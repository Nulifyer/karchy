#pragma once

#include <QHash>
#include <QObject>
#include <QVariant>
#include <QtQml/qqmlregistration.h>

typedef struct _GVolumeMonitor GVolumeMonitor;
typedef struct _GMountOperation GMountOperation;
typedef struct _GVolume GVolume;
typedef struct _GDBusConnection GDBusConnection;

// Drives that are plugged in are opened by the desktop, as Windows gives a
// USB stick a drive letter (D-208): the shell's Files service sets `active`,
// and each removable volume udisks says to mount automatically is mounted
// when it appears, while this person's session is the one in front (another
// person signed in on the same computer leaves it to them). An encrypted
// one asks for its password through `asked`. Volumes already there when
// `active` is set are mounted without a question: a locked one waits for
// Unlock… in Files. Everything waits on GIO's signals and callbacks.
class AutoMount : public QObject {
  Q_OBJECT
  QML_ELEMENT
  QML_SINGLETON

  Q_PROPERTY(bool active READ active WRITE setActive NOTIFY activeChanged)

public:
  explicit AutoMount(QObject *parent = nullptr);
  ~AutoMount() override;

  bool active() const { return m_active; }
  void setActive(bool active);

  // Mount the volume on `device` ("/dev/sdb1"), asking for its password
  // when it is encrypted: Files' and Settings' Unlock…. The end comes
  // through `mounted` with `plugged` false.
  Q_INVOKABLE void unlock(const QString &device);
  // The answer to `asked`: the password, and whether the keyring keeps it
  // ("Automatically unlock on this computer").
  Q_INVOKABLE void answer(int request, const QString &password, bool remember);
  Q_INVOKABLE void abort(int request);

  // From GIO's callbacks.
  void volumeAdded(GVolume *volume);
  void mountVolume(GVolume *volume, bool plugged, bool ask, bool retry);
  void finish(GVolume *volume, const QString &device, bool plugged, bool ask, bool ok, const QString &error, bool wrongPassword);
  void ask(GMountOperation *op, GVolume *volume, bool retry, bool canRemember);
  void questionGone(GMountOperation *op);

Q_SIGNALS:
  void activeChanged();
  // A volume was mounted, or wasn't: { device, drive, name, location, size,
  // ok, error ("canceled" when the person canceled), plugged (it was just
  // plugged in; false for unlock()) }.
  void mounted(const QVariantMap &result);
  // An encrypted volume's password: { request, device, name, retry (the
  // last one was wrong), canRemember }.
  void asked(const QVariantMap &question);
  // The question isn't wanted anymore: the drive was pulled out.
  void questionClosed(int request);

private:
  bool m_active = false;
  GVolumeMonitor *m_monitor = nullptr;
  GDBusConnection *m_system = nullptr;
  QHash<int, GMountOperation *> m_requests;
  int m_nextRequest = 1;
};
