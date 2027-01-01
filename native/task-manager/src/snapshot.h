#pragma once

#include <QHash>
#include <QList>
#include <QMetaType>
#include <QString>
#include <QVariantList>
#include <QVector>
#include <memory>

// One reading of the computer, as the sampler's thread hands it to the
// models on the window's thread. A figure that couldn't be read, or needs a
// second reading first, is -1: the window shows nothing for it, never 0.

enum class Kind : quint8 { App, Vm, Container, Background, System };

inline QString kindName(Kind k) {
  switch (k) {
  case Kind::App: return QStringLiteral("app");
  case Kind::Vm: return QStringLiteral("vm");
  case Kind::Container: return QStringLiteral("container");
  case Kind::Background: return QStringLiteral("background");
  case Kind::System: return QStringLiteral("system");
  }
  return {};
}

struct WindowInfo {
  int pid = 0;
  QString address, cls, title;
};

struct ProcData {
  int pid = 0;
  QString name;
  double cpu = -1;
  qint64 memory = -1;
  double diskRead = -1, diskWrite = -1, netDown = -1, netUp = -1, gpu = -1;
  bool mine = false, stuck = false;
};

struct UnitData {
  // The cgroup's path under /sys/fs/cgroup, or "kernel".
  QString key;
  Kind kind = Kind::System;
  QString name, icon, appId, unit, vmName, containerId;
  // Lowercase words the filter looks in: name, app id, unit, windows.
  QString search;
  int count = 0;
  double cpu = -1;
  qint64 memory = -1;
  double diskRead = -1, diskWrite = -1, netDown = -1, netUp = -1, gpu = -1;
  bool hasWindow = false, mine = false, frozen = false, stuck = false, isSelf = false, critical = false;
  QList<int> pids;
  int mainPid = 0;
  QVector<ProcData> procs;
};

struct DeviceData {
  QString id, kind, name, model, series;
  double value = -1;
  // [{key, value, unit}]
  QVariantList facts;
  bool operator==(const DeviceData &) const = default;
};

struct Totals {
  double cpu = -1;
  qint64 memoryUsed = -1, memoryTotal = -1;
  double memoryPercent = -1;
  double diskRead = -1, diskWrite = -1, diskActive = -1, netDown = -1, netUp = -1, gpu = -1;
};

struct Pressure {
  double cpuSome = -1, memorySome = -1, memoryFull = -1, ioSome = -1, ioFull = -1;
};

struct Available {
  bool gpu = false, gpuPerApp = false, network = false, networkPerApp = false, diskPerApp = false, fans = false;
  bool operator==(const Available &) const = default;
};

struct Snapshot {
  QVector<UnitData> units;
  // False for a reading of the devices alone: `units` is then empty because
  // nothing looked, not because nothing runs.
  bool unitsRead = true;
  QVector<DeviceData> devices;
  // The newest value of each history series (none on the first reading).
  QVector<QPair<QString, double>> series;
  Totals totals;
  Pressure pressure;
  Available available;
  // Monotonic ms of the reading.
  double time = 0;
  QString error;
};

using SnapshotPtr = std::shared_ptr<const Snapshot>;
using MemoryPatch = QHash<int, qint64>;
Q_DECLARE_METATYPE(SnapshotPtr)
Q_DECLARE_METATYPE(MemoryPatch)
Q_DECLARE_METATYPE(QVector<WindowInfo>)
