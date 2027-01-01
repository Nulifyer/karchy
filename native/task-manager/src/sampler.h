#pragma once

#include "bus.h"
#include "devicemodel.h"
#include "snapshot.h"
#include "unitmodel.h"

#include <QElapsedTimer>
#include <QObject>
#include <QThread>
#include <QVariantMap>
#include <QtQml/qqmlregistration.h>

class Reader;

// What the task manager knows about the computer: the units and devices of
// the newest reading, the computer's totals, pressure, and 61 seconds of
// history per graph. The readings come from a thread of their own; nothing
// here waits on a file or D-Bus. Actions return at once and report a
// failure with actionFailed.
class Sampler : public QObject {
  Q_OBJECT
  QML_ELEMENT
  QML_SINGLETON

  // The window shown and not paused: one reading a second.
  Q_PROPERTY(bool active READ active WRITE setActive NOTIFY activeChanged)
  // While not active, memory or disk pressure wakes the sampler, which
  // reads once a second until the computer has been calm for 10 s.
  Q_PROPERTY(bool recordOnPressure READ recordOnPressure WRITE setRecordOnPressure NOTIFY recordOnPressureChanged)
  // Per-app network (nethogs) while Processes is shown.
  Q_PROPERTY(bool networkPerApp READ networkPerApp WRITE setNetworkPerApp NOTIFY networkPerAppChanged)
  // Only the devices are shown (the summary window): processes aren't read,
  // and `units` stays as it was.
  Q_PROPERTY(bool devicesOnly READ devicesOnly WRITE setDevicesOnly NOTIFY devicesOnlyChanged)
  // Hyprland's windows: [{pid, address, class, title}]. A unit with one is
  // an app.
  Q_PROPERTY(QVariantList windows READ windows WRITE setWindows NOTIFY windowsChanged)
  // Pressure has woken the sampler while the window is closed.
  Q_PROPERTY(bool recording READ recording NOTIFY recordingChanged)

  Q_PROPERTY(int tick READ tick NOTIFY tickChanged)
  Q_PROPERTY(double sampleTime READ sampleTime NOTIFY tickChanged)
  Q_PROPERTY(QString error READ error NOTIFY tickChanged)
  Q_PROPERTY(QVariantMap available READ available NOTIFY tickChanged)
  Q_PROPERTY(QVariantMap totals READ totals NOTIFY tickChanged)
  Q_PROPERTY(QVariantMap pressure READ pressure NOTIFY tickChanged)
  Q_PROPERTY(UnitModel *units READ units CONSTANT)
  Q_PROPERTY(DeviceModel *devices READ devices CONSTANT)

public:
  static constexpr int kHistory = 61;
  struct Series {
    double values[kHistory] = {};
    int count = 0, head = 0;
    // i from 0 (oldest) to count - 1 (newest).
    double at(int i) const { return values[(head - count + i + kHistory) % kHistory]; }
    void push(double v) {
      values[head] = v;
      head = (head + 1) % kHistory;
      if (count < kHistory) count++;
    }
  };

  explicit Sampler(QObject *parent = nullptr);
  ~Sampler() override;
  // The one the QML engine made, for Graph's default.
  static Sampler *instance();

  bool active() const { return m_active; }
  void setActive(bool v);
  bool recordOnPressure() const { return m_recordOnPressure; }
  void setRecordOnPressure(bool v);
  bool networkPerApp() const { return m_networkPerApp; }
  void setNetworkPerApp(bool v);
  bool devicesOnly() const { return m_devicesOnly; }
  void setDevicesOnly(bool v);
  QVariantList windows() const { return m_windows; }
  void setWindows(const QVariantList &v);
  bool recording() const { return m_recording; }

  int tick() const { return m_tick; }
  double sampleTime() const { return m_snapshot ? m_snapshot->time : 0; }
  QString error() const { return m_snapshot ? m_snapshot->error : QString(); }
  QVariantMap available() const;
  QVariantMap totals() const;
  QVariantMap pressure() const;
  UnitModel *units() const { return m_units; }
  DeviceModel *devices() const { return m_devices; }

  // For Graph: a series by name (nullptr when it has none), when the newest
  // reading arrived, and the time between the last two (both ms on clock()).
  const Series *series(const QString &name) const;
  double arrivedAt() const { return m_arrivedAt; }
  double interval() const { return m_interval; }
  double now() const { return double(m_clock.nsecsElapsed()) / 1e6; }

  // One reading as if ms had passed (tests).
  Q_INVOKABLE void step(int ms);
  // A series' values, oldest first (tests and the window's own checks).
  Q_INVOKABLE QVariantList history(const QString &series) const;
  // SIGTERM to every process of a unit (systemd's KillUnit for this
  // person's units).
  Q_INVOKABLE void terminate(const QString &unitId);
  Q_INVOKABLE void terminatePid(int pid);
  Q_INVOKABLE void killPid(int pid);
  // Ends every process of the unit at once (cgroup.kill).
  Q_INVOKABLE void forceStop(const QString &unitId);
  // Freezes or thaws the unit (cgroup.freeze).
  Q_INVOKABLE void suspend(const QString &unitId, bool frozen);

Q_SIGNALS:
  void activeChanged();
  void recordOnPressureChanged();
  void networkPerAppChanged();
  void devicesOnlyChanged();
  void windowsChanged();
  void recordingChanged();
  void tickChanged();
  void actionFailed(const QString &id, const QString &reason);

private:
  void sampled(const SnapshotPtr &snapshot);
  const UnitData *unitFor(const QString &id) const;
  void writeCgroup(const QString &id, const char *file, const QByteArray &text);
  void signalPid(const QString &id, int pid, int sig);
  void signalPids(const QString &id, const QList<int> &pids, int sig);

  QThread m_thread;
  Reader *m_reader = nullptr;
  UnitModel *m_units;
  DeviceModel *m_devices;
  SnapshotPtr m_snapshot;
  QHash<QString, Series> m_series;
  QElapsedTimer m_clock;
  double m_arrivedAt = 0, m_interval = 1000;
  bool m_active = false, m_recordOnPressure = true, m_networkPerApp = false, m_recording = false, m_devicesOnly = false;
  QVariantList m_windows;
  int m_tick = 0;
  std::shared_ptr<kt::Guard> m_guard;
};
