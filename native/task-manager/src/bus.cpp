#include "bus.h"

namespace kt {

QThreadPool *busPool() {
  static QThreadPool *pool = [] {
    auto *p = new QThreadPool;
    p->setMaxThreadCount(2);
    p->setExpiryTimeout(5000);
    return p;
  }();
  return pool;
}

void whenBus(bool system, std::shared_ptr<Guard> guard, std::function<void(QDBusConnection)> done) {
  busPool()->start([system, guard, done] {
    QDBusConnection bus = system ? QDBusConnection::systemBus() : QDBusConnection::sessionBus();
    guard->post([bus, done] { done(bus); });
  });
}

} // namespace kt
