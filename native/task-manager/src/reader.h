#pragma once

#include "bus.h"
#include "desktopentries.h"
#include "snapshot.h"

#include <QDBusConnection>
#include <QElapsedTimer>
#include <QHash>
#include <QObject>
#include <QProcess>
#include <QSet>
#include <QSocketNotifier>
#include <QTimer>
#include <optional>

// The sampler's thread: everything that reads the computer. One reading
// walks the cgroup tree (a row is a systemd unit), reads each process's
// /proc files, the disks, adapters, GPUs and sensors, and hands a Snapshot
// to the window's thread. It reads once a second while the window is shown,
// or while memory or disk pressure has woken it (PSI triggers: the kernel
// tells it, nothing polls); otherwise it does nothing at all.
class Reader : public QObject {
  Q_OBJECT

public:
  explicit Reader(QObject *parent = nullptr);
  ~Reader() override;

public Q_SLOTS:
  void start();
  void setActive(bool active);
  void setRecordOnPressure(bool on);
  void setNetworkPerApp(bool on);
  void setDevicesOnly(bool on);
  void setWindows(const QVector<WindowInfo> &windows);
  // The units whose processes are shown: their processes' memory is read.
  void setDetail(const QStringList &unitKeys);
  void step(int ms);

Q_SIGNALS:
  void sampled(SnapshotPtr snapshot);
  void memoryPatch(const MemoryPatch &patch);
  void recordingChanged(bool recording);

private:
  struct Proc {
    quint64 start = 0;
    quint32 gen = 0;
    QString comm;
    quint64 ticks = 0;
    bool haveTicks = false;
    qint64 readBytes = -1, writeBytes = -1;
    uint uid = 0;
    bool kthread = false, cmdChecked = false, shell = false;
    char state = '?';
    int threads = 0;
    QVector<int> drmFds;
    double fdScanAt = -1e12;
    // This reading's figures.
    double cpu = -1, diskRead = -1, diskWrite = -1, gpu = -1;
    qint64 memory = -1;
  };
  struct UnitCache {
    quint32 gen = 0;
    qint64 usage = -1, ioRead = -1, ioWrite = -1, rx = -1, tx = -1;
  };
  struct Leaf {
    QByteArray path; // relative to /sys/fs/cgroup
    QString name;    // the directory's name, escaped as systemd wrote it
    bool user = false;
    int otherUid = -1;
    QVector<int> pids;
  };
  struct Prev {
    qint64 a = -1, b = -1, c = -1;
  };

  void scheduleNext();
  void updateRunning();
  void read(double dtMs);
  bool readCpu(Snapshot &s, QVector<double> &perCore);
  void readMemory(Snapshot &s, qint64 &cached, qint64 &swapTotal, qint64 &swapFree, qint64 &compressed);
  void readPressure(Snapshot &s);
  void walk(const QByteArray &rel, int level, bool inUser);
  void collect(const QByteArray &rel, QVector<int> &pids, int depth);
  bool populated(const QByteArray &rel);
  void readProc(int pid, Proc &p, bool wantIo, bool wantMemory, bool wantGpu);
  void scanDrmFds(int pid, Proc &p);
  double readProcGpu(int pid, Proc &p);
  void readDevices(Snapshot &s, const QVector<double> &perCore, qint64 cached, qint64 swapTotal, qint64 swapFree,
                   qint64 compressed, int processes, int threads);
  void readHwmon();
  QString pciName(const QString &vendor, const QString &device);
  void lookUpDescription(const QString &unit, bool user);
  void armPressure();
  void disarmPressure();
  void pressureWoke();
  void pressureConfirm();
  bool pressureTotals(qint64 &memory, qint64 &io);
  void startNethogs();
  void stopNethogs();
  void nethogsOutput();

  QTimer m_timer;
  QElapsedTimer m_clock;
  double m_lastReal = 0, m_time = 0, m_lastDt = 0;
  bool m_active = false, m_recordOnPressure = true, m_networkPerApp = false, m_recording = false;
  bool m_devicesOnly = false, m_diskPerApp = false;
  // The next reading is due in 250 ms: the units are being read again.
  bool m_soon = false;
  bool m_haveBase = false;
  int m_readingsSinceStart = 0;
  int m_calm = 0;
  int m_lean = 0;
  quint32 m_gen = 0;
  uint m_uid = 0;
  int m_self = 0;
  long m_hz = 100;
  int m_ncpu = 1;

  QByteArray m_buf, m_path, m_path2;
  QHash<int, Proc> m_procs;
  QHash<QString, UnitCache> m_units;
  QVector<Leaf> m_leaves;
  QVector<int> m_rootPids;
  QHash<int, int> m_pidLeaf;
  QSet<QString> m_detail;
  QVector<WindowInfo> m_windows;

  // CPU: total and idle jiffies per line of /proc/stat ("cpu", "cpu0", ...).
  QVector<Prev> m_cpuPrev;
  Prev m_memPressurePrev, m_ioPressurePrev;
  QHash<QString, Prev> m_diskPrev, m_netPrev;
  QHash<QByteArray, QHash<QByteArray, quint64>> m_clients;
  QHash<QByteArray, quint32> m_clientGen;
  QHash<QString, QHash<QByteArray, quint64>> m_cardEngines;
  QSet<QString> m_physicalDevs; // "maj:min" of the physical disks
  bool m_fdinfoGpu = false;
  bool m_gpuPerAppSeen = false;

  // Static facts read once.
  QString m_cpuModel;
  int m_cores = -1, m_logical = -1;
  QHash<QString, QString> m_pciNames;
  QHash<int, QString> m_userNames;
  bool m_passwdRead = false;

  // Sensors: rebuilt each reading from /sys/class/hwmon.
  struct Sensor {
    QString label;
    double value;
  };
  struct Chip {
    QString name;
    QVector<Sensor> fans, temps;
    int skip = 0;
  };
  QHash<QString, Chip> m_chips;
  QHash<QString, Prev> m_diskTemp; // a: millidegrees, b: readings until the next read
  QVector<Sensor> m_fans, m_temps;
  double m_cpuTemp = -1;

  DesktopEntries *m_entries = nullptr;

  // Unit descriptions from systemd, asked once per unit.
  std::shared_ptr<kt::Guard> m_guard;
  std::optional<QDBusConnection> m_userBus, m_systemBus;
  QHash<QString, QString> m_descriptions;
  QSet<QString> m_descAsked;
  int m_descInFlight = 0;

  // PSI triggers.
  int m_psiMemory = -1, m_psiIo = -1;
  QSocketNotifier *m_psiMemoryNote = nullptr, *m_psiIoNote = nullptr;
  QTimer m_psiConfirm;
  Prev m_psiBase;

  // nethogs: per-process network, while asked for.
  QProcess *m_nethogs = nullptr;
  QByteArray m_nethogsPartial;
  QHash<int, QPair<double, double>> m_netFrame, m_netNext;
  bool m_netRunning = false, m_netInFrame = false;
};
