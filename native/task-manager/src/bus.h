#pragma once

#include <QDBusConnection>
#include <QMutex>
#include <QObject>
#include <QPointer>
#include <QThreadPool>
#include <functional>
#include <memory>

// Reaching D-Bus without waiting on it. Qt connects to a bus the first time
// it is asked for one, and waits for the bus to answer; a bus that hangs
// would hang whoever asked. So the first ask happens on a thread of this
// pool, and the answer comes back to the asking object's own thread. After
// that, every call is asynchronous.
namespace kt {

QThreadPool *busPool();

// Lets a pool thread post to an object that may be deleted meanwhile: the
// object's destructor calls clear(), and post() drops the call after that.
class Guard {
public:
  explicit Guard(QObject *target) : m_target(target) {}
  void clear() {
    QMutexLocker lock(&m_mutex);
    m_target = nullptr;
  }
  template <typename F> void post(F &&f) {
    QMutexLocker lock(&m_mutex);
    if (m_target) QMetaObject::invokeMethod(m_target, std::forward<F>(f), Qt::QueuedConnection);
  }

private:
  QMutex m_mutex;
  QObject *m_target;
};

// Connects to the system bus (system true) or this person's session bus on
// a pool thread, then calls done(connection) on guard's object's thread.
// The connection may not be connected (no bus): done checks isConnected().
void whenBus(bool system, std::shared_ptr<Guard> guard, std::function<void(QDBusConnection)> done);

} // namespace kt
