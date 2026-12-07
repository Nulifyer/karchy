#pragma once

#include <QString>

// NVIDIA's management library, opened with dlopen on the first NVIDIA card:
// the proprietary and open drivers give no busy figure in sysfs or DRM
// fdinfo. Absent library or a call that fails: the figure is absent.
namespace nvml {

struct Reading {
  double utilization = -1;
  qint64 memoryUsed = -1, memoryTotal = -1;
  double temperature = -1;
};

// Loads and starts the library once; false when it isn't there.
bool available();
// The card at a PCI address ("0000:09:00.0").
Reading read(const QString &pciAddress);
QString driverVersion();

} // namespace nvml
