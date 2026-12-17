#pragma once

#include <QHash>
#include <QObject>
#include <QVariant>
#include <QtQml/qqmlregistration.h>
#include <memory>

// What fills a folder: every file and folder under it, measured once on
// threads of its own, then asked for one folder at a time (the Disk usage
// view). Sizes are the room files take on the disk, so a sparse disk image
// counts what is written in it and a file with several names counts once.
// Only the folder's own drive is measured: other drives, network folders and
// snapshots under it are left out.
class DiskUsage : public QObject {
  Q_OBJECT
  QML_ELEMENT

  // The folder measured, "" when there is none.
  Q_PROPERTY(QString location READ location NOTIFY measuringChanged)
  Q_PROPERTY(bool measuring READ measuring NOTIFY measuringChanged)
  // How far a measurement is.
  Q_PROPERTY(double measuredFiles READ measuredFiles NOTIFY progressed)
  Q_PROPERTY(double measuredBytes READ measuredBytes NOTIFY progressed)
  // Counts up each time the sizes change: what is drawn from them follows it.
  Q_PROPERTY(int revision READ revision NOTIFY changed)

public:
  explicit DiskUsage(QObject *parent = nullptr);
  ~DiskUsage() override;

  QString location() const { return m_location; }
  bool measuring() const { return m_scan != nullptr; }
  double measuredFiles() const { return m_files; }
  double measuredBytes() const { return m_bytes; }
  int revision() const { return m_revision; }

  // Measures `location` (a local folder), dropping what was measured before.
  Q_INVOKABLE void measure(const QString &location);
  // Stops and forgets everything.
  Q_INVOKABLE void clear();
  // Whether `location` is in what has been measured, or is being measured.
  Q_INVOKABLE bool covers(const QString &location) const;
  // The size of each item of a measured folder, by name. An item that isn't
  // in it has no size of its own to show: a folder on another drive or one
  // that can't be opened, or a small file, whose listed size will do.
  Q_INVOKABLE QVariantMap sizes(const QString &location) const;
  // { bytes, files, folders, unreadable } under a measured folder, {} when
  // it isn't one. `unreadable`: the folders that couldn't be opened.
  Q_INVOKABLE QVariantMap totals(const QString &location) const;
  // The folder as a treemap of `width` by `height`: blocks in the order to
  // draw them, each { name, path (under `location`), top (the item of the
  // folder it is in), x, y, width, height, depth, bytes, isDir, nested (it
  // holds blocks of its own under its label), more (how many items too small
  // to draw this block stands for, 0 for one item) }. `header` is the height
  // of a folder's label, `gap` the room between blocks, `least` the smallest
  // side of a block.
  Q_INVOKABLE QVariantList blocks(const QString &location, double width, double height, double gap, double header,
                                  double least) const;
  // A measured folder's items changed (a file went to the Trash, a copy
  // came): it is read again, and only the folders new in it, and those named
  // in `again`, are measured.
  Q_INVOKABLE void refresh(const QString &folder, const QStringList &again = {});

  struct Tree;
  struct Scan;

Q_SIGNALS:
  void measuringChanged();
  void progressed();
  void changed();

private:
  int find(const QString &location) const;

  QString m_location;
  std::shared_ptr<Scan> m_scan;
  std::shared_ptr<Tree> m_tree;
  double m_files = 0;
  double m_bytes = 0;
  int m_revision = 0;
  quint64 m_generation = 0;
  // The newest refresh of each folder: an older one's answer is dropped.
  QHash<QString, int> m_refreshes;
  int m_nextRefresh = 0;
};
