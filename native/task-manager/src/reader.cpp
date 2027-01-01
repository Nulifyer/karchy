#include "reader.h"

#include "files.h"
#include "nvml.h"

#include <QDBusMessage>
#include <QDBusPendingCallWatcher>
#include <QDBusPendingReply>
#include <QDBusVariant>
#include <QFile>
#include <QHostAddress>
#include <algorithm>
#include <arpa/inet.h>
#include <cstring>
#include <dirent.h>
#include <fcntl.h>
#include <ifaddrs.h>
#include <net/if.h>
#include <sys/stat.h>
#include <sys/vfs.h>
#include <unistd.h>

// PF_KTHREAD in /proc/<pid>/stat's flags.
static constexpr quint64 kKernelThread = 0x00200000;
// Memory some 150 ms and disk full 300 ms in a 2 s window: the PSI triggers
// that wake the sampler while the window is closed. Unprivileged triggers
// need a window that is a multiple of 2 s.
static constexpr char kMemoryTrigger[] = "some 150000 2000000";
static constexpr char kIoTrigger[] = "full 300000 2000000";
static constexpr qint64 kMemoryStallUs = 150000, kIoStallUs = 300000;
// Recording stops after this many calm readings in a row.
static constexpr int kCalmReadings = 10;
// A reading that takes longer than this leaves out the optional per-process
// reads (disk counters, GPU handles) for the next 30 readings, so thousands
// of processes still read within the second.
static constexpr qint64 kLeanAfterMs = 400;

static QVariantMap fact(const QString &key, const QVariant &value, const QString &unit = {}) {
  return {{QStringLiteral("key"), key}, {QStringLiteral("value"), value}, {QStringLiteral("unit"), unit}};
}

// Adds a number fact only when it was read.
static void addFact(QVariantList &facts, const QString &key, double value, const QString &unit) {
  if (value >= 0) facts << fact(key, value, unit);
}

static void addFact(QVariantList &facts, const QString &key, const QString &value) {
  if (!value.isEmpty()) facts << fact(key, value);
}

// The entries of a folder (names only), or empty when it can't be read.
static QVector<QByteArray> listDir(const char *path, bool dirsOnly) {
  QVector<QByteArray> out;
  DIR *d = opendir(path);
  if (!d) return out;
  while (dirent *e = readdir(d)) {
    if (e->d_name[0] == '.') continue;
    if (dirsOnly && e->d_type != DT_DIR) {
      if (e->d_type != DT_UNKNOWN) continue;
      struct stat st;
      QByteArray full = QByteArray(path) + '/' + e->d_name;
      if (stat(full.constData(), &st) != 0 || !S_ISDIR(st.st_mode)) continue;
    }
    out << QByteArray(e->d_name);
  }
  closedir(d);
  return out;
}

// The app ids a unit name can stand for, most likely first:
// app-<launcher>-<appid>-<random>.scope (uwsm), app-<appid>-<pid>.scope
// (GLib, Qt), app-<appid>@autostart.service (systemd's XDG autostart).
// A "-" inside an app id is written \x2d, so splitting on "-" first and
// unescaping each part keeps the parts right.
static QStringList appIdCandidates(const QString &unit) {
  QString base = unit;
  if (base.endsWith(QLatin1String(".scope"))) base.chop(6);
  else if (base.endsWith(QLatin1String(".service"))) base.chop(8);
  else return {};
  if (!base.startsWith(QLatin1String("app-"))) return {};
  base = base.mid(4);
  const bool at = base.contains(u'@');
  QStringList parts = base.section(u'@', 0, 0).split(u'-', Qt::SkipEmptyParts);
  for (QString &p : parts) p = kt::unescapeUnit(p);
  QStringList out;
  const auto join = [&](qsizetype from, qsizetype to) { return parts.mid(from, to - from).join(u'-'); };
  const qsizetype n = parts.size();
  if (at) {
    if (n >= 2) out << join(1, n);
    out << join(0, n);
  } else {
    if (n >= 3) out << join(1, n - 1);
    if (n >= 2) out << join(0, n - 1);
    out << join(0, n);
  }
  out.removeAll(QString());
  out.removeDuplicates();
  return out;
}

// sd-bus's object path for a unit name.
static QString unitPath(const QString &unit) {
  QString out = QStringLiteral("/org/freedesktop/systemd1/unit/");
  const QByteArray u = unit.toUtf8();
  for (qsizetype i = 0; i < u.size(); i++) {
    const char c = u[i];
    if ((c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9' && i > 0)) out += QChar(c);
    else out += QStringLiteral("_%1").arg(uchar(c), 2, 16, QChar(u'0'));
  }
  return out;
}

static bool isProcfs(const char *path) {
  struct statfs st;
  return statfs(path, &st) == 0 && st.f_type == 0x9fa0;
}

Reader::Reader(QObject *parent) : QObject(parent), m_timer(this), m_psiConfirm(this) {
  m_psiConfirm.setSingleShot(true);
  m_psiConfirm.setInterval(2000);
  connect(&m_psiConfirm, &QTimer::timeout, this, &Reader::pressureConfirm);
  m_timer.setSingleShot(true);
  connect(&m_timer, &QTimer::timeout, this, [this] {
    read(-1);
    scheduleNext();
  });
  m_clock.start();
  m_uid = getuid();
  m_self = getpid();
  m_hz = sysconf(_SC_CLK_TCK);
  if (m_hz <= 0) m_hz = 100;
  m_buf.resize(64 * 1024);
  m_path.reserve(512);
  m_path2.reserve(512);
  m_procs.reserve(2048);
  m_guard = std::make_shared<kt::Guard>(this);
}

Reader::~Reader() {
  m_guard->clear();
  disarmPressure();
  if (m_nethogs) {
    m_nethogs->disconnect(this);
    m_nethogs->kill();
    m_nethogs->waitForFinished(500);
  }
}

void Reader::start() {
  m_entries = new DesktopEntries(this);
  m_entries->load();
  armPressure();
  // The buses for units' descriptions, connected before the first reading
  // needs them.
  kt::whenBus(false, m_guard, [this](QDBusConnection bus) { m_userBus = bus; });
  kt::whenBus(true, m_guard, [this](QDBusConnection bus) { m_systemBus = bus; });
}

void Reader::setActive(bool active) {
  if (m_active == active) return;
  m_active = active;
  if (active && m_recording) {
    // The window takes over from recording: the same readings go on.
    m_recording = false;
    Q_EMIT recordingChanged(false);
  }
  updateRunning();
}

void Reader::setRecordOnPressure(bool on) {
  if (m_recordOnPressure == on) return;
  m_recordOnPressure = on;
  if (on) armPressure();
  else {
    disarmPressure();
    if (m_recording) {
      m_recording = false;
      Q_EMIT recordingChanged(false);
      updateRunning();
    }
  }
}

void Reader::setNetworkPerApp(bool on) {
  m_networkPerApp = on;
  if (on && m_active) startNethogs();
  else stopNethogs();
}

void Reader::setDevicesOnly(bool on) {
  if (m_devicesOnly == on) return;
  m_devicesOnly = on;
  if (on || !m_timer.isActive()) return;
  // The units are wanted again: soon, but not so soon after the last reading
  // that the devices' rates come from a few milliseconds. Their own figures
  // need a second reading, 250 ms later.
  const double since = double(m_clock.nsecsElapsed()) / 1e6 - m_lastReal;
  m_soon = true;
  m_timer.start(std::max(0, 250 - int(since)));
}

void Reader::setWindows(const QVector<WindowInfo> &windows) { m_windows = windows; }

void Reader::setDetail(const QStringList &unitKeys) {
  QSet<QString> next(unitKeys.begin(), unitKeys.end());
  MemoryPatch patch;
  for (const QString &key : next) {
    if (m_detail.contains(key)) continue;
    const QVector<int> *pids = nullptr;
    if (key == QLatin1String("kernel")) pids = &m_rootPids;
    else
      for (const Leaf &l : std::as_const(m_leaves))
        if (QLatin1String(l.path) == key) pids = &l.pids;
    if (!pids) continue;
    for (int pid : *pids) {
      kt::rooted(m_path, QByteArray("/proc/") + QByteArray::number(pid) + "/status");
      qsizetype len = kt::readFile(m_path.constData(), m_buf);
      if (len <= 0) continue;
      int64_t anon = kt::field(m_buf.constData(), len, "RssAnon"), shmem = kt::field(m_buf.constData(), len, "RssShmem");
      if (anon >= 0) patch.insert(pid, (anon + std::max<int64_t>(shmem, 0)) * 1024);
    }
  }
  m_detail = next;
  if (!patch.isEmpty()) Q_EMIT memoryPatch(patch);
}

void Reader::step(int ms) { read(std::max(1, ms)); }

void Reader::updateRunning() {
  const bool run = m_active || m_recording;
  if (m_active && m_networkPerApp) startNethogs();
  else stopNethogs();
  if (run && !m_timer.isActive()) {
    m_readingsSinceStart = 0;
    m_haveBase = false;
    read(-1);
    scheduleNext();
  } else if (!run) {
    m_timer.stop();
  }
}

void Reader::scheduleNext() {
  if (!(m_active || m_recording)) return;
  // The first two readings 250 ms apart, so figures that need two readings
  // show at once; then one a second.
  m_timer.start(m_readingsSinceStart == 1 || m_soon ? 250 : 1000);
  m_soon = false;
}

// ---------------------------------------------------------------------------
// The cgroup tree

bool Reader::populated(const QByteArray &rel) {
  kt::rooted(m_path2, "/sys/fs/cgroup/");
  m_path2 += rel;
  m_path2 += "/cgroup.events";
  qsizetype len = kt::readFile(m_path2.constData(), m_buf);
  if (len <= 0) return true;
  return kt::field(m_buf.constData(), len, "populated") != 0;
}

void Reader::collect(const QByteArray &rel, QVector<int> &pids, int depth) {
  kt::rooted(m_path, "/sys/fs/cgroup/");
  m_path += rel;
  const QByteArray dir = m_path;
  m_path += "/cgroup.procs";
  qsizetype len = kt::readFile(m_path.constData(), m_buf);
  for (const char *p = m_buf.constData(), *end = p + std::max<qsizetype>(len, 0); p < end;) {
    char *stop = nullptr;
    long pid = strtol(p, &stop, 10);
    if (stop == p) break;
    if (pid > 0) pids << int(pid);
    p = stop;
    while (p < end && (*p == '\n' || *p == ' ')) p++;
  }
  if (depth > 16) return;
  for (const QByteArray &child : listDir(dir.constData(), true)) collect(rel + '/' + child, pids, depth + 1);
}

void Reader::walk(const QByteArray &rel, int level, bool inUser) {
  kt::rooted(m_path, "/sys/fs/cgroup");
  if (!rel.isEmpty()) {
    m_path += '/';
    m_path += rel;
  }
  const QVector<QByteArray> dirs = listDir(m_path.constData(), true);
  const QByteArray mySlice = "user-" + QByteArray::number(m_uid) + ".slice";
  const QByteArray myManager = "user@" + QByteArray::number(m_uid) + ".service";
  for (const QByteArray &name : dirs) {
    const QByteArray child = rel.isEmpty() ? name : rel + '/' + name;
    if (!populated(child)) continue;
    const bool slice = name.endsWith(".slice");
    if (!inUser && rel == "user.slice" && name.startsWith("user-") && slice) {
      if (name == mySlice) {
        walk(child, level + 1, false);
      } else {
        // Another person's session: one row, named after them.
        Leaf leaf{child, QString::fromUtf8(name), false, name.mid(5, name.size() - 11).toInt(), {}};
        collect(child, leaf.pids, 0);
        if (!leaf.pids.isEmpty()) m_leaves << leaf;
      }
      continue;
    }
    if (!inUser && name == myManager && rel == "user.slice/" + mySlice) {
      walk(child, level + 1, true);
      continue;
    }
    if (slice && level < 16) {
      walk(child, level + 1, inUser);
      continue;
    }
    // Podman's conmon watches a container from beside it; it is no row.
    if (inUser && name.startsWith("libpod-conmon-")) continue;
    Leaf leaf{child, QString::fromUtf8(name), inUser, -1, {}};
    collect(child, leaf.pids, 0);
    if (!leaf.pids.isEmpty()) m_leaves << leaf;
  }
}

// ---------------------------------------------------------------------------
// Processes

void Reader::readProc(int pid, Proc &p, bool wantIo, bool wantMemory, bool wantGpu) {
  Q_UNUSED(wantGpu);
  const QByteArray dir = "/proc/" + QByteArray::number(pid);
  if (wantIo) {
    kt::rooted(m_path, dir + "/io");
    qsizetype len = kt::readFile(m_path.constData(), m_buf);
    int64_t r = len > 0 ? kt::field(m_buf.constData(), len, "read_bytes") : -1;
    int64_t w = len > 0 ? kt::field(m_buf.constData(), len, "write_bytes") : -1;
    if (r >= 0 && w >= 0) {
      if (p.readBytes >= 0) {
        p.diskRead = std::max<int64_t>(0, r - p.readBytes);
        p.diskWrite = std::max<int64_t>(0, w - p.writeBytes);
      }
      p.readBytes = r;
      p.writeBytes = w;
    } else {
      p.readBytes = p.writeBytes = -1;
    }
  } else {
    p.readBytes = p.writeBytes = -1;
  }
  if (wantMemory) {
    kt::rooted(m_path, dir + "/status");
    qsizetype len = kt::readFile(m_path.constData(), m_buf);
    int64_t anon = len > 0 ? kt::field(m_buf.constData(), len, "RssAnon") : -1;
    int64_t shmem = len > 0 ? kt::field(m_buf.constData(), len, "RssShmem") : -1;
    if (anon >= 0) p.memory = (anon + std::max<int64_t>(shmem, 0)) * 1024;
  }
}

void Reader::scanDrmFds(int pid, Proc &p) {
  p.drmFds.clear();
  kt::rooted(m_path, "/proc/" + QByteArray::number(pid) + "/fd");
  const QByteArray dir = m_path;
  DIR *d = opendir(dir.constData());
  if (!d) return;
  char target[64];
  while (dirent *e = readdir(d)) {
    if (e->d_name[0] == '.') continue;
    QByteArray link = dir + '/' + e->d_name;
    ssize_t n = readlink(link.constData(), target, sizeof target - 1);
    if (n <= 0) continue;
    target[n] = 0;
    if (strncmp(target, "/dev/dri/", 9) == 0) p.drmFds << atoi(e->d_name);
  }
  closedir(d);
}

double Reader::readProcGpu(int pid, Proc &p) {
  if (p.drmFds.isEmpty()) return -1;
  double total = 0;
  bool any = false;
  for (int fd : std::as_const(p.drmFds)) {
    kt::rooted(m_path, "/proc/" + QByteArray::number(pid) + "/fdinfo/" + QByteArray::number(fd));
    qsizetype len = kt::readFile(m_path.constData(), m_buf);
    if (len <= 0) continue;
    QByteArray pdev, client;
    QHash<QByteArray, quint64> engines;
    for (const QByteArray &line : QByteArray::fromRawData(m_buf.constData(), len).split('\n')) {
      if (line.startsWith("drm-pdev:")) pdev = line.mid(9).trimmed();
      else if (line.startsWith("drm-client-id:")) client = line.mid(14).trimmed();
      else if (line.startsWith("drm-engine-") && !line.startsWith("drm-engine-capacity")) {
        const qsizetype colon = line.indexOf(':');
        if (colon < 0) continue;
        engines.insert(line.mid(11, colon - 11), line.mid(colon + 1).trimmed().split(' ').value(0).toULongLong());
      }
    }
    if (engines.isEmpty() || client.isEmpty()) continue;
    m_gpuPerAppSeen = true;
    any = true;
    const QByteArray key = pdev + '/' + client;
    // The same client reached through two handles, or from two processes,
    // counts once.
    if (m_clientGen.value(key) == m_gen) continue;
    m_clientGen.insert(key, m_gen);
    auto prev = m_clients.constFind(key);
    if (prev != m_clients.constEnd()) {
      quint64 busiest = 0;
      for (auto it = engines.cbegin(); it != engines.cend(); ++it) {
        const quint64 before = prev->value(it.key(), it.value());
        const quint64 delta = it.value() > before ? it.value() - before : 0;
        busiest = std::max(busiest, delta);
        m_cardEngines[QString::fromLatin1(pdev)][it.key()] += delta;
      }
      total += double(busiest);
    }
    m_clients.insert(key, engines);
  }
  return any ? total : -1;
}

// ---------------------------------------------------------------------------
// One reading

bool Reader::readCpu(Snapshot &s, QVector<double> &perCore) {
  kt::rooted(m_path, "/proc/stat");
  qsizetype len = kt::readFile(m_path.constData(), m_buf);
  if (len <= 0) return false;
  int line = 0;
  for (const char *p = m_buf.constData(), *end = p + len; p < end && strncmp(p, "cpu", 3) == 0; line++) {
    const char *q = p + 3;
    while (q < end && *q != ' ') q++;
    quint64 v[8] = {};
    for (int i = 0; i < 8; i++) {
      char *stop = nullptr;
      v[i] = strtoull(q, &stop, 10);
      q = stop;
    }
    const qint64 total = qint64(v[0] + v[1] + v[2] + v[3] + v[4] + v[5] + v[6] + v[7]);
    const qint64 idle = qint64(v[3] + v[4]);
    if (m_cpuPrev.size() <= line) m_cpuPrev.resize(line + 1);
    Prev &prev = m_cpuPrev[line];
    double pct = -1;
    if (prev.a >= 0 && total > prev.a) pct = std::clamp(100.0 * double((total - prev.a) - (idle - prev.b)) / double(total - prev.a), 0.0, 100.0);
    prev.a = total;
    prev.b = idle;
    if (line == 0) s.totals.cpu = pct;
    else perCore << pct;
    const char *nl = static_cast<const char *>(memchr(p, '\n', size_t(end - p)));
    if (!nl) break;
    p = nl + 1;
  }
  m_ncpu = std::max<int>(1, int(perCore.size()));
  return true;
}

void Reader::readMemory(Snapshot &s, qint64 &cached, qint64 &swapTotal, qint64 &swapFree, qint64 &compressed) {
  kt::rooted(m_path, "/proc/meminfo");
  qsizetype len = kt::readFile(m_path.constData(), m_buf);
  cached = swapTotal = swapFree = compressed = -1;
  if (len <= 0) return;
  const char *b = m_buf.constData();
  const auto kb = [&](const char *key) {
    int64_t v = kt::field(b, len, key);
    return v < 0 ? qint64(-1) : qint64(v) * 1024;
  };
  const qint64 total = kb("MemTotal"), avail = kb("MemAvailable");
  cached = kb("Cached");
  swapTotal = kb("SwapTotal");
  swapFree = kb("SwapFree");
  compressed = kb("Zswap");
  if (total > 0 && avail >= 0) {
    s.totals.memoryTotal = total;
    s.totals.memoryUsed = total - avail;
    s.totals.memoryPercent = 100.0 * double(total - avail) / double(total);
  }
}

void Reader::readPressure(Snapshot &s) {
  const auto read = [&](const char *path, double &some, double *full, Prev *prevTotal, bool totalOfFull) {
    kt::rooted(m_path, path);
    qsizetype len = kt::readFile(m_path.constData(), m_buf);
    if (len <= 0) return;
    for (const QByteArray &line : QByteArray::fromRawData(m_buf.constData(), len).split('\n')) {
      const bool isSome = line.startsWith("some "), isFull = line.startsWith("full ");
      if (!isSome && !isFull) continue;
      const qsizetype a = line.indexOf("avg10="), t = line.indexOf("total=");
      const double avg = a >= 0 ? line.mid(a + 6).split(' ').value(0).toDouble() : -1;
      if (isSome) some = avg;
      else if (full) *full = avg;
      if (prevTotal && t >= 0 && isFull == totalOfFull) prevTotal->c = line.mid(t + 6).trimmed().toLongLong();
    }
  };
  read("/proc/pressure/cpu", s.pressure.cpuSome, nullptr, nullptr, false);
  read("/proc/pressure/memory", s.pressure.memorySome, &s.pressure.memoryFull, &m_memPressurePrev, false);
  read("/proc/pressure/io", s.pressure.ioSome, &s.pressure.ioFull, &m_ioPressurePrev, true);
}

void Reader::read(double dtOverride) {
  QElapsedTimer spent;
  spent.start();
  const double now = double(m_clock.nsecsElapsed()) / 1e6;
  double dt = dtOverride > 0 ? dtOverride : now - m_lastReal;
  m_lastReal = now;
  m_time += m_readingsSinceStart == 0 && dtOverride <= 0 ? 0 : dt;
  if (dt <= 0) dt = 1;
  const bool rates = m_haveBase;
  const double seconds = dt / 1000.0;
  m_lastDt = dt;
  m_gen++;
  m_readingsSinceStart++;
  const bool lean = m_lean > 0;
  if (m_lean > 0) m_lean--;

  auto snap = std::make_shared<Snapshot>();
  Snapshot &s = *snap;
  s.time = m_time;
  s.units.reserve(m_leaves.size() + 8);

  QVector<double> perCore;
  perCore.reserve(m_ncpu);
  if (!readCpu(s, perCore)) s.error = QStringLiteral("/proc/stat can't be read.");
  qint64 cached, swapTotal, swapFree, compressed;
  readMemory(s, cached, swapTotal, swapFree, compressed);
  readPressure(s);

  // The physical disks, whose device numbers io.stat is counted on (a
  // dm-crypt volume and the disk under it would count the same bytes twice).
  m_physicalDevs.clear();
  kt::rooted(m_path, "/sys/block");
  QVector<QByteArray> blocks = listDir(m_path.constData(), false);
  std::sort(blocks.begin(), blocks.end());
  QVector<QByteArray> disks;
  for (const QByteArray &b : blocks) {
    if (b.startsWith("loop") || b.startsWith("zram") || b.startsWith("dm-") || b.startsWith("ram")) continue;
    kt::rooted(m_path, "/sys/block/" + b + "/device");
    if (access(m_path.constData(), F_OK) != 0) continue;
    kt::rooted(m_path, "/sys/block/" + b + "/size");
    if (kt::readNumber(m_path.constData(), m_buf) <= 0) continue;
    disks << b;
    kt::rooted(m_path, "/sys/block/" + b + "/dev");
    m_physicalDevs.insert(kt::readLine(m_path.constData(), m_buf));
  }

  // GPUs whose busy figure comes from DRM fdinfo: their per-process
  // figures are read from each process's DRM handles.
  kt::rooted(m_path, "/sys/class/drm");
  QVector<QByteArray> cards;
  for (const QByteArray &c : listDir(m_path.constData(), false))
    if (c.startsWith("card") && !c.contains('-')) cards << c;
  std::sort(cards.begin(), cards.end());
  m_fdinfoGpu = false;
  static const QSet<QString> fdinfoDrivers = {
    QStringLiteral("i915"), QStringLiteral("xe"), QStringLiteral("amdgpu"), QStringLiteral("msm"),
    QStringLiteral("panfrost"), QStringLiteral("panthor"), QStringLiteral("v3d"), QStringLiteral("etnaviv"),
    QStringLiteral("lima"), QStringLiteral("asahi"), QStringLiteral("powervr")};
  struct Card {
    QByteArray name;
    QString driver, slot, vendor, device;
  };
  QVector<Card> cardInfo;
  for (const QByteArray &c : cards) {
    Card card{c, {}, {}, {}, {}};
    kt::rooted(m_path, "/sys/class/drm/" + c + "/device/uevent");
    qsizetype len = kt::readFile(m_path.constData(), m_buf);
    for (const QByteArray &line : QByteArray::fromRawData(m_buf.constData(), std::max<qsizetype>(len, 0)).split('\n')) {
      if (line.startsWith("DRIVER=")) card.driver = QString::fromLatin1(line.mid(7));
      else if (line.startsWith("PCI_SLOT_NAME=")) card.slot = QString::fromLatin1(line.mid(14));
    }
    kt::rooted(m_path, "/sys/class/drm/" + c + "/device/vendor");
    card.vendor = kt::readLine(m_path.constData(), m_buf);
    kt::rooted(m_path, "/sys/class/drm/" + c + "/device/device");
    card.device = kt::readLine(m_path.constData(), m_buf);
    if (fdinfoDrivers.contains(card.driver)) m_fdinfoGpu = true;
    cardInfo << card;
  }

  // The devices alone need no process read, except where the graphics card's
  // use is added up from the processes' DRM handles.
  s.unitsRead = !m_devicesOnly;
  for (const Card &card : std::as_const(cardInfo))
    if (fdinfoDrivers.contains(card.driver) && card.driver != QLatin1String("amdgpu")) s.unitsRead = true;

  // Units. Not read, they and their processes are forgotten below, so the
  // first reading that has them again starts from no earlier figure.
  m_leaves.clear();
  m_rootPids.clear();
  m_pidLeaf.clear();
  if (s.unitsRead) {
    QVector<int> rootPids;
    kt::rooted(m_path, "/sys/fs/cgroup/cgroup.procs");
    qsizetype len = kt::readFile(m_path.constData(), m_buf);
    if (len < 0 && s.error.isEmpty()) s.error = QStringLiteral("/sys/fs/cgroup can't be read.");
    for (const char *p = m_buf.constData(), *end = p + std::max<qsizetype>(len, 0); p < end;) {
      char *stop = nullptr;
      long pid = strtol(p, &stop, 10);
      if (stop == p) break;
      if (pid > 0) rootPids << int(pid);
      p = stop;
      while (p < end && *p == '\n') p++;
    }
    m_rootPids = rootPids;
    walk(QByteArray(), 0, false);
  }
  for (int i = 0; i < m_leaves.size(); i++)
    for (int pid : std::as_const(m_leaves[i].pids)) m_pidLeaf.insert(pid, i);

  // Windows by unit.
  QHash<int, QVector<const WindowInfo *>> windowsOf;
  for (const WindowInfo &w : std::as_const(m_windows)) {
    const int leaf = m_pidLeaf.value(w.pid, -1);
    if (leaf >= 0) windowsOf[leaf] << &w;
  }

  // Processes: everything from /proc/<pid>/stat, the rest as needed.
  int processes = 0, threads = 0;
  int fdScans = 0;
  const auto readStat = [&](int pid) -> Proc * {
    const QByteArray dir = "/proc/" + QByteArray::number(pid);
    kt::rooted(m_path, dir + "/stat");
    qsizetype len = kt::readFile(m_path.constData(), m_buf);
    if (len <= 0) return nullptr; // gone since cgroup.procs was read
    const char *b = m_buf.constData();
    const char *open = static_cast<const char *>(memchr(b, '(', size_t(len)));
    const char *close = static_cast<const char *>(memrchr(b, ')', size_t(len)));
    if (!open || !close || close < open) return nullptr;
    // Fields 3 onwards, after the name.
    quint64 f[23] = {};
    char state = close + 2 < b + len ? close[2] : '?';
    const char *p = close + 3;
    for (int i = 4; i <= 22 && p < b + len; i++) {
      char *stop = nullptr;
      f[i] = strtoull(p, &stop, 10);
      if (stop == p) break;
      p = stop;
    }
    Proc &proc = m_procs[pid];
    if (proc.gen != 0 && proc.start != f[22]) proc = Proc{}; // the pid was used again
    if (proc.comm.isEmpty() || proc.gen == 0) proc.comm = QString::fromUtf8(open + 1, close - open - 1);
    if (proc.gen == 0) {
      // The kernel cuts a process's name at 15 characters; the program's
      // file has the whole of it. (readlink of exe takes no lock on the
      // process's memory, unlike reading its cmdline.)
      if (proc.comm.size() == 15) {
        kt::rooted(m_path, dir + "/exe");
        char exe[512];
        const ssize_t n = readlink(m_path.constData(), exe, sizeof exe - 1);
        if (n > 0) {
          exe[n] = 0;
          QString base = QString::fromUtf8(exe).section(u'/', -1);
          if (base.endsWith(QLatin1String(" (deleted)"))) base.chop(10);
          if (base.startsWith(proc.comm)) proc.comm = base;
        }
      }
      kt::rooted(m_path, dir);
      struct stat st;
      proc.uid = stat(m_path.constData(), &st) == 0 ? st.st_uid : uint(-1);
    }
    proc.start = f[22];
    proc.state = state;
    proc.threads = int(f[20]);
    proc.kthread = (f[9] & kKernelThread) || f[4] == 2 || pid == 2;
    const quint64 ticks = f[14] + f[15];
    proc.cpu = -1;
    if (proc.haveTicks && rates)
      proc.cpu = std::clamp(100.0 * double(ticks - std::min(ticks, proc.ticks)) / double(m_hz) / seconds / m_ncpu, 0.0, 100.0);
    proc.ticks = ticks;
    proc.haveTicks = true;
    proc.gen = m_gen;
    proc.diskRead = proc.diskWrite = proc.gpu = -1;
    proc.memory = -1;
    return &proc;
  };

  const auto procData = [&](int pid, const Proc &p, bool netKnown, bool mainEntry, const QString &entryName) {
    ProcData d;
    d.pid = pid;
    d.name = mainEntry && !entryName.isEmpty() ? entryName : p.shell ? QStringLiteral("karchy shell") : p.comm;
    d.cpu = p.cpu;
    d.memory = p.memory;
    d.diskRead = p.diskRead >= 0 && rates ? p.diskRead / seconds : -1;
    d.diskWrite = p.diskWrite >= 0 && rates ? p.diskWrite / seconds : -1;
    d.gpu = p.gpu;
    if (netKnown) {
      const auto n = m_netFrame.value(pid, {0.0, 0.0});
      d.netDown = n.first;
      d.netUp = n.second;
    }
    d.mine = p.uid == m_uid;
    d.stuck = p.state == 'D';
    return d;
  };

  QByteArray io;
  const bool netKnown = m_netRunning;
  for (int li = 0; li < m_leaves.size(); li++) {
    const Leaf &leaf = m_leaves[li];
    UnitData u;
    u.key = QString::fromUtf8(leaf.path);
    u.unit = kt::unescapeUnit(leaf.name);
    u.mine = leaf.user;
    const QByteArray cg = "/sys/fs/cgroup/" + leaf.path;

    // Kind.
    const QString &raw = leaf.name;
    if (leaf.user) {
      if (raw.startsWith(QLatin1String("karchy-vm-")) && raw.endsWith(QLatin1String(".service"))) {
        u.kind = Kind::Vm;
        u.vmName = kt::unescapeUnit(raw.mid(10, raw.size() - 18));
      } else if ((raw.startsWith(QLatin1String("libpod-")) || raw.startsWith(QLatin1String("docker-"))) &&
                 raw.endsWith(QLatin1String(".scope"))) {
        u.kind = Kind::Container;
        u.containerId = raw.mid(raw.indexOf(u'-') + 1).left(12);
      } else if (windowsOf.contains(li)) {
        u.kind = Kind::App;
      } else {
        u.kind = Kind::Background;
      }
    }
    u.hasWindow = windowsOf.contains(li);

    // Unit figures from the cgroup.
    UnitCache &uc = m_units[u.key];
    kt::rooted(m_path, cg + "/cpu.stat");
    qsizetype len = kt::readFile(m_path.constData(), m_buf);
    const int64_t usage = len > 0 ? kt::field(m_buf.constData(), len, "usage_usec") : -1;
    if (usage >= 0 && uc.usage >= 0 && rates && uc.gen == m_gen - 1)
      u.cpu = std::clamp(100.0 * double(std::max<int64_t>(0, usage - uc.usage)) / (dt * 1000.0) / m_ncpu, 0.0, 100.0);
    uc.usage = usage;
    kt::rooted(m_path, cg + "/memory.current");
    const int64_t current = kt::readNumber(m_path.constData(), m_buf);
    if (current >= 0) {
      kt::rooted(m_path, cg + "/memory.stat");
      len = kt::readFile(m_path.constData(), m_buf);
      const int64_t file = len > 0 ? kt::field(m_buf.constData(), len, "file") : -1;
      const int64_t shmem = len > 0 ? kt::field(m_buf.constData(), len, "shmem") : -1;
      u.memory = file >= 0 ? std::max<int64_t>(0, current - (file - std::max<int64_t>(shmem, 0))) : current;
    }
    kt::rooted(m_path, cg + "/cgroup.freeze");
    u.frozen = kt::readNumber(m_path.constData(), m_buf) == 1;
    kt::rooted(m_path, cg + "/io.stat");
    len = kt::readFile(m_path.constData(), m_buf);
    const bool haveIoStat = len >= 0;
    if (haveIoStat) {
      qint64 r = 0, w = 0;
      for (const QByteArray &line : QByteArray::fromRawData(m_buf.constData(), len).split('\n')) {
        const qsizetype sp = line.indexOf(' ');
        if (sp <= 0 || !m_physicalDevs.contains(QString::fromLatin1(line.left(sp)))) continue;
        for (const QByteArray &kv : line.mid(sp + 1).split(' ')) {
          if (kv.startsWith("rbytes=")) r += kv.mid(7).toLongLong();
          else if (kv.startsWith("wbytes=")) w += kv.mid(7).toLongLong();
        }
      }
      if (uc.ioRead >= 0 && rates && uc.gen == m_gen - 1) {
        u.diskRead = std::max<qint64>(0, r - uc.ioRead) / seconds;
        u.diskWrite = std::max<qint64>(0, w - uc.ioWrite) / seconds;
      }
      uc.ioRead = r;
      uc.ioWrite = w;
    }

    // Processes.
    const bool detail = m_detail.contains(u.key);
    double procRead = 0, procWrite = 0, gpu = 0;
    bool anyIo = false, anyGpu = false;
    quint64 oldest = ~0ull;
    bool allStuck = true;
    bool hasShell = false;
    u.procs.reserve(leaf.pids.size());
    QVector<Proc *> live;
    live.reserve(leaf.pids.size());
    for (int pid : leaf.pids) {
      Proc *p = readStat(pid);
      if (!p) continue;
      const bool mine = p->uid == m_uid;
      readProc(pid, *p, mine && (!haveIoStat || detail) && !(lean && !detail), detail, false);
      if (m_fdinfoGpu && mine && !lean) {
        if (m_time - p->fdScanAt > 10000 && fdScans < 200) {
          scanDrmFds(pid, *p);
          p->fdScanAt = m_time;
          fdScans++;
        }
        const double ns = readProcGpu(pid, *p);
        if (ns >= 0 && rates) p->gpu = std::clamp(100.0 * ns / (dt * 1e6), 0.0, 100.0);
      }
      if (!p->cmdChecked && (p->comm == QLatin1String("quickshell") || p->comm == QLatin1String("qs") ||
                             p->comm.startsWith(QLatin1String(".quickshell")))) {
        p->cmdChecked = true;
        kt::rooted(m_path, "/proc/" + QByteArray::number(pid) + "/cmdline");
        qsizetype n = kt::readFile(m_path.constData(), m_buf);
        if (n > 0) {
          const QList<QByteArray> args = QByteArray(m_buf.constData(), n).split('\0');
          bool karchy = false;
          for (int i = 0; i < args.size(); i++) {
            const QByteArray &a = args[i];
            if (a.endsWith("shell/shell.qml") || a.endsWith("/karchy/shell") || a.endsWith("/karchy/shell/") ||
                (a == "-c" && args.value(i + 1) == "karchy"))
              karchy = true;
          }
          p->shell = karchy;
        }
      }
      hasShell = hasShell || p->shell;
      if (p->diskRead >= 0) {
        procRead += p->diskRead;
        procWrite += p->diskWrite;
        anyIo = true;
      }
      if (p->gpu >= 0) {
        gpu += p->gpu;
        anyGpu = true;
      }
      if (p->start < oldest) {
        oldest = p->start;
        u.mainPid = pid;
      }
      allStuck = allStuck && p->state == 'D';
      threads += p->threads;
      processes++;
      live << p;
      u.pids << pid;
    }
    if (u.pids.isEmpty()) continue; // every process ended meanwhile
    u.count = int(u.pids.size());
    u.stuck = allStuck;
    u.isSelf = u.pids.contains(m_self);
    if (!haveIoStat && anyIo && rates) {
      u.diskRead = procRead / seconds;
      u.diskWrite = procWrite / seconds;
    }
    if (m_gpuPerAppSeen) u.gpu = anyGpu ? std::min(100.0, gpu) : 0;

    // Network: a container in its own network namespace reads it there.
    bool ownNet = false;
    if (u.kind == Kind::Container) {
      char a[64] = {}, b[64] = {};
      kt::rooted(m_path, "/proc/" + QByteArray::number(u.mainPid) + "/ns/net");
      kt::rooted(m_path2, "/proc/self/ns/net");
      const bool same = readlink(m_path.constData(), a, sizeof a - 1) > 0 && readlink(m_path2.constData(), b, sizeof b - 1) > 0 && strcmp(a, b) == 0;
      if (!same) {
        kt::rooted(m_path, "/proc/" + QByteArray::number(u.mainPid) + "/net/dev");
        len = kt::readFile(m_path.constData(), m_buf);
        if (len > 0) {
          ownNet = true;
          qint64 rx = 0, tx = 0;
          const QList<QByteArray> lines = QByteArray::fromRawData(m_buf.constData(), len).split('\n');
          for (int i = 2; i < lines.size(); i++) {
            const qsizetype colon = lines[i].indexOf(':');
            if (colon < 0 || lines[i].left(colon).trimmed() == "lo") continue;
            const QList<QByteArray> f = lines[i].mid(colon + 1).simplified().split(' ');
            rx += f.value(0).toLongLong();
            tx += f.value(8).toLongLong();
          }
          if (uc.rx >= 0 && rates && uc.gen == m_gen - 1) {
            u.netDown = std::max<qint64>(0, rx - uc.rx) / seconds;
            u.netUp = std::max<qint64>(0, tx - uc.tx) / seconds;
          }
          uc.rx = rx;
          uc.tx = tx;
        }
      }
    }
    uc.gen = m_gen;

    // Names.
    const DesktopEntries::Entry *entry = nullptr;
    if (leaf.user) {
      for (const WindowInfo *w : windowsOf.value(li))
        if ((entry = m_entries ? m_entries->match(w->cls) : nullptr)) break;
      const QStringList ids = appIdCandidates(raw);
      if (!entry && m_entries)
        for (const QString &id : ids)
          if ((entry = m_entries->match(id))) break;
      u.appId = entry ? entry->id : ids.value(0);
      if (u.appId.isEmpty() && !windowsOf.value(li).isEmpty()) u.appId = windowsOf.value(li).first()->cls;
    }
    if (entry) {
      u.name = entry->name;
      u.icon = entry->icon;
    } else if (u.unit.startsWith(QLatin1String("wayland-wm@")) && u.unit.endsWith(QLatin1String(".service"))) {
      u.name = QStringLiteral("Hyprland");
    } else if (u.unit == QLatin1String("karchy-files.service")) {
      u.name = QStringLiteral("Files");
    } else if (u.unit == QLatin1String("karchy-task-manager.service")) {
      u.name = QStringLiteral("Task manager");
    } else if (hasShell) {
      u.name = QStringLiteral("karchy shell");
    } else if (u.kind == Kind::Vm) {
      u.name = u.vmName;
    } else if (u.kind == Kind::Container) {
      u.name = u.containerId;
    } else if (leaf.otherUid >= 0) {
      if (!m_passwdRead) {
        m_passwdRead = true;
        kt::rooted(m_path, "/etc/passwd");
        qsizetype n = kt::readFile(m_path.constData(), m_buf);
        for (const QByteArray &line : QByteArray::fromRawData(m_buf.constData(), std::max<qsizetype>(n, 0)).split('\n')) {
          const QList<QByteArray> f = line.split(':');
          if (f.size() > 2) m_userNames.insert(f[2].toInt(), QString::fromUtf8(f[0]));
        }
      }
      u.name = m_userNames.value(leaf.otherUid, QString::number(leaf.otherUid));
    } else {
      const QString descKey = (leaf.user ? QStringLiteral("u:") : QStringLiteral("s:")) + u.unit;
      const QString desc = m_descriptions.value(descKey);
      if (!desc.isEmpty()) u.name = desc;
      else if (!m_descAsked.contains(descKey)) lookUpDescription(u.unit, leaf.user);
    }
    const QString entryName = entry ? entry->name : QString();
    for (int i = 0; i < live.size(); i++) {
      const int pid = u.pids[i];
      ProcData d = procData(pid, *live[i], netKnown && !ownNet, pid == u.mainPid, entryName);
      if (u.kind == Kind::Container && ownNet) d.netDown = d.netUp = -1;
      u.procs << d;
      if (u.name.isEmpty() && pid == u.mainPid) u.name = live[i]->comm;
    }
    if (!ownNet && netKnown) {
      u.netDown = u.netUp = 0;
      for (const ProcData &d : std::as_const(u.procs)) {
        u.netDown += std::max(0.0, d.netDown);
        u.netUp += std::max(0.0, d.netUp);
      }
    }
    u.critical = u.isSelf || hasShell || (u.unit.startsWith(QLatin1String("wayland-wm@")) && u.unit.endsWith(QLatin1String(".service")));
    u.search = QStringList{u.name, u.appId, u.unit, u.vmName, u.containerId}.join(u' ').toLower();
    for (const WindowInfo *w : windowsOf.value(li)) u.search += u' ' + w->cls.toLower() + u' ' + w->title.toLower();
    s.units << std::move(u);
  }

  // The kernel's threads (and anything else left in the root cgroup).
  {
    UnitData k;
    k.key = QStringLiteral("kernel");
    k.name = QStringLiteral("Linux kernel");
    k.kind = Kind::System;
    double cpu = 0;
    bool anyCpu = false;
    const bool detail = m_detail.contains(k.key);
    for (int pid : std::as_const(m_rootPids)) {
      Proc *p = readStat(pid);
      if (!p) continue;
      if (detail) readProc(pid, *p, false, true, false);
      if (p->cpu >= 0) {
        cpu += p->cpu;
        anyCpu = true;
      }
      if (!p->kthread) {
        processes++;
        threads += p->threads;
      }
      k.pids << pid;
      ProcData d = procData(pid, *p, false, false, {});
      d.netDown = d.netUp = -1;
      k.procs << d;
    }
    if (!k.pids.isEmpty()) {
      k.count = int(k.pids.size());
      k.mainPid = k.pids.contains(2) ? 2 : k.pids.first();
      k.cpu = anyCpu ? std::min(100.0, cpu) : -1;
      k.search = QStringLiteral("linux kernel");
      s.units << std::move(k);
    }
  }

  // Forget processes and units that are gone.
  for (auto it = m_procs.begin(); it != m_procs.end();)
    it = it->gen == m_gen ? std::next(it) : m_procs.erase(it);
  for (auto it = m_units.begin(); it != m_units.end();)
    it = it->gen == m_gen ? std::next(it) : m_units.erase(it);
  for (auto it = m_clientGen.begin(); it != m_clientGen.end();) {
    if (it.value() != m_gen) {
      m_clients.remove(it.key());
      it = m_clientGen.erase(it);
    } else {
      ++it;
    }
  }

  if (!s.unitsRead) processes = threads = -1;
  readDevices(s, perCore, cached, swapTotal, swapFree, compressed, processes, threads);

  // GPUs.
  {
    int index = 0;
    for (const Card &card : std::as_const(cardInfo)) {
      DeviceData d;
      d.kind = QStringLiteral("gpu");
      d.id = QStringLiteral("gpu:") + QString::fromLatin1(card.name);
      d.series = d.id;
      const QByteArray dev = "/sys/class/drm/" + card.name + "/device";
      double util = -1, temp = -1;
      qint64 vramUsed = -1, vramTotal = -1, shared = -1;
      QString driver = card.driver;
      if (card.driver == QLatin1String("amdgpu")) {
        kt::rooted(m_path, dev + "/gpu_busy_percent");
        util = double(kt::readNumber(m_path.constData(), m_buf));
        kt::rooted(m_path, dev + "/mem_info_vram_used");
        vramUsed = kt::readNumber(m_path.constData(), m_buf);
        kt::rooted(m_path, dev + "/mem_info_vram_total");
        vramTotal = kt::readNumber(m_path.constData(), m_buf);
        kt::rooted(m_path, dev + "/mem_info_gtt_used");
        shared = kt::readNumber(m_path.constData(), m_buf);
        kt::rooted(m_path, dev + "/hwmon");
        for (const QByteArray &h : listDir(m_path.constData(), false)) {
          kt::rooted(m_path, dev + "/hwmon/" + h + "/temp1_input");
          const int64_t t = kt::readNumber(m_path.constData(), m_buf);
          if (t >= 0) temp = t / 1000.0;
        }
      } else if (card.driver == QLatin1String("nvidia") && kt::root().isEmpty()) {
        // A card the kernel has powered down is idle; asking NVML would
        // wake it.
        kt::rooted(m_path, "/sys/bus/pci/devices/" + card.slot.toLatin1() + "/power/runtime_status");
        if (kt::readLine(m_path.constData(), m_buf) == QLatin1String("suspended")) {
          util = 0;
        } else if (nvml::available()) {
          const nvml::Reading r = nvml::read(card.slot);
          util = r.utilization;
          vramUsed = r.memoryUsed;
          vramTotal = r.memoryTotal;
          temp = r.temperature;
        }
        const QString version = nvml::driverVersion();
        if (!version.isEmpty()) driver = QStringLiteral("nvidia ") + version;
      }
      if (util < 0 && fdinfoDrivers.contains(card.driver) && m_gpuPerAppSeen) {
        const auto engines = m_cardEngines.value(card.slot);
        quint64 busiest = 0;
        for (quint64 v : engines) busiest = std::max(busiest, v);
        util = rates ? std::clamp(100.0 * double(busiest) / (dt * 1e6), 0.0, 100.0) : -1;
        if (!rates && fdinfoDrivers.contains(card.driver)) util = -1;
      }
      const bool readable = util >= 0 || (fdinfoDrivers.contains(card.driver) && !rates && m_gpuPerAppSeen);
      if (!readable) continue;
      d.name = QStringLiteral("GPU %1").arg(index++);
      d.model = pciName(card.vendor, card.device);
      d.value = util;
      addFact(d.facts, QStringLiteral("utilization"), util, QStringLiteral("%"));
      addFact(d.facts, QStringLiteral("videoMemoryUsed"), double(vramUsed), QStringLiteral("bytes"));
      addFact(d.facts, QStringLiteral("videoMemoryTotal"), double(vramTotal), QStringLiteral("bytes"));
      addFact(d.facts, QStringLiteral("sharedMemory"), double(shared), QStringLiteral("bytes"));
      addFact(d.facts, QStringLiteral("temperature"), temp, QStringLiteral("°C"));
      addFact(d.facts, QStringLiteral("driver"), driver);
      if (util >= 0) {
        s.totals.gpu = std::max(s.totals.gpu, util);
        if (rates) s.series << qMakePair(d.series, util);
      }
      s.devices << d;
      s.available.gpu = true;
    }
    m_cardEngines.clear();
  }

  // Fans: every fan and temperature the sensors report.
  if (!m_fans.isEmpty()) {
    DeviceData d;
    d.id = d.kind = QStringLiteral("fans");
    d.name = QStringLiteral("Fans");
    d.series = QStringLiteral("fans.") + m_fans.first().label;
    double most = 0;
    for (const Sensor &f : std::as_const(m_fans)) {
      d.facts << fact(QStringLiteral("fan:") + f.label, f.value, QStringLiteral("rpm"));
      most = std::max(most, f.value);
      if (rates) s.series << qMakePair(QStringLiteral("fans.") + f.label, f.value);
    }
    for (const Sensor &t : std::as_const(m_temps))
      d.facts << fact(QStringLiteral("temp:") + t.label, t.value, QStringLiteral("°C"));
    d.value = most;
    s.devices << d;
    s.available.fans = true;
  }

  // What this computer reports.
  kt::rooted(m_path, "/usr/bin/nethogs");
  s.available.networkPerApp = access(m_path.constData(), X_OK) == 0;
  s.available.gpuPerApp = m_gpuPerAppSeen;
  if (s.unitsRead) m_diskPerApp = false;
  for (const UnitData &u : std::as_const(s.units))
    if (u.diskRead >= 0 || (!rates && u.mine)) m_diskPerApp = true;
  s.available.diskPerApp = m_diskPerApp;

  // Recording on pressure stops after 10 calm seconds.
  if (m_recording) {
    bool calm = true;
    const auto over = [&](Prev &p, double share) {
      const bool high = p.a >= 0 && p.c >= p.a && double(p.c - p.a) / (dt * 1000.0) > share;
      p.a = p.c;
      return high;
    };
    if (over(m_memPressurePrev, 0.075)) calm = false;
    if (over(m_ioPressurePrev, 0.15)) calm = false;
    m_calm = calm ? m_calm + 1 : 0;
    if (m_calm >= kCalmReadings) {
      m_recording = false;
      Q_EMIT recordingChanged(false);
    }
  } else {
    m_memPressurePrev.a = m_memPressurePrev.c;
    m_ioPressurePrev.a = m_ioPressurePrev.c;
  }

  m_haveBase = true;
  if (spent.elapsed() > kLeanAfterMs) m_lean = 30;
  Q_EMIT sampled(snap);
}

// ---------------------------------------------------------------------------
// Devices

void Reader::readHwmon() {
  m_fans.clear();
  m_temps.clear();
  m_cpuTemp = -1;
  double acpi = -1;
  kt::rooted(m_path, "/sys/class/hwmon");
  QVector<QByteArray> mons = listDir(m_path.constData(), false);
  std::sort(mons.begin(), mons.end(), [](const QByteArray &a, const QByteArray &b) {
    return a.size() != b.size() ? a.size() < b.size() : a < b;
  });
  QSet<QString> fanLabels, seen;
  for (const QByteArray &mon : mons) {
    const QByteArray dir = "/sys/class/hwmon/" + mon;
    const QString key = QString::fromLatin1(mon);
    seen.insert(key);
    Chip &chip = m_chips[key];
    // A chip that is slow to answer (an embedded controller: tens of ms),
    // or a disk's (each read is a command to the drive, which keeps it from
    // its deepest power saving), is read every fifth time; its last values
    // stand in between.
    if (chip.skip > 0) {
      chip.skip--;
    } else {
      QElapsedTimer cost;
      cost.start();
      chip.fans.clear();
      chip.temps.clear();
      kt::rooted(m_path, dir + "/name");
      chip.name = kt::readLine(m_path.constData(), m_buf);
      kt::rooted(m_path, dir);
      QVector<QByteArray> entries = listDir(m_path.constData(), false);
      std::sort(entries.begin(), entries.end());
      for (const QByteArray &e : entries) {
        const bool fan = e.startsWith("fan"), temp = e.startsWith("temp");
        if ((!fan && !temp) || !e.endsWith("_input")) continue;
        const QByteArray base = e.left(e.size() - 6);
        kt::rooted(m_path, dir + '/' + e);
        const int64_t raw = kt::readNumber(m_path.constData(), m_buf);
        if (raw < 0) continue;
        kt::rooted(m_path, dir + '/' + base + "_label");
        QString label = kt::readLine(m_path.constData(), m_buf);
        if (fan) {
          if (label.isEmpty()) label = QStringLiteral("Fan %1").arg(QString::fromLatin1(base.mid(3)));
          chip.fans << Sensor{label, double(raw)};
        } else {
          chip.temps << Sensor{label.isEmpty() ? QString::fromLatin1(base) : label, raw / 1000.0};
        }
      }
      const bool disk = chip.name == QLatin1String("nvme") || chip.name == QLatin1String("drivetemp");
      chip.skip = disk || cost.elapsed() > 10 ? 4 : 0;
    }
    for (Sensor f : std::as_const(chip.fans)) {
      if (fanLabels.contains(f.label)) f.label = chip.name + u' ' + f.label;
      fanLabels.insert(f.label);
      m_fans << f;
    }
    for (const Sensor &t : std::as_const(chip.temps)) {
      m_temps << Sensor{chip.name + u' ' + t.label, t.value};
      if ((chip.name == QLatin1String("k10temp") && (t.label == QLatin1String("Tctl") || t.label == QLatin1String("Tdie"))) ||
          (chip.name == QLatin1String("coretemp") && t.label.startsWith(QLatin1String("Package"))))
        m_cpuTemp = t.value;
      if (chip.name == QLatin1String("acpitz") && acpi < 0) acpi = t.value;
    }
  }
  for (auto it = m_chips.begin(); it != m_chips.end();) it = seen.contains(it.key()) ? std::next(it) : m_chips.erase(it);
  if (m_cpuTemp < 0) m_cpuTemp = acpi;
}

QString Reader::pciName(const QString &vendor, const QString &device) {
  const QString key = vendor + u':' + device;
  auto it = m_pciNames.constFind(key);
  if (it != m_pciNames.constEnd()) return *it;
  QString out;
  const QByteArray v = vendor.mid(2).toLatin1().toLower(), d = device.mid(2).toLatin1().toLower();
  kt::rooted(m_path, "/usr/share/hwdata/pci.ids");
  QFile f(QString::fromLocal8Bit(m_path));
  if (!v.isEmpty() && f.open(QIODevice::ReadOnly)) {
    QString vendorName;
    bool inVendor = false;
    while (!f.atEnd()) {
      const QByteArray line = f.readLine();
      if (line.startsWith('#') || line.trimmed().isEmpty()) continue;
      if (line[0] != '\t') {
        if (inVendor) break;
        if (line.startsWith(v + "  ")) {
          inVendor = true;
          vendorName = QString::fromUtf8(line.mid(v.size() + 2).trimmed());
        }
        continue;
      }
      if (inVendor && line.startsWith('\t' + d + "  ")) {
        QString name = QString::fromUtf8(line.mid(d.size() + 3).trimmed());
        // "GB203 [GeForce RTX 5080]" reads as "NVIDIA GeForce RTX 5080".
        const qsizetype open = name.indexOf(u'['), close = name.lastIndexOf(u']');
        if (open >= 0 && close > open) name = name.mid(open + 1, close - open - 1);
        QString shortVendor = vendorName.section(u' ', 0, 0);
        const qsizetype vo = vendorName.indexOf(u'['), vc = vendorName.lastIndexOf(u']');
        if (vo >= 0 && vc > vo) shortVendor = vendorName.mid(vo + 1, vc - vo - 1).section(u'/', 0, 0);
        out = name.startsWith(shortVendor) ? name : shortVendor + u' ' + name;
        break;
      }
    }
  }
  m_pciNames.insert(key, out);
  return out;
}

void Reader::readDevices(Snapshot &s, const QVector<double> &perCore, qint64 cached, qint64 swapTotal, qint64 swapFree,
                         qint64 compressed, int processes, int threads) {
  const bool rates = m_haveBase;
  readHwmon();

  // CPU.
  if (m_logical < 0) {
    kt::rooted(m_path, "/proc/cpuinfo");
    qsizetype len = kt::readFile(m_path.constData(), m_buf);
    QSet<QString> cores;
    int logical = 0;
    QString physical;
    for (const QByteArray &line : QByteArray::fromRawData(m_buf.constData(), std::max<qsizetype>(len, 0)).split('\n')) {
      const qsizetype colon = line.indexOf(':');
      if (colon < 0) continue;
      const QByteArray k = line.left(colon).trimmed();
      const QString v = QString::fromUtf8(line.mid(colon + 1).trimmed());
      if (k == "processor") logical++;
      else if ((k == "model name" || k == "Hardware" || k == "Model") && m_cpuModel.isEmpty()) m_cpuModel = v;
      else if (k == "physical id") physical = v;
      else if (k == "core id") cores.insert(physical + u'/' + v);
    }
    m_logical = logical > 0 ? logical : int(perCore.size());
    m_cores = cores.isEmpty() ? m_logical : int(cores.size());
  }
  {
    DeviceData d;
    d.id = d.kind = d.series = QStringLiteral("cpu");
    d.name = QStringLiteral("CPU");
    d.model = m_cpuModel;
    d.value = s.totals.cpu;
    double speed = 0;
    int speeds = 0;
    for (int i = 0; i < perCore.size(); i++) {
      kt::rooted(m_path, "/sys/devices/system/cpu/cpu" + QByteArray::number(i) + "/cpufreq/scaling_cur_freq");
      const int64_t khz = kt::readNumber(m_path.constData(), m_buf);
      if (khz > 0) {
        speed += double(khz) * 1000.0;
        speeds++;
      }
    }
    kt::rooted(m_path, "/proc/uptime");
    double uptime = -1;
    if (kt::readFile(m_path.constData(), m_buf) > 0) uptime = strtod(m_buf.constData(), nullptr);
    addFact(d.facts, QStringLiteral("utilization"), s.totals.cpu, QStringLiteral("%"));
    addFact(d.facts, QStringLiteral("speed"), speeds ? speed / speeds : -1, QStringLiteral("Hz"));
    addFact(d.facts, QStringLiteral("temperature"), m_cpuTemp, QStringLiteral("°C"));
    addFact(d.facts, QStringLiteral("waiting"), s.pressure.cpuSome, QStringLiteral("%"));
    addFact(d.facts, QStringLiteral("processes"), processes, QString());
    addFact(d.facts, QStringLiteral("threads"), threads, QString());
    addFact(d.facts, QStringLiteral("uptime"), uptime >= 0 ? std::floor(uptime) : -1, QStringLiteral("s"));
    addFact(d.facts, QStringLiteral("cores"), m_cores, QString());
    addFact(d.facts, QStringLiteral("logicalProcessors"), m_logical, QString());
    s.devices << d;
    if (rates) {
      s.series << qMakePair(QStringLiteral("cpu"), s.totals.cpu);
      for (int i = 0; i < perCore.size(); i++) s.series << qMakePair(QStringLiteral("cpu.%1").arg(i), perCore[i]);
    }
  }

  // Memory.
  if (s.totals.memoryTotal > 0) {
    DeviceData d;
    d.id = d.kind = d.series = QStringLiteral("memory");
    d.name = QStringLiteral("Memory");
    d.value = s.totals.memoryPercent;
    // zram's compressed store, when the swap is zram.
    kt::rooted(m_path, "/sys/block");
    for (const QByteArray &b : listDir(m_path.constData(), false)) {
      if (!b.startsWith("zram")) continue;
      kt::rooted(m_path, "/sys/block/" + b + "/mm_stat");
      qsizetype len = kt::readFile(m_path.constData(), m_buf);
      if (len <= 0) continue;
      const QList<QByteArray> f = QByteArray(m_buf.constData(), len).simplified().split(' ');
      if (f.size() > 2) compressed = std::max<qint64>(compressed, 0) + f[2].toLongLong();
    }
    addFact(d.facts, QStringLiteral("inUse"), double(s.totals.memoryUsed), QStringLiteral("bytes"));
    addFact(d.facts, QStringLiteral("available"), double(s.totals.memoryTotal - s.totals.memoryUsed), QStringLiteral("bytes"));
    addFact(d.facts, QStringLiteral("cached"), double(cached), QStringLiteral("bytes"));
    addFact(d.facts, QStringLiteral("waiting"), s.pressure.memorySome, QStringLiteral("%"));
    if (swapTotal > 0) {
      addFact(d.facts, QStringLiteral("swapUsed"), double(swapTotal - std::max<qint64>(swapFree, 0)), QStringLiteral("bytes"));
      addFact(d.facts, QStringLiteral("swapTotal"), double(swapTotal), QStringLiteral("bytes"));
    }
    addFact(d.facts, QStringLiteral("compressed"), double(compressed), QStringLiteral("bytes"));
    addFact(d.facts, QStringLiteral("total"), double(s.totals.memoryTotal), QStringLiteral("bytes"));
    s.devices << d;
    s.series << qMakePair(QStringLiteral("memory"), double(s.totals.memoryUsed));
  }

  // Disks.
  {
    kt::rooted(m_path, "/sys/block");
    QVector<QByteArray> blocks = listDir(m_path.constData(), false);
    std::sort(blocks.begin(), blocks.end());
    int index = 0;
    double totalRead = 0, totalWrite = 0, busiest = -1;
    bool any = false;
    QSet<QString> seen;
    for (const QByteArray &b : blocks) {
      if (b.startsWith("loop") || b.startsWith("zram") || b.startsWith("dm-") || b.startsWith("ram")) continue;
      const QByteArray dir = "/sys/block/" + b;
      kt::rooted(m_path, dir + "/device");
      if (access(m_path.constData(), F_OK) != 0) continue;
      kt::rooted(m_path, dir + "/size");
      const int64_t sectors = kt::readNumber(m_path.constData(), m_buf);
      if (sectors <= 0) continue;
      const QString name = QString::fromLatin1(b);
      DeviceData d;
      d.kind = QStringLiteral("disk");
      d.id = QStringLiteral("disk:") + name;
      d.series = d.id + QStringLiteral(".active");
      d.name = QStringLiteral("Disk %1").arg(index++);
      kt::rooted(m_path, dir + "/device/model");
      d.model = kt::readLine(m_path.constData(), m_buf);
      kt::rooted(m_path, dir + "/stat");
      qsizetype len = kt::readFile(m_path.constData(), m_buf);
      double read = -1, write = -1, active = -1;
      if (len > 0) {
        qint64 f[11] = {};
        const char *p = m_buf.constData();
        for (int i = 0; i < 11; i++) {
          char *stop = nullptr;
          f[i] = strtoll(p, &stop, 10);
          p = stop;
        }
        Prev &prev = m_diskPrev[name];
        if (prev.a >= 0 && rates && m_lastDt > 0) {
          read = std::max<qint64>(0, f[2] - prev.a) * 512.0 / (m_lastDt / 1000.0);
          write = std::max<qint64>(0, f[6] - prev.b) * 512.0 / (m_lastDt / 1000.0);
          active = std::clamp(100.0 * double(std::max<qint64>(0, f[9] - prev.c)) / m_lastDt, 0.0, 100.0);
        }
        prev.a = f[2];
        prev.b = f[6];
        prev.c = f[9];
      }
      seen.insert(name);
      kt::rooted(m_path, dir + "/queue/rotational");
      const int64_t rotational = kt::readNumber(m_path.constData(), m_buf);
      // The drive's temperature: a command to the drive, so every fifth
      // reading (as its hwmon chip above).
      Prev &tempAt = m_diskTemp[name];
      if (tempAt.b <= 0) {
        tempAt.a = -1000;
        kt::rooted(m_path, dir + "/device");
        const QByteArray devDir = m_path;
        for (const QByteArray &e : listDir(devDir.constData(), false)) {
          if (!e.startsWith("hwmon")) continue;
          QByteArray mon = devDir + '/' + e;
          if (e == "hwmon") {
            const auto inner = listDir(mon.constData(), false);
            if (inner.isEmpty()) continue;
            mon += '/' + inner.first();
          }
          const int64_t t = kt::readNumber((mon + "/temp1_input").constData(), m_buf);
          if (t >= 0) tempAt.a = t;
        }
        tempAt.b = 5;
      }
      tempAt.b--;
      const double temp = tempAt.a >= 0 ? tempAt.a / 1000.0 : -1;
      d.value = active;
      addFact(d.facts, QStringLiteral("activeTime"), active, QStringLiteral("%"));
      addFact(d.facts, QStringLiteral("read"), read, QStringLiteral("bytes/s"));
      addFact(d.facts, QStringLiteral("write"), write, QStringLiteral("bytes/s"));
      addFact(d.facts, QStringLiteral("waiting"), s.pressure.ioSome, QStringLiteral("%"));
      addFact(d.facts, QStringLiteral("capacity"), double(sectors) * 512.0, QStringLiteral("bytes"));
      addFact(d.facts, QStringLiteral("temperature"), temp, QStringLiteral("°C"));
      if (rotational >= 0) addFact(d.facts, QStringLiteral("type"), rotational ? QStringLiteral("HDD") : QStringLiteral("SSD"));
      if (read >= 0) {
        any = true;
        totalRead += read;
        totalWrite += write;
        busiest = std::max(busiest, active);
        s.series << qMakePair(d.id + QStringLiteral(".read"), read) << qMakePair(d.id + QStringLiteral(".write"), write)
                 << qMakePair(d.id + QStringLiteral(".active"), active);
      }
      s.devices << d;
    }
    for (auto it = m_diskPrev.begin(); it != m_diskPrev.end();) it = seen.contains(it.key()) ? std::next(it) : m_diskPrev.erase(it);
    for (auto it = m_diskTemp.begin(); it != m_diskTemp.end();) it = seen.contains(it.key()) ? std::next(it) : m_diskTemp.erase(it);
    if (any) {
      s.totals.diskRead = totalRead;
      s.totals.diskWrite = totalWrite;
      s.totals.diskActive = busiest;
    }
  }

  // Network adapters: real hardware (a device behind it, or wireless).
  {
    kt::rooted(m_path, "/sys/class/net");
    QVector<QByteArray> ifs = listDir(m_path.constData(), false);
    std::sort(ifs.begin(), ifs.end());
    // Addresses, on a real computer only (they come from the kernel, not a
    // file under the root).
    QHash<QString, QString> v4, v6;
    if (kt::root().isEmpty()) {
      ifaddrs *list = nullptr;
      if (getifaddrs(&list) == 0) {
        for (ifaddrs *a = list; a; a = a->ifa_next) {
          if (!a->ifa_addr) continue;
          const QString name = QString::fromLocal8Bit(a->ifa_name);
          if (a->ifa_addr->sa_family == AF_INET && !v4.contains(name)) {
            v4.insert(name, QHostAddress(a->ifa_addr).toString());
          } else if (a->ifa_addr->sa_family == AF_INET6) {
            QHostAddress addr(a->ifa_addr);
            // A global address over a link-local one.
            if (!v6.contains(name) || !addr.isLinkLocal()) {
              addr.setScopeId({});
              if (!v6.contains(name) || !QHostAddress(v6.value(name)).isGlobal()) v6.insert(name, addr.toString());
            }
          }
        }
        freeifaddrs(list);
      }
    }
    QHash<QString, double> signal;
    {
      kt::rooted(m_path, "/proc/net/wireless");
      qsizetype len = kt::readFile(m_path.constData(), m_buf);
      const QList<QByteArray> lines = QByteArray::fromRawData(m_buf.constData(), std::max<qsizetype>(len, 0)).split('\n');
      for (int i = 2; i < lines.size(); i++) {
        const qsizetype colon = lines[i].indexOf(':');
        if (colon < 0) continue;
        const QList<QByteArray> f = lines[i].mid(colon + 1).simplified().split(' ');
        if (f.size() > 1) signal.insert(QString::fromLatin1(lines[i].left(colon).trimmed()), std::min(100.0, f[1].toDouble() * 100.0 / 70.0));
      }
    }
    double down = 0, up = 0;
    bool any = false;
    QSet<QString> seen;
    for (const QByteArray &n : ifs) {
      const QByteArray dir = "/sys/class/net/" + n;
      kt::rooted(m_path, dir + "/device");
      const bool device = access(m_path.constData(), F_OK) == 0;
      kt::rooted(m_path, dir + "/wireless");
      const bool wireless = access(m_path.constData(), F_OK) == 0;
      if (!device && !wireless) continue;
      const QString name = QString::fromLatin1(n);
      s.available.network = true;
      kt::rooted(m_path, dir + "/statistics/rx_bytes");
      const int64_t rx = kt::readNumber(m_path.constData(), m_buf);
      kt::rooted(m_path, dir + "/statistics/tx_bytes");
      const int64_t tx = kt::readNumber(m_path.constData(), m_buf);
      Prev &prev = m_netPrev[name];
      double rd = -1, td = -1;
      if (prev.a >= 0 && rx >= 0 && rates && m_lastDt > 0) {
        rd = std::max<int64_t>(0, rx - prev.a) / (m_lastDt / 1000.0);
        td = std::max<int64_t>(0, tx - prev.b) / (m_lastDt / 1000.0);
        down += rd;
        up += td;
        any = true;
      }
      prev.a = rx;
      prev.b = tx;
      seen.insert(name);
      kt::rooted(m_path, dir + "/operstate");
      if (kt::readLine(m_path.constData(), m_buf) != QLatin1String("up")) continue;
      DeviceData d;
      d.kind = QStringLiteral("net");
      d.id = QStringLiteral("net:") + name;
      d.series = d.id + QStringLiteral(".down");
      d.name = wireless ? QStringLiteral("Wi-Fi") : QStringLiteral("Ethernet");
      d.model = name;
      d.value = rd >= 0 ? rd + td : -1;
      kt::rooted(m_path, dir + "/speed");
      const int64_t mbit = wireless ? -1 : kt::readNumber(m_path.constData(), m_buf);
      addFact(d.facts, QStringLiteral("download"), rd, QStringLiteral("bytes/s"));
      addFact(d.facts, QStringLiteral("upload"), td, QStringLiteral("bytes/s"));
      addFact(d.facts, QStringLiteral("signal"), signal.value(name, -1), QStringLiteral("%"));
      addFact(d.facts, QStringLiteral("ipv4"), v4.value(name));
      addFact(d.facts, QStringLiteral("ipv6"), v6.value(name));
      addFact(d.facts, QStringLiteral("adapter"), name);
      addFact(d.facts, QStringLiteral("linkSpeed"), mbit > 0 ? double(mbit) * 1e6 : -1, QStringLiteral("bit/s"));
      if (rd >= 0) s.series << qMakePair(d.id + QStringLiteral(".down"), rd) << qMakePair(d.id + QStringLiteral(".up"), td);
      s.devices << d;
    }
    for (auto it = m_netPrev.begin(); it != m_netPrev.end();) it = seen.contains(it.key()) ? std::next(it) : m_netPrev.erase(it);
    if (any) {
      s.totals.netDown = down;
      s.totals.netUp = up;
    }
  }
}

// ---------------------------------------------------------------------------
// Unit descriptions from systemd

void Reader::lookUpDescription(const QString &unit, bool user) {
  if (m_descInFlight > 32) return;
  std::optional<QDBusConnection> &bus = user ? m_userBus : m_systemBus;
  if (!bus) return; // not connected yet: asked again next reading
  const QString key = (user ? QStringLiteral("u:") : QStringLiteral("s:")) + unit;
  m_descAsked.insert(key);
  if (!bus->isConnected()) return;
  QDBusMessage call = QDBusMessage::createMethodCall(QStringLiteral("org.freedesktop.systemd1"), unitPath(unit),
                                                     QStringLiteral("org.freedesktop.DBus.Properties"), QStringLiteral("Get"));
  call << QStringLiteral("org.freedesktop.systemd1.Unit") << QStringLiteral("Description");
  m_descInFlight++;
  auto *watch = new QDBusPendingCallWatcher(bus->asyncCall(call, 5000), this);
  connect(watch, &QDBusPendingCallWatcher::finished, this, [this, key, unit](QDBusPendingCallWatcher *w) {
    m_descInFlight--;
    QDBusPendingReply<QDBusVariant> reply = *w;
    if (!reply.isError()) {
      const QString desc = reply.value().variant().toString();
      // A scope systemd made for an app has its own name as description,
      // and systemd-run's is the whole command line: the process's name
      // reads better.
      if (!desc.isEmpty() && desc != unit && !desc.startsWith(QLatin1String("[systemd-run]")))
        m_descriptions.insert(key, desc);
    }
    w->deleteLater();
  });
}

// ---------------------------------------------------------------------------
// Pressure triggers

void Reader::armPressure() {
  if (!m_recordOnPressure || m_psiMemory >= 0 || !kt::root().isEmpty()) return;
  if (!isProcfs("/proc")) return;
  const auto arm = [this](const char *path, const char *trigger, int &fd, QSocketNotifier *&note) {
    fd = open(path, O_RDWR | O_NONBLOCK | O_CLOEXEC);
    if (fd < 0) return;
    if (write(fd, trigger, strlen(trigger) + 1) < 0) {
      close(fd);
      fd = -1;
      return;
    }
    note = new QSocketNotifier(fd, QSocketNotifier::Exception, this);
    connect(note, &QSocketNotifier::activated, this, &Reader::pressureWoke);
  };
  arm("/proc/pressure/memory", kMemoryTrigger, m_psiMemory, m_psiMemoryNote);
  arm("/proc/pressure/io", kIoTrigger, m_psiIo, m_psiIoNote);
}

void Reader::disarmPressure() {
  delete m_psiMemoryNote;
  delete m_psiIoNote;
  m_psiMemoryNote = m_psiIoNote = nullptr;
  if (m_psiMemory >= 0) close(m_psiMemory);
  if (m_psiIo >= 0) close(m_psiIo);
  m_psiMemory = m_psiIo = -1;
}

// The stall totals (µs) the triggers watch: memory "some" and disk "full".
bool Reader::pressureTotals(qint64 &memory, qint64 &io) {
  memory = io = -1;
  const auto total = [this](const char *path, const char *kind) -> qint64 {
    kt::rooted(m_path, path);
    qsizetype len = kt::readFile(m_path.constData(), m_buf);
    for (const QByteArray &line : QByteArray::fromRawData(m_buf.constData(), std::max<qsizetype>(len, 0)).split('\n')) {
      const qsizetype t = line.indexOf("total=");
      if (line.startsWith(kind) && t >= 0) return line.mid(t + 6).trimmed().toLongLong();
    }
    return -1;
  };
  memory = total("/proc/pressure/memory", "some ");
  io = total("/proc/pressure/io", "full ");
  return memory >= 0 || io >= 0;
}

void Reader::pressureWoke() {
  if (m_active || !m_recordOnPressure || m_recording || m_psiConfirm.isActive()) return;
  // The kernel also wakes unprivileged triggers when the stall was a few
  // microseconds, so a wake only starts a check: the next 2 s must stall
  // as much as the trigger asks before recording starts.
  if (!pressureTotals(m_psiBase.a, m_psiBase.b)) return;
  m_psiConfirm.start();
}

void Reader::pressureConfirm() {
  if (m_active || !m_recordOnPressure || m_recording) return;
  qint64 memory, io;
  if (!pressureTotals(memory, io)) return;
  const bool memoryStalled = m_psiBase.a >= 0 && memory - m_psiBase.a >= kMemoryStallUs;
  const bool ioStalled = m_psiBase.b >= 0 && io - m_psiBase.b >= kIoStallUs;
  if (!memoryStalled && !ioStalled) return;
  m_recording = true;
  m_calm = 0;
  Q_EMIT recordingChanged(true);
  updateRunning();
}

// ---------------------------------------------------------------------------
// nethogs

void Reader::startNethogs() {
  if (m_nethogs) return;
  kt::rooted(m_path, "/usr/bin/nethogs");
  if (access(m_path.constData(), X_OK) != 0) return;
  m_nethogs = new QProcess(this);
  m_nethogs->setProgram(QString::fromLocal8Bit(m_path));
  m_nethogs->setArguments({QStringLiteral("-t"), QStringLiteral("-d"), QStringLiteral("1")});
  m_nethogs->setStandardErrorFile(QProcess::nullDevice());
  m_nethogs->setStandardInputFile(QProcess::nullDevice());
  connect(m_nethogs, &QProcess::readyReadStandardOutput, this, &Reader::nethogsOutput);
  QProcess *proc = m_nethogs;
  connect(m_nethogs, &QProcess::finished, this, [this, proc] {
    proc->deleteLater();
    if (m_nethogs != proc) return;
    // It ended by itself: the column shows "–" until it is asked for again.
    m_nethogs = nullptr;
    m_netRunning = false;
    m_netFrame.clear();
  });
  connect(m_nethogs, &QProcess::errorOccurred, this, [this, proc](QProcess::ProcessError e) {
    if (e != QProcess::FailedToStart) return;
    proc->deleteLater();
    if (m_nethogs == proc) m_nethogs = nullptr;
  });
  m_nethogsPartial.clear();
  m_netInFrame = false;
  m_nethogs->start();
}

void Reader::stopNethogs() {
  m_netRunning = false;
  m_netFrame.clear();
  if (!m_nethogs) return;
  QProcess *proc = m_nethogs;
  m_nethogs = nullptr;
  proc->disconnect(this);
  connect(proc, &QProcess::finished, proc, &QObject::deleteLater);
  proc->terminate();
}

void Reader::nethogsOutput() {
  if (!m_nethogs) return;
  m_nethogsPartial += m_nethogs->readAllStandardOutput();
  qsizetype nl;
  while ((nl = m_nethogsPartial.indexOf('\n')) >= 0) {
    const QByteArray line = m_nethogsPartial.left(nl);
    m_nethogsPartial.remove(0, nl + 1);
    if (line.startsWith("Refreshing:")) {
      m_netNext.clear();
      m_netInFrame = true;
    } else if (line.trimmed().isEmpty()) {
      if (m_netInFrame) {
        m_netFrame = m_netNext;
        m_netRunning = true;
        m_netInFrame = false;
      }
    } else if (m_netInFrame) {
      // "<program>/<pid>/<uid>\t<sent KB/s>\t<received KB/s>"
      const QList<QByteArray> cols = line.split('\t');
      if (cols.size() < 3) continue;
      const QList<QByteArray> id = cols[0].split('/');
      if (id.size() < 3) continue;
      const int pid = id[id.size() - 2].toInt();
      if (pid <= 0) continue;
      auto &v = m_netNext[pid];
      v.first += cols[2].toDouble() * 1024.0;
      v.second += cols[1].toDouble() * 1024.0;
    }
  }
}
