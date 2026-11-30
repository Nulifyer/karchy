#pragma once

#include <QHash>
#include <QSet>
#include <QObject>
#include <QVariant>
#include <QtQml/qqmlregistration.h>

typedef struct _GVolumeMonitor GVolumeMonitor;
typedef struct _GMountOperation GMountOperation;

// What GIO has connected besides the disks: network shares opened by
// address (smb://, sftp://), phones and cameras (MTP), and the questions
// connecting asks (a share's username and password). The disks themselves,
// USB drives and kept shares come from karchy-settings-storage, the same
// source as Settings › Storage.
class Mounts : public QObject {
  Q_OBJECT
  QML_ELEMENT
  QML_SINGLETON

  // Each { name, location, uri, icon, kind: "network" | "phone" | "other",
  // mounted, canUnmount, canEject, server }
  Q_PROPERTY(QVariantList places READ places NOTIFY placesChanged)

public:
  explicit Mounts(QObject *parent = nullptr);
  ~Mounts() override;

  QVariantList places() const { return m_places; }

  // Connect what holds `location` (smb://server/share/...); answers come
  // back through `asked` and `answer`, the end through `connected`.
  Q_INVOKABLE void connectTo(const QString &location);
  // Mount a phone or another volume GIO lists but hasn't mounted.
  Q_INVOKABLE void mountVolume(const QString &uuidOrName);
  Q_INVOKABLE void disconnect(const QString &location, bool eject);
  // The answer to a question: `fields` has user, domain, password,
  // anonymous, remember ("never" | "session" | "always") or choice.
  Q_INVOKABLE void answer(int request, const QVariantMap &fields);
  Q_INVOKABLE void abort(int request);

  // From GIO's callbacks.
  void refresh();
  void finishConnect(const QString &location, bool ok, const QString &error, bool denied = false);
  void ask(GMountOperation *op, const QVariantMap &question);

Q_SIGNALS:
  void placesChanged();
  // A question while connecting: { request, kind: "password" | "choice",
  // message, user, domain, needUser, needDomain, needPassword,
  // anonymousAllowed, canRemember, choices }
  void asked(const QVariantMap &question);
  // `denied`: the server refused the user name or password given.
  void connected(const QString &location, bool ok, const QString &error, bool denied);
  void disconnected(const QString &location, bool ok, const QString &error);
  // mountVolume(name) ended: where the volume is now, when it worked.
  void volumeMounted(const QString &name, const QString &location, bool ok, const QString &error);

private:
  GVolumeMonitor *m_monitor = nullptr;
  QVariantList m_places;
  QHash<int, GMountOperation *> m_requests;
  // A connected share's room: uri -> { free, size }, asked of GIO without
  // waiting, so a slow server never holds the list up.
  QHash<QString, QVariantMap> m_space;
  QSet<QString> m_asking;
public:
  void setSpace(const QString &uri, const QVariantMap &space);
  int m_nextRequest = 1;
};
