#pragma once

#include <QHash>
#include <QObject>
#include <QVariant>
#include <QtQml/qqmlregistration.h>
#include <atomic>
#include <memory>

// What Properties shows: one file's facts (type, where it is, its times,
// who owns it and who may read, change or run it), the size of folders,
// counted off the GUI thread, and the permission changes Properties makes.
class FileInfo : public QObject {
  Q_OBJECT
  QML_ELEMENT
  QML_SINGLETON

public:
  explicit FileInfo(QObject *parent = nullptr);
  ~FileInfo() override;

  // { name, location, path, folder, mime, isDir, isLink, target, size,
  //   modified, accessed, created (ms, 0 when unknown), mode, owner, group,
  //   mine (this person owns it), executable, filesystem } or { error }.
  Q_INVOKABLE QVariantMap read(const QString &location) const;
  // Counts the files, folders and bytes under `locations` (a file counts
  // itself) on a worker thread; `measured` reports as it goes and once at
  // the end. Returns the count's id.
  Q_INVOKABLE int measure(const QStringList &locations);
  Q_INVOKABLE void stop(int id);
  // Sets the permission bits (the lower 12 of `mode`). "" or what went wrong.
  Q_INVOKABLE QString setMode(const QString &location, int mode);

Q_SIGNALS:
  void measured(int id, double bytes, int files, int folders, bool done);

private:
  int m_next = 1;
  QHash<int, std::shared_ptr<std::atomic<bool>>> m_running;
};
