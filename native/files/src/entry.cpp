#include "entry.h"

#include <QDateTime>
#include <QElapsedTimer>
#include <QDir>
#include <QFile>
#include <QMimeDatabase>
#include <QSet>
#include <QSettings>
#include <QStandardPaths>
#include <QStorageInfo>
#include <QUrl>

#include <gio/gio.h>

#include <dirent.h>
#include <fcntl.h>
#include <sys/stat.h>
#include <unistd.h>

namespace {

const QSet<QString> &archiveTypes() {
  static const QSet<QString> set = {
    "application/zip", "application/x-tar", "application/x-7z-compressed", "application/vnd.rar",
    "application/x-rar", "application/gzip", "application/x-xz", "application/zstd", "application/x-bzip2",
    "application/x-compressed-tar", "application/x-xz-compressed-tar", "application/x-zstd-compressed-tar",
    "application/x-bzip2-compressed-tar", "application/x-lzma", "application/x-cpio", "application/x-iso9660-image",
    "application/vnd.debian.binary-package", "application/x-rpm", "application/java-archive",
    "application/x-zstd-compressed-tar"};
  return set;
}

const QSet<QString> &codeTypes() {
  static const QSet<QString> set = {
    "application/x-shellscript", "application/javascript", "application/json", "application/xml",
    "application/toml", "application/x-yaml", "application/yaml", "application/x-python", "application/x-perl",
    "application/x-ruby", "application/x-php", "application/sql", "application/x-desktop",
    "application/x-qml", "text/x-qml", "application/x-sharedlib-source"};
  return set;
}

bool starts(const QString &s, const char *prefix) { return s.startsWith(QLatin1String(prefix)); }

// Names a folder's `.hidden` file lists, as GIO and Thunar honour it.
QSet<QString> hiddenList(const QString &dir) {
  QSet<QString> out;
  QFile f(dir + "/.hidden");
  if (!f.open(QIODevice::ReadOnly)) return out;
  const auto lines = QString::fromUtf8(f.readAll()).split('\n');
  for (const auto &l : lines)
    if (!l.isEmpty()) out.insert(l);
  return out;
}

// MIME types by name. A folder holds a few kinds of file many times over:
// each extension is looked up once. The whole suffix is the key ("tar.gz",
// not "gz") and case counts, as the shared-mime-info patterns do.
struct MimeCache {
  QMimeDatabase mimes;
  QHash<QString, QString> bySuffix;
  QString of(const QString &name) {
    const int dot = name.indexOf('.', 1);
    if (dot <= 0) return mimes.mimeTypeForFile(name, QMimeDatabase::MatchExtension).name();
    const QString suffix = name.mid(dot);
    auto it = bySuffix.constFind(suffix);
    if (it != bySuffix.constEnd()) return *it;
    const QString m = mimes.mimeTypeForFile(name, QMimeDatabase::MatchExtension).name();
    bySuffix.insert(suffix, m);
    return m;
  }
};

// One entry of the folder open as `fd`, by its stat. False when it can't be
// read (it went away meanwhile). `dev` is the device it is on, for a walk
// that stays on one filesystem.
bool fill(int fd, const char *n, const QString &base, MimeCache &mimes, const QSet<QString> &hidden, Entry &e,
          dev_t *dev = nullptr) {
  e.name = QFile::decodeName(n);
  e.path = base + e.name;
  struct stat st;
  if (fstatat(fd, n, &st, AT_SYMLINK_NOFOLLOW) != 0) return false;
  if (dev) *dev = st.st_dev;
  if (S_ISLNK(st.st_mode)) {
    e.isLink = true;
    struct stat target;
    if (fstatat(fd, n, &target, 0) == 0) st = target;
    else e.broken = true;
  }
  e.isDir = S_ISDIR(st.st_mode);
  e.size = e.isDir ? 0 : st.st_size;
  e.modified = qint64(st.st_mtim.tv_sec) * 1000 + st.st_mtim.tv_nsec / 1000000;
  e.executable = !e.isDir && (st.st_mode & 0111);
  e.hidden = n[0] == '.' || e.name.endsWith('~') || hidden.contains(e.name);
  if (e.isDir) e.mime = QStringLiteral("inode/directory");
  else if (e.broken) e.mime = QStringLiteral("inode/symlink");
  else if (!S_ISREG(st.st_mode)) e.mime = QStringLiteral("inode/x-special");
  else e.mime = mimes.of(e.name);
  if (e.mime == "application/octet-stream" && st.st_size == 0) e.mime = QStringLiteral("application/x-zerosize");
  return true;
}

QString openError(int error, bool *notFound = nullptr) {
  const bool missing = error == ENOENT || error == ENOTDIR;
  if (notFound) *notFound = missing;
  return error == EACCES ? QStringLiteral("You don't have permission to open this folder.")
    : missing ? QStringLiteral("This folder doesn't exist.")
    : QString::fromLocal8Bit(strerror(error));
}

Listing::Result readLocal(const QString &dir, const std::atomic<bool> &cancel) {
  Listing::Result r;
  QByteArray native = QFile::encodeName(dir);
  int fd = ::open(native.constData(), O_RDONLY | O_DIRECTORY | O_CLOEXEC);
  if (fd < 0) {
    r.error = openError(errno, &r.notFound);
    return r;
  }
  DIR *d = fdopendir(fd);
  if (!d) { ::close(fd); r.error = QString::fromLocal8Bit(strerror(errno)); return r; }

  MimeCache mimes;
  const QSet<QString> hidden = hiddenList(dir);
  const QString base = dir.endsWith('/') ? dir : dir + '/';
  r.entries.reserve(256);
  while (struct dirent *de = readdir(d)) {
    if (cancel.load(std::memory_order_relaxed)) break;
    const char *n = de->d_name;
    if (n[0] == '.' && (n[1] == 0 || (n[1] == '.' && n[2] == 0))) continue;
    Entry e;
    if (fill(fd, n, base, mimes, hidden, e)) r.entries.push_back(std::move(e));
  }
  closedir(d);
  return r;
}

QString str(GFileInfo *info, const char *attr) {
  const char *v = g_file_info_get_attribute_string(info, attr);
  return v ? QString::fromUtf8(v) : QString();
}

Listing::Result readGio(const QString &location, const std::atomic<bool> &cancel) {
  Listing::Result r;
  GFile *dir = g_file_new_for_commandline_arg(location.toUtf8().constData());
  GCancellable *c = g_cancellable_new();
  GError *err = nullptr;
  GFileEnumerator *en = g_file_enumerate_children(dir,
    "standard::name,standard::display-name,standard::type,standard::size,standard::is-hidden,"
    "standard::is-backup,standard::is-symlink,standard::fast-content-type,standard::content-type,"
    "standard::target-uri,time::modified,access::can-execute",
    G_FILE_QUERY_INFO_NONE, c, &err);
  if (!en) {
    r.notMounted = err && g_error_matches(err, G_IO_ERROR, G_IO_ERROR_NOT_MOUNTED);
    r.notFound = err && g_error_matches(err, G_IO_ERROR, G_IO_ERROR_NOT_FOUND);
    r.error = err ? QString::fromUtf8(err->message) : QStringLiteral("This place can't be opened.");
    if (err) g_error_free(err);
    g_object_unref(c);
    g_object_unref(dir);
    return r;
  }
  while (!cancel.load(std::memory_order_relaxed)) {
    GFileInfo *info = g_file_enumerator_next_file(en, c, &err);
    if (!info) break;
    Entry e;
    e.name = QString::fromUtf8(g_file_info_get_display_name(info));
    GFile *child = g_file_enumerator_get_child(en, info);
    char *uri = g_file_get_uri(child);
    char *path = g_file_get_path(child);
    e.uri = QString::fromUtf8(uri);
    e.path = path ? QString::fromUtf8(path) : QString();
    g_free(uri);
    g_free(path);
    g_object_unref(child);
    GFileType type = g_file_info_get_file_type(info);
    e.mountable = type == G_FILE_TYPE_MOUNTABLE || type == G_FILE_TYPE_SHORTCUT;
    e.isDir = type == G_FILE_TYPE_DIRECTORY || e.mountable;
    e.target = str(info, G_FILE_ATTRIBUTE_STANDARD_TARGET_URI);
    e.isLink = g_file_info_get_is_symlink(info);
    e.hidden = g_file_info_get_is_hidden(info) || g_file_info_get_is_backup(info);
    e.size = e.isDir ? 0 : g_file_info_get_size(info);
    if (g_file_info_has_attribute(info, G_FILE_ATTRIBUTE_TIME_MODIFIED))
      e.modified = qint64(g_file_info_get_attribute_uint64(info, G_FILE_ATTRIBUTE_TIME_MODIFIED)) * 1000;
    e.executable = !e.isDir && g_file_info_get_attribute_boolean(info, G_FILE_ATTRIBUTE_ACCESS_CAN_EXECUTE);
    QString ct = str(info, G_FILE_ATTRIBUTE_STANDARD_CONTENT_TYPE);
    if (ct.isEmpty()) ct = str(info, G_FILE_ATTRIBUTE_STANDARD_FAST_CONTENT_TYPE);
    e.mime = e.isDir ? QStringLiteral("inode/directory") : ct;
    g_object_unref(info);
    r.entries.push_back(std::move(e));
  }
  if (err) {
    r.error = QString::fromUtf8(err->message);
    g_error_free(err);
  }
  g_object_unref(en);
  g_object_unref(c);
  g_object_unref(dir);
  return r;
}

// One trash folder (files/ and info/ under `root`), as the freedesktop.org
// Trash specification lays it out. `topdir` is the volume a per-volume trash
// belongs to: its Path= lines are relative to it.
void readTrashDir(const QString &root, const QString &topdir, Listing::Result &r, const std::atomic<bool> &cancel) {
  QDir info(root + "/info");
  if (!info.exists()) return;
  QMimeDatabase mimes;
  const auto infos = info.entryList({"*.trashinfo"}, QDir::Files | QDir::Hidden);
  for (const auto &file : infos) {
    if (cancel.load(std::memory_order_relaxed)) return;
    // Plain key=value lines; not QSettings, which reads a comma as a list.
    QString rawPath, rawDate;
    QFile infoFile(info.filePath(file));
    if (!infoFile.open(QIODevice::ReadOnly)) continue;
    for (const auto &line : QString::fromUtf8(infoFile.readAll()).split('\n')) {
      if (line.startsWith("Path=")) rawPath = line.mid(5).trimmed();
      else if (line.startsWith("DeletionDate=")) rawDate = line.mid(13).trimmed();
    }
    const QString name = file.chopped(10);
    const QString filePath = root + "/files/" + name;
    struct stat st;
    if (lstat(QFile::encodeName(filePath).constData(), &st) != 0) continue;
    Entry e;
    e.name = name;
    e.path = filePath;
    e.id = filePath;
    e.uri = QUrl::fromLocalFile(filePath).toString(QUrl::FullyEncoded);
    QString orig = QUrl::fromPercentEncoding(rawPath.toUtf8());
    if (!orig.startsWith('/')) orig = topdir + '/' + orig;
    e.origPath = orig;
    e.name = QFileInfo(orig).fileName();
    const auto when = QDateTime::fromString(rawDate, Qt::ISODate);
    e.deleted = when.isValid() ? when.toMSecsSinceEpoch() : 0;
    e.isDir = S_ISDIR(st.st_mode);
    e.isLink = S_ISLNK(st.st_mode);
    e.size = e.isDir ? 0 : st.st_size;
    e.modified = qint64(st.st_mtim.tv_sec) * 1000;
    e.mime = e.isDir ? QStringLiteral("inode/directory") : mimes.mimeTypeForFile(e.name, QMimeDatabase::MatchExtension).name();
    r.entries.push_back(std::move(e));
  }
}

}

QString Kind::of(const Entry &e) {
  const QString &m = e.mime;
  if (e.mountable) return QStringLiteral("share");
  if (e.isDir) return QStringLiteral("folder");
  if (e.broken) return QStringLiteral("link");
  if (starts(m, "image/")) return QStringLiteral("image");
  if (starts(m, "video/")) return QStringLiteral("video");
  if (starts(m, "audio/")) return QStringLiteral("audio");
  if (m == "application/pdf") return QStringLiteral("pdf");
  if (archiveTypes().contains(m)) return QStringLiteral("archive");
  if (codeTypes().contains(m) || starts(m, "text/x-") || m == "text/css" || m == "text/html"
      || m == "text/markdown" || m == "text/javascript")
    return m == "text/markdown" ? QStringLiteral("text") : QStringLiteral("code");
  if (starts(m, "text/")) return QStringLiteral("text");
  if (starts(m, "application/vnd.oasis.opendocument") || starts(m, "application/vnd.openxmlformats")
      || starts(m, "application/vnd.ms-") || m == "application/msword" || m == "application/rtf")
    return QStringLiteral("document");
  if (m == "application/x-executable" || m == "application/x-pie-executable" || m == "application/x-sharedlib"
      || m == "application/vnd.appimage" || (e.executable && m == "application/octet-stream"))
    return QStringLiteral("program");
  return QStringLiteral("file");
}

bool Listing::isLocal(const QString &location) { return location.startsWith('/'); }

QString Listing::trashLocation() { return QStringLiteral("trash:///"); }

QString Listing::trashDir() {
  return QStandardPaths::writableLocation(QStandardPaths::GenericDataLocation) + "/Trash";
}

Listing::Result Listing::read(const QString &location, const std::atomic<bool> &cancel) {
  if (location == trashLocation()) return readTrash(cancel);
  if (isLocal(location)) {
    Result r = readLocal(location, cancel);
    // Read-only mounts answer EROFS, folders of others EACCES.
    r.writable = ::access(QFile::encodeName(location).constData(), W_OK | X_OK) == 0;
    return r;
  }
  Result r = readGio(location, cancel);
  GFile *dir = g_file_new_for_commandline_arg(location.toUtf8().constData());
  if (GFileInfo *info = g_file_query_info(dir, G_FILE_ATTRIBUTE_ACCESS_CAN_WRITE, G_FILE_QUERY_INFO_NONE, nullptr, nullptr)) {
    if (g_file_info_has_attribute(info, G_FILE_ATTRIBUTE_ACCESS_CAN_WRITE))
      r.writable = g_file_info_get_attribute_boolean(info, G_FILE_ATTRIBUTE_ACCESS_CAN_WRITE);
    g_object_unref(info);
  }
  g_object_unref(dir);
  return r;
}

QList<QPair<QString, QString>> Listing::trashRoots() {
  QList<QPair<QString, QString>> out{{trashDir(), QString()}};
  const QString uid = QString::number(getuid());
  // The mount table as text, as the window's other mount questions read it:
  // nothing here waits on a mount, and a share's trash isn't looked for
  // (a share that is away would hang the look).
  static const QSet<QString> skip = {"proc", "sysfs", "devtmpfs", "devpts", "tmpfs", "cgroup2", "securityfs",
    "pstore", "efivarfs", "bpf", "tracefs", "debugfs", "configfs", "fusectl", "mqueue", "hugetlbfs", "autofs",
    "binfmt_misc", "overlay", "squashfs", "ramfs", "nsfs", "cifs", "smb3", "nfs", "nfs4", "9p", "sshfs"};
  QFile f(QStringLiteral("/proc/self/mountinfo"));
  if (!f.open(QIODevice::ReadOnly)) return out;
  QString homeMount;
  QList<QPair<QString, QString>> mounts;  // point, type
  for (const auto &line : QString::fromUtf8(f.readAll()).split('\n')) {
    const auto parts = line.split(' ');
    const int dash = parts.indexOf("-");
    if (parts.size() < 6 || dash < 0 || dash + 1 >= parts.size()) continue;
    QString point = parts[4];
    point.replace("\\040", " ");
    const QString type = parts[dash + 1];
    const bool readOnly = parts[5].split(',').contains("ro");
    const QString home = QDir::homePath();
    if ((home == point || home.startsWith(point == "/" ? point : point + '/')) && point.size() > homeMount.size()) homeMount = point;
    if (readOnly || skip.contains(type) || type.startsWith("fuse")) continue;
    mounts.push_back({point, type});
  }
  QSet<QString> seen;
  for (const auto &m : mounts) {
    const QString &root = m.first;
    if (root == "/" || root == homeMount || seen.contains(root)) continue;
    seen.insert(root);
    out.push_back({root + "/.Trash-" + uid, root});
    out.push_back({root + "/.Trash/" + uid, root});
  }
  return out;
}

Listing::Result Listing::readTrash(const std::atomic<bool> &cancel) {
  Result r;
  for (const auto &t : trashRoots()) readTrashDir(t.first, t.second, r, cancel);
  return r;
}

QVector<QPair<QString, QString>> Listing::sniff(const QVector<Entry> &entries, const std::atomic<bool> &cancel) {
  QVector<QPair<QString, QString>> out;
  QMimeDatabase mimes;
  int looked = 0;
  for (const auto &e : entries) {
    if (cancel.load(std::memory_order_relaxed) || looked > 4000) break;
    if (e.isDir || e.path.isEmpty() || e.size == 0 || e.mime != "application/octet-stream") continue;
    ++looked;
    const QString m = mimes.mimeTypeForFile(e.path, QMimeDatabase::MatchContent).name();
    if (m != e.mime) out.push_back({e.name, m});
  }
  return out;
}

QString Listing::search(const QString &root, const QString &text, bool showHidden, int limit,
                        const std::atomic<bool> &cancel, const std::function<void(QVector<Entry>, bool)> &batch) {
  const QByteArray native = QFile::encodeName(root);
  struct stat top;
  if (::stat(native.constData(), &top) != 0) return openError(errno);
  if (!S_ISDIR(top.st_mode)) return openError(ENOTDIR);

  MimeCache mimes;
  QVector<Entry> found;
  int total = 0;
  QElapsedTimer clock;
  clock.start();
  // Breadth first, so what is near the folder comes first.
  QStringList queue{QString()};
  const QString base = root.endsWith('/') ? root : root + '/';
  while (!queue.isEmpty() && total < limit) {
    if (cancel.load(std::memory_order_relaxed)) return {};
    const QString rel = queue.takeFirst();
    const QString dir = rel.isEmpty() ? root : base + rel;
    // The folder searched may itself be a link; the ones found in it are
    // never followed.
    int fd = ::open(QFile::encodeName(dir).constData(), O_RDONLY | O_DIRECTORY | O_CLOEXEC | (rel.isEmpty() ? 0 : O_NOFOLLOW));
    if (fd < 0) continue;
    DIR *d = fdopendir(fd);
    if (!d) { ::close(fd); continue; }
    const QSet<QString> hidden = hiddenList(dir);
    const QString prefix = dir.endsWith('/') ? dir : dir + '/';
    while (struct dirent *de = readdir(d)) {
      if (cancel.load(std::memory_order_relaxed)) break;
      const char *n = de->d_name;
      if (n[0] == '.' && (n[1] == 0 || (n[1] == '.' && n[2] == 0))) continue;
      if (n[0] == '.' && !showHidden) continue;
      const QString name = QFile::decodeName(n);
      const bool match = name.contains(text, Qt::CaseInsensitive);
      // A folder is looked into unless it is hidden, a link, or another
      // filesystem mounted inside this one (a drive, a share).
      const bool maybeDir = de->d_type == DT_DIR || de->d_type == DT_UNKNOWN;
      if (!match && !maybeDir) continue;
      Entry e;
      dev_t dev = 0;
      if (!fill(fd, n, prefix, mimes, hidden, e, &dev)) continue;
      if (e.isDir && !e.isLink && dev == top.st_dev && (showHidden || !e.hidden))
        queue << (rel.isEmpty() ? e.name : rel + '/' + e.name);
      if (!match || (e.hidden && !showHidden)) continue;
      e.rel = rel;
      found.push_back(std::move(e));
      if (++total >= limit) break;
    }
    closedir(d);
    if (!found.isEmpty() && clock.elapsed() > 150) {
      batch(std::move(found), false);
      found.clear();
      clock.restart();
    }
  }
  if (cancel.load()) return {};
  batch(std::move(found), true);
  return {};
}
