#include "fileinfo.h"

#include "entry.h"
#include "background.h"

#include <QCoreApplication>
#include <QElapsedTimer>
#include <QFile>
#include <QFileInfo>
#include <QMimeDatabase>
#include <QPointer>
#include <QThreadPool>
#include <QUrl>

#include <gio/gio.h>

#include <functional>

#include <dirent.h>
#include <fcntl.h>
#include <grp.h>
#include <pwd.h>
#include <sys/stat.h>
#include <unistd.h>

namespace {

QString pathOf(const QString &location) {
  if (location.startsWith('/')) return location;
  GFile *f = g_file_new_for_commandline_arg(location.toUtf8().constData());
  char *p = g_file_get_path(f);
  QString out = p ? QString::fromUtf8(p) : QString();
  g_free(p);
  g_object_unref(f);
  return out;
}

qint64 ms(const struct statx_timestamp &t) { return qint64(t.tv_sec) * 1000 + t.tv_nsec / 1000000; }

QString userName(uid_t uid) {
  struct passwd *pw = getpwuid(uid);
  return pw ? QString::fromLocal8Bit(pw->pw_name) : QString::number(uid);
}

QString groupName(gid_t gid) {
  struct group *gr = getgrgid(gid);
  return gr ? QString::fromLocal8Bit(gr->gr_name) : QString::number(gid);
}

// The filesystem a path is on, from the mount table as text, so a share
// that doesn't answer never holds the window up.
QString filesystemOf(const QString &path) {
  QFile f("/proc/self/mountinfo");
  if (!f.open(QIODevice::ReadOnly)) return {};
  QString best, type;
  for (const auto &line : QString::fromUtf8(f.readAll()).split('\n')) {
    const auto parts = line.split(' ');
    const int dash = parts.indexOf("-");
    if (parts.size() < 5 || dash < 0 || dash + 1 >= parts.size()) continue;
    QString point = parts[4];
    point.replace("\\040", " ");
    if ((path == point || path.startsWith(point == "/" ? point : point + '/')) && point.size() >= best.size()) {
      best = point;
      type = parts[dash + 1];
    }
  }
  return type;
}

struct Totals {
  qint64 bytes = 0;
  int files = 0;
  int folders = 0;
  int unreadable = 0;
};

// Every file and folder under `dir` (open as `fd`), not following links nor
// leaving the filesystem it started on.
void walk(int fd, dev_t dev, Totals &t, const std::atomic<bool> &cancel, const std::function<void()> &tick) {
  DIR *d = fdopendir(fd);
  if (!d) { ::close(fd); ++t.unreadable; return; }
  while (struct dirent *de = readdir(d)) {
    if (cancel.load(std::memory_order_relaxed)) break;
    const char *n = de->d_name;
    if (n[0] == '.' && (n[1] == 0 || (n[1] == '.' && n[2] == 0))) continue;
    struct stat st;
    if (fstatat(dirfd(d), n, &st, AT_SYMLINK_NOFOLLOW) != 0) continue;
    if (S_ISDIR(st.st_mode)) {
      ++t.folders;
      if (st.st_dev != dev) continue;
      int child = openat(dirfd(d), n, O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW);
      if (child >= 0) walk(child, dev, t, cancel, tick);
      else ++t.unreadable;
    } else {
      ++t.files;
      t.bytes += st.st_size;
    }
    tick();
  }
  closedir(d);
}

}

FileInfo::FileInfo(QObject *parent) : QObject(parent) {}

FileInfo::~FileInfo() {
  for (const auto &c : std::as_const(m_running)) c->store(true);
}

namespace {
QVariantMap readInfo(const QString &location);
}

int FileInfo::read(const QString &location) {
  const int id = m_next++;
  QPointer<FileInfo> self(this);
  backgroundPool()->start([self, id, location] {
    const QVariantMap info = readInfo(location);
    QMetaObject::invokeMethod(qApp, [self, id, info] { if (self) Q_EMIT self->readDone(id, info); }, Qt::QueuedConnection);
  });
  return id;
}

namespace {
QVariantMap readInfo(const QString &location) {
  QVariantMap m;
  const QString path = pathOf(location);
  m["location"] = location;
  m["path"] = path;
  if (path.isEmpty()) {
    // A place with no local path (a server's list of shares): GIO's facts.
    GFile *f = g_file_new_for_commandline_arg(location.toUtf8().constData());
    GError *err = nullptr;
    GFileInfo *info = g_file_query_info(f, "standard::display-name,standard::content-type,standard::size,time::modified",
      G_FILE_QUERY_INFO_NONE, nullptr, &err);
    if (!info) {
      m["error"] = err ? QString::fromUtf8(err->message) : QStringLiteral("This place can't be read.");
      if (err) g_error_free(err);
      g_object_unref(f);
      return m;
    }
    m["name"] = QString::fromUtf8(g_file_info_get_display_name(info));
    const char *type = g_file_info_get_content_type(info);
    m["mime"] = type ? QString::fromUtf8(type) : QStringLiteral("inode/directory");
    m["isDir"] = true;
    m["modified"] = double(g_file_info_get_attribute_uint64(info, G_FILE_ATTRIBUTE_TIME_MODIFIED)) * 1000;
    g_object_unref(info);
    g_object_unref(f);
    return m;
  }

  const QByteArray native = QFile::encodeName(path);
  struct statx lst, st;
  if (statx(AT_FDCWD, native.constData(), AT_SYMLINK_NOFOLLOW, STATX_ALL | STATX_BTIME, &lst) != 0) {
    m["error"] = errno == ENOENT ? QStringLiteral("It isn't there anymore: it was moved, renamed or deleted.")
      : errno == EACCES ? QStringLiteral("You don't have permission to see this.")
      : QString::fromLocal8Bit(strerror(errno));
    return m;
  }
  const bool link = S_ISLNK(lst.stx_mode);
  st = lst;
  bool broken = false;
  if (link && statx(AT_FDCWD, native.constData(), 0, STATX_ALL | STATX_BTIME, &st) != 0) { st = lst; broken = true; }

  const QFileInfo fi(path);
  m["name"] = path == "/" ? QStringLiteral("/") : fi.fileName();
  m["folder"] = fi.absolutePath();
  m["isLink"] = link;
  m["broken"] = broken;
  if (link) m["target"] = fi.symLinkTarget().isEmpty() ? QFile::symLinkTarget(path) : fi.symLinkTarget();
  const bool dir = S_ISDIR(st.stx_mode);
  m["isDir"] = dir;
  m["mime"] = dir ? QStringLiteral("inode/directory")
    : broken ? QStringLiteral("inode/symlink")
    : QMimeDatabase().mimeTypeForFile(path).name();
  m["size"] = double(st.stx_size);
  m["modified"] = double(ms(st.stx_mtime));
  m["accessed"] = double(ms(st.stx_atime));
  m["created"] = (st.stx_mask & STATX_BTIME) ? double(ms(st.stx_btime)) : 0.0;
  m["mode"] = int(st.stx_mode & 07777);
  m["owner"] = userName(st.stx_uid);
  m["group"] = groupName(st.stx_gid);
  m["mine"] = st.stx_uid == getuid();
  m["executable"] = !dir && (st.stx_mode & 0111);
  m["filesystem"] = filesystemOf(path);

  // A file on a network place (gvfs reaches it through its FUSE folder) is
  // named and placed by its address, and has no permissions to change here:
  // the server keeps them.
  GFile *g = g_file_new_for_commandline_arg(location.toUtf8().constData());
  char *uri = g_file_get_uri(g);
  if (uri && strncmp(uri, "file://", 7) != 0) {
    GFileInfo *info = g_file_query_info(g, G_FILE_ATTRIBUTE_STANDARD_DISPLAY_NAME, G_FILE_QUERY_INFO_NONE, nullptr, nullptr);
    if (info) {
      m["name"] = QString::fromUtf8(g_file_info_get_display_name(info));
      g_object_unref(info);
    }
    if (GFile *parent = g_file_get_parent(g)) {
      char *p = g_file_get_uri(parent);
      m["folder"] = QUrl::fromPercentEncoding(QByteArray(p));
      g_free(p);
      g_object_unref(parent);
    }
    m.remove("mode");
    m["remote"] = true;
  }
  g_free(uri);
  g_object_unref(g);
  return m;
}
}

int FileInfo::measure(const QStringList &locations) {
  const int id = m_next++;
  auto cancel = std::make_shared<std::atomic<bool>>(false);
  m_running.insert(id, cancel);
  QPointer<FileInfo> self(this);
  backgroundPool()->start([self, id, locations, cancel] {
    // A share's path is gvfs's to give, which can wait: here, not on the
    // GUI thread.
    QStringList paths;
    for (const auto &l : locations) {
      const QString p = pathOf(l);
      if (!p.isEmpty()) paths << p;
    }
    Totals t;
    QElapsedTimer clock;
    clock.start();
    auto report = [&](bool done) {
      const Totals now = t;
      QMetaObject::invokeMethod(qApp, [self, id, now, done] {
        if (!self) return;
        if (done) self->m_running.remove(id);
        Q_EMIT self->measured(id, double(now.bytes), now.files, now.folders, done, now.unreadable);
      }, Qt::QueuedConnection);
    };
    auto tick = [&] {
      if (clock.elapsed() < 150) return;
      clock.restart();
      report(false);
    };
    for (const auto &p : paths) {
      if (cancel->load()) return;
      const QByteArray native = QFile::encodeName(p);
      struct stat st;
      if (lstat(native.constData(), &st) != 0) continue;
      if (!S_ISDIR(st.st_mode)) { ++t.files; t.bytes += st.st_size; continue; }
      if (paths.size() > 1) ++t.folders;
      int fd = ::open(native.constData(), O_RDONLY | O_DIRECTORY | O_CLOEXEC);
      if (fd >= 0) walk(fd, st.st_dev, t, *cancel, tick);
      else ++t.unreadable;
    }
    if (!cancel->load()) report(true);
  });
  return id;
}

void FileInfo::stop(int id) {
  auto c = m_running.take(id);
  if (c) c->store(true);
}

int FileInfo::setMode(const QString &location, int mode) {
  const int id = m_next++;
  QPointer<FileInfo> self(this);
  backgroundPool()->start([self, id, location, mode] {
    QString error;
    const QString path = pathOf(location);
    if (path.isEmpty()) error = QStringLiteral("This place has no permissions to change.");
    else if (::chmod(QFile::encodeName(path).constData(), mode_t(mode & 07777)) != 0)
      error = errno == EPERM ? QStringLiteral("Only the owner can change who may open this.")
        : QString::fromLocal8Bit(strerror(errno));
    QMetaObject::invokeMethod(qApp, [self, id, error] { if (self) Q_EMIT self->modeSet(id, error); }, Qt::QueuedConnection);
  });
  return id;
}
