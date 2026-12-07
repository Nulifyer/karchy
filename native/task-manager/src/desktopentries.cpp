#include "desktopentries.h"

#include <QDir>
#include <QDirIterator>
#include <QFile>
#include <QStandardPaths>

DesktopEntries::DesktopEntries(QObject *parent) : QObject(parent), m_watcher(this), m_settle(this) {
  // An install writes several files; read them once it settles.
  m_settle.setSingleShot(true);
  m_settle.setInterval(500);
  connect(&m_settle, &QTimer::timeout, this, &DesktopEntries::load);
  connect(&m_watcher, &QFileSystemWatcher::directoryChanged, this, &DesktopEntries::scheduleLoad);
}

void DesktopEntries::scheduleLoad() { m_settle.start(); }

static QStringList applicationDirs() {
  QStringList dirs;
  QString home = qEnvironmentVariable("XDG_DATA_HOME");
  if (home.isEmpty()) home = QDir::homePath() + QStringLiteral("/.local/share");
  dirs << home + QStringLiteral("/applications");
  QString data = qEnvironmentVariable("XDG_DATA_DIRS");
  if (data.isEmpty()) data = QStringLiteral("/usr/local/share:/usr/share");
  for (const QString &d : data.split(u':', Qt::SkipEmptyParts)) dirs << d + QStringLiteral("/applications");
  dirs.removeDuplicates();
  return dirs;
}

void DesktopEntries::load() {
  m_byId.clear();
  m_byClass.clear();
  m_byTail.clear();
  const QStringList dirs = applicationDirs();
  QStringList watched;
  for (const QString &dir : dirs) {
    if (!QFileInfo(dir).isDir()) continue;
    watched << dir;
    QDirIterator it(dir, {QStringLiteral("*.desktop")}, QDir::Files, QDirIterator::Subdirectories);
    while (it.hasNext()) {
      const QString path = it.next();
      // The desktop id: the path under applications/ with "/" as "-".
      QString id = path.mid(dir.size() + 1);
      id.chop(8);
      id.replace(u'/', u'-');
      const QString idKey = id.toLower();
      // An earlier folder ($XDG_DATA_HOME first) wins.
      if (m_byId.contains(idKey)) continue;
      QFile f(path);
      if (!f.open(QIODevice::ReadOnly)) continue;
      Entry e;
      e.id = id;
      QString wmClass;
      bool inEntry = false, hidden = false;
      while (!f.atEnd()) {
        const QByteArray line = f.readLine().trimmed();
        if (line.startsWith('[')) {
          if (inEntry) break;
          inEntry = line == "[Desktop Entry]";
          continue;
        }
        if (!inEntry) continue;
        if (line.startsWith("Name=")) e.name = QString::fromUtf8(line.mid(5));
        else if (line.startsWith("Icon=")) e.icon = QString::fromUtf8(line.mid(5));
        else if (line.startsWith("StartupWMClass=")) wmClass = QString::fromUtf8(line.mid(15));
        else if (line == "Hidden=true") hidden = true;
      }
      if (hidden || e.name.isEmpty()) {
        m_byId.insert(idKey, Entry{});
        continue;
      }
      m_byId.insert(idKey, e);
      if (!wmClass.isEmpty() && !m_byClass.contains(wmClass.toLower())) m_byClass.insert(wmClass.toLower(), e);
      const qsizetype dot = idKey.lastIndexOf(u'.');
      if (dot > 0 && !m_byTail.contains(idKey.mid(dot + 1))) m_byTail.insert(idKey.mid(dot + 1), e);
    }
  }
  const QStringList old = m_watcher.directories();
  if (old != watched) {
    if (!old.isEmpty()) m_watcher.removePaths(old);
    if (!watched.isEmpty()) m_watcher.addPaths(watched);
  }
  m_generation++;
}

const DesktopEntries::Entry *DesktopEntries::match(const QString &idOrClass) const {
  if (idOrClass.isEmpty()) return nullptr;
  const QString k = idOrClass.toLower();
  auto found = [](const QHash<QString, Entry> &h, const QString &key) -> const Entry * {
    auto it = h.constFind(key);
    return it != h.constEnd() && !it->name.isEmpty() ? &*it : nullptr;
  };
  if (auto *e = found(m_byClass, k)) return e;
  if (auto *e = found(m_byId, k)) return e;
  if (auto *e = found(m_byTail, k)) return e;
  return nullptr;
}
