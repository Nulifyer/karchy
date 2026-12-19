#pragma once

#include "searchquery.h"

#include <QString>
#include <QStringList>
#include <QVector>
#include <atomic>
#include <functional>

// One row of a folder: what a listing reads about a file, once, off the GUI
// thread. `path` is the file's local path when it has one (a gvfs share
// reached through its FUSE folder has one too), else empty; `uri` always
// names it.
struct Entry {
  QString name;
  QString path;
  QString uri;
  QString mime;
  // A search result: the folder it is in, under the folder searched ("" for
  // that folder itself).
  QString rel;
  // What identifies the row when its name may not: in the Trash, two files
  // can have the same original name. Empty elsewhere.
  QString id;
  // Where a mountable entry (a share on an SMB server) leads.
  QString target;
  // The Trash: where the file was, and when it was moved there.
  QString origPath;
  qint64 deleted = 0;
  qint64 size = 0;
  // What it takes on the disk, a folder's whole contents included, where Disk
  // usage has measured it; -1 where not.
  qint64 used = -1;
  qint64 modified = 0;  // ms since the epoch
  // A search result: how well it fits (SearchQuery::score), and its place
  // in the results while they are shown in that order.
  int score = 0;
  int seq = 0;
  // Found in a folder looked in last (a cache): it ranks after the rest.
  bool late = false;
  bool isDir = false;
  bool isLink = false;
  bool broken = false;
  bool hidden = false;
  bool executable = false;
  bool mountable = false;
};

// What identifies a row in its list: the name, in search results the name
// under the folder searched, in the Trash the trashed file's path.
inline QString keyOf(const Entry &e) {
  if (!e.id.isEmpty()) return e.id;
  return e.rel.isEmpty() ? e.name : e.rel + '/' + e.name;
}

namespace Kind {
// What a file is, in the words of an icon: one per glyph the window draws.
QString of(const Entry &e);
}

namespace Listing {

struct Result {
  QVector<Entry> entries;
  QString error;
  bool notMounted = false;
  bool notFound = false;
  // Whether this person can add, rename and remove items in the folder: a
  // read-only drive or someone else's folder can't. A place that doesn't
  // say is taken as writable.
  bool writable = true;
};

// Read a folder: a local path through readdir/statx, anything else through
// GIO. `cancel` turns true when the result is no longer wanted.
Result read(const QString &location, const std::atomic<bool> &cancel);

// The Trash of this person (the home trash) and of every mounted volume
// they have one on: each file with where it came from and when.
Result readTrash(const std::atomic<bool> &cancel);

// Each trash folder this person has: { folder, the volume it belongs to }.
// A volume's folder is named only when it passes trashRootUsable().
// Looks at the volumes: call it off the GUI thread.
QList<QPair<QString, QString>> trashRoots();

// Whether a volume's trash folder may be used, by the Trash specification:
// $topdir/.Trash a real folder (not a link) with the sticky bit and
// .Trash/$uid in it, or $topdir/.Trash-$uid, a real folder this person
// owns; its files/ and info/ real folders where they exist. The home trash
// (`topdir` empty) is this person's own and always is.
bool trashRootUsable(const QString &root, const QString &topdir);

// A .trashinfo, read as the Trash specification has it: the [Trash Info]
// group's Path (bytes, escaped as in URLs) and DeletionDate. `origPath` is
// empty when the file can't be read or its Path names a place the spec
// doesn't allow for this trash folder: in a volume's trash only a path
// relative to the volume, with no "..", that stays on it.
struct TrashInfo {
  QString origPath;
  qint64 deleted = 0;  // ms since the epoch, 0 when not known
};
TrashInfo readTrashInfo(const QString &infoFile, const QString &root, const QString &topdir);

// Files the name alone didn't identify (no extension): look at their first
// bytes. Returns name -> mime for those that turned out to be something.
QVector<QPair<QString, QString>> sniff(const QVector<Entry> &entries, const std::atomic<bool> &cancel);

// Files and folders under `root` that match `query` (SearchQuery): breadth
// first, on root's own drive only (Drive), at most `limit`, each with its
// score. Found entries go to `batch` as they come (every 150 ms or so), the
// last call with `done`, and `limited` when it stopped at the limit.
// Returns why the search couldn't start, or "".
QString search(const QString &root, const SearchQuery::Query &query, bool showHidden, int limit, qint64 nowMs,
               const std::atomic<bool> &cancel, const std::function<void(QVector<Entry>, bool done, bool limited)> &batch);

bool isLocal(const QString &location);
QString trashLocation();
QString trashDir();

}
