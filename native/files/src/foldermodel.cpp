#include "foldermodel.h"

#include <QCollator>
#include <QDateTime>
#include <QMimeDatabase>
#include <QRegularExpression>
#include <QCoreApplication>
#include <QElapsedTimer>
#include <QMimeDatabase>
#include <QPointer>
#include <QThreadPool>
#include <QUrl>

#include <gio/gio.h>

#include <algorithm>

namespace {

using Options = FolderModel::ArrangeOptions;

// A picker's type filter, ready to test files against: a file shows when a
// rule matches its name (a glob, case ignored) or its type (that MIME type,
// a type it is a kind of, so text/plain takes text/x-python too, or "image/*").
struct TypeFilter {
  QList<QRegularExpression> globs;
  QStringList mimes;
  QHash<QString, bool> seen;
  QMimeDatabase db;

  explicit TypeFilter(const QVariantList &rules) {
    for (const auto &r : rules) {
      const QVariantMap m = r.toMap();
      const QString pattern = m.value("pattern").toString();
      if (pattern.isEmpty()) continue;
      if (m.value("type").toInt() == 1) mimes << pattern;
      else globs << QRegularExpression(QRegularExpression::wildcardToRegularExpression(pattern),
        QRegularExpression::CaseInsensitiveOption);
    }
  }
  bool empty() const { return globs.isEmpty() && mimes.isEmpty(); }
  bool matches(const Entry &e) {
    for (const auto &g : globs)
      if (g.match(e.name).hasMatch()) return true;
    if (mimes.isEmpty()) return false;
    auto it = seen.constFind(e.mime);
    if (it != seen.constEnd()) return *it;
    bool ok = false;
    const QMimeType type = db.mimeTypeForName(e.mime);
    for (const auto &m : mimes) {
      if (m == "*/*" || m == e.mime || (m.endsWith("/*") && e.mime.startsWith(m.chopped(1)))
          || (type.isValid() && type.inherits(m))) { ok = true; break; }
    }
    seen.insert(e.mime, ok);
    return ok;
  }
};

// An entry's size as shown: measured, or listed; -1 for a folder that has
// neither.
qint64 sizeOf(const Entry &e) { return e.used >= 0 ? e.used : e.isDir ? -1 : e.size; }

// Folders first, then the chosen key; names compare as people read them
// ("file2" before "file10", case ignored), as Explorer and Thunar do. Sorted
// by the sizes Disk usage measured, a folder stands among the files by its
// own, and one without a size comes after them.
QVector<Entry> arrangeRows(const QVector<Entry> &all, const Options &o, int *hidden) {
  QVector<Entry> rows;
  rows.reserve(all.size());
  int h = 0;
  TypeFilter types(o.types);
  const SearchQuery::Query filter = SearchQuery::parse(o.filter);
  for (const auto &e : all) {
    if (e.hidden) ++h;
    if (e.hidden && !o.showHidden) continue;
    if (o.dirsOnly && !e.isDir) continue;
    if (!e.isDir && !types.empty() && !types.matches(e)) continue;
    if (!filter.isEmpty() && !SearchQuery::matches(filter, SearchQuery::Subject(e.name, e.rel))) continue;
    rows.push_back(e);
    if (!o.used.isEmpty() && e.rel.isEmpty()) rows.back().used = o.used.value(e.name, -1);
  }
  if (hidden) *hidden = h;

  QCollator collator;
  collator.setNumericMode(true);
  collator.setCaseSensitivity(Qt::CaseInsensitive);
  QVector<QCollatorSortKey> keys;
  keys.reserve(rows.size());
  for (const auto &e : rows) keys.push_back(collator.sortKey(e.name));
  QVector<int> order(rows.size());
  for (int i = 0; i < order.size(); ++i) order[i] = i;

  auto byName = [&](int a, int b) { return keys[a].compare(keys[b]) < 0; };
  auto cmp = [&](int a, int b) {
    const Entry &x = rows[a], &y = rows[b];
    // Search results best first: the order they were given (rank()).
    if (o.key == "relevance") return x.seq < y.seq;
    int c = 0;
    if (!o.used.isEmpty() && o.key == "size") {
      const qint64 p = sizeOf(x), q = sizeOf(y);
      if (p != q) return o.desc ? p > q : p < q;
      return byName(a, b);
    }
    if (x.isDir != y.isDir) return x.isDir;
    if (o.key == "modified") c = x.modified < y.modified ? -1 : x.modified > y.modified ? 1 : 0;
    else if (o.key == "size" && !x.isDir) c = x.size < y.size ? -1 : x.size > y.size ? 1 : 0;
    else if (o.key == "type") c = QString::compare(x.mime, y.mime);
    else if (o.key == "deleted") c = x.deleted < y.deleted ? -1 : x.deleted > y.deleted ? 1 : 0;
    else if (o.key == "origin") c = QString::compare(x.origPath, y.origPath);
    else if (o.key == "folder") c = QString::compare(x.rel, y.rel);
    if (c == 0) return o.desc ? byName(b, a) : byName(a, b);
    return o.desc ? c > 0 : c < 0;
  };
  std::stable_sort(order.begin(), order.end(), cmp);
  QVector<Entry> out;
  out.reserve(rows.size());
  for (int i : order) out.push_back(std::move(rows[i]));
  return out;
}

// Search results best first (SearchQuery::score), names as they read for
// those that fit as well, each then numbered in that order.
void rank(QVector<Entry> &all) {
  QCollator collator;
  collator.setNumericMode(true);
  collator.setCaseSensitivity(Qt::CaseInsensitive);
  std::stable_sort(all.begin(), all.end(), [&](const Entry &x, const Entry &y) {
    if (x.score != y.score) return x.score > y.score;
    return collator.compare(x.name, y.name) < 0;
  });
  for (int i = 0; i < all.size(); ++i) all[i].seq = i;
}

// The parts of an entry the view shows; a change in any of them is a change.
bool same(const Entry &a, const Entry &b) {
  return a.size == b.size && a.used == b.used && a.modified == b.modified && a.mime == b.mime && a.isDir == b.isDir
    && a.hidden == b.hidden && a.broken == b.broken && a.isLink == b.isLink;
}

}

FolderModel::FolderModel(QObject *parent) : QAbstractListModel(parent) {
  m_changed.setSingleShot(true);
  m_changed.setInterval(120);
  // A burst of changes (a copy writing many files) is read once; one that
  // never stops (a download) is still read once a second.
  connect(&m_watcher, &QFileSystemWatcher::directoryChanged, this, [this] {
    if (!m_changed.isActive()) m_burst.start();
    if (m_burst.elapsed() < 1000) m_changed.start();
  });
  connect(&m_changed, &QTimer::timeout, this, [this] { startRead(false); });
  // A search changed by typing looks again once the typing pauses.
  m_searchDelay.setSingleShot(true);
  m_searchDelay.setInterval(250);
  connect(&m_searchDelay, &QTimer::timeout, this, [this] { if (!m_search.isEmpty()) startSearch(true); });
}

FolderModel::~FolderModel() {
  if (m_cancel) m_cancel->store(true);
}

int FolderModel::rowCount(const QModelIndex &parent) const { return parent.isValid() ? 0 : m_rows.size(); }

QHash<int, QByteArray> FolderModel::roleNames() const {
  return {
    {NameRole, "name"}, {PathRole, "path"}, {UriRole, "uri"}, {OpenRole, "location"}, {IsDirRole, "isDir"},
    {IsLinkRole, "isLink"}, {BrokenRole, "broken"}, {HiddenRole, "hidden"}, {SizeRole, "size"},
    {ModifiedRole, "modified"}, {MimeRole, "mime"}, {KindRole, "kind"}, {TypeNameRole, "typeName"},
    {SelectedRole, "selected"}, {OrigPathRole, "origPath"}, {DeletedRole, "deleted"},
    {MountableRole, "mountable"}, {FolderRole, "folder"}, {ExecutableRole, "executable"}, {KeyRole, "key"}, {SizedRole, "sized"},
  };
}

QString FolderModel::typeName(const QString &mime) const {
  auto it = m_typeNames.constFind(mime);
  if (it != m_typeNames.constEnd()) return *it;
  QString name;
  if (mime == "inode/directory") name = QStringLiteral("Folder");
  else {
    name = QMimeDatabase().mimeTypeForName(mime).comment();
    if (name.isEmpty()) name = QStringLiteral("File");
    else name[0] = name[0].toUpper();
  }
  m_typeNames.insert(mime, name);
  return name;
}

QVariant FolderModel::data(const QModelIndex &index, int role) const {
  if (!index.isValid() || index.row() >= m_rows.size()) return {};
  const Entry &e = m_rows[index.row()];
  switch (role) {
    case NameRole: return e.name;
    case PathRole: return e.path;
    case UriRole: return e.uri.isEmpty() ? QUrl::fromLocalFile(e.path).toString(QUrl::FullyEncoded) : e.uri;
    case OpenRole:
      // A folder on a network place opens at its address, so the address
      // bar shows smb://nas/media/Films and not gvfs's FUSE folder; a file
      // keeps its local path, which every app can open.
      if (e.mountable && !e.target.isEmpty()) return e.target;
      if (e.isDir && !e.uri.isEmpty() && !e.uri.startsWith("file:")) return e.uri;
      return e.path.isEmpty() ? e.uri : e.path;
    case IsDirRole: return e.isDir;
    case IsLinkRole: return e.isLink;
    case BrokenRole: return e.broken;
    case HiddenRole: return e.hidden;
    case SizeRole: return double(e.used >= 0 ? e.used : e.size);
    case SizedRole: return sizeOf(e) >= 0;
    case ModifiedRole: return double(e.modified);
    case MimeRole: return e.mime;
    case KindRole: return Kind::of(e);
    case TypeNameRole: return e.mountable ? QStringLiteral("Shared folder") : typeName(e.mime);
    case SelectedRole: return m_selected.contains(keyOf(e));
    case OrigPathRole: return e.origPath;
    case DeletedRole: return double(e.deleted);
    case MountableRole: return e.mountable;
    case FolderRole: return e.rel;
    case ExecutableRole: return e.executable;
    case KeyRole: return keyOf(e);
  }
  return {};
}

void FolderModel::setLocation(const QString &location) {
  if (location == m_location) { reload(); return; }
  m_location = location;
  if (!m_watcher.directories().isEmpty()) m_watcher.removePaths(m_watcher.directories());
  Q_EMIT locationChanged();
  startRead(true);
}

void FolderModel::reload() { startRead(false); }

bool FolderModel::isTrash() const { return m_location == Listing::trashLocation(); }
bool FolderModel::isLocal() const { return Listing::isLocal(m_location); }

void FolderModel::setStatus(Status s, const QString &error) {
  if (s == m_status && error == m_error) return;
  m_status = s;
  m_error = error;
  Q_EMIT statusChanged();
}

void FolderModel::watch() {
  if (!m_watcher.directories().isEmpty()) m_watcher.removePaths(m_watcher.directories());
  if (isLocal()) m_watcher.addPath(m_location);
  else if (isTrash()) m_watcher.addPath(Listing::trashDir() + "/files");
}

void FolderModel::startRead(bool fresh) {
  if (m_location.isEmpty()) return;
  if (!m_search.isEmpty()) { startSearch(!fresh); return; }
  m_resultsShown = false;
  if (m_cancel) m_cancel->store(true);
  auto cancel = std::make_shared<std::atomic<bool>>(false);
  m_cancel = cancel;
  const quint64 generation = ++m_generation;
  if (fresh) {
    // A new folder starts empty, so nothing of the last one can be clicked.
    beginResetModel();
    m_rows.clear();
    m_rowOf.clear();
    m_all.reset();
    endResetModel();
    if (!m_selected.isEmpty()) { m_selected.clear(); Q_EMIT selectionChanged(); }
    Q_EMIT countChanged();
    setStatus(Loading);
  }
  const QString location = m_location;
  const Options o = options();
  QPointer<FolderModel> self(this);
  QThreadPool::globalInstance()->start([self, location, o, cancel, generation, fresh] {
    QElapsedTimer t;
    t.start();
    Listing::Result r = Listing::read(location, *cancel);
    if (cancel->load()) return;
    auto all = std::make_shared<QVector<Entry>>(std::move(r.entries));
    const qint64 readMs = t.elapsed();
    int hidden = 0;
    QVector<Entry> rows = arrangeRows(*all, o, &hidden);
    const int ms = int(t.elapsed());
    if (qEnvironmentVariableIsSet("KARCHY_FILES_PROFILE"))
      qWarning("files: read %lld ms, arrange %lld ms, %lld rows", readMs, t.elapsed() - readMs, qint64(rows.size()));
    QMetaObject::invokeMethod(qApp, [self, all, rows = std::move(rows), r, hidden, ms, generation, fresh, o]() mutable {
      if (!self || generation != self->m_generation) return;
      // An arrange still running was for the rows this replaces.
      ++self->m_arrangeGeneration;
      // Sorted, filtered or hidden items switched while it was read: the
      // rows follow what is asked now.
      const Options now = self->options();
      if (!(now == o)) rows = arrangeRows(*all, now, &hidden);
      self->m_loadMs = ms;
      self->m_hiddenCount = hidden;
      if (self->m_writable != r.writable) { self->m_writable = r.writable; Q_EMIT self->writableChanged(); }
      if (!r.error.isEmpty() && all->isEmpty()) {
        self->m_all = all;
        self->setStatus(r.notMounted ? NeedsMount : r.notFound ? NotFound : Failed, r.error);
        Q_EMIT self->countChanged();
        return;
      }
      self->m_all = all;
      if (fresh) self->applyReset(std::move(rows), generation);
      else self->applyDiff(std::move(rows));
      self->setStatus(Ready);
      self->watch();
      Q_EMIT self->loaded(fresh);
    }, Qt::QueuedConnection);

    // Files with no extension: look inside, after the folder is on screen.
    auto sniffed = Listing::sniff(*all, *cancel);
    if (sniffed.isEmpty() || cancel->load()) return;
    QMetaObject::invokeMethod(qApp, [self, sniffed, generation] {
      if (!self || generation != self->m_generation) return;
      auto copy = std::make_shared<QVector<Entry>>(*self->m_all);
      QHash<QString, QString> byName;
      for (const auto &p : sniffed) byName.insert(p.first, p.second);
      for (auto &e : *copy) if (byName.contains(e.name)) e.mime = byName.value(e.name);
      self->m_all = copy;
      for (int i = 0; i < self->m_rows.size(); ++i) {
        auto it = byName.constFind(self->m_rows[i].name);
        if (it == byName.constEnd()) continue;
        self->m_rows[i].mime = *it;
        self->emitRow(i, {MimeRole, KindRole, TypeNameRole});
      }
    }, Qt::QueuedConnection);
  });
}

// The most a search shows: past it, a narrower search finds it sooner.
static const int SearchLimit = 5000;

void FolderModel::setSearch(const QString &v) {
  if (v == m_search) return;
  // Only quotes, nothing to look for yet: the search stays as it was.
  if (!v.isEmpty() && SearchQuery::parse(v).isEmpty()) {
    if (m_search.isEmpty()) return;
    m_search = v;
    Q_EMIT searchChanged();
    return;
  }
  const QString before = m_search;
  m_search = v;
  if (v.isEmpty()) {
    m_searchDelay.stop();
    m_searching = false;
    m_searchLimited = false;
    m_searchKey = QStringLiteral("relevance");
    m_searchDesc = false;
    Q_EMIT searchChanged();
    Q_EMIT arrangeChanged();
    startRead(true);
    return;
  }
  m_query = SearchQuery::parse(v);
  if (before.isEmpty()) {
    m_searchKey = QStringLiteral("relevance");
    m_searchDesc = false;
    Q_EMIT arrangeChanged();
    // The folder's own items that match are the first results.
    startSearch(true);
    return;
  }
  if (!m_searching && !m_searchLimited && m_all && SearchQuery::refines(before, v)) {
    narrow();
    Q_EMIT searchChanged();
    return;
  }
  // What the last search was still sending is for words no longer asked.
  if (m_cancel) m_cancel->store(true);
  ++m_generation;
  narrow();
  m_searching = true;
  m_searchLimited = false;
  Q_EMIT searchChanged();
  m_searchDelay.start();
}

void FolderModel::narrow() {
  if (!m_all) return;
  const qint64 now = QDateTime::currentMSecsSinceEpoch();
  auto all = std::make_shared<QVector<Entry>>();
  for (const auto &e : *m_all) {
    const SearchQuery::Subject s(e.name, e.rel);
    if (!SearchQuery::matches(m_query, s)) continue;
    all->push_back(e);
    all->back().score = SearchQuery::score(m_query, s, e.modified, now) - (e.late ? SearchQuery::Late : 0);
  }
  // Nothing selected: the rows take the new order at once. Otherwise they
  // stay where they are, so the selection doesn't move away.
  if (!m_resultsShown || m_selected.isEmpty()) rank(*all);
  m_seq = std::max(m_seq, int(all->size()));
  m_all = all;
  m_resultsShown = true;
  int hidden = 0;
  QVector<Entry> rows = arrangeRows(*all, options(), &hidden);
  m_hiddenCount = hidden;
  applyDiff(std::move(rows));
}

void FolderModel::startSearch(bool keep) {
  m_searchDelay.stop();
  if (m_cancel) m_cancel->store(true);
  auto cancel = std::make_shared<std::atomic<bool>>(false);
  m_cancel = cancel;
  const quint64 generation = ++m_generation;
  if (!m_watcher.directories().isEmpty()) m_watcher.removePaths(m_watcher.directories());
  // m_query is setSearch's: a box with only quotes keeps the last one.
  m_searchSeen.clear();
  if (keep && m_all) {
    narrow();
  } else {
    beginResetModel();
    m_rows.clear();
    m_rowOf.clear();
    m_all = std::make_shared<QVector<Entry>>();
    endResetModel();
    m_seq = 0;
    m_resultsShown = true;
    if (!m_selected.isEmpty()) { m_selected.clear(); Q_EMIT selectionChanged(); }
  }
  Q_EMIT countChanged();
  m_searching = true;
  m_searchLimited = false;
  Q_EMIT searchChanged();
  setStatus(m_all->isEmpty() ? Loading : Ready);

  const QString location = m_location;
  const bool local = isLocal(), trash = isTrash();
  const SearchQuery::Query query = m_query;
  const bool showHidden = m_showHidden;
  // On a share each result also gets its address, so a folder found opens
  // at smb://nas/media/Films and not at gvfs's folder for it.
  const QString uriBase = isLocal() ? QString() : (m_location.endsWith('/') ? m_location.chopped(1) : m_location);
  const qint64 now = QDateTime::currentMSecsSinceEpoch();
  QPointer<FolderModel> self(this);
  QThreadPool::globalInstance()->start([self, location, local, trash, query, showHidden, cancel, generation, uriBase, now] {
    // A share is searched through gvfs's folder for it, which is slow but
    // works; a place with no folder (a server's list of shares) can't be.
    // gvfs gives that folder here, off the GUI thread: it can wait.
    QString root = local ? location : QString();
    if (root.isEmpty() && !trash) {
      GFile *f = g_file_new_for_commandline_arg(location.toUtf8().constData());
      char *p = g_file_get_path(f);
      if (p) root = QString::fromUtf8(p);
      g_free(p);
      g_object_unref(f);
    }
    const QString error = root.isEmpty()
      ? QStringLiteral("This place can't be searched. Open one of its folders and search there.")
      : Listing::search(root, query, showHidden, SearchLimit, now, *cancel,
      [&](QVector<Entry> found, bool done, bool limited) {
        if (!uriBase.isEmpty()) {
          for (auto &e : found) {
            QString uri = uriBase;
            for (const auto &part : keyOf(e).split('/')) uri += '/' + QString::fromUtf8(QUrl::toPercentEncoding(part));
            e.uri = uri;
          }
        }
        // The best of each batch first; each comes after what is shown, so
        // nothing moves while it looks.
        std::stable_sort(found.begin(), found.end(), [](const Entry &x, const Entry &y) { return x.score > y.score; });
        QMetaObject::invokeMethod(qApp, [self, found = std::move(found), done, limited, generation]() mutable {
          if (!self || generation != self->m_generation) return;
          auto all = std::make_shared<QVector<Entry>>(*self->m_all);
          QHash<QString, int> at;
          at.reserve(all->size());
          for (int i = 0; i < all->size(); ++i) at.insert(keyOf((*all)[i]), i);
          for (auto &e : found) {
            const QString key = keyOf(e);
            self->m_searchSeen.insert(key);
            auto it = at.constFind(key);
            if (it != at.constEnd()) {
              // Shown already (it matched before): it keeps its place.
              e.seq = (*all)[*it].seq;
              (*all)[*it] = std::move(e);
            } else {
              e.seq = self->m_seq++;
              at.insert(key, all->size());
              all->push_back(std::move(e));
            }
          }
          if (done) {
            // What was shown and wasn't found again is gone, unless the
            // search stopped before it could find it.
            if (!limited)
              all->erase(std::remove_if(all->begin(), all->end(), [&](const Entry &e) { return !self->m_searchSeen.contains(keyOf(e)); }), all->end());
            // Once it is done the rows take their order, best first, unless
            // something is selected: then they stay where they are.
            if (self->m_selected.isEmpty()) rank(*all);
          }
          self->m_all = all;
          int hidden = 0;
          QVector<Entry> rows = arrangeRows(*all, self->options(), &hidden);
          self->m_hiddenCount = hidden;
          self->applyDiff(std::move(rows));
          self->setStatus(Ready);
          if (done) {
            self->m_searching = false;
            self->m_searchLimited = limited;
            Q_EMIT self->searchChanged();
            // Unless what was told of it started something else.
            if (self && generation == self->m_generation) Q_EMIT self->loaded(true);
          }
        }, Qt::QueuedConnection);
      });
    if (error.isEmpty() || cancel->load()) return;
    QMetaObject::invokeMethod(qApp, [self, error, generation] {
      if (!self || generation != self->m_generation) return;
      self->m_searching = false;
      Q_EMIT self->searchChanged();
      self->setStatus(Failed, error);
    }, Qt::QueuedConnection);
  });
}

void FolderModel::arrange() {
  if (!m_all) return;
  const auto all = m_all;
  const Options o = options();
  // Its own count: arranging the rows already read must not cancel a read
  // or a search that is still going (their results are arranged as asked
  // when they come).
  const quint64 generation = ++m_arrangeGeneration;
  // A few thousand rows sort in a millisecond or two: no thread for those,
  // so typing in the filter never shows a stale list.
  if (all->size() < 5000) {
    int hidden = 0;
    applyReset(arrangeRows(*all, o, &hidden), generation);
    m_hiddenCount = hidden;
    return;
  }
  QPointer<FolderModel> self(this);
  QThreadPool::globalInstance()->start([self, all, o, generation] {
    int hidden = 0;
    QVector<Entry> rows = arrangeRows(*all, o, &hidden);
    QMetaObject::invokeMethod(qApp, [self, all, rows = std::move(rows), generation, hidden]() mutable {
      if (!self || generation != self->m_arrangeGeneration || self->m_all != all) return;
      self->m_hiddenCount = hidden;
      self->applyReset(std::move(rows), generation);
    }, Qt::QueuedConnection);
  });
}

void FolderModel::applyReset(QVector<Entry> rows, quint64) {
  beginResetModel();
  m_rows = std::move(rows);
  rebuildIndex();
  endResetModel();
  // What is selected and no longer shown stays selected only while shown.
  QSet<QString> kept;
  for (const auto &n : std::as_const(m_selected)) if (m_rowOf.contains(n)) kept.insert(n);
  const bool changed = kept.size() != m_selected.size();
  m_selected = kept;
  Q_EMIT countChanged();
  if (changed) Q_EMIT selectionChanged();
}

// The new rows against the shown ones, both in the same order: remove what
// went (or moved, because its sort key changed), then walk the new list and
// insert what is new where it belongs.
void FolderModel::applyDiff(QVector<Entry> rows) {
  QHash<QString, int> next;
  next.reserve(rows.size());
  for (int i = 0; i < rows.size(); ++i) next.insert(keyOf(rows[i]), i);

  bool selectionLost = false;
  const QString key = sortKey();
  // Rows that must go: gone, or their place in the order changed.
  {
    for (int i = m_rows.size() - 1; i >= 0; --i) {
      auto it = next.constFind(keyOf(m_rows[i]));
      bool remove = it == next.constEnd();
      if (!remove) {
        const Entry &n = rows[*it];
        const bool keyChanged = (key == "modified" && n.modified != m_rows[i].modified)
          || (key == "size" && (n.size != m_rows[i].size || n.used != m_rows[i].used)) || (key == "type" && n.mime != m_rows[i].mime)
          || (key == "relevance" && n.seq != m_rows[i].seq) || n.isDir != m_rows[i].isDir;
        remove = keyChanged;
      }
      if (!remove) continue;
      int end = i;
      // Gather a run of rows to remove together.
      while (i > 0) {
        auto pit = next.constFind(keyOf(m_rows[i - 1]));
        if (pit != next.constEnd()) break;
        --i;
      }
      beginRemoveRows({}, i, end);
      for (int k = i; k <= end; ++k)
        if (!next.contains(keyOf(m_rows[k])) && m_selected.remove(keyOf(m_rows[k]))) selectionLost = true;
      m_rows.remove(i, end - i + 1);
      endRemoveRows();
    }
  }
  // The rest is a subsequence of `rows`, in the same order.
  for (int j = 0; j < rows.size(); ++j) {
    if (j < m_rows.size() && keyOf(m_rows[j]) == keyOf(rows[j])) {
      if (!same(m_rows[j], rows[j])) {
        m_rows[j] = rows[j];
        emitRow(j, {});
      }
      continue;
    }
    int k = j;
    while (k < rows.size() && !(j < m_rows.size() && keyOf(m_rows[j]) == keyOf(rows[k]))) ++k;
    beginInsertRows({}, j, k - 1);
    for (int n = j; n < k; ++n) m_rows.insert(n, rows[n]);
    endInsertRows();
    j = k - 1;
  }
  if (m_rows.size() > rows.size()) {
    beginRemoveRows({}, rows.size(), m_rows.size() - 1);
    m_rows.resize(rows.size());
    endRemoveRows();
  }
  rebuildIndex();
  Q_EMIT countChanged();
  if (selectionLost) Q_EMIT selectionChanged();
}

void FolderModel::rebuildIndex() {
  m_rowOf.clear();
  m_rowOf.reserve(m_rows.size());
  for (int i = 0; i < m_rows.size(); ++i) m_rowOf.insert(keyOf(m_rows[i]), i);
}

void FolderModel::emitRow(int row, const QVector<int> &roles) {
  const QModelIndex i = index(row);
  Q_EMIT dataChanged(i, i, roles);
}

void FolderModel::setShowHidden(bool v) {
  if (v == m_showHidden) return;
  m_showHidden = v;
  Q_EMIT arrangeChanged();
  arrange();
}

void FolderModel::setSortKey(const QString &v) {
  QString &key = m_search.isEmpty() ? m_sortKey : m_searchKey;
  if (v == key) return;
  key = v;
  Q_EMIT arrangeChanged();
  arrange();
}

void FolderModel::setFolderSort(const QString &key, bool desc) {
  if (key == m_sortKey && desc == m_desc) return;
  m_sortKey = key;
  m_desc = desc;
  Q_EMIT arrangeChanged();
  if (m_search.isEmpty()) arrange();
}

void FolderModel::setSortDescending(bool v) {
  bool &desc = m_search.isEmpty() ? m_desc : m_searchDesc;
  if (v == desc) return;
  desc = v;
  Q_EMIT arrangeChanged();
  arrange();
}

Options FolderModel::options() const {
  return Options{m_showHidden, sortKey(), sortDescending(), m_filter, isTrash(), m_types, m_dirsOnly, m_used};
}

void FolderModel::setTypes(const QVariantList &v) {
  if (v == m_types) return;
  m_types = v;
  Q_EMIT arrangeChanged();
  arrange();
}

void FolderModel::setDirsOnly(bool v) {
  if (v == m_dirsOnly) return;
  m_dirsOnly = v;
  Q_EMIT arrangeChanged();
  arrange();
}

QVariantMap FolderModel::used() const {
  QVariantMap out;
  for (auto it = m_used.begin(); it != m_used.end(); ++it) out.insert(it.key(), double(it.value()));
  return out;
}

void FolderModel::setUsed(const QVariantMap &v) {
  QHash<QString, qint64> next;
  next.reserve(v.size());
  for (auto it = v.begin(); it != v.end(); ++it) next.insert(it.key(), qint64(it.value().toDouble()));
  if (next == m_used) return;
  // Sizes measured again move only the rows that changed; the first ones,
  // and their end, put the whole list in another order.
  const bool again = !next.isEmpty() && !m_used.isEmpty();
  m_used = next;
  Q_EMIT usedChanged();
  if (!again || !m_all) arrange();
  else {
    ++m_arrangeGeneration;
    int hidden = 0;
    applyDiff(arrangeRows(*m_all, options(), &hidden));
  }
  // What is selected has another size now.
  if (!m_selected.isEmpty()) Q_EMIT selectionChanged();
}

void FolderModel::setFilter(const QString &v) {
  if (v == m_filter) return;
  m_filter = v;
  Q_EMIT arrangeChanged();
  arrange();
}

QVariantMap FolderModel::get(int row) const {
  QVariantMap m;
  if (row < 0 || row >= m_rows.size()) return m;
  const auto roles = roleNames();
  for (auto it = roles.begin(); it != roles.end(); ++it) m.insert(QString::fromUtf8(it.value()), data(index(row), it.key()));
  return m;
}

int FolderModel::indexOfName(const QString &name) const { return m_rowOf.value(name, -1); }

int FolderModel::findPrefix(const QString &prefix, int from) const {
  if (prefix.isEmpty() || m_rows.isEmpty()) return -1;
  const int n = m_rows.size();
  for (int k = 0; k < n; ++k) {
    const int i = (qMax(0, from) + k) % n;
    if (m_rows[i].name.startsWith(prefix, Qt::CaseInsensitive)) return i;
  }
  return -1;
}

qint64 FolderModel::selectedSize() const {
  qint64 total = 0;
  for (const auto &n : m_selected) {
    const int i = m_rowOf.value(n, -1);
    if (i >= 0) total += qMax(qint64(0), sizeOf(m_rows[i]));
  }
  return total;
}

int FolderModel::selectedFolders() const {
  int total = 0;
  for (const auto &n : m_selected) {
    const int i = m_rowOf.value(n, -1);
    if (i >= 0 && sizeOf(m_rows[i]) < 0) ++total;
  }
  return total;
}

bool FolderModel::isSelected(int row) const {
  return row >= 0 && row < m_rows.size() && m_selected.contains(keyOf(m_rows[row]));
}

void FolderModel::select(int row, bool on) {
  if (row < 0 || row >= m_rows.size()) return;
  const QString &n = keyOf(m_rows[row]);
  if (on == m_selected.contains(n)) return;
  if (on) m_selected.insert(n);
  else m_selected.remove(n);
  emitRow(row, {SelectedRole});
  Q_EMIT selectionChanged();
}

void FolderModel::toggle(int row) { select(row, !isSelected(row)); }

// The selection as a whole: the view is told of the rows that changed, after
// they have. A row told of before reads its old state and stays painted.
void FolderModel::setSelection(const QSet<QString> &next) {
  if (next == m_selected) return;
  const QSet<QString> before = m_selected;
  m_selected = next;
  QVector<int> rows;
  const auto changed = [&](const QSet<QString> &in, const QSet<QString> &other) {
    for (const auto &n : in) {
      const int i = other.contains(n) ? -1 : m_rowOf.value(n, -1);
      if (i >= 0) rows.append(i);
    }
  };
  changed(before, next);
  changed(next, before);
  // Rows next to each other in one notice: a folder may hold 50,000.
  std::sort(rows.begin(), rows.end());
  for (int i = 0, from = 0; i < rows.size(); ++i) {
    if (i + 1 < rows.size() && rows[i + 1] == rows[i] + 1) continue;
    Q_EMIT dataChanged(index(rows[from]), index(rows[i]), {SelectedRole});
    from = i + 1;
  }
  Q_EMIT selectionChanged();
}

void FolderModel::selectOnly(int row) {
  QSet<QString> next;
  if (row >= 0 && row < m_rows.size()) next.insert(keyOf(m_rows[row]));
  setSelection(next);
}

void FolderModel::selectRange(int from, int to, bool keep) {
  if (m_rows.isEmpty()) return;
  if (from > to) std::swap(from, to);
  from = qBound(0, from, int(m_rows.size()) - 1);
  to = qBound(0, to, int(m_rows.size()) - 1);
  QSet<QString> next = keep ? m_selected : QSet<QString>();
  for (int i = from; i <= to; ++i) next.insert(keyOf(m_rows[i]));
  setSelection(next);
}

void FolderModel::selectAll() {
  if (m_rows.isEmpty()) return;
  selectRange(0, int(m_rows.size()) - 1, true);
}

void FolderModel::clearSelection() { setSelection({}); }

void FolderModel::selectNames(const QStringList &names) {
  QSet<QString> next;
  for (const auto &n : names)
    if (m_rowOf.contains(n)) next.insert(n);
  setSelection(next);
}

void FolderModel::bandBegin(int mode) {
  m_bandMode = mode;
  m_bandBefore = m_selected;
  if (mode == BandReplace) clearSelection();
}

void FolderModel::bandSelect(int firstRow, int lastRow, int firstColumn, int lastColumn, int columns) {
  QSet<QString> next = m_bandMode == BandReplace ? QSet<QString>() : m_bandBefore;
  columns = qMax(1, columns);
  firstRow = qMax(0, firstRow);
  lastRow = qMin(lastRow, (int(m_rows.size()) - 1) / columns);
  firstColumn = qMax(0, firstColumn);
  lastColumn = qMin(lastColumn, columns - 1);
  for (int r = firstRow; r <= lastRow; ++r) {
    for (int c = firstColumn; c <= lastColumn; ++c) {
      const int i = r * columns + c;
      if (i >= m_rows.size()) break;
      const QString &n = keyOf(m_rows[i]);
      if (m_bandMode == BandToggle && m_bandBefore.contains(n)) next.remove(n);
      else next.insert(n);
    }
  }
  setSelection(next);
}

void FolderModel::bandCancel() {
  QSet<QString> next;
  for (const auto &n : std::as_const(m_bandBefore))
    if (m_rowOf.contains(n)) next.insert(n);
  setSelection(next);
}

QStringList FolderModel::selectedLocations() const {
  QStringList out;
  for (const auto &e : m_rows)
    if (m_selected.contains(keyOf(e))) out << (e.path.isEmpty() ? e.uri : e.path);
  return out;
}

QStringList FolderModel::selectedNames() const {
  QStringList out;
  for (const auto &e : m_rows)
    if (m_selected.contains(keyOf(e))) out << keyOf(e);
  return out;
}

QVariantList FolderModel::selectedEntries() const {
  QVariantList out;
  for (int i = 0; i < m_rows.size(); ++i)
    if (m_selected.contains(keyOf(m_rows[i]))) out << get(i);
  return out;
}
