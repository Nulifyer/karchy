#include "nvml.h"

#include <dlfcn.h>

namespace nvml {

namespace {
using Device = void *;
struct Utilization {
  unsigned int gpu, memory;
};
struct Memory {
  unsigned long long total, free, used;
};

int (*init)();
int (*byPci)(const char *, Device *);
int (*utilization)(Device, Utilization *);
int (*memoryInfo)(Device, Memory *);
int (*temperature)(Device, int, unsigned int *);
int (*driver)(char *, unsigned int);

bool load() {
  void *lib = dlopen("libnvidia-ml.so.1", RTLD_NOW | RTLD_LOCAL);
  if (!lib) return false;
  init = reinterpret_cast<decltype(init)>(dlsym(lib, "nvmlInit_v2"));
  byPci = reinterpret_cast<decltype(byPci)>(dlsym(lib, "nvmlDeviceGetHandleByPciBusId_v2"));
  utilization = reinterpret_cast<decltype(utilization)>(dlsym(lib, "nvmlDeviceGetUtilizationRates"));
  memoryInfo = reinterpret_cast<decltype(memoryInfo)>(dlsym(lib, "nvmlDeviceGetMemoryInfo"));
  temperature = reinterpret_cast<decltype(temperature)>(dlsym(lib, "nvmlDeviceGetTemperature"));
  driver = reinterpret_cast<decltype(driver)>(dlsym(lib, "nvmlSystemGetDriverVersion"));
  if (!init || !byPci || init() != 0) {
    dlclose(lib);
    return false;
  }
  return true;
}
} // namespace

bool available() {
  static const bool loaded = load();
  return loaded;
}

Reading read(const QString &pciAddress) {
  Reading r;
  if (!available()) return r;
  Device dev = nullptr;
  if (byPci(pciAddress.toLatin1().constData(), &dev) != 0) return r;
  Utilization u;
  if (utilization && utilization(dev, &u) == 0) r.utilization = u.gpu;
  Memory m;
  if (memoryInfo && memoryInfo(dev, &m) == 0) {
    r.memoryUsed = qint64(m.used);
    r.memoryTotal = qint64(m.total);
  }
  unsigned int t = 0;
  if (temperature && temperature(dev, 0, &t) == 0) r.temperature = t;
  return r;
}

QString driverVersion() {
  if (!available() || !driver) return {};
  char buf[96] = {};
  if (driver(buf, sizeof buf) != 0) return {};
  return QString::fromLatin1(buf);
}

} // namespace nvml
