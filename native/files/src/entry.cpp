#include "entry.h"
#include "drive.h"

#include <QDateTime>
#include <QElapsedTimer>
#include <QDir>
#include <QFile>
#include <QMimeDatabase>
#include <QSet>
#include <QStandardPaths>
#include <QStorageInfo>
#include <QUrl>

#include <gio/gio.h>

#include <cerrno>
#include <cstring>
#include <deque>
#include <set>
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
// read (it went away meanwhile).
bool fill(int fd, const char *n, const QString &base, MimeCache &mimes, const QSet<QString> &hidden, Entry &e) {
  e.name = QFile::decodeName(n);
  e.path = base + e.name;
  struct stat st;
  if (fstatat(fd, n, &st, AT_SYMLINK_NOFOLLOW) != 0) return false;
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
    const QString name = file.chopped(10);
    const QString filePath = root + "/files/" + name;
    struct stat st;
    if (lstat(QFile::encodeName(filePath).constData(), &st) != 0) continue;
    Entry e;
    e.name = name;
    e.path = filePath;
    e.id = filePath;
    e.uri = QUrl::fromLocalFile(filePath).toString(QUrl::FullyEncoded);
    // An entry whose Path isn't allowed is listed by its name in the Trash,
    // with no place to go back to: Restore refuses it, Delete takes it.
    const Listing::TrashInfo ti = Listing::readTrashInfo(info.filePath(file), root, topdir);
    e.origPath = ti.origPath;
    if (!ti.origPath.isEmpty()) e.name = QFileInfo(ti.origPath).fileName();
    e.deleted = ti.deleted;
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
    for (const QString &dir : {root + "/.Trash-" + uid, root + "/.Trash/" + uid})
      if (trashRootUsable(dir, root)) out.push_back({dir, root});
  }
  return out;
}

namespace {

// A real folder (lstat: not a link to one). `absentOk`: or nothing there.
bool realDir(const QString &path, bool absentOk, struct stat *out = nullptr) {
  struct stat st;
  if (lstat(QFile::encodeName(path).constData(), &st) != 0) return absentOk && errno == ENOENT;
  if (out) *out = st;
  return S_ISDIR(st.st_mode);
}

// The parent of `path` as it resolves on disk (links followed), from the
// nearest folder of it that exists.
QString resolvedParent(const QString &path) {
  QString dir = QFileInfo(path).absolutePath();
  for (;;) {
    const QString real = QFileInfo(dir).canonicalFilePath();
    if (!real.isEmpty()) return real;
    const QString up = QFileInfo(dir).absolutePath();
    if (up == dir) return {};
    dir = up;
  }
}

bool within(const QString &path, const QString &dir) {
  return path == dir || path.startsWith(dir == "/" ? dir : dir + '/');
}

}

bool Listing::trashRootUsable(const QString &root, const QString &topdir) {
  if (topdir.isEmpty()) return true;
  const QString uid = QString::number(getuid());
  struct stat st;
  if (root == topdir + "/.Trash/" + uid) {
    // Shared by everyone on the volume: only the sticky bit keeps others
    // from replacing this person's folder in it.
    if (!realDir(topdir + "/.Trash", false, &st) || !(st.st_mode & S_ISVTX)) return false;
  } else if (root != topdir + "/.Trash-" + uid) {
    return false;
  }
  // A volume without owners (FAT, exFAT, NTFS) gives every file to the
  // person it is mounted for, so this holds there too.
  if (!realDir(root, false, &st) || st.st_uid != getuid()) return false;
  return realDir(root + "/files", true) && realDir(root + "/info", true);
}

Listing::TrashInfo Listing::readTrashInfo(const QString &infoFile, const QString &root, const QString &topdir) {
  TrashInfo out;
  QFile f(infoFile);
  if (!f.open(QIODevice::ReadOnly)) return out;
  // Plain key=value lines in the [Trash Info] group: not QSettings, which
  // reads a comma as a list and a ; or \ as more than a character.
  // A key there twice counts the first time, as the specification says.
  QByteArray rawPath, rawDate;
  bool inGroup = false, hasPath = false, hasDate = false;
  for (const QByteArray &whole : f.read(64 * 1024).split('\n')) {
    const QByteArray line = whole.trimmed();
    if (line.startsWith('[')) inGroup = line == "[Trash Info]";
    else if (!inGroup) continue;
    else if (!hasPath && line.startsWith("Path=")) { rawPath = line.mid(5); hasPath = true; }
    else if (!hasDate && line.startsWith("DeletionDate=")) { rawDate = line.mid(13); hasDate = true; }
  }
  const auto when = QDateTime::fromString(QString::fromLatin1(rawDate), Qt::ISODate);
  out.deleted = when.isValid() ? when.toMSecsSinceEpoch() : 0;

  const QByteArray bytes = QByteArray::fromPercentEncoding(rawPath);
  if (bytes.isEmpty() || bytes.contains('\0')) return out;
  const QString p = QFile::decodeName(bytes);
  for (const auto &part : p.split('/'))
    if (part == "..") return out;
  if (p.startsWith('/')) {
    // Only the home trash may name a place anywhere.
    if (topdir.isEmpty()) out.origPath = QDir::cleanPath(p);
    return out;
  }
  // A relative path is from the folder the trash folder is in: the volume,
  // or for the home trash $XDG_DATA_HOME.
  const QString base = topdir.isEmpty() ? QFileInfo(root).absolutePath() : topdir;
  const QString orig = QDir::cleanPath(base + '/' + p);
  if (!within(orig, base) || orig == base) return out;
  if (!topdir.isEmpty()) {
    // And stays on the volume as its folders resolve: a link on the drive
    // can't lead Restore elsewhere.
    const QString top = QFileInfo(topdir).canonicalFilePath();
    const QString parent = resolvedParent(orig);
    if (top.isEmpty() || parent.isEmpty() || !within(parent, top)) return out;
  }
  out.origPath = orig;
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

namespace {

// A cache directory tag (bford.info/cachedir): a file that starts with this.
bool cacheTag(int fd) {
  static const char sig[] = "Signature: 8a477f597d28d172789f06886806bc55";
  const int tag = ::openat(fd, "CACHEDIR.TAG", O_RDONLY | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK);
  if (tag < 0) return false;
  char head[sizeof sig - 1];
  const ssize_t got = ::read(tag, head, sizeof head);
  ::close(tag);
  return got == ssize_t(sizeof head) && memcmp(head, sig, sizeof head) == 0;
}

}

QString Listing::search(const QString &root, const SearchQuery::Query &query, bool showHidden, int limit, qint64 nowMs,
                        const std::atomic<bool> &cancel, const std::function<void(QVector<Entry>, bool, bool)> &batch) {
  const QByteArray native = QFile::encodeName(root);
  struct stat top;
  if (::stat(native.constData(), &top) != 0) return openError(errno);
  if (!S_ISDIR(top.st_mode)) return openError(ENOTDIR);
  // The mount table names real folders: the one searched may be a link.
  QByteArray real = native;
  if (char *rp = ::realpath(native.constData(), nullptr)) { real = rp; free(rp); }
  const Drive::Mounts mounts = Drive::mountsFor(real);
  const QByteArray realBase = real.endsWith('/') ? real : real + '/';

  MimeCache mimes;
  QVector<Entry> found;
  int total = 0;
  QElapsedTimer clock;
  clock.start();
  struct Folder {
    QString rel;
    dev_t parentDev;
    bool late;
  };
  // Breadth first, so what is near the folder comes first. A folder marked
  // as a cache (CACHEDIR.TAG, as Cargo's target/ and uv's cache have), one
  // with a .nomedia, and node_modules are looked in after everything else:
  // their thousands of files don't fill the results before the person's own.
  std::deque<Folder> queue{{QString(), top.st_dev, false}}, later;
  bool lateNow = false;
  std::set<std::pair<dev_t, ino_t>> seen;
  const QString base = root.endsWith('/') ? root : root + '/';
  while (total < limit) {
    if (cancel.load(std::memory_order_relaxed)) return {};
    if (queue.empty()) {
      if (later.empty()) break;
      std::swap(queue, later);
      lateNow = true;
    }
    const Folder folder = queue.front();
    queue.pop_front();
    const QString &rel = folder.rel;
    const QString dir = rel.isEmpty() ? root : base + rel;
    // Another drive, a share, /proc: not opened (an automount would wait).
    if (!rel.isEmpty() && mounts.others.contains(realBase + QFile::encodeName(rel))) continue;
    // The folder searched may itself be a link; the ones found in it are
    // never followed.
    int fd = ::open(QFile::encodeName(dir).constData(), O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NONBLOCK | (rel.isEmpty() ? 0 : O_NOFOLLOW));
    if (fd < 0) continue;
    struct stat st;
    // A snapshot holds copies of what is found where it is now; a folder
    // seen already (a bind mount) isn't searched twice.
    if (fstat(fd, &st) != 0 || (!rel.isEmpty() && st.st_dev != folder.parentDev && Drive::isSnapshot(fd))
        || seen.count({st.st_dev, st.st_ino})) { ::close(fd); continue; }
    DIR *d = fdopendir(fd);
    if (!d) { ::close(fd); continue; }
    std::vector<std::pair<QByteArray, unsigned char>> names;
    bool marked = false;
    while (struct dirent *de = readdir(d)) {
      const char *n = de->d_name;
      if (n[0] == '.' && (n[1] == 0 || (n[1] == '.' && n[2] == 0))) continue;
      if (!rel.isEmpty() && !folder.late && !lateNow && (strcmp(n, ".nomedia") == 0 || (strcmp(n, "CACHEDIR.TAG") == 0 && cacheTag(fd)))) marked = true;
      names.push_back({QByteArray(n), de->d_type});
    }
    // The folder searched is never put off: it is what was asked for.
    if (marked) {
      later.push_back({rel, folder.parentDev, true});
      closedir(d);
      continue;
    }
    seen.insert({st.st_dev, st.st_ino});
    const QSet<QString> hidden = hiddenList(dir);
    const QString prefix = dir.endsWith('/') ? dir : dir + '/';
    const bool late = folder.late || lateNow;
    auto look = [&](const QString &name) {
      const QString sub = rel.isEmpty() ? name : rel + '/' + name;
      const bool wait = !late && name == QLatin1String("node_modules");
      (wait ? later : queue).push_back({sub, st.st_dev, late || wait});
    };
    for (const auto &[bytes, type] : names) {
      if (cancel.load(std::memory_order_relaxed)) break;
      const char *n = bytes.constData();
      if (n[0] == '.' && !showHidden) continue;
      const QString name = QFile::decodeName(n);
      const SearchQuery::Subject subject(name, rel);
      const bool match = SearchQuery::matches(query, subject);
      // A folder is looked into unless it is hidden or a link. One that
      // isn't a result needs no stat: open() above refuses a link.
      if (!match && type == DT_DIR) {
        if (showHidden || !(name.endsWith('~') || hidden.contains(name))) look(name);
        continue;
      }
      if (!match && type != DT_UNKNOWN) continue;
      Entry e;
      if (!fill(fd, n, prefix, mimes, hidden, e)) continue;
      if (e.isDir && !e.isLink && (showHidden || !e.hidden)) look(name);
      if (!match || (e.hidden && !showHidden)) continue;
      e.rel = rel;
      // What waited for the rest comes after it in the order too.
      e.late = late;
      e.score = SearchQuery::score(query, subject, e.modified, nowMs) - (late ? SearchQuery::Late : 0);
      found.push_back(std::move(e));
      if (++total >= limit) break;
    }
    closedir(d);
    if (!found.isEmpty() && clock.elapsed() > 150) {
      batch(std::move(found), false, false);
      found.clear();
      clock.restart();
    }
  }
  if (cancel.load()) return {};
  batch(std::move(found), true, total >= limit);
  return {};
}
