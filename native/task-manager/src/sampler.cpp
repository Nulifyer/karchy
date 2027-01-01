#include "sampler.h"

#include "files.h"
#include "reader.h"

#include <QDBusMessage>
#include <QDBusPendingCallWatcher>
#include <QDBusPendingReply>
#include <cerrno>
#include <csignal>
#include <cstring>

static Sampler *s_instance = nullptr;

// Actions that write to the cgroup tree run here, never on the window's
// thread, and never behind a reading that waits on a stuck process.
static QThreadPool *actionPool() {
  static QThreadPool *pool = [] {
    auto *p = new QThreadPool;
    p->setMaxThreadCount(2);
    p->setExpiryTimeout(5000);
    return p;
  }();
  return pool;
}

Sampler::Sampler(QObject *parent)
    : QObject(parent), m_units(new UnitModel(this)), m_devices(new DeviceModel(this)) {
  qRegisterMetaType<SnapshotPtr>();
  qRegisterMetaType<MemoryPatch>();
  qRegisterMetaType<QVector<WindowInfo>>();
  s_instance = this;
  m_clock.start();
  m_guard = std::make_shared<kt::Guard>(this);

  m_thread.setObjectName(QStringLiteral("task-manager-sampler"));
  m_reader = new Reader;
  m_reader->moveToThread(&m_thread);
  connect(&m_thread, &QThread::finished, m_reader, &QObject::deleteLater);
  connect(m_reader, &Reader::sampled, this, &Sampler::sampled);
  connect(m_reader, &Reader::memoryPatch, m_units, &UnitModel::applyMemory);
  connect(m_reader, &Reader::recordingChanged, this, [this](bool on) {
    if (m_recording == on) return;
    m_recording = on;
    Q_EMIT recordingChanged();
  });
  connect(m_units, &UnitModel::detailChanged, m_reader, &Reader::setDetail);
  m_thread.start();
  QMetaObject::invokeMethod(m_reader, &Reader::start, Qt::QueuedConnection);
}

Sampler::~Sampler() {
  m_guard->clear();
  if (s_instance == this) s_instance = nullptr;
  m_thread.quit();
  // A reading stuck on a dying process is left behind rather than waited
  // on for long.
  if (!m_thread.wait(3000)) m_thread.terminate();
}

Sampler *Sampler::instance() { return s_instance; }

void Sampler::setActive(bool v) {
  if (m_active == v) return;
  m_active = v;
  QMetaObject::invokeMethod(m_reader, [r = m_reader, v] { r->setActive(v); }, Qt::QueuedConnection);
  Q_EMIT activeChanged();
}

void Sampler::setRecordOnPressure(bool v) {
  if (m_recordOnPressure == v) return;
  m_recordOnPressure = v;
  QMetaObject::invokeMethod(m_reader, [r = m_reader, v] { r->setRecordOnPressure(v); }, Qt::QueuedConnection);
  Q_EMIT recordOnPressureChanged();
}

void Sampler::setNetworkPerApp(bool v) {
  if (m_networkPerApp == v) return;
  m_networkPerApp = v;
  QMetaObject::invokeMethod(m_reader, [r = m_reader, v] { r->setNetworkPerApp(v); }, Qt::QueuedConnection);
  Q_EMIT networkPerAppChanged();
}

void Sampler::setDevicesOnly(bool v) {
  if (m_devicesOnly == v) return;
  m_devicesOnly = v;
  QMetaObject::invokeMethod(m_reader, [r = m_reader, v] { r->setDevicesOnly(v); }, Qt::QueuedConnection);
  Q_EMIT devicesOnlyChanged();
}

void Sampler::setWindows(const QVariantList &v) {
  m_windows = v;
  QVector<WindowInfo> list;
  list.reserve(v.size());
  for (const QVariant &item : v) {
    const QVariantMap m = item.toMap();
    WindowInfo w;
    w.pid = m.value(QStringLiteral("pid")).toInt();
    w.address = m.value(QStringLiteral("address")).toString();
    w.cls = m.value(QStringLiteral("class")).toString();
    w.title = m.value(QStringLiteral("title")).toString();
    if (w.pid > 0) list << w;
  }
  QMetaObject::invokeMethod(m_reader, [r = m_reader, list] { r->setWindows(list); }, Qt::QueuedConnection);
  Q_EMIT windowsChanged();
}

void Sampler::step(int ms) {
  QMetaObject::invokeMethod(m_reader, [r = m_reader, ms] { r->step(ms); }, Qt::QueuedConnection);
}

void Sampler::sampled(const SnapshotPtr &snapshot) {
  m_snapshot = snapshot;
  for (const auto &[name, v] : snapshot->series) m_series[name].push(v);
  const double now = this->now();
  if (m_tick > 0) m_interval = std::clamp(now - m_arrivedAt, 250.0, 2000.0);
  m_arrivedAt = now;
  if (snapshot->unitsRead) m_units->setSnapshot(snapshot);
  m_devices->setDevices(snapshot->devices);
  m_tick++;
  Q_EMIT tickChanged();
}

const Sampler::Series *Sampler::series(const QString &name) const {
  auto it = m_series.constFind(name);
  return it == m_series.constEnd() || it->count == 0 ? nullptr : &*it;
}

QVariantList Sampler::history(const QString &name) const {
  QVariantList out;
  if (const Series *s = series(name))
    for (int i = 0; i < s->count; i++) out << s->at(i);
  return out;
}

QVariantMap Sampler::available() const {
  const Available a = m_snapshot ? m_snapshot->available : Available{};
  return {{QStringLiteral("gpu"), a.gpu},
          {QStringLiteral("gpuPerApp"), a.gpuPerApp},
          {QStringLiteral("network"), a.network},
          {QStringLiteral("networkPerApp"), a.networkPerApp},
          {QStringLiteral("diskPerApp"), a.diskPerApp},
          {QStringLiteral("fans"), a.fans}};
}

QVariantMap Sampler::totals() const {
  const Totals t = m_snapshot ? m_snapshot->totals : Totals{};
  return {{QStringLiteral("cpu"), t.cpu},
          {QStringLiteral("memoryUsed"), double(t.memoryUsed)},
          {QStringLiteral("memoryTotal"), double(t.memoryTotal)},
          {QStringLiteral("memoryPercent"), t.memoryPercent},
          {QStringLiteral("diskRead"), t.diskRead},
          {QStringLiteral("diskWrite"), t.diskWrite},
          {QStringLiteral("diskActive"), t.diskActive},
          {QStringLiteral("netDown"), t.netDown},
          {QStringLiteral("netUp"), t.netUp},
          {QStringLiteral("gpu"), t.gpu}};
}

QVariantMap Sampler::pressure() const {
  const Pressure p = m_snapshot ? m_snapshot->pressure : Pressure{};
  return {{QStringLiteral("cpuSome"), p.cpuSome},
          {QStringLiteral("memorySome"), p.memorySome},
          {QStringLiteral("memoryFull"), p.memoryFull},
          {QStringLiteral("ioSome"), p.ioSome},
          {QStringLiteral("ioFull"), p.ioFull}};
}

// ---------------------------------------------------------------------------
// Actions

const UnitData *Sampler::unitFor(const QString &id) const {
  if (!m_snapshot) return nullptr;
  for (const UnitData &u : m_snapshot->units)
    if (u.key == id) return &u;
  return nullptr;
}

void Sampler::signalPid(const QString &id, int pid, int sig) {
  if (pid <= 1) {
    QMetaObject::invokeMethod(this, [this, id] { Q_EMIT actionFailed(id, QStringLiteral("No such process.")); }, Qt::QueuedConnection);
    return;
  }
  if (::kill(pid, sig) != 0) {
    const QString reason = QString::fromLocal8Bit(strerror(errno));
    QMetaObject::invokeMethod(this, [this, id, reason] { Q_EMIT actionFailed(id, reason); }, Qt::QueuedConnection);
  }
}

// Every process of a unit; one failure reported, the first.
void Sampler::signalPids(const QString &id, const QList<int> &pids, int sig) {
  QString reason;
  for (int pid : pids)
    if (pid > 1 && ::kill(pid, sig) != 0 && reason.isEmpty()) reason = QString::fromLocal8Bit(strerror(errno));
  if (!reason.isEmpty())
    QMetaObject::invokeMethod(this, [this, id, reason] { Q_EMIT actionFailed(id, reason); }, Qt::QueuedConnection);
}

void Sampler::terminatePid(int pid) { signalPid(QStringLiteral("pid:%1").arg(pid), pid, SIGTERM); }

void Sampler::killPid(int pid) { signalPid(QStringLiteral("pid:%1").arg(pid), pid, SIGKILL); }

void Sampler::terminate(const QString &unitId) {
  if (unitId.startsWith(QLatin1String("pid:"))) return terminatePid(unitId.mid(4).toInt());
  const UnitData *u = unitFor(unitId);
  if (!u || unitId == QLatin1String("kernel")) {
    QMetaObject::invokeMethod(this, [this, unitId] { Q_EMIT actionFailed(unitId, QStringLiteral("It can't be ended.")); }, Qt::QueuedConnection);
    return;
  }
  if (!u->mine) {
    signalPids(unitId, u->pids, SIGTERM);
    return;
  }
  // This person's unit: systemd sends the signal to every process in it,
  // including ones started after this reading.
  const QString unit = u->unit;
  const QList<int> pids = u->pids;
  kt::whenBus(false, m_guard, [this, unitId, unit, pids](QDBusConnection bus) {
    if (!bus.isConnected()) {
      signalPids(unitId, pids, SIGTERM);
      return;
    }
    QDBusMessage call = QDBusMessage::createMethodCall(QStringLiteral("org.freedesktop.systemd1"), QStringLiteral("/org/freedesktop/systemd1"),
                                                       QStringLiteral("org.freedesktop.systemd1.Manager"), QStringLiteral("KillUnit"));
    call << unit << QStringLiteral("all") << int(SIGTERM);
    auto *watch = new QDBusPendingCallWatcher(bus.asyncCall(call, 10000), this);
    connect(watch, &QDBusPendingCallWatcher::finished, this, [this, unitId](QDBusPendingCallWatcher *w) {
      QDBusPendingReply<> reply = *w;
      if (reply.isError()) Q_EMIT actionFailed(unitId, reply.error().message());
      w->deleteLater();
    });
  });
}

void Sampler::writeCgroup(const QString &id, const char *file, const QByteArray &text) {
  const UnitData *u = unitFor(id);
  if (!u || id == QLatin1String("kernel")) {
    QMetaObject::invokeMethod(this, [this, id] { Q_EMIT actionFailed(id, QStringLiteral("It can't be ended.")); }, Qt::QueuedConnection);
    return;
  }
  QByteArray path;
  kt::rooted(path, "/sys/fs/cgroup/" + id.toUtf8() + '/' + file);
  auto guard = m_guard;
  actionPool()->start([guard, id, path, text, this] {
    const QString error = kt::writeFile(path.constData(), text);
    if (!error.isEmpty()) guard->post([this, id, error] { Q_EMIT actionFailed(id, error); });
  });
}

void Sampler::forceStop(const QString &unitId) {
  if (unitId.startsWith(QLatin1String("pid:"))) return killPid(unitId.mid(4).toInt());
  writeCgroup(unitId, "cgroup.kill", "1");
}

void Sampler::suspend(const QString &unitId, bool frozen) { writeCgroup(unitId, "cgroup.freeze", frozen ? "1" : "0"); }
