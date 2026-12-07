#pragma once

#include <QFileSystemWatcher>
#include <QHash>
#include <QObject>
#include <QString>
#include <QTimer>

// The installed apps' desktop entries, for naming a unit after its app:
// Name= and Icon= by StartupWMClass and by desktop id. Lives on the
// sampler's thread; read again when an applications folder changes (a
// watcher, never a timer that polls).
class DesktopEntries : public QObject {
  Q_OBJECT

public:
  struct Entry {
    QString id, name, icon;
  };

  explicit DesktopEntries(QObject *parent = nullptr);
  void load();
  // The entry for a window class or app id, or nullptr: StartupWMClass
  // first, then the desktop id, then the last part of a reverse-DNS id
  // ("org.gnome.Nautilus" for "nautilus"), all ignoring case.
  const Entry *match(const QString &idOrClass) const;
  // Changes each time the entries are read again.
  int generation() const { return m_generation; }

private:
  void scheduleLoad();

  QHash<QString, Entry> m_byId, m_byClass, m_byTail;
  QFileSystemWatcher m_watcher;
  QTimer m_settle;
  int m_generation = 0;
};
