#include "fileops.h"
#include "entry.h"
#include "background.h"

#include <QClipboard>
#include <QDirIterator>
#include <QSet>
#include <QCoreApplication>
#include <QDateTime>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QGuiApplication>
#include <QMimeData>
#include <QPointer>
#include <QRegularExpression>
#include <QStandardPaths>
#include <QThread>
#include <QUrl>

#include <gio/gio.h>

#include <archive.h>
#include <archive_entry.h>

#include <fcntl.h>
#include <sys/stat.h>
#include <sys/statvfs.h>
#include <unistd.h>

// ------------------------------------------------------------ mount table

namespace {

struct MountPoint {
  QString dir;
  QString fstype;
  QString source;
};

// /proc/self/mountinfo, read as text: no statfs, so a share whose server is
// away never holds the window up.
QVector<MountPoint> mountTable() {
  QVector<MountPoint> out;
  QFile f(QStringLiteral("/proc/self/mountinfo"));
  if (!f.open(QIODevice::ReadOnly)) return out;
  const auto lines = QString::fromUtf8(f.readAll()).split('\n');
  for (const auto &line : lines) {
    const int dash = line.indexOf(QLatin1String(" - "));
    if (dash < 0) continue;
    const auto left = line.left(dash).split(' ');
    const auto right = line.mid(dash + 3).split(' ');
    if (left.size() < 5 || right.size() < 2) continue;
    QString dir = left[4];
    dir.replace(QLatin1String("\\040"), QLatin1String(" "));
    out.push_back({dir, right[0], right[1]});
  }
  return out;
}

const MountPoint *mountOf(const QVector<MountPoint> &table, const QString &path) {
  const MountPoint *best = nullptr;
  for (const auto &m : table) {
    const bool under = path == m.dir || m.dir == "/" || path.startsWith(m.dir + '/');
    if (under && (!best || m.dir.size() > best->dir.size())) best = &m;
  }
  return best;
}

bool networkFs(const QString &type) {
  return type == "cifs" || type == "smb3" || type == "nfs" || type == "nfs4" || type.startsWith("fuse")
    || type == "sshfs" || type == "9p" || type == "autofs";
}

QString describe(const QStringList &sources) {
  if (sources.size() == 1) {
    QString n = QFileInfo(sources.first()).fileName();
    if (n.isEmpty()) n = sources.first();
    return QStringLiteral("“%1”").arg(n);
  }
  return QStringLiteral("%1 items").arg(sources.size());
}

QString placeName(const QString &location) {
  if (location == QDir::homePath()) return QStringLiteral("Home");
  const QString n = QFileInfo(location).fileName();
  return n.isEmpty() ? location : n;
}

GFile *gfile(const QString &location) { return g_file_new_for_commandline_arg(location.toUtf8().constData()); }

QString locOf(GFile *f) {
  char *p = g_file_get_path(f);
  if (p) { QString s = QString::fromUtf8(p); g_free(p); return s; }
  char *u = g_file_get_uri(f);
  QString s = QString::fromUtf8(u);
  g_free(u);
  return s;
}

QString childName(const QString &name, int n, bool copySuffix) {
  // "Report.pdf" -> "Report (2).pdf" or "Report - Copy.pdf", as Windows names
  // them. A leading dot is part of the name, not an extension.
  int dot = name.lastIndexOf('.');
  if (dot <= 0) dot = name.size();
  // Two-part extensions stay whole.
  for (const char *ext : {".tar.gz", ".tar.xz", ".tar.zst", ".tar.bz2"})
    if (name.endsWith(QLatin1String(ext)) && name.size() > int(strlen(ext))) dot = name.size() - int(strlen(ext));
  const QString base = name.left(dot), ext = name.mid(dot);
  if (copySuffix) return n <= 1 ? base + " - Copy" + ext : QStringLiteral("%1 - Copy (%2)%3").arg(base).arg(n).arg(ext);
  return QStringLiteral("%1 (%2)%3").arg(base).arg(n).arg(ext);
}

}

// ------------------------------------------------------------ jobs

struct FileOps::Job {
  int id = 0;
  QString kind;
  QStringList sources;
  QString destination;
  QString title;

  mutable QMutex mutex;
  QWaitCondition answered;
  QString state = QStringLiteral("running");  // running, asking, done, failed, canceled
  qint64 doneBytes = 0, totalBytes = 0;
  // Counted by the job thread without the lock, read under it for the window.
  std::atomic<int> doneItems{0};
  int totalItems = 0;
  QString current;
  QString message;
  QVariantMap question;
  QString answer;
  QString policy;  // a "for all" answer
  qint64 lastPost = 0;
  // When the bytes started to move: the time left is worked out from it.
  qint64 startedMs = 0;

  GCancellable *cancellable = g_cancellable_new();
  FileOps *ops = nullptr;

  QString undoKind;
  QList<QPair<QString, QString>> undoPairs;
  QStringList touched;
  QStringList failures;
  bool skippedAny = false;
  // Of the sources, how many were copied, moved or trashed, whole or in
  // part (not skipped, not failed): what the window's toast counts.
  int handled = 0;
  // Where the sources went, each by its final name ("Report (2).pdf").
  QStringList landed;

  ~Job() { g_object_unref(cancellable); }

  bool canceled() const { return g_cancellable_is_cancelled(cancellable); }

  void progress(qint64 bytes, const QString &file = {}) {
    {
      QMutexLocker l(&mutex);
      doneBytes = bytes;
      if (!file.isEmpty()) current = file;
      const qint64 now = QDateTime::currentMSecsSinceEpoch();
      if (startedMs == 0) startedMs = now;
      if (now - lastPost < 80) return;
      lastPost = now;
    }
    ops->post(this);
  }

  QVariantMap fileInfo(GFile *f) {
    QVariantMap m;
    GFileInfo *i = g_file_query_info(f, "standard::size,time::modified,standard::type", G_FILE_QUERY_INFO_NOFOLLOW_SYMLINKS, cancellable, nullptr);
    if (i) {
      m["size"] = double(g_file_info_get_size(i));
      m["modified"] = double(g_file_info_get_attribute_uint64(i, G_FILE_ATTRIBUTE_TIME_MODIFIED)) * 1000;
      m["isDir"] = g_file_info_get_file_type(i) == G_FILE_TYPE_DIRECTORY;
      g_object_unref(i);
    }
    return m;
  }

  // The destination has the name already: ask, and wait for the answer.
  QString ask(GFile *src, GFile *dst) {
    QString from;
    if (GFile *p = g_file_get_parent(src)) { from = placeName(locOf(p)); g_object_unref(p); }
    return askAbout(fileInfo(src), from, dst);
  }

  // The same question for something that isn't a file yet (an archive's
  // entry): `source` is { size, modified, isDir }, `from` where it comes from.
  QString askAbout(const QVariantMap &source, const QString &from, GFile *dst) {
    {
      QMutexLocker l(&mutex);
      if (!policy.isEmpty()) return policy;
    }
    QVariantMap q;
    char *n = g_file_get_basename(dst);
    q["name"] = QString::fromUtf8(n);
    g_free(n);
    q["source"] = source;
    q["existing"] = fileInfo(dst);
    if (GFile *p = g_file_get_parent(dst)) { q["folder"] = placeName(locOf(p)); g_object_unref(p); }
    q["from"] = from;
    return waitFor(q, QStringLiteral("skip"));
  }

  // A protected archive's password ("" when the person cancels).
  QString askPassword(const QString &archiveName, bool wrong) {
    QVariantMap q;
    q["kind"] = QStringLiteral("password");
    q["name"] = archiveName;
    q["wrong"] = wrong;
    return waitFor(q, QString());
  }

  QString waitFor(const QVariantMap &q, const QString &whenCanceled) {
    QMutexLocker l(&mutex);
    question = q;
    answer.clear();
    state = QStringLiteral("asking");
    l.unlock();
    ops->post(this);
    l.relock();
    while (answer.isEmpty() && !canceled()) answered.wait(&mutex);
    state = QStringLiteral("running");
    question.clear();
    const QString a = canceled() ? whenCanceled : answer;
    l.unlock();
    ops->post(this);
    return a;
  }

  QVariantMap toMap() const {
    QMutexLocker l(&mutex);
    QVariantMap m;
    m["id"] = id;
    m["kind"] = kind;
    m["title"] = title;
    m["state"] = state;
    m["done"] = double(doneBytes);
    m["total"] = double(totalBytes);
    m["doneItems"] = doneItems.load();
    m["totalItems"] = totalItems;
    m["current"] = current;
    m["message"] = message;
    m["question"] = question;
    // Seconds left at the rate so far; -1 until there is a rate to go by.
    const qint64 ran = startedMs > 0 ? QDateTime::currentMSecsSinceEpoch() - startedMs : 0;
    m["secondsLeft"] = totalBytes > 0 && doneBytes > 0 && ran >= 2000 && doneBytes < totalBytes
      ? double(ran) / 1000.0 * double(totalBytes - doneBytes) / double(doneBytes) : -1.0;
    m["progress"] = totalBytes > 0 ? double(doneBytes) / double(totalBytes)
      : totalItems > 0 ? double(doneItems.load()) / double(totalItems) : -1.0;
    return m;
  }
};

namespace {

using Job = FileOps::Job;

void progressCb(goffset current, goffset, gpointer data) {
  auto *ctx = static_cast<QPair<Job *, qint64> *>(data);
  ctx->first->progress(ctx->second + current);
}

// What a set of sources holds: bytes and files, for the progress bar.
void count(Job *job, GFile *f, qint64 &bytes, int &items) {
  if (job->canceled()) return;
  GFileInfo *info = g_file_query_info(f, "standard::type,standard::size", G_FILE_QUERY_INFO_NOFOLLOW_SYMLINKS, job->cancellable, nullptr);
  if (!info) return;
  const bool dir = g_file_info_get_file_type(info) == G_FILE_TYPE_DIRECTORY;
  bytes += dir ? 0 : g_file_info_get_size(info);
  ++items;
  g_object_unref(info);
  if (!dir) return;
  GFileEnumerator *en = g_file_enumerate_children(f, "standard::name,standard::type,standard::size", G_FILE_QUERY_INFO_NOFOLLOW_SYMLINKS, job->cancellable, nullptr);
  if (!en) return;
  while (GFileInfo *ci = g_file_enumerator_next_file(en, job->cancellable, nullptr)) {
    GFile *child = g_file_enumerator_get_child(en, ci);
    if (g_file_info_get_file_type(ci) == G_FILE_TYPE_DIRECTORY) count(job, child, bytes, items);
    else { bytes += g_file_info_get_size(ci); ++items; }
    g_object_unref(child);
    g_object_unref(ci);
  }
  g_object_unref(en);
}

GFile *uniqueChild(GFile *parent, const QString &name, bool copySuffix) {
  for (int n = copySuffix ? 1 : 2; n < 10000; ++n) {
    GFile *c = g_file_get_child(parent, childName(name, n, copySuffix).toUtf8().constData());
    if (!g_file_query_exists(c, nullptr)) return c;
    g_object_unref(c);
  }
  return g_file_get_child(parent, name.toUtf8().constData());
}

bool isDirectory(GFile *f, GCancellable *c) {
  return g_file_query_file_type(f, G_FILE_QUERY_INFO_NOFOLLOW_SYMLINKS, c) == G_FILE_TYPE_DIRECTORY;
}

// What went wrong, in a person's words where GIO's would be a system's
// ("Error opening file “/home/…”: Permission denied").
QString plainError(const GError *err) {
  if (err->domain == G_IO_ERROR) {
    switch (err->code) {
    case G_IO_ERROR_PERMISSION_DENIED: return QStringLiteral("You don't have permission.");
    case G_IO_ERROR_NO_SPACE: return QStringLiteral("There isn't enough space.");
    case G_IO_ERROR_READ_ONLY: return QStringLiteral("This place is read-only.");
    case G_IO_ERROR_FILENAME_TOO_LONG: return QStringLiteral("The name is too long.");
    case G_IO_ERROR_INVALID_FILENAME: return QStringLiteral("The name can't be used here.");
    default: break;
    }
  }
  return QString::fromUtf8(err->message);
}

void fail(Job *job, GFile *f, GError *err) {
  if (!err) return;
  if (!g_error_matches(err, G_IO_ERROR, G_IO_ERROR_CANCELLED)) {
    char *n = g_file_get_basename(f);
    QString why = plainError(err);
    if (why != QString::fromUtf8(err->message)) why[0] = why[0].toLower();
    job->failures << QStringLiteral("%1: %2").arg(QString::fromUtf8(n), why);
    g_free(n);
  }
  g_error_free(err);
}

// What a copy created, each with what it was copied from: what its undo
// takes away (or a move's puts back). A folder merged into one already there
// isn't in it, only what the copy added inside it.
using Made = QList<QPair<QString, QString>>;

// Copy `src` to `dst`, folders whole. Returns true when everything was
// copied (nothing skipped or failed), so a move may delete the source.
bool copyTree(Job *job, GFile *src, GFile *dst, qint64 &base, bool top, Made *made = nullptr) {
  if (job->canceled()) return false;
  if (isDirectory(src, job->cancellable)) {
    GError *err = nullptr;
    GFile *target = g_object_ref(dst);
    if (g_file_query_exists(target, job->cancellable)) {
      if (!isDirectory(target, job->cancellable)) {
        const QString a = job->ask(src, target);
        if (a == "skip") { job->skippedAny = true; g_object_unref(target); return false; }
        if (a == "both") {
          GFile *parent = g_file_get_parent(target);
          char *n = g_file_get_basename(target);
          g_object_unref(target);
          target = uniqueChild(parent, QString::fromUtf8(n), false);
          g_free(n);
          g_object_unref(parent);
        } else {
          g_file_delete(target, job->cancellable, nullptr);
        }
      }
      // A folder onto a folder of the same name merges, as Explorer does;
      // files in both are asked about one by one.
    }
    const bool merging = g_file_query_exists(target, job->cancellable);
    if (!merging && !g_file_make_directory(target, job->cancellable, &err)) {
      fail(job, src, err);
      g_object_unref(target);
      return false;
    }
    if (made && !merging) made->push_back({locOf(src), locOf(target)});
    ++job->doneItems;
    bool all = true;
    GFileEnumerator *en = g_file_enumerate_children(src, "standard::name", G_FILE_QUERY_INFO_NOFOLLOW_SYMLINKS, job->cancellable, &err);
    if (!en) {
      // A folder that can't be read: the empty one made for it goes too.
      fail(job, src, err);
      if (!merging) {
        g_file_delete(target, nullptr, nullptr);
        if (made && !made->isEmpty() && made->last().second == locOf(target)) made->removeLast();
      }
      g_object_unref(target);
      return false;
    }
    if (top) job->landed << locOf(target);
    while (GFileInfo *ci = g_file_enumerator_next_file(en, job->cancellable, nullptr)) {
      GFile *child = g_file_enumerator_get_child(en, ci);
      GFile *childDst = g_file_get_child(target, g_file_info_get_name(ci));
      all = copyTree(job, child, childDst, base, false, merging ? made : nullptr) && all;
      g_object_unref(childDst);
      g_object_unref(child);
      g_object_unref(ci);
      if (job->canceled()) { all = false; break; }
    }
    g_object_unref(en);
    // A folder it made keeps the original's permissions and times, as a
    // copied file does; one merged into keeps its own.
    if (!merging)
      g_file_copy_attributes(src, target, GFileCopyFlags(G_FILE_COPY_NOFOLLOW_SYMLINKS | G_FILE_COPY_ALL_METADATA),
        job->cancellable, nullptr);
    g_object_unref(target);
    return all;
  }

  GFile *target = g_object_ref(dst);
  GFileCopyFlags flags = GFileCopyFlags(G_FILE_COPY_NOFOLLOW_SYMLINKS | G_FILE_COPY_ALL_METADATA);
  GFileInfo *info = g_file_query_info(src, "standard::size", G_FILE_QUERY_INFO_NOFOLLOW_SYMLINKS, job->cancellable, nullptr);
  const qint64 size = info ? g_file_info_get_size(info) : 0;
  if (info) g_object_unref(info);
  char *bn = g_file_get_basename(src);
  job->progress(base, QString::fromUtf8(bn));
  g_free(bn);
  for (;;) {
    GError *err = nullptr;
    QPair<Job *, qint64> ctx{job, base};
    // A file this copy creates: one that fails or is canceled halfway goes,
    // so nothing half-written is left looking whole. One it replaces stays.
    const bool existed = g_file_query_exists(target, nullptr);
    if (g_file_copy(src, target, flags, job->cancellable, progressCb, &ctx, &err)) break;
    if (!existed && !g_error_matches(err, G_IO_ERROR, G_IO_ERROR_EXISTS)) g_file_delete(target, nullptr, nullptr);
    if (g_error_matches(err, G_IO_ERROR, G_IO_ERROR_EXISTS)) {
      g_error_free(err);
      const QString a = job->ask(src, target);
      if (a == "skip") { job->skippedAny = true; base += size; ++job->doneItems; g_object_unref(target); return false; }
      if (a == "replace") { flags = GFileCopyFlags(flags | G_FILE_COPY_OVERWRITE); continue; }
      GFile *parent = g_file_get_parent(target);
      char *n = g_file_get_basename(target);
      g_object_unref(target);
      target = uniqueChild(parent, QString::fromUtf8(n), false);
      g_free(n);
      g_object_unref(parent);
      continue;
    }
    fail(job, src, err);
    g_object_unref(target);
    return false;
  }
  if (made) made->push_back({locOf(src), locOf(target)});
  if (top) job->landed << locOf(target);
  base += size;
  ++job->doneItems;
  job->progress(base);
  g_object_unref(target);
  return true;
}

// A size as shell/Commons/Format.js › bytes() writes it (D-197): decimal
// units, bytes and kilobytes whole, above that one decimal, none from 100 up.
QString sizeText(qint64 bytes) {
  static const char *units[] = {"B", "kB", "MB", "GB", "TB", "PB"};
  double n = double(bytes);
  int unit = 0;
  while (unit < 5 && n >= 999.5) { n /= 1000; ++unit; }
  QString text = unit < 2 || n >= 99.95 ? QString::number(qRound64(n)) : QString::number(n, 'f', 1);
  if (text.endsWith(QLatin1String(".0"))) text.chop(2);
  return text + ' ' + QLatin1String(units[unit]);
}

// Whether the place `dest` is on has room for `bytes`; when it hasn't, the
// job fails with what it needs before anything is written. A place that
// doesn't say how much is free is tried.
bool roomFor(Job *job, GFile *dest, qint64 bytes) {
  GFileInfo *info = g_file_query_filesystem_info(dest, G_FILE_ATTRIBUTE_FILESYSTEM_FREE, job->cancellable, nullptr);
  if (!info) return true;
  const bool known = g_file_info_has_attribute(info, G_FILE_ATTRIBUTE_FILESYSTEM_FREE);
  const qint64 free = qint64(g_file_info_get_attribute_uint64(info, G_FILE_ATTRIBUTE_FILESYSTEM_FREE));
  g_object_unref(info);
  if (!known || bytes <= free) return true;
  job->failures << QStringLiteral("There isn't enough space in %1: this needs %2, and %3 is free.")
    .arg(placeName(locOf(dest)), sizeText(bytes), sizeText(free));
  return false;
}

bool deleteTree(Job *job, GFile *f) {
  if (job->canceled()) return false;
  GError *err = nullptr;
  if (isDirectory(f, job->cancellable)) {
    GFileEnumerator *en = g_file_enumerate_children(f, "standard::name", G_FILE_QUERY_INFO_NOFOLLOW_SYMLINKS, job->cancellable, &err);
    if (!en) { fail(job, f, err); return false; }
    while (GFileInfo *ci = g_file_enumerator_next_file(en, job->cancellable, nullptr)) {
      GFile *child = g_file_enumerator_get_child(en, ci);
      deleteTree(job, child);
      g_object_unref(child);
      g_object_unref(ci);
    }
    g_object_unref(en);
  }
  if (!g_file_delete(f, job->cancellable, &err)) { fail(job, f, err); return false; }
  ++job->doneItems;
  if (job->totalItems > 0) job->progress(0);
  return true;
}

// The .trashinfo beside a file in a Trash's files/ folder.
QString infoFor(const QString &trashed) {
  QFileInfo fi(trashed);
  return fi.dir().absolutePath().chopped(5) + "info/" + fi.fileName() + ".trashinfo";
}

// Where a trashed file (in one of `roots`' files/ folder) goes back to, read
// as the list reads it; empty when it isn't in one of them or its record
// names no place it may go.
QString origOf(const QString &trashed, const QList<QPair<QString, QString>> &roots) {
  const QFileInfo fi(trashed);
  if (fi.dir().dirName() != QLatin1String("files")) return {};
  const QString root = QFileInfo(fi.absolutePath()).absolutePath();
  for (const auto &t : roots)
    if (QDir::cleanPath(t.first) == root) return Listing::readTrashInfo(infoFor(trashed), t.first, t.second).origPath;
  return {};
}

// Where g_file_trash put `orig`: the newest entry in the trash folders whose
// info names it.
QString findTrashed(const QString &orig) {
  QList<QPair<QString, QString>> roots{{Listing::trashDir(), QString()}};
  const auto table = mountTable();
  if (const MountPoint *m = mountOf(table, orig); m && m->dir != "/") {
    const QString uid = QString::number(getuid());
    for (const QString &dir : {m->dir + "/.Trash-" + uid, m->dir + "/.Trash/" + uid})
      if (Listing::trashRootUsable(dir, m->dir)) roots.push_back({dir, m->dir});
  }
  QString best;
  qint64 bestTime = 0;
  const QString name = QFileInfo(orig).fileName();
  for (const auto &root : roots) {
    QDir info(root.first + "/info");
    const auto files = info.entryList({name + "*.trashinfo"}, QDir::Files | QDir::Hidden);
    for (const auto &f : files) {
      const auto ti = Listing::readTrashInfo(info.filePath(f), root.first, root.second);
      if (ti.origPath != orig) continue;
      if (best.isEmpty() || ti.deleted > bestTime) { best = root.first + "/files/" + f.chopped(10); bestTime = ti.deleted; }
    }
  }
  return best;
}

}

FileOps::FileOps(QObject *parent) : QObject(parent) {
  if (auto *cb = QGuiApplication::clipboard()) {
    connect(cb, &QClipboard::dataChanged, this, &FileOps::readClipboard);
    readClipboard();
  }
}

FileOps::~FileOps() {
  for (auto &j : m_jobs) {
    g_cancellable_cancel(j->cancellable);
    QMutexLocker l(&j->mutex);
    j->answered.wakeAll();
  }
}

QVariantList FileOps::jobs() const {
  QVariantList out;
  for (const auto &j : m_jobs) out << j->toMap();
  return out;
}

QString FileOps::undoText() const { return m_undo.isEmpty() ? QString() : m_undo.last().text; }

QString FileOps::home() const { return QDir::homePath(); }

// Called from job threads: through qApp with a guarded pointer, so a job
// that outlives this object (the shell reloading during a copy) reports to
// nothing rather than to freed memory.
void FileOps::post(Job *) {
  QPointer<FileOps> self(this);
  QMetaObject::invokeMethod(qApp, [self] { if (self) Q_EMIT self->jobsChanged(); }, Qt::QueuedConnection);
}

void FileOps::finished(Job *job) {
  QPointer<FileOps> guard(this);
  QMetaObject::invokeMethod(qApp, [guard, this, id = job->id] {
    if (!guard) return;
    for (const auto &found : std::as_const(m_jobs)) {
      if (found->id != id) continue;
      // Held here: a jobFinished handler may start a job, and m_jobs grows.
      const std::shared_ptr<Job> j = found;
      bool ok, canceled;
      QString message;
      {
        QMutexLocker l(&j->mutex);
        ok = j->state == "done";
        canceled = j->state == "canceled";
        message = j->message;
      }
      const bool undoable = ok && !j->undoKind.isEmpty() && !j->undoPairs.isEmpty();
      if (undoable) {
        m_undo.push_back({QStringLiteral("Undo ") + j->title.left(1).toLower() + j->title.mid(1), j->undoKind, j->undoPairs});
        while (m_undo.size() > 20) m_undo.removeFirst();
        Q_EMIT undoChanged();
      }
      Q_EMIT jobsChanged();
      Q_EMIT jobFinished(id, ok, message, j->touched,
        QVariantMap{{QStringLiteral("handled"), j->handled}, {QStringLiteral("undoable"), undoable},
          {QStringLiteral("landed"), j->landed}});
      // A job that went as asked leaves nothing to look at; one that failed
      // stays until dismissed.
      if (ok || canceled) dismiss(id);
      break;
    }
  }, Qt::QueuedConnection);
}

int FileOps::start(std::shared_ptr<Job> job) {
  job->id = m_nextId++;
  job->ops = this;
  m_jobs.push_back(job);
  Q_EMIT jobsChanged();
  return job->id;
}

void FileOps::cancel(int id) {
  for (auto &j : m_jobs)
    if (j->id == id) {
      g_cancellable_cancel(j->cancellable);
      // Under the lock: a job about to wait for an answer sees the cancel.
      QMutexLocker l(&j->mutex);
      j->answered.wakeAll();
    }
}

void FileOps::dismiss(int id) {
  for (int i = 0; i < m_jobs.size(); ++i) {
    if (m_jobs[i]->id != id) continue;
    QMutexLocker l(&m_jobs[i]->mutex);
    if (m_jobs[i]->state == "running" || m_jobs[i]->state == "asking") return;
    l.unlock();
    m_jobs.removeAt(i);
    Q_EMIT jobsChanged();
    return;
  }
}

void FileOps::resolve(int id, const QString &choice, bool forAll) {
  for (auto &j : m_jobs) {
    if (j->id != id) continue;
    QMutexLocker l(&j->mutex);
    j->answer = choice;
    if (forAll) j->policy = choice;
    j->answered.wakeAll();
  }
}

namespace {

void runThread(std::shared_ptr<Job> job, std::function<void(Job *)> body) {
  QThread *t = QThread::create([job, body] {
    body(job.get());
    {
      QMutexLocker l(&job->mutex);
      if (job->canceled()) {
        job->state = QStringLiteral("canceled");
        job->message = job->title + QStringLiteral(" was canceled.");
      } else if (!job->failures.isEmpty()) {
        job->state = QStringLiteral("failed");
        job->message = job->failures.size() == 1 ? job->failures.first()
          : QStringLiteral("%1 items couldn't be done. %2").arg(job->failures.size()).arg(job->failures.first());
      } else {
        job->state = QStringLiteral("done");
      }
    }
    job->ops->finished(job.get());
  });
  QObject::connect(t, &QThread::finished, t, &QObject::deleteLater);
  t->start();
}

}

namespace {
// A folder into itself or into a folder inside it: the copy would never end.
QStringList intoItself(const QStringList &sources, const QString &destination) {
  QStringList bad;
  GFile *dest = gfile(destination);
  for (const auto &s : sources) {
    GFile *f = gfile(s);
    if (g_file_equal(f, dest) || g_file_has_prefix(dest, f)) bad << s;
    g_object_unref(f);
  }
  g_object_unref(dest);
  return bad;
}
}

int FileOps::copy(const QStringList &sources, const QString &destination) {
  if (!intoItself(sources, destination).isEmpty()) {
    m_lastError = QStringLiteral("A folder can't be copied into itself.");
    return 0;
  }
  auto job = std::make_shared<Job>();
  job->kind = QStringLiteral("copy");
  job->sources = sources;
  job->destination = destination;
  job->title = QStringLiteral("Copying %1 to %2").arg(describe(sources), placeName(destination));
  job->touched = {destination};
  job->undoKind = QStringLiteral("copy");
  const int id = start(job);
  runThread(job, [](Job *j) {
    qint64 bytes = 0;
    int items = 0;
    for (const auto &s : j->sources) { GFile *f = gfile(s); count(j, f, bytes, items); g_object_unref(f); }
    { QMutexLocker l(&j->mutex); j->totalBytes = bytes; j->totalItems = items; }
    GFile *dest = gfile(j->destination);
    if (!j->canceled() && !roomFor(j, dest, bytes)) { g_object_unref(dest); return; }
    qint64 base = 0;
    for (const auto &s : j->sources) {
      if (j->canceled()) break;
      GFile *src = gfile(s);
      char *n = g_file_get_basename(src);
      GFile *parent = g_file_get_parent(src);
      // Pasted into its own folder: a copy beside it, named as Explorer does.
      const bool beside = parent && g_file_equal(parent, dest);
      GFile *dst = beside ? uniqueChild(dest, QString::fromUtf8(n), true) : g_file_get_child(dest, n);
      Made made;
      if (copyTree(j, src, dst, base, true, &made) || !made.isEmpty()) ++j->handled;
      j->undoPairs += made;
      g_free(n);
      if (parent) g_object_unref(parent);
      g_object_unref(dst);
      g_object_unref(src);
    }
    g_object_unref(dest);
  });
  return id;
}

int FileOps::move(const QStringList &sources, const QString &destination) {
  if (!intoItself(sources, destination).isEmpty()) {
    m_lastError = QStringLiteral("A folder can't be moved into itself.");
    return 0;
  }
  auto job = std::make_shared<Job>();
  job->kind = QStringLiteral("move");
  job->sources = sources;
  job->destination = destination;
  job->title = QStringLiteral("Moving %1 to %2").arg(describe(sources), placeName(destination));
  job->undoKind = QStringLiteral("move");
  job->touched = {destination};
  for (const auto &s : sources) job->touched << parentOf(s);
  const int id = start(job);
  runThread(job, [](Job *j) {
    GFile *dest = gfile(j->destination);
    QStringList slow;
    { QMutexLocker l(&j->mutex); j->totalItems = j->sources.size(); }
    // Same filesystem: a rename each, instant whatever the size.
    for (const auto &s : j->sources) {
      if (j->canceled()) break;
      GFile *src = gfile(s);
      GFile *parent = g_file_get_parent(src);
      if (parent && g_file_equal(parent, dest)) { g_object_unref(parent); g_object_unref(src); continue; }
      if (parent) g_object_unref(parent);
      char *n = g_file_get_basename(src);
      GFile *dst = g_file_get_child(dest, n);
      g_free(n);
      GFileCopyFlags flags = GFileCopyFlags(G_FILE_COPY_NOFOLLOW_SYMLINKS | G_FILE_COPY_NO_FALLBACK_FOR_MOVE);
      for (;;) {
        GError *err = nullptr;
        if (g_file_move(src, dst, flags, j->cancellable, nullptr, nullptr, &err)) {
          j->undoPairs.push_back({s, locOf(dst)});
          ++j->doneItems;
          ++j->handled;
          j->landed << locOf(dst);
          j->progress(0);
          break;
        }
        if (g_error_matches(err, G_IO_ERROR, G_IO_ERROR_EXISTS) || g_error_matches(err, G_IO_ERROR, G_IO_ERROR_WOULD_MERGE)) {
          g_error_free(err);
          if (isDirectory(src, j->cancellable) && isDirectory(dst, j->cancellable)) { slow << s; break; }
          const QString a = j->ask(src, dst);
          if (a == "skip") { j->skippedAny = true; break; }
          if (a == "replace") { flags = GFileCopyFlags(flags | G_FILE_COPY_OVERWRITE); continue; }
          char *bn = g_file_get_basename(dst);
          g_object_unref(dst);
          dst = uniqueChild(dest, QString::fromUtf8(bn), false);
          g_free(bn);
          continue;
        }
        if (g_error_matches(err, G_IO_ERROR, G_IO_ERROR_NOT_SUPPORTED) || g_error_matches(err, G_IO_ERROR, G_IO_ERROR_WOULD_RECURSE)) {
          g_error_free(err);
          slow << s;
          break;
        }
        fail(j, src, err);
        break;
      }
      g_object_unref(dst);
      g_object_unref(src);
    }
    // Another drive, or a folder into one of the same name: copy, then
    // delete what was copied whole.
    if (!slow.isEmpty() && !j->canceled()) {
      qint64 bytes = 0;
      int items = 0;
      for (const auto &s : slow) { GFile *f = gfile(s); count(j, f, bytes, items); g_object_unref(f); }
      { QMutexLocker l(&j->mutex); j->totalBytes = bytes; j->totalItems = items; j->doneItems = 0; }
      qint64 base = 0;
      if (!j->canceled() && !roomFor(j, dest, bytes)) slow.clear();
      for (const auto &s : slow) {
        if (j->canceled()) break;
        GFile *src = gfile(s);
        char *n = g_file_get_basename(src);
        GFile *dst = g_file_get_child(dest, n);
        g_free(n);
        Made made;
        if (copyTree(j, src, dst, base, true, &made) && !j->canceled()) {
          if (deleteTree(j, src)) { j->undoPairs += made; ++j->handled; }
        }
        g_object_unref(dst);
        g_object_unref(src);
      }
    }
    g_object_unref(dest);
  });
  return id;
}

int FileOps::trash(const QStringList &locations) {
  auto job = std::make_shared<Job>();
  job->kind = QStringLiteral("trash");
  job->sources = locations;
  job->title = QStringLiteral("Moving %1 to the Trash").arg(describe(locations));
  job->undoKind = QStringLiteral("trash");
  for (const auto &s : locations) job->touched << parentOf(s);
  job->touched << Listing::trashLocation();
  const int id = start(job);
  runThread(job, [](Job *j) {
    { QMutexLocker l(&j->mutex); j->totalItems = j->sources.size(); }
    for (const auto &s : j->sources) {
      if (j->canceled()) break;
      GFile *f = gfile(s);
      GError *err = nullptr;
      if (g_file_trash(f, j->cancellable, &err)) {
        const QString where = Listing::isLocal(s) ? findTrashed(s) : QString();
        if (!where.isEmpty()) j->undoPairs.push_back({s, where});
        ++j->doneItems;
        ++j->handled;
        j->progress(0);
      } else if (g_error_matches(err, G_IO_ERROR, G_IO_ERROR_NOT_SUPPORTED)) {
        g_error_free(err);
        char *n = g_file_get_basename(f);
        j->failures << QStringLiteral("%1: this place has no Trash. Delete it permanently instead.").arg(QString::fromUtf8(n));
        g_free(n);
      } else {
        fail(j, f, err);
      }
      g_object_unref(f);
    }
  });
  return id;
}

namespace {
// Each of the job's sources, deleted, with its .trashinfo when it was in a
// Trash.
void deleteAll(Job *j) {
  qint64 bytes = 0;
  int items = 0;
  for (const auto &s : j->sources) { GFile *f = gfile(s); count(j, f, bytes, items); g_object_unref(f); }
  { QMutexLocker l(&j->mutex); j->totalItems = items; }
  for (const auto &s : j->sources) {
    if (j->canceled()) break;
    GFile *f = gfile(s);
    if (deleteTree(j, f)) {
      const QString info = infoFor(s);
      if (s.contains("/Trash/files/") || s.contains("/.Trash")) QFile::remove(info);
    }
    g_object_unref(f);
  }
}
}

int FileOps::deleteForever(const QStringList &locations) {
  auto job = std::make_shared<Job>();
  job->kind = QStringLiteral("delete");
  job->sources = locations;
  job->title = QStringLiteral("Deleting %1").arg(describe(locations));
  for (const auto &s : locations) job->touched << parentOf(s);
  const int id = start(job);
  runThread(job, [](Job *j) { deleteAll(j); });
  return id;
}

int FileOps::restore(const QStringList &trashedPaths) {
  auto job = std::make_shared<Job>();
  job->kind = QStringLiteral("restore");
  job->sources = trashedPaths;
  const auto roots = Listing::trashRoots();
  QStringList origs;
  for (const auto &s : trashedPaths) origs << origOf(s, roots);
  job->title = QStringLiteral("Restoring %1").arg(trashedPaths.size() == 1
    ? QStringLiteral("“%1”").arg(QFileInfo(origs.first().isEmpty() ? trashedPaths.first() : origs.first()).fileName())
    : describe(trashedPaths));
  job->touched << Listing::trashLocation();
  for (const auto &o : origs) if (!o.isEmpty()) job->touched << QFileInfo(o).absolutePath();
  const int id = start(job);
  runThread(job, [](Job *j) {
    { QMutexLocker l(&j->mutex); j->totalItems = j->sources.size(); }
    // Looked at again here, when the files move: what the drive says now.
    const auto roots = Listing::trashRoots();
    for (const auto &s : j->sources) {
      if (j->canceled()) break;
      const QString orig = origOf(s, roots);
      if (orig.isEmpty()) {
        j->failures << QStringLiteral("%1 can't be restored: where it came from isn't known.").arg(QFileInfo(s).fileName());
        continue;
      }
      QDir().mkpath(QFileInfo(orig).absolutePath());
      GFile *src = gfile(s), *dst = gfile(orig);
      GFileCopyFlags flags = G_FILE_COPY_NOFOLLOW_SYMLINKS;
      for (;;) {
        GError *err = nullptr;
        if (g_file_move(src, dst, flags, j->cancellable, nullptr, nullptr, &err)) {
          QFile::remove(infoFor(s));
          ++j->doneItems;
          break;
        }
        if (g_error_matches(err, G_IO_ERROR, G_IO_ERROR_EXISTS)) {
          g_error_free(err);
          const QString a = j->ask(src, dst);
          if (a == "skip") break;
          if (a == "replace") { flags = GFileCopyFlags(flags | G_FILE_COPY_OVERWRITE); continue; }
          GFile *parent = g_file_get_parent(dst);
          g_object_unref(dst);
          dst = uniqueChild(parent, QFileInfo(orig).fileName(), false);
          g_object_unref(parent);
          continue;
        }
        fail(j, src, err);
        break;
      }
      g_object_unref(src);
      g_object_unref(dst);
    }
  });
  return id;
}

int FileOps::emptyTrash() {
  auto job = std::make_shared<Job>();
  job->kind = QStringLiteral("delete");
  job->title = QStringLiteral("Emptying the Trash");
  job->touched = {Listing::trashLocation()};
  const int id = start(job);
  // What is in the Trash is found on the job's thread: each volume's trash
  // folder is looked into, and a drive can be slow to answer.
  runThread(job, [](Job *j) {
    // Everything in each trash folder, and every .trashinfo: a file whose
    // info is missing, or an info whose file is, takes room too. (Deleting
    // a file there removes its info; an info is listed only when its file
    // is gone.)
    QStringList all;
    const auto everything = QDir::AllEntries | QDir::Hidden | QDir::System | QDir::NoDotAndDotDot;
    for (const auto &t : Listing::trashRoots()) {
      const QDir files(t.first + "/files"), info(t.first + "/info");
      for (const auto &name : files.entryList(everything)) all << files.filePath(name);
      for (const auto &name : info.entryList(everything)) {
        const QFileInfo file(files.filePath(name.endsWith(".trashinfo") ? name.chopped(10) : name));
        if (!file.exists() && !file.isSymLink()) all << info.filePath(name);
      }
    }
    j->sources = all;
    deleteAll(j);
  });
  return id;
}

int FileOps::undo() {
  if (m_undo.isEmpty()) return 0;
  const UndoStep step = m_undo.takeLast();
  Q_EMIT undoChanged();
  auto job = std::make_shared<Job>();
  job->kind = QStringLiteral("undo");
  job->title = step.text;
  for (const auto &p : step.pairs) job->touched << parentOf(p.first) << parentOf(p.second);
  if (step.kind == "trash") job->touched << Listing::trashLocation();
  const int id = start(job);
  runThread(job, [step](Job *j) {
    { QMutexLocker l(&j->mutex); j->totalItems = step.pairs.size(); }
    for (const auto &p : step.pairs) {
      if (j->canceled()) break;
      // Each step checks the file is still where the operation left it.
      if (step.kind == "move" || step.kind == "rename" || step.kind == "trash") {
        GFile *now = gfile(p.second), *back = gfile(p.first);
        GError *err = nullptr;
        if (!g_file_query_exists(now, j->cancellable)) {
          j->failures << QStringLiteral("%1 is no longer there.").arg(QFileInfo(p.second).fileName());
        } else if (g_file_query_exists(back, j->cancellable)) {
          j->failures << QStringLiteral("%1 can't go back: a file of that name is there now.").arg(QFileInfo(p.first).fileName());
        } else if ([&] {
                     // A merged move took the folder it came from away.
                     if (GFile *parent = g_file_get_parent(back)) {
                       g_file_make_directory_with_parents(parent, j->cancellable, nullptr);
                       g_object_unref(parent);
                     }
                     return g_file_move(now, back, G_FILE_COPY_NOFOLLOW_SYMLINKS, j->cancellable, nullptr, nullptr, &err);
                   }()) {
          if (step.kind == "trash") QFile::remove(infoFor(p.second));
        } else {
          fail(j, now, err);
        }
        g_object_unref(now);
        g_object_unref(back);
      } else {
        // A copy or a new file: the copy goes to the Trash, where it can be
        // got back.
        GFile *made = gfile(p.second);
        GError *err = nullptr;
        if (!g_file_trash(made, j->cancellable, &err)) {
          // Where there is no Trash, a copy this made is simply deleted, as
          // Explorer's undo of a copy does.
          if (g_error_matches(err, G_IO_ERROR, G_IO_ERROR_NOT_SUPPORTED)) { g_error_free(err); deleteTree(j, made); }
          else fail(j, made, err);
        }
        g_object_unref(made);
      }
      ++j->doneItems;
    }
  });
  return id;
}

// ------------------------------------------------------------ quick operations

int FileOps::later(std::function<QVariantMap()> work, std::function<void(const QVariantMap &)> then) {
  const int id = m_nextId++;
  QPointer<FileOps> self(this);
  backgroundPool()->start([self, id, work, then] {
    const QVariantMap result = work();
    QMetaObject::invokeMethod(qApp, [self, id, result, then] {
      if (!self) return;
      if (then) then(result);
      Q_EMIT self->answered(id, result);
    }, Qt::QueuedConnection);
  });
  return id;
}

namespace {
QVariantMap failed(const QString &error) { return {{QStringLiteral("error"), error}}; }
}

int FileOps::rename(const QString &location, const QString &newName) {
  const QString name = newName.trimmed();
  QString refused;
  if (name.isEmpty()) refused = QStringLiteral("Type a name.");
  else if (name.contains('/')) refused = QStringLiteral("A name can't contain “/”.");
  else if (name == "." || name == "..") refused = QStringLiteral("That name is taken by the system.");
  const QString oldName = nameOf(location);
  QPointer<FileOps> self(this);
  return later([location, name, refused, oldName]() -> QVariantMap {
    if (!refused.isEmpty()) return failed(refused);
    GFile *f = gfile(location);
    GFile *parent = g_file_get_parent(f);
    GFile *dst = g_file_get_child(parent, name.toUtf8().constData());
    QVariantMap out;
    if (g_file_equal(f, dst)) {
      out["location"] = location;
    } else if (g_file_query_exists(dst, nullptr) && QString::compare(oldName, name, Qt::CaseInsensitive) != 0) {
      out = failed(QStringLiteral("There is already a file named “%1” here.").arg(name));
    } else {
      GError *err = nullptr;
      if (g_file_move(f, dst, GFileCopyFlags(G_FILE_COPY_NOFOLLOW_SYMLINKS | G_FILE_COPY_NO_FALLBACK_FOR_MOVE), nullptr, nullptr, nullptr, &err)) {
        out["location"] = locOf(dst);
        out["renamed"] = true;
      } else {
        out = failed(plainError(err));
        g_error_free(err);
      }
    }
    g_object_unref(dst);
    g_object_unref(parent);
    g_object_unref(f);
    return out;
  }, [self, location](const QVariantMap &r) {
    if (!self || !r.value("renamed").toBool()) return;
    self->m_undo.push_back({QStringLiteral("Undo rename"), QStringLiteral("rename"), {{location, r.value("location").toString()}}});
    Q_EMIT self->undoChanged();
  });
}

namespace {
// A new folder, or a file from a template (or empty), numbered when the name
// is taken.
QVariantMap makeChild(const QString &parent, const QString &name, bool folder, const QString &templatePath) {
  GFile *p = gfile(parent);
  GFile *c = g_file_get_child(p, name.toUtf8().constData());
  if (g_file_query_exists(c, nullptr)) { g_object_unref(c); c = uniqueChild(p, name, false); }
  GError *err = nullptr;
  bool ok;
  if (folder) {
    ok = g_file_make_directory(c, nullptr, &err);
  } else if (!templatePath.isEmpty()) {
    GFile *t = gfile(templatePath);
    ok = g_file_copy(t, c, G_FILE_COPY_NONE, nullptr, nullptr, nullptr, &err);
    g_object_unref(t);
  } else {
    GFileOutputStream *s = g_file_create(c, G_FILE_CREATE_NONE, nullptr, &err);
    ok = s != nullptr;
    if (s) { g_output_stream_close(G_OUTPUT_STREAM(s), nullptr, nullptr); g_object_unref(s); }
  }
  QVariantMap out = ok ? QVariantMap{{QStringLiteral("location"), locOf(c)}}
    : failed(err ? plainError(err) : QStringLiteral("It couldn't be made."));
  if (err) g_error_free(err);
  g_object_unref(c);
  g_object_unref(p);
  return out;
}
}

int FileOps::makeFolder(const QString &parent, const QString &name) {
  QPointer<FileOps> self(this);
  return later([parent, name] { return makeChild(parent, name, true, {}); }, [self](const QVariantMap &r) {
    if (!self || r.value("location").toString().isEmpty()) return;
    self->m_undo.push_back({QStringLiteral("Undo new folder"), QStringLiteral("create"), {{QString(), r.value("location").toString()}}});
    Q_EMIT self->undoChanged();
  });
}

int FileOps::makeFile(const QString &parent, const QString &name, const QString &templatePath) {
  QPointer<FileOps> self(this);
  return later([parent, name, templatePath] { return makeChild(parent, name, false, templatePath); }, [self](const QVariantMap &r) {
    if (!self || r.value("location").toString().isEmpty()) return;
    self->m_undo.push_back({QStringLiteral("Undo new file"), QStringLiteral("create"), {{QString(), r.value("location").toString()}}});
    Q_EMIT self->undoChanged();
  });
}

int FileOps::lookup(const QString &location) {
  return later([location]() -> QVariantMap {
    if (Listing::isLocal(location)) {
      const QFileInfo fi(location);
      return {{QStringLiteral("exists"), fi.exists()}, {QStringLiteral("isDir"), fi.isDir()}};
    }
    GFile *f = gfile(location);
    const GFileType type = g_file_query_file_type(f, G_FILE_QUERY_INFO_NONE, nullptr);
    g_object_unref(f);
    return {{QStringLiteral("exists"), type != G_FILE_TYPE_UNKNOWN}, {QStringLiteral("isDir"), type == G_FILE_TYPE_DIRECTORY}};
  });
}

// ------------------------------------------------------------ clipboard

QString FileOps::urisText(const QStringList &locations) const {
  QStringList uris;
  for (const auto &l : locations) uris << uriOf(l);
  return uris.join("\r\n") + "\r\n";
}

void FileOps::setClipboard(const QStringList &locations, bool cut) {
  auto *cb = QGuiApplication::clipboard();
  if (!cb || locations.isEmpty()) return;
  QStringList uris;
  for (const auto &l : locations) uris << uriOf(l);
  auto *data = new QMimeData;
  // Thunar and Nautilus read the first, Dolphin the last, browsers and
  // everything else the uri-list; a text field gets the paths.
  data->setData(QStringLiteral("x-special/gnome-copied-files"), (QString(cut ? "cut" : "copy") + "\n" + uris.join('\n')).toUtf8());
  data->setData(QStringLiteral("text/uri-list"), (uris.join("\r\n") + "\r\n").toUtf8());
  data->setText(locations.join('\n'));
  data->setData(QStringLiteral("application/x-kde-cutselection"), cut ? "1" : "0");
  cb->setMimeData(data);
  m_clipLocations = locations;
  m_clipCut = cut;
  Q_EMIT clipboardChanged();
}

void FileOps::clearClipboard() {
  if (auto *cb = QGuiApplication::clipboard()) cb->clear();
  m_clipLocations.clear();
  m_clipCut = false;
  Q_EMIT clipboardChanged();
}

void FileOps::copyText(const QString &text) {
  if (auto *cb = QGuiApplication::clipboard()) cb->setText(text);
}

void FileOps::readClipboard() {
  auto *cb = QGuiApplication::clipboard();
  const QMimeData *d = cb ? cb->mimeData() : nullptr;
  QStringList locations;
  bool cut = false;
  if (d && d->hasFormat("x-special/gnome-copied-files")) {
    auto lines = QString::fromUtf8(d->data("x-special/gnome-copied-files")).split('\n', Qt::SkipEmptyParts);
    if (!lines.isEmpty()) cut = lines.takeFirst().trimmed() == "cut";
    for (const auto &l : lines) {
      const QUrl u(l.trimmed());
      locations << (u.isLocalFile() ? u.toLocalFile() : l.trimmed());
    }
  } else if (d && d->hasUrls()) {
    for (const auto &u : d->urls()) locations << (u.isLocalFile() ? u.toLocalFile() : u.toString());
    cut = d->data("application/x-kde-cutselection") == "1";
  }
  if (locations == m_clipLocations && cut == m_clipCut) return;
  m_clipLocations = locations;
  m_clipCut = cut;
  Q_EMIT clipboardChanged();
}

// ------------------------------------------------------------ places

QString FileOps::normalize(const QString &input) const {
  QString t = input.trimmed();
  if (t.size() >= 2 && ((t.startsWith('"') && t.endsWith('"')) || (t.startsWith('\'') && t.endsWith('\'')))) t = t.mid(1, t.size() - 2);
  if (t.isEmpty()) return {};
  if (t == "~") return QDir::homePath();
  if (t.startsWith("~/")) return QDir::cleanPath(QDir::homePath() + t.mid(1));
  // \\server\share\folder, as Windows writes a network place.
  if (t.startsWith("\\\\")) {
    QString rest = t.mid(2);
    rest.replace('\\', '/');
    return QStringLiteral("smb://") + rest;
  }
  if (t == "trash:" || t == "trash:/" || t == "trash:///") return Listing::trashLocation();
  if (t.startsWith("file://")) return QDir::cleanPath(QUrl(t).toLocalFile());
  if (t.startsWith('/')) return QDir::cleanPath(t);
  static const QRegularExpression scheme(QStringLiteral("^[a-z][a-z0-9+.-]*://"));
  if (scheme.match(t).hasMatch()) {
    // smb://server/ is the server's list of shares; anything deeper is
    // written without a trailing slash, so one place has one address.
    while (t.endsWith('/') && t.count('/') > 3) t.chop(1);
    if (t.count('/') == 2) t += '/';
    return t;
  }
  return {};
}

QString FileOps::parentOf(const QString &location) const {
  if (location.isEmpty() || location == "/" || location == Listing::trashLocation()) return {};
  if (Listing::isLocal(location)) {
    const QString p = QFileInfo(location).absolutePath();
    return p == location ? QString() : p;
  }
  GFile *f = gfile(location);
  GFile *p = g_file_get_parent(f);
  QString out;
  if (p) {
    char *u = g_file_get_uri(p);
    out = QString::fromUtf8(u);
    g_free(u);
    g_object_unref(p);
  }
  g_object_unref(f);
  // smb:// alone is no place to show.
  if (out.endsWith(":///") || out.endsWith("://")) return {};
  return out;
}

QString FileOps::nameOf(const QString &location) const {
  if (Listing::isLocal(location)) return QFileInfo(location).fileName();
  const QUrl u(location);
  QString path = u.path();
  while (path.endsWith('/')) path.chop(1);
  const QString last = path.section('/', -1);
  return last.isEmpty() ? u.host() : QUrl::fromPercentEncoding(last.toUtf8());
}

QString FileOps::localPath(const QString &location) const {
  if (Listing::isLocal(location)) return location;
  GFile *f = gfile(location);
  char *p = g_file_get_path(f);
  QString out = p ? QString::fromUtf8(p) : QString();
  g_free(p);
  g_object_unref(f);
  return out;
}

QString FileOps::uriOf(const QString &location) const {
  if (Listing::isLocal(location)) return QUrl::fromLocalFile(location).toString(QUrl::FullyEncoded);
  return location;
}

QString FileOps::userDir(const QString &kind) const {
  QFile f(QStandardPaths::writableLocation(QStandardPaths::ConfigLocation) + "/user-dirs.dirs");
  if (f.open(QIODevice::ReadOnly)) {
    const QString key = "XDG_" + kind.toUpper() + "_DIR=";
    for (const auto &line : QString::fromUtf8(f.readAll()).split('\n')) {
      if (!line.startsWith(key)) continue;
      QString v = line.mid(key.size()).trimmed();
      if (v.startsWith('"')) v = v.mid(1, v.size() - 2);
      v.replace("$HOME", QDir::homePath());
      return v;
    }
  }
  return {};
}

QVariantList FileOps::templates() const {
  QVariantList out;
  const QString dir = userDir("TEMPLATES");
  // xdg-user-dirs writes "$HOME/" for a folder taken away: no templates.
  if (dir.isEmpty() || QDir::cleanPath(dir) == QDir::cleanPath(QDir::homePath())) return out;
  const auto files = QDir(dir).entryInfoList(QDir::Files, QDir::Name);
  for (const auto &fi : files) {
    QVariantMap m;
    m["label"] = fi.completeBaseName();
    m["name"] = fi.fileName();
    m["path"] = fi.absoluteFilePath();
    out << m;
  }
  return out;
}

QVariantMap FileOps::space(const QString &location) const {
  QVariantMap out;
  if (!Listing::isLocal(location)) return out;
  const auto table = mountTable();
  const MountPoint *m = mountOf(table, location);
  if (!m || networkFs(m->fstype)) return out;
  struct statvfs s;
  if (statvfs(QFile::encodeName(location).constData(), &s) != 0) return out;
  out["free"] = double(s.f_bavail) * s.f_frsize;
  out["size"] = double(s.f_blocks) * s.f_frsize;
  return out;
}

int FileOps::settle(const QString &location) {
  if (!Listing::isLocal(location)) return -1;
  const auto table = mountTable();
  const MountPoint *m = mountOf(table, location);
  if (!m || networkFs(m->fstype)) return -1;
  const QByteArray path = QFile::encodeName(location);
  return later([path] {
    const int fd = ::open(path.constData(), O_RDONLY | O_CLOEXEC);
    if (fd >= 0) {
      ::syncfs(fd);
      ::close(fd);
    }
    return QVariantMap();
  });
}

QVariantMap FileOps::volumeOf(const QString &location) const {
  QVariantMap out;
  if (!Listing::isLocal(location)) return out;
  const auto table = mountTable();
  const MountPoint *m = mountOf(table, location);
  const MountPoint *root = mountOf(table, QStringLiteral("/"));
  if (!m || m->dir == "/" || (root && m->source == root->source) || m->fstype == "tmpfs") return out;
  out["root"] = m->dir;
  out["name"] = QFileInfo(m->dir).fileName();
  out["network"] = networkFs(m->fstype);
  return out;
}

bool FileOps::sameDevice(const QString &a, const QString &b) const {
  if (!Listing::isLocal(a) || !Listing::isLocal(b)) return false;
  const auto table = mountTable();
  const MountPoint *x = mountOf(table, a), *y = mountOf(table, b);
  return x && y && x->dir == y->dir;
}

QStringList FileOps::fromUris(const QVariant &urls) const {
  QStringList out;
  for (const auto &v : urls.toList()) {
    const QUrl u = v.toUrl().isValid() ? v.toUrl() : QUrl(v.toString());
    out << (u.isLocalFile() ? u.toLocalFile() : u.toString());
  }
  return out;
}

int FileOps::modifiers() const { return int(QGuiApplication::queryKeyboardModifiers()); }

// ------------------------------------------------------------ archives

// Extracting and compressing (D-208) through libarchive, which pacman itself
// uses, so every karchy computer has it: ZIP, 7z, RAR, tar and its
// compressions, ISO, cpio. As Windows' Extract All and "Compress to ZIP
// file" do, without a separate archive app.

namespace {

const char *const ArchiveExtensions[] = {".tar.gz", ".tar.xz", ".tar.zst", ".tar.bz2", ".tar.lz", ".tar.lzma", ".tar.Z",
  ".tgz", ".txz", ".tzst", ".tbz2", ".tbz", ".zip", ".7z", ".rar", ".tar", ".iso", ".cpio", ".jar", ".gz", ".xz",
  ".zst", ".bz2", ".lz4", ".deb", ".rpm"};

QString stemOf(const QString &name) {
  for (const char *ext : ArchiveExtensions)
    if (name.endsWith(QLatin1String(ext), Qt::CaseInsensitive) && name.size() > int(strlen(ext)))
      return name.left(name.size() - int(strlen(ext)));
  return name;
}

// `name` in `parent`, or "name (2)" and on when it is taken.
GFile *freeChild(GFile *parent, const QString &name) {
  GFile *c = g_file_get_child(parent, name.toUtf8().constData());
  if (!g_file_query_exists(c, nullptr)) return c;
  g_object_unref(c);
  return uniqueChild(parent, name, false);
}

// An entry's path made safe to put under a folder: no leading "/", no "..",
// no "." parts. "" for one that names nothing or climbs out.
QString safePath(const char *raw) {
  QStringList parts;
  for (const QString &p : QString::fromUtf8(raw ? raw : "").split('/', Qt::SkipEmptyParts)) {
    if (p == ".") continue;
    if (p == "..") return {};
    parts << p;
  }
  return parts.join('/');
}

struct Reader {
  archive *a = nullptr;
  ~Reader() { if (a) archive_read_free(a); }
  bool open(const QString &path, const QString &password, QString *error) {
    a = archive_read_new();
    archive_read_support_filter_all(a);
    archive_read_support_format_all(a);
    if (!password.isEmpty()) archive_read_add_passphrase(a, password.toUtf8().constData());
    if (archive_read_open_filename(a, QFile::encodeName(path).constData(), 1 << 16) != ARCHIVE_OK) {
      if (error) *error = QString::fromUtf8(archive_error_string(a) ? archive_error_string(a) : "It can't be read.");
      return false;
    }
    return true;
  }
};

bool passwordError(archive *a) {
  const char *e = archive_error_string(a);
  const QString m = QString::fromUtf8(e ? e : "");
  return m.contains("passphrase", Qt::CaseInsensitive) || m.contains("password", Qt::CaseInsensitive)
    || m.contains("Decryption", Qt::CaseInsensitive) || m.contains("encrypted", Qt::CaseInsensitive);
}

// The archive's top-level names, whether any entry is protected, and
// whether the password (if any) opens it: one pass over the headers,
// reading the first protected file's data to try the password.
struct Survey {
  QSet<QString> top;
  int entries = 0;
  bool encrypted = false;
  bool passwordOk = true;
  QString error;
};

Survey survey(Job *j, const QString &path, const QString &password) {
  Survey s;
  Reader r;
  if (!r.open(path, password, &s.error)) return s;
  archive_entry *e = nullptr;
  bool tried = false;
  int rc = ARCHIVE_OK;
  while (!j->canceled() && (rc = archive_read_next_header(r.a, &e)) == ARCHIVE_OK) {
    const QString p = safePath(archive_entry_pathname(e));
    if (!p.isEmpty()) { s.top.insert(p.section('/', 0, 0)); ++s.entries; }
    if (archive_entry_is_encrypted(e)) {
      s.encrypted = true;
      if (!tried && archive_entry_filetype(e) == AE_IFREG && archive_entry_size(e) > 0) {
        tried = true;
        char buf[4096];
        if (password.isEmpty() || archive_read_data(r.a, buf, sizeof buf) < 0) s.passwordOk = false;
      }
    }
  }
  if (rc != ARCHIVE_EOF && rc != ARCHIVE_OK && !j->canceled()) {
    if (passwordError(r.a)) { s.encrypted = true; s.passwordOk = false; }
    else s.error = QString::fromUtf8(archive_error_string(r.a) ? archive_error_string(r.a) : "It can't be read.");
  }
  if (archive_read_has_encrypted_entries(r.a) > 0) s.encrypted = true;
  if (s.encrypted && password.isEmpty()) s.passwordOk = false;
  return s;
}

}

QString FileOps::archiveStem(const QString &location) const { return stemOf(QFileInfo(location).fileName()); }

int FileOps::extract(const QString &archivePath, const QString &destination, bool here) {
  auto job = std::make_shared<Job>();
  job->kind = QStringLiteral("extract");
  job->sources = {archivePath};
  job->destination = here ? parentOf(archivePath) : destination;
  job->title = QStringLiteral("Extracting %1").arg(describe({archivePath}));
  job->undoKind = QStringLiteral("copy");
  const int id = start(job);
  runThread(job, [here](Job *j) {
    const QString path = j->sources.first();
    const QString name = QFileInfo(path).fileName();
    { QMutexLocker l(&j->mutex); j->totalBytes = QFileInfo(path).size(); }

    // A protected archive: its password first, asked again while wrong.
    QString password;
    Survey s = survey(j, path, password);
    bool wrong = false;
    while (!j->canceled() && s.error.isEmpty() && s.encrypted && !s.passwordOk) {
      password = j->askPassword(name, wrong);
      if (password.isEmpty()) { g_cancellable_cancel(j->cancellable); break; }
      s = survey(j, path, password);
      wrong = true;
    }
    if (j->canceled()) return;
    if (!s.error.isEmpty()) { j->failures << QStringLiteral("“%1” can't be opened: %2").arg(name, s.error); return; }
    // How many: the question about a name taken offers "for every
    // conflict" when there are several.
    { QMutexLocker l(&j->mutex); j->totalItems = s.entries; }

    // Where the files go.
    GFile *dest = gfile(j->destination);
    GError *err = nullptr;
    if (!g_file_make_directory_with_parents(dest, j->cancellable, &err) && !g_error_matches(err, G_IO_ERROR, G_IO_ERROR_EXISTS)) {
      fail(j, dest, err);
      g_object_unref(dest);
      return;
    }
    g_clear_error(&err);
    GFile *target = nullptr;
    bool newFolder = false;
    if (here) {
      // One item whose name is free: beside the archive. Otherwise a new
      // folder named after it, so its files don't spill among others.
      bool oneFree = false;
      if (s.top.size() == 1) {
        GFile *only = g_file_get_child(dest, s.top.values().first().toUtf8().constData());
        oneFree = !g_file_query_exists(only, nullptr);
        g_object_unref(only);
      }
      target = oneFree ? G_FILE(g_object_ref(dest)) : freeChild(dest, stemOf(name));
      if (!oneFree) {
        if (!g_file_make_directory(target, j->cancellable, &err)) { fail(j, target, err); g_object_unref(target); g_object_unref(dest); return; }
        newFolder = true;
        j->undoPairs.push_back({path, locOf(target)});
      }
    } else {
      target = G_FILE(g_object_ref(dest));
    }
    const QString base = locOf(target);
    // What the files went into, or the one item put beside the archive:
    // what Files shows or selects afterwards.
    j->touched = {here && !newFolder ? base + '/' + s.top.values().first() : base, j->destination};

    Reader r;
    QString error;
    if (!r.open(path, password, &error)) {
      j->failures << QStringLiteral("“%1” can't be opened: %2").arg(name, error);
      g_object_unref(target);
      g_object_unref(dest);
      return;
    }
    archive *out = archive_write_disk_new();
    archive_write_disk_set_options(out, ARCHIVE_EXTRACT_TIME | ARCHIVE_EXTRACT_SECURE_SYMLINKS
      | ARCHIVE_EXTRACT_SECURE_NODOTDOT);
    archive_write_disk_set_standard_lookup(out);
    QSet<QString> made;
    archive_entry *e = nullptr;
    int rc = ARCHIVE_OK;
    while (!j->canceled() && (rc = archive_read_next_header(r.a, &e)) == ARCHIVE_OK) {
      QString rel = safePath(archive_entry_pathname(e));
      if (rel.isEmpty()) continue;
      const bool dir = archive_entry_filetype(e) == AE_IFDIR;
      GFile *dst = g_file_resolve_relative_path(target, rel.toUtf8().constData());
      if (!dir && g_file_query_exists(dst, nullptr)) {
        QVariantMap source;
        source["size"] = double(archive_entry_size(e));
        source["modified"] = double(archive_entry_mtime(e)) * 1000;
        source["isDir"] = false;
        const QString a = j->askAbout(source, name, dst);
        if (a == "skip") { j->skippedAny = true; g_object_unref(dst); ++j->doneItems; continue; }
        if (a == "both") {
          GFile *parent = g_file_get_parent(dst);
          char *n = g_file_get_basename(dst);
          GFile *other = uniqueChild(parent, QString::fromUtf8(n), false);
          g_free(n);
          g_object_unref(parent);
          g_object_unref(dst);
          dst = other;
          rel = QDir(base).relativeFilePath(locOf(dst));
        }
      }
      // What Undo takes away: each top-level item this made.
      const QString top = rel.section('/', 0, 0);
      if (!newFolder && !made.contains(top)) {
        made.insert(top);
        GFile *t = g_file_get_child(target, top.toUtf8().constData());
        if (!g_file_query_exists(t, nullptr)) j->undoPairs.push_back({path, locOf(t)});
        g_object_unref(t);
      }
      const QByteArray full = QFile::encodeName(locOf(dst));
      archive_entry_set_pathname(e, full.constData());
      if (const char *link = archive_entry_hardlink(e)) {
        const QString l = safePath(link);
        archive_entry_set_hardlink(e, QFile::encodeName(base + '/' + l).constData());
      }
      g_object_unref(dst);
      if (archive_write_header(out, e) < ARCHIVE_WARN) {
        j->failures << QStringLiteral("%1: %2").arg(rel, QString::fromUtf8(archive_error_string(out)));
        continue;
      }
      if (!dir && archive_entry_size(e) != 0) {
        const void *buf;
        size_t size;
        la_int64_t offset;
        int d;
        while (!j->canceled() && (d = archive_read_data_block(r.a, &buf, &size, &offset)) == ARCHIVE_OK) {
          if (archive_write_data_block(out, buf, size, offset) < ARCHIVE_OK) {
            j->failures << QStringLiteral("%1: %2").arg(rel, QString::fromUtf8(archive_error_string(out)));
            break;
          }
          j->progress(archive_filter_bytes(r.a, -1), rel);
        }
        if (!j->canceled() && d < ARCHIVE_WARN)
          j->failures << QStringLiteral("%1: %2").arg(rel, QString::fromUtf8(archive_error_string(r.a)));
      }
      archive_write_finish_entry(out);
      ++j->doneItems;
      j->progress(archive_filter_bytes(r.a, -1), rel);
    }
    if (!j->canceled() && rc != ARCHIVE_EOF && rc != ARCHIVE_OK)
      j->failures << QStringLiteral("“%1”: %2").arg(name, QString::fromUtf8(archive_error_string(r.a)));
    archive_write_close(out);
    archive_write_free(out);
    g_object_unref(target);
    g_object_unref(dest);
  });
  return id;
}

int FileOps::compress(const QStringList &sources, const QString &archivePath) {
  auto job = std::make_shared<Job>();
  job->kind = QStringLiteral("compress");
  job->sources = sources;
  job->destination = archivePath;
  job->title = QStringLiteral("Compressing %1").arg(describe(sources));
  job->undoKind = QStringLiteral("copy");
  const int id = start(job);
  runThread(job, [](Job *j) {
    // Every file under the sources, each with its name in the archive (the
    // sources' own names at the top).
    struct Item { QString path, name; qint64 size; };
    QList<Item> items;
    qint64 total = 0;
    for (const QString &s : j->sources) {
      const QFileInfo fi(s);
      const QString top = fi.fileName();
      const bool folder = fi.isDir() && !fi.isSymLink();
      items << Item{s, top, folder ? 0 : fi.size()};
      total += items.last().size;
      if (!folder) continue;
      QDirIterator it(s, QDir::AllEntries | QDir::Hidden | QDir::System | QDir::NoDotAndDotDot, QDirIterator::Subdirectories);
      while (it.hasNext() && !j->canceled()) {
        it.next();
        const QFileInfo c = it.fileInfo();
        items << Item{c.filePath(), top + '/' + QDir(s).relativeFilePath(c.filePath()), c.isDir() && !c.isSymLink() ? 0 : c.size()};
        total += items.last().size;
      }
    }
    { QMutexLocker l(&j->mutex); j->totalBytes = total; j->totalItems = items.size(); }

    const QFileInfo want(j->destination);
    GFile *folder = gfile(want.absolutePath());
    GFile *made = freeChild(folder, want.fileName());
    g_object_unref(folder);
    const QString out = locOf(made);
    g_object_unref(made);
    j->touched = {out, want.absolutePath()};

    archive *a = archive_write_new();
    archive_write_set_format_zip(a);
    archive_write_zip_set_compression_deflate(a);
    if (archive_write_open_filename(a, QFile::encodeName(out).constData()) != ARCHIVE_OK) {
      j->failures << QStringLiteral("“%1” can't be made: %2").arg(QFileInfo(out).fileName(), QString::fromUtf8(archive_error_string(a)));
      archive_write_free(a);
      return;
    }
    qint64 done = 0;
    QByteArray buf(1 << 16, Qt::Uninitialized);
    for (const Item &it : std::as_const(items)) {
      if (j->canceled()) break;
      struct stat st;
      const QByteArray native = QFile::encodeName(it.path);
      if (lstat(native.constData(), &st) != 0) { j->failures << QStringLiteral("%1: it's gone.").arg(it.name); continue; }
      archive_entry *e = archive_entry_new();
      archive_entry_copy_stat(e, &st);
      archive_entry_set_pathname_utf8(e, it.name.toUtf8().constData());
      if (S_ISLNK(st.st_mode)) {
        char link[4096];
        const ssize_t n = readlink(native.constData(), link, sizeof link - 1);
        if (n > 0) { link[n] = 0; archive_entry_set_symlink(e, link); }
      }
      if (archive_write_header(a, e) < ARCHIVE_WARN) {
        j->failures << QStringLiteral("%1: %2").arg(it.name, QString::fromUtf8(archive_error_string(a)));
        archive_entry_free(e);
        continue;
      }
      if (S_ISREG(st.st_mode)) {
        QFile f(it.path);
        if (!f.open(QIODevice::ReadOnly)) j->failures << QStringLiteral("%1: %2").arg(it.name, f.errorString());
        while (f.isOpen() && !j->canceled()) {
          const qint64 n = f.read(buf.data(), buf.size());
          if (n <= 0) break;
          archive_write_data(a, buf.constData(), size_t(n));
          done += n;
          j->progress(done, it.name);
        }
      }
      archive_entry_free(e);
      ++j->doneItems;
    }
    archive_write_close(a);
    archive_write_free(a);
    // Canceled or failed: no half-made archive is left behind.
    if (j->canceled() || !j->failures.isEmpty()) QFile::remove(out);
    else j->undoPairs.push_back({j->sources.first(), out});
  });
  return id;
}
