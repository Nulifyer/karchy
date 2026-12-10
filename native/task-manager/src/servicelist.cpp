#include "servicelist.h"

#include "files.h"

#include <QDBusArgument>
#include <QDBusMetaType>
#include <QDBusPendingCallWatcher>
#include <QDBusPendingReply>
#include <QFile>
#include <QRegularExpression>

static const QString kService = QStringLiteral("org.freedesktop.systemd1");
static const QString kPath = QStringLiteral("/org/freedesktop/systemd1");
static const QString kManager = QStringLiteral("org.freedesktop.systemd1.Manager");
static const QString kUnit = QStringLiteral("org.freedesktop.systemd1.Unit");
static const QString kServiceIface = QStringLiteral("org.freedesktop.systemd1.Service");
static const QString kProperties = QStringLiteral("org.freedesktop.DBus.Properties");

ServiceList::ServiceList(QObject *parent) : KeyedRows<ServiceRow>(parent), m_check(this), m_rebuild(this) {
  m_guard = std::make_shared<kt::Guard>(this);
  // Many signals arrive together (a restart sends several); one rebuild
  // after them.
  m_rebuild.setSingleShot(true);
  m_rebuild.setInterval(0);
  connect(&m_rebuild, &QTimer::timeout, this, &ServiceList::rebuild);
  m_check.setSingleShot(true);
  m_check.setInterval(300);
  connect(&m_check, &QTimer::timeout, this, &ServiceList::checkNew);
}

ServiceList::~ServiceList() {
  m_guard->clear();
  disconnectBus();
}

QHash<int, QByteArray> ServiceList::roleNames() const {
  return {{UnitRole, "unit"},       {NameRole, "name"},         {DescriptionRole, "description"},
          {StatusRole, "status"},   {StartsRole, "starts"},     {SinceRole, "since"},
          {ExitCodeRole, "exitCode"}, {ResultRole, "result"},   {MemoryRole, "memory"},
          {MainPidRole, "mainPid"}, {CanToggleRole, "canToggle"}, {PendingRole, "pending"}};
}

QVariant ServiceList::data(const QModelIndex &index, int role) const {
  if (!index.isValid() || index.row() >= m_rows.size()) return {};
  const ServiceRow &r = m_rows[index.row()];
  switch (role) {
  case UnitRole: return r.key;
  case NameRole: return r.name;
  case DescriptionRole: return r.description;
  case StatusRole: return r.status;
  case StartsRole: return r.starts;
  case SinceRole: return r.since;
  case ExitCodeRole: return r.exitCode;
  case ResultRole: return r.result;
  case MemoryRole: return r.memory;
  case MainPidRole: return r.mainPid;
  case CanToggleRole: return r.canToggle;
  case PendingRole: return r.pending;
  }
  return {};
}

void ServiceList::setScope(const QString &v) {
  if (m_scope == v) return;
  disconnectBus();
  m_scope = v;
  m_bus.reset();
  m_units.clear();
  m_byPath.clear();
  setError({});
  rebuild();
  Q_EMIT scopeChanged();
  if (m_active) connectBus();
}

void ServiceList::setActive(bool v) {
  if (m_active == v) return;
  m_active = v;
  if (v) connectBus();
  else disconnectBus();
  Q_EMIT activeChanged();
}

void ServiceList::setFilter(const QString &v) {
  if (m_filter == v) return;
  m_filter = v;
  rebuild();
  Q_EMIT filterChanged();
}

void ServiceList::setError(const QString &e) {
  if (m_error == e) return;
  m_error = e;
  Q_EMIT errorChanged();
}

void ServiceList::setLoading(bool v) {
  if (m_loading == v) return;
  m_loading = v;
  Q_EMIT loadingChanged();
}

void ServiceList::reload() {
  disconnectBus();
  m_bus.reset();
  setError({});
  if (m_active) connectBus();
}

QDBusMessage ServiceList::managerCall(const QString &method) const {
  return QDBusMessage::createMethodCall(kService, kPath, kManager, method);
}

// ---------------------------------------------------------------------------
// Following systemd

void ServiceList::connectBus() {
  const int generation = ++m_generation;
  m_queue.clear();
  m_queued.clear();
  m_inFlight.clear();
  m_again.clear();
  m_announced.clear();
  setLoading(true);
  const auto withBus = [this, generation](QDBusConnection bus) {
    if (generation != m_generation || !m_active) return;
    m_bus = bus;
    if (!bus.isConnected()) {
      setError(bus.lastError().message().isEmpty() ? QStringLiteral("The bus can't be reached.") : bus.lastError().message());
      setLoading(false);
      return;
    }
    bus.connect(kService, kPath, kManager, QStringLiteral("JobNew"), this, SLOT(onJobNew(uint, QDBusObjectPath, QString)));
    bus.connect(kService, kPath, kManager, QStringLiteral("JobRemoved"), this,
                SLOT(onJobRemoved(uint, QDBusObjectPath, QString, QString)));
    bus.connect(kService, kPath, kManager, QStringLiteral("UnitNew"), this, SLOT(onUnitNew(QString, QDBusObjectPath)));
    bus.connect(kService, kPath, kManager, QStringLiteral("UnitRemoved"), this, SLOT(onUnitRemoved(QString, QDBusObjectPath)));
    bus.connect(kService, kPath, kManager, QStringLiteral("Reloading"), this, SLOT(onReloading(bool)));
    // Every unit's changes: any path under systemd.
    bus.connect(kService, QString(), kProperties, QStringLiteral("PropertiesChanged"), this, SLOT(onProperties(QDBusMessage)));
    m_connected = true;
    bus.asyncCall(managerCall(QStringLiteral("Subscribe")));
    load();
  };
  if (m_bus) withBus(*m_bus);
  else kt::whenBus(m_scope == QLatin1String("system"), m_guard, withBus);
}

void ServiceList::disconnectBus() {
  m_generation++;
  m_queue.clear();
  m_queued.clear();
  m_inFlight.clear();
  m_again.clear();
  m_announced.clear();
  m_check.stop();
  if (!m_bus || !m_connected) return;
  m_connected = false;
  QDBusConnection bus = *m_bus;
  bus.disconnect(kService, kPath, kManager, QStringLiteral("JobNew"), this, SLOT(onJobNew(uint, QDBusObjectPath, QString)));
  bus.disconnect(kService, kPath, kManager, QStringLiteral("JobRemoved"), this,
                 SLOT(onJobRemoved(uint, QDBusObjectPath, QString, QString)));
  bus.disconnect(kService, kPath, kManager, QStringLiteral("UnitNew"), this, SLOT(onUnitNew(QString, QDBusObjectPath)));
  bus.disconnect(kService, kPath, kManager, QStringLiteral("UnitRemoved"), this, SLOT(onUnitRemoved(QString, QDBusObjectPath)));
  bus.disconnect(kService, kPath, kManager, QStringLiteral("Reloading"), this, SLOT(onReloading(bool)));
  bus.disconnect(kService, QString(), kProperties, QStringLiteral("PropertiesChanged"), this, SLOT(onProperties(QDBusMessage)));
  bus.asyncCall(managerCall(QStringLiteral("Unsubscribe")));
  setLoading(false);
}

void ServiceList::load() {
  if (!m_bus) return;
  const int generation = m_generation;
  QDBusMessage units = managerCall(QStringLiteral("ListUnitsByPatterns"));
  units << QStringList() << QStringList{QStringLiteral("*.service")};
  QDBusMessage files = managerCall(QStringLiteral("ListUnitFilesByPatterns"));
  files << QStringList() << QStringList{QStringLiteral("*.service")};
  auto *unitsWatch = new QDBusPendingCallWatcher(m_bus->asyncCall(units, 15000), this);
  auto *filesWatch = new QDBusPendingCallWatcher(m_bus->asyncCall(files, 15000), this);
  auto pending = std::make_shared<int>(2);
  auto listed = std::make_shared<QHash<QString, Info>>();
  auto unitFiles = std::make_shared<QHash<QString, QPair<QString, QString>>>(); // unit -> (path, state)
  const auto done = [this, generation, pending, listed, unitFiles] {
    if (--*pending > 0 || generation != m_generation) return;
    QHash<QString, Info> next;
    for (auto it = listed->begin(); it != listed->end(); ++it) {
      Info info = it.value();
      const Info old = m_units.value(it.key());
      if (old.detailed) {
        // Keep what is known until the new details come.
        info = old;
        info.loaded = true;
      }
      const auto file = unitFiles->value(it.key());
      if (!file.second.isEmpty() && info.fileState.isEmpty()) info.fileState = file.second;
      next.insert(it.key(), info);
    }
    // Unit files systemd hasn't loaded, which can be switched on or off.
    QHash<QString, QString> toRead;
    for (auto it = unitFiles->cbegin(); it != unitFiles->cend(); ++it) {
      if (next.contains(it.key())) continue;
      const QString &state = it.value().second;
      if (state != QLatin1String("enabled") && state != QLatin1String("disabled")) continue;
      Info info;
      info.fileState = state;
      info.filePath = it.value().first;
      info.activeState = QStringLiteral("inactive");
      info.description = m_units.value(it.key()).description;
      info.detailed = true;
      next.insert(it.key(), info);
      if (info.description.isEmpty()) toRead.insert(it.key(), info.filePath);
    }
    m_units = next;
    m_byPath.clear();
    for (auto it = m_units.cbegin(); it != m_units.cend(); ++it)
      if (!it->path.isEmpty()) m_byPath.insert(it->path, it.key());
    m_firstLoad = true;
    for (auto it = m_units.cbegin(); it != m_units.cend(); ++it)
      if (it->loaded) fetch(it.key());
    drained();
    // Descriptions of the files not loaded, read off this thread.
    if (!toRead.isEmpty()) {
      auto guard = m_guard;
      kt::busPool()->start([guard, toRead, generation, this] {
        QHash<QString, QString> found;
        for (auto it = toRead.cbegin(); it != toRead.cend(); ++it) {
          QFile f(it.value());
          if (!f.open(QIODevice::ReadOnly)) continue;
          while (!f.atEnd()) {
            const QByteArray line = f.readLine().trimmed();
            if (line.startsWith("Description=")) {
              found.insert(it.key(), QString::fromUtf8(line.mid(12)));
              break;
            }
          }
        }
        guard->post([this, found, generation] {
          if (generation != m_generation) return;
          for (auto it = found.cbegin(); it != found.cend(); ++it)
            if (m_units.contains(it.key())) m_units[it.key()].description = it.value();
          scheduleRebuild();
        });
      });
    }
    scheduleRebuild();
  };

  connect(unitsWatch, &QDBusPendingCallWatcher::finished, this, [this, listed, done, generation](QDBusPendingCallWatcher *w) {
    w->deleteLater();
    const QDBusMessage reply = w->reply();
    if (generation != m_generation) return;
    if (reply.type() == QDBusMessage::ErrorMessage) {
      setError(reply.errorMessage());
      setLoading(false);
      return;
    }
    setError({});
    const QDBusArgument arg = reply.arguments().value(0).value<QDBusArgument>();
    arg.beginArray();
    while (!arg.atEnd()) {
      QString name, description, load, active, sub, following, jobType;
      QDBusObjectPath path, jobPath;
      uint jobId = 0;
      arg.beginStructure();
      arg >> name >> description >> load >> active >> sub >> following >> path >> jobId >> jobType >> jobPath;
      arg.endStructure();
      Info info;
      info.description = description;
      info.loadState = load;
      info.activeState = active;
      info.subState = sub;
      info.path = path.path();
      info.job = jobId != 0;
      info.loaded = true;
      listed->insert(name, info);
    }
    arg.endArray();
    done();
  });
  connect(filesWatch, &QDBusPendingCallWatcher::finished, this, [unitFiles, done](QDBusPendingCallWatcher *w) {
    w->deleteLater();
    const QDBusMessage reply = w->reply();
    if (reply.type() != QDBusMessage::ErrorMessage) {
      const QDBusArgument arg = reply.arguments().value(0).value<QDBusArgument>();
      arg.beginArray();
      while (!arg.atEnd()) {
        QString path, state;
        arg.beginStructure();
        arg >> path >> state;
        arg.endStructure();
        unitFiles->insert(path.section(u'/', -1), {path, state});
      }
      arg.endArray();
    }
    done();
  });
}

void ServiceList::fetch(const QString &unit) {
  if (!m_bus || !m_units.contains(unit)) return;
  if (m_inFlight.contains(unit)) m_again.insert(unit);
  else if (!m_queued.contains(unit)) {
    m_queued.insert(unit);
    m_queue << unit;
  }
  pump();
}

void ServiceList::pump() {
  static constexpr int kAtOnce = 6;
  const int generation = m_generation;
  while (m_inFlight.size() < kAtOnce && !m_queue.isEmpty()) {
    const QString unit = m_queue.takeFirst();
    m_queued.remove(unit);
    // Reading a unit systemd has let go of loads it again: only ones still
    // loaded are read.
    const auto found = m_units.constFind(unit);
    if (found == m_units.cend() || !found->loaded || found->path.isEmpty()) continue;
    m_inFlight.insert(unit);
    auto left = std::make_shared<int>(2);
    for (const QString &iface : {kUnit, kServiceIface}) {
      QDBusMessage get = QDBusMessage::createMethodCall(kService, found->path, kProperties, QStringLiteral("GetAll"));
      get << iface;
      auto *watch = new QDBusPendingCallWatcher(m_bus->asyncCall(get, 15000), this);
      connect(watch, &QDBusPendingCallWatcher::finished, this, [this, unit, generation, iface, left](QDBusPendingCallWatcher *w) {
        w->deleteLater();
        if (generation != m_generation) return;
        QDBusPendingReply<QVariantMap> reply = *w;
        auto it = m_units.find(unit);
        if (it != m_units.end() && !reply.isError()) {
          applyProperties(*it, reply.value());
          if (iface == kUnit) it->detailed = true;
        }
        scheduleRebuild();
        if (--*left > 0) return;
        m_inFlight.remove(unit);
        if (m_again.remove(unit)) fetch(unit);
        else pump();
        drained();
      });
    }
  }
}

void ServiceList::drained() {
  if (m_firstLoad && m_queue.isEmpty() && m_inFlight.isEmpty()) {
    m_firstLoad = false;
    setLoading(false);
  }
}

// Units systemd announced: the ones still loaded a moment later are read.
// Many are loaded only for an instant (a "systemctl status", a unit another
// one names) and let go again; reading those would load them once more.
void ServiceList::checkNew() {
  if (!m_bus || m_announced.isEmpty()) return;
  const QStringList names(m_announced.cbegin(), m_announced.cend());
  m_announced.clear();
  const int generation = m_generation;
  QDBusMessage list = managerCall(QStringLiteral("ListUnitsByPatterns"));
  list << QStringList() << names;
  auto *watch = new QDBusPendingCallWatcher(m_bus->asyncCall(list, 15000), this);
  connect(watch, &QDBusPendingCallWatcher::finished, this, [this, generation](QDBusPendingCallWatcher *w) {
    w->deleteLater();
    const QDBusMessage reply = w->reply();
    if (generation != m_generation || reply.type() == QDBusMessage::ErrorMessage) return;
    const QDBusArgument arg = reply.arguments().value(0).value<QDBusArgument>();
    arg.beginArray();
    while (!arg.atEnd()) {
      QString name, description, load, active, sub, following, jobType;
      QDBusObjectPath path, jobPath;
      uint jobId = 0;
      arg.beginStructure();
      arg >> name >> description >> load >> active >> sub >> following >> path >> jobId >> jobType >> jobPath;
      arg.endStructure();
      auto it = m_units.find(name);
      if (it == m_units.end() || !it->loaded) continue;
      it->description = description;
      it->loadState = load;
      it->activeState = active;
      it->subState = sub;
      it->job = jobId != 0;
      fetch(name);
    }
    arg.endArray();
    scheduleRebuild();
  });
}

void ServiceList::applyProperties(Info &info, const QVariantMap &props) {
  for (auto it = props.cbegin(); it != props.cend(); ++it) {
    const QString &k = it.key();
    const QVariant &v = it.value();
    if (k == QLatin1String("ActiveState")) info.activeState = v.toString();
    else if (k == QLatin1String("SubState")) info.subState = v.toString();
    else if (k == QLatin1String("LoadState")) info.loadState = v.toString();
    else if (k == QLatin1String("UnitFileState")) info.fileState = v.toString();
    else if (k == QLatin1String("Description")) info.description = v.toString();
    else if (k == QLatin1String("StateChangeTimestamp")) info.since = double(v.toULongLong()) / 1000.0;
    else if (k == QLatin1String("InactiveExitTimestamp") || k == QLatin1String("ActiveEnterTimestamp")) {
      if (v.toULongLong() > 0) info.everRan = true;
    } else if (k == QLatin1String("TriggeredBy")) info.triggered = !v.toStringList().isEmpty();
    else if (k == QLatin1String("Result")) info.result = v.toString();
    else if (k == QLatin1String("ExecMainStatus")) info.exitCode = v.toInt();
    else if (k == QLatin1String("MainPID")) info.mainPid = int(v.toUInt());
    else if (k == QLatin1String("MemoryCurrent")) {
      const quint64 m = v.toULongLong();
      info.memory = m == ~0ull ? -1 : double(m);
    } else if (k == QLatin1String("Job")) {
      uint id = 0;
      if (v.canConvert<QDBusArgument>()) {
        const QDBusArgument arg = v.value<QDBusArgument>();
        QDBusObjectPath p;
        arg.beginStructure();
        arg >> id >> p;
        arg.endStructure();
      }
      info.job = id != 0;
    }
  }
}

void ServiceList::onJobNew(uint, const QDBusObjectPath &, const QString &unit) {
  auto it = m_units.find(unit);
  if (it == m_units.end()) return;
  it->job = true;
  scheduleRebuild();
}

void ServiceList::onJobRemoved(uint, const QDBusObjectPath &, const QString &unit, const QString &) {
  auto it = m_units.find(unit);
  if (it == m_units.end()) return;
  it->job = false;
  // The job's end can come before the unit's own change.
  fetch(unit);
  scheduleRebuild();
}

void ServiceList::onUnitNew(const QString &unit, const QDBusObjectPath &path) {
  if (!unit.endsWith(QLatin1String(".service"))) return;
  Info &info = m_units[unit];
  if (info.loaded && info.path == path.path()) return;
  info.loaded = true;
  info.path = path.path();
  m_byPath.insert(info.path, unit);
  m_announced.insert(unit);
  if (!m_check.isActive()) m_check.start();
}

void ServiceList::onUnitRemoved(const QString &unit, const QDBusObjectPath &path) {
  auto it = m_units.find(unit);
  if (it == m_units.end()) return;
  m_byPath.remove(path.path());
  // An unloaded unit stays listed when its file can be switched on or off.
  if (it->fileState == QLatin1String("enabled") || it->fileState == QLatin1String("disabled")) {
    it->loaded = false;
    it->path.clear();
    it->activeState = QStringLiteral("inactive");
    it->job = false;
  } else {
    m_units.erase(it);
  }
  scheduleRebuild();
}

void ServiceList::onReloading(bool reloading) {
  // After a daemon-reload unit files and their states may all differ.
  if (!reloading) load();
}

void ServiceList::onProperties(const QDBusMessage &message) {
  const QString unit = m_byPath.value(message.path());
  if (unit.isEmpty()) return;
  const QList<QVariant> args = message.arguments();
  if (args.size() < 2) return;
  const QString iface = args[0].toString();
  if (iface != kUnit && iface != kServiceIface) return;
  auto it = m_units.find(unit);
  if (it == m_units.end()) return;
  applyProperties(*it, qdbus_cast<QVariantMap>(args[1]));
  // systemd sends some properties only as "changed, read them again".
  if (args.size() > 2 && !qdbus_cast<QStringList>(args[2]).isEmpty()) fetch(unit);
  scheduleRebuild();
}

// ---------------------------------------------------------------------------
// Rows

void ServiceList::scheduleRebuild() { m_rebuild.start(); }

void ServiceList::rebuild() {
  static const QRegularExpression space(QStringLiteral("\\s+"));
  const QStringList words = m_filter.toLower().split(space, Qt::SkipEmptyParts);
  const bool system = m_scope == QLatin1String("system");
  QVector<ServiceRow> rows;
  int failed = 0;
  for (auto it = m_units.cbegin(); it != m_units.cend(); ++it) {
    const QString &unit = it.key();
    const Info &i = *it;
    if (!i.detailed) continue;
    // Templates with no instance, units with no file, and masked or static
    // units that never ran are not services anyone runs.
    if (unit.endsWith(QLatin1String("@.service"))) continue;
    if (i.loadState == QLatin1String("not-found")) continue;
    const bool inactive = i.activeState == QLatin1String("inactive");
    if ((i.loadState == QLatin1String("masked") || i.fileState.startsWith(QLatin1String("masked"))) && inactive) continue;
    if (i.fileState == QLatin1String("static") && inactive && !i.everRan) continue;
    ServiceRow r;
    r.key = unit;
    r.name = kt::unescapeUnit(unit.chopped(8));
    r.description = i.description;
    const QString &a = i.activeState;
    r.status = a == QLatin1String("failed")         ? QStringLiteral("failed")
               : a == QLatin1String("activating")   ? QStringLiteral("starting")
               : a == QLatin1String("deactivating") ? QStringLiteral("stopping")
               : a == QLatin1String("active") || a == QLatin1String("reloading") || a == QLatin1String("refreshing")
                   ? QStringLiteral("running")
                   : QStringLiteral("stopped");
    const QString &f = i.fileState;
    if (f.startsWith(QLatin1String("enabled")) || f.startsWith(QLatin1String("linked")))
      r.starts = system ? QStringLiteral("startup") : QStringLiteral("signin");
    else if (f == QLatin1String("disabled")) r.starts = i.triggered ? QStringLiteral("needed") : QStringLiteral("off");
    else if (f.startsWith(QLatin1String("masked"))) r.starts = QStringLiteral("off");
    else r.starts = QStringLiteral("needed");
    r.canToggle = f == QLatin1String("enabled") || f == QLatin1String("disabled");
    r.since = i.since;
    r.exitCode = r.status == QLatin1String("failed") ? i.exitCode : 0;
    r.result = i.result;
    r.memory = i.loaded ? i.memory : -1;
    r.mainPid = i.loaded ? i.mainPid : 0;
    r.pending = i.job;
    if (r.status == QLatin1String("failed")) failed++;
    bool match = true;
    for (const QString &w : words)
      if (!r.name.contains(w, Qt::CaseInsensitive) && !r.description.contains(w, Qt::CaseInsensitive)) match = false;
    if (match) rows << r;
  }
  const auto rank = [](const ServiceRow &r) {
    if (r.status == QLatin1String("failed")) return 0;
    if (r.status != QLatin1String("stopped")) return 1;
    return 2;
  };
  std::sort(rows.begin(), rows.end(), [&](const ServiceRow &a, const ServiceRow &b) {
    const int ra = rank(a), rb = rank(b);
    if (ra != rb) return ra < rb;
    const int c = a.name.compare(b.name, Qt::CaseInsensitive);
    return c != 0 ? c < 0 : a.key < b.key;
  });
  const int before = int(m_rows.size());
  apply(rows);
  if (before != m_rows.size()) Q_EMIT countChanged();
  if (failed != m_failedCount) {
    m_failedCount = failed;
    Q_EMIT failedCountChanged();
  }
}

// ---------------------------------------------------------------------------
// Actions

void ServiceList::call(const QString &unit, const QString &method, const QVariantList &args, bool reloadAfter) {
  const bool system = m_scope == QLatin1String("system");
  const auto send = [this, unit, method, args, reloadAfter, system](QDBusConnection bus) {
    if (!bus.isConnected()) {
      Q_EMIT failed(unit, QStringLiteral("The bus can't be reached."));
      return;
    }
    QDBusMessage msg = managerCall(method);
    msg.setArguments(args);
    // systemd asks for the password through the polkit agent.
    msg.setInteractiveAuthorizationAllowed(true);
    auto *watch = new QDBusPendingCallWatcher(bus.asyncCall(msg, 120000), this);
    connect(watch, &QDBusPendingCallWatcher::finished, this, [this, unit, reloadAfter, system, bus](QDBusPendingCallWatcher *w) {
      w->deleteLater();
      const QDBusMessage reply = w->reply();
      if (reply.type() == QDBusMessage::ErrorMessage) {
        // A password prompt closed without an answer comes back as access
        // denied: the person changed their mind, which is no failure.
        if (system && (reply.errorName() == QLatin1String("org.freedesktop.DBus.Error.AccessDenied") ||
                       reply.errorName() == QLatin1String("org.freedesktop.DBus.Error.InteractiveAuthorizationRequired")))
          return;
        Q_EMIT failed(unit, reply.errorMessage());
        return;
      }
      if (reloadAfter) {
        QDBusMessage reload = managerCall(QStringLiteral("Reload"));
        reload.setInteractiveAuthorizationAllowed(true);
        QDBusConnection(bus).asyncCall(reload, 60000);
      }
    });
  };
  if (m_bus) send(*m_bus);
  else kt::whenBus(system, m_guard, send);
}

void ServiceList::start(const QString &unit) { call(unit, QStringLiteral("StartUnit"), {unit, QStringLiteral("replace")}); }

void ServiceList::stop(const QString &unit) { call(unit, QStringLiteral("StopUnit"), {unit, QStringLiteral("replace")}); }

void ServiceList::restart(const QString &unit) { call(unit, QStringLiteral("RestartUnit"), {unit, QStringLiteral("replace")}); }

void ServiceList::setAutomatic(const QString &unit, bool on) {
  if (on) call(unit, QStringLiteral("EnableUnitFiles"), {QStringList{unit}, false, false}, true);
  else call(unit, QStringLiteral("DisableUnitFiles"), {QStringList{unit}, false}, true);
}
