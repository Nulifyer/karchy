#pragma once

#include <QObject>
#include <QStringList>
#include <QtQml/qqmlregistration.h>

class FileManagerAdaptor;

// org.freedesktop.FileManager1 on the session bus: what browsers ("Show in
// folder"), editors ("Reveal in file manager") and the desktop portal's
// OpenDirectory call to show a file in the file manager. While `active`, the
// name is held (queued behind another file manager that holds it, and given
// up when `active` turns false); each call arrives as a signal with the
// locations as local paths where they have one.
class FileManagerBus : public QObject {
  Q_OBJECT
  QML_ELEMENT

  Q_PROPERTY(bool active READ active WRITE setActive NOTIFY activeChanged)
  // The name is ours now (another file manager may hold it first).
  Q_PROPERTY(bool owner READ owner NOTIFY ownerChanged)

public:
  explicit FileManagerBus(QObject *parent = nullptr);
  ~FileManagerBus() override;

  bool active() const { return m_active; }
  void setActive(bool active);
  bool owner() const { return m_owner; }

  // From the adaptor.
  void call(const QString &method, const QStringList &uris);

Q_SIGNALS:
  void activeChanged();
  void ownerChanged();
  void showFolders(const QStringList &locations);
  void showItems(const QStringList &locations);
  void showItemProperties(const QStringList &locations);

private:
  void setOwner(bool owner);

  FileManagerAdaptor *m_adaptor = nullptr;
  bool m_active = false;
  bool m_owner = false;
};
