#include "filemanagerbus.h"

#include <QDBusConnection>
#include <QDBusConnectionInterface>
#include <QUrl>

namespace {
const QString Service = QStringLiteral("org.freedesktop.FileManager1");
const QString Path = QStringLiteral("/org/freedesktop/FileManager1");
}

// The object the bus sees: the three methods of the interface, as the
// freedesktop.org file manager spec has them.
class FileManagerAdaptor : public QObject {
  Q_OBJECT
  Q_CLASSINFO("D-Bus Interface", "org.freedesktop.FileManager1")

public:
  explicit FileManagerAdaptor(FileManagerBus *bus) : QObject(bus), m_bus(bus) {}

public Q_SLOTS:
  Q_SCRIPTABLE void ShowFolders(const QStringList &uris, const QString &) { m_bus->call("folders", uris); }
  Q_SCRIPTABLE void ShowItems(const QStringList &uris, const QString &) { m_bus->call("items", uris); }
  Q_SCRIPTABLE void ShowItemProperties(const QStringList &uris, const QString &) { m_bus->call("properties", uris); }

private:
  FileManagerBus *m_bus;
};

FileManagerBus::FileManagerBus(QObject *parent) : QObject(parent), m_adaptor(new FileManagerAdaptor(this)) {
  QDBusConnectionInterface *bus = QDBusConnection::sessionBus().interface();
  if (!bus) return;
  // The name came to us from the queue, or went to another file manager.
  connect(bus, &QDBusConnectionInterface::serviceOwnerChanged, this,
    [this](const QString &name, const QString &, const QString &now) {
      if (name != Service) return;
      setOwner(m_active && now == QDBusConnection::sessionBus().baseService());
    });
}

FileManagerBus::~FileManagerBus() { setActive(false); }

void FileManagerBus::setActive(bool active) {
  if (active == m_active) return;
  m_active = active;
  QDBusConnection bus = QDBusConnection::sessionBus();
  if (active) {
    bus.registerObject(Path, m_adaptor, QDBusConnection::ExportScriptableSlots);
    // Behind a file manager that holds it now, and ahead of one that asks
    // later: the person chose this one as the default.
    auto reply = bus.interface()->registerService(Service, QDBusConnectionInterface::QueueService,
      QDBusConnectionInterface::DontAllowReplacement);
    setOwner(reply.isValid() && reply.value() == QDBusConnectionInterface::ServiceRegistered);
  } else {
    bus.unregisterObject(Path);
    bus.interface()->unregisterService(Service);
    setOwner(false);
  }
  Q_EMIT activeChanged();
}

void FileManagerBus::setOwner(bool owner) {
  if (owner == m_owner) return;
  m_owner = owner;
  Q_EMIT ownerChanged();
}

void FileManagerBus::call(const QString &method, const QStringList &uris) {
  QStringList locations;
  for (const auto &u : uris) {
    // A plain path is taken too: some callers send one.
    const QUrl url(u);
    locations << (url.isLocalFile() ? url.toLocalFile() : u);
  }
  if (locations.isEmpty()) return;
  if (method == "folders") Q_EMIT showFolders(locations);
  else if (method == "items") Q_EMIT showItems(locations);
  else Q_EMIT showItemProperties(locations);
}

#include "filemanagerbus.moc"
