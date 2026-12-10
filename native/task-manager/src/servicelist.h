#pragma once

#include "bus.h"
#include "keyedrows.h"

#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusObjectPath>
#include <QSet>
#include <QTimer>
#include <QtQml/qqmlregistration.h>
#include <optional>

struct ServiceRow {
  QString key; // the unit, "sshd.service"
  QString name, description, status, starts, result;
  double since = 0, memory = -1;
  int exitCode = 0, mainPid = 0;
  bool canToggle = false, pending = false;
  bool operator==(const ServiceRow &) const = default;
};

// Services: systemd's .service units for the computer ("system") or this
// person ("user"), read over D-Bus and kept current by systemd's own
// signals (no polling), only while active. Start, stop, restart and
// "Start automatically" go to systemd with the password prompt allowed;
// a prompt closed without a password is no failure.
class ServiceList : public KeyedRows<ServiceRow> {
  Q_OBJECT
  QML_ELEMENT

  Q_PROPERTY(QString scope READ scope WRITE setScope NOTIFY scopeChanged)
  Q_PROPERTY(bool active READ active WRITE setActive NOTIFY activeChanged)
  Q_PROPERTY(QString filter READ filter WRITE setFilter NOTIFY filterChanged)
  Q_PROPERTY(QString error READ error NOTIFY errorChanged)
  Q_PROPERTY(bool loading READ loading NOTIFY loadingChanged)
  Q_PROPERTY(int failedCount READ failedCount NOTIFY failedCountChanged)
  Q_PROPERTY(int count READ rowCount NOTIFY countChanged)

public:
  enum Role {
    UnitRole = Qt::UserRole + 1, NameRole, DescriptionRole, StatusRole, StartsRole, SinceRole, ExitCodeRole,
    ResultRole, MemoryRole, MainPidRole, CanToggleRole, PendingRole
  };

  explicit ServiceList(QObject *parent = nullptr);
  ~ServiceList() override;

  QVariant data(const QModelIndex &index, int role) const override;
  QHash<int, QByteArray> roleNames() const override;

  QString scope() const { return m_scope; }
  void setScope(const QString &v);
  bool active() const { return m_active; }
  void setActive(bool v);
  QString filter() const { return m_filter; }
  void setFilter(const QString &v);
  QString error() const { return m_error; }
  bool loading() const { return m_loading; }
  int failedCount() const { return m_failedCount; }

  Q_INVOKABLE void start(const QString &unit);
  Q_INVOKABLE void stop(const QString &unit);
  Q_INVOKABLE void restart(const QString &unit);
  Q_INVOKABLE void setAutomatic(const QString &unit, bool on);
  // Reads everything again (Try again).
  Q_INVOKABLE void reload();

Q_SIGNALS:
  void scopeChanged();
  void activeChanged();
  void filterChanged();
  void errorChanged();
  void loadingChanged();
  void failedCountChanged();
  void countChanged();
  void failed(const QString &unit, const QString &message);

private Q_SLOTS:
  void onJobNew(uint id, const QDBusObjectPath &job, const QString &unit);
  void onJobRemoved(uint id, const QDBusObjectPath &job, const QString &unit, const QString &result);
  void onUnitNew(const QString &unit, const QDBusObjectPath &path);
  void onUnitRemoved(const QString &unit, const QDBusObjectPath &path);
  void onReloading(bool reloading);
  void onProperties(const QDBusMessage &message);

private:
  struct Info {
    QString description, activeState, subState, loadState, fileState, result, path, filePath;
    double since = 0, memory = -1;
    int exitCode = 0, mainPid = 0;
    bool loaded = false, detailed = false, triggered = false, everRan = false, job = false;
  };

  void connectBus();
  void disconnectBus();
  void load();
  void fetch(const QString &unit);
  void pump();
  void checkNew();
  void drained();
  void applyProperties(Info &info, const QVariantMap &props);
  void scheduleRebuild();
  void rebuild();
  void setError(const QString &e);
  void setLoading(bool v);
  void call(const QString &unit, const QString &method, const QVariantList &args, bool reloadAfter = false);
  QDBusMessage managerCall(const QString &method) const;

  QString m_scope = QStringLiteral("system");
  bool m_active = false;
  QString m_filter;
  QString m_error;
  bool m_loading = false;
  int m_failedCount = 0;
  int m_generation = 0;
  bool m_firstLoad = false;
  // Details are read a few units at a time, each unit once however many
  // signals ask for it, so a burst of changes can't pile replies up on
  // the bus.
  QStringList m_queue;
  QSet<QString> m_queued, m_inFlight, m_again;
  // Units systemd announced, looked up together a moment later.
  QSet<QString> m_announced;
  QTimer m_check;
  std::optional<QDBusConnection> m_bus;
  bool m_connected = false;
  QHash<QString, Info> m_units;
  QHash<QString, QString> m_byPath;
  QTimer m_rebuild;
  std::shared_ptr<kt::Guard> m_guard;
};
