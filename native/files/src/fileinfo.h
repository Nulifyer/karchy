#pragma once

#include <QHash>
#include <QObject>
#include <QVariant>
#include <QtQml/qqmlregistration.h>
#include <atomic>
#include <memory>

// What Properties shows: one file's facts (type, where it is, its times,
// who owns it and who may read, change or run it), the size of folders,
// and the permission changes Properties makes. All of it on background
// threads: a file on a share that stops answering must not hold the shell.
class FileInfo : public QObject {
  Q_OBJECT
  QML_ELEMENT
  QML_SINGLETON

public:
  explicit FileInfo(QObject *parent = nullptr);
  ~FileInfo() override;

  // Reads { name, location, path, folder, mime, isDir, isLink, target,
  // size, modified, accessed, created (ms, 0 when unknown), mode, owner,
  // group, mine (this person owns it), executable, filesystem, remote } or
  // { error }; `readDone(id, info)` brings it. Returns the id.
  Q_INVOKABLE int read(const QString &location);
  // Counts the files, folders and bytes under `locations` (a file counts
  // itself) on a worker thread; `measured` reports as it goes and once at
  // the end. Returns the count's id.
  Q_INVOKABLE int measure(const QStringList &locations);
  Q_INVOKABLE void stop(int id);
  // Sets the permission bits (the lower 12 of `mode`); `modeSet(id, error)`
  // says how it went ("" when it worked). Returns the id.
  Q_INVOKABLE int setMode(const QString &location, int mode);

Q_SIGNALS:
  // `unreadable`: the folders that couldn't be opened to count (another
  // person's), so their contents aren't in the totals.
  void measured(int id, double bytes, int files, int folders, bool done, int unreadable);
  void readDone(int id, const QVariantMap &info);
  void modeSet(int id, const QString &error);

private:
  int m_next = 1;
  QHash<int, std::shared_ptr<std::atomic<bool>>> m_running;
};
