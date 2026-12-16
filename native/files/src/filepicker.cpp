#include "filepicker.h"

#include <QDBusConnection>
#include <QDBusConnectionInterface>
#include <QDBusServiceWatcher>
#include <QJsonDocument>
#include <QJsonObject>

namespace {
const QString Service = QStringLiteral("org.karchy.FilePicker");
const QString Path = QStringLiteral("/org/karchy/FilePicker");
}

class FilePickerAdaptor : public QObject {
  Q_OBJECT
  Q_CLASSINFO("D-Bus Interface", "org.karchy.FilePicker")

public:
  explicit FilePickerAdaptor(FilePicker *picker) : QObject(picker), m_picker(picker) {}

public Q_SLOTS:
  // Answered later: the reply is sent when the person is done. (QtDBus
  // wants the message after the inputs and before the outputs.)
  Q_SCRIPTABLE uint Pick(const QString &request, const QDBusMessage &message, QString &result) {
    message.setDelayedReply(true);
    m_picker->pick(request, message);
    result.clear();
    return 1;
  }
  Q_SCRIPTABLE void Close(const QString &id) { m_picker->close(id); }

private:
  FilePicker *m_picker;
};

FilePicker::FilePicker(QObject *parent)
    : QObject(parent), m_adaptor(new FilePickerAdaptor(this)),
      m_callers(new QDBusServiceWatcher(this)) {
  m_callers->setConnection(QDBusConnection::sessionBus());
  m_callers->setWatchMode(QDBusServiceWatcher::WatchForUnregistration);
  connect(m_callers, &QDBusServiceWatcher::serviceUnregistered, this, &FilePicker::callerLeft);
}

FilePicker::~FilePicker() {
  // Nobody will answer these now: the apps get their cancel.
  for (auto it = m_pending.begin(); it != m_pending.end(); ++it)
    QDBusConnection::sessionBus().send(it.value().createReply(QVariantList{1u, QString()}));
  setActive(false);
}

void FilePicker::setActive(bool active) {
  if (active == m_active) return;
  m_active = active;
  QDBusConnection bus = QDBusConnection::sessionBus();
  if (active) {
    bus.registerObject(Path, m_adaptor, QDBusConnection::ExportScriptableSlots);
    // A shell started again takes the name over from the one before it.
    bus.interface()->registerService(Service, QDBusConnectionInterface::ReplaceExistingService,
      QDBusConnectionInterface::AllowReplacement);
  } else {
    bus.unregisterObject(Path);
    bus.interface()->unregisterService(Service);
  }
  Q_EMIT activeChanged();
}

void FilePicker::pick(const QString &json, const QDBusMessage &message) {
  const QVariantMap request = QJsonDocument::fromJson(json.toUtf8()).object().toVariantMap();
  const QString id = request.value("id").toString();
  if (id.isEmpty() || m_pending.contains(id)) {
    QDBusConnection::sessionBus().send(message.createReply(QVariantList{1u, QString()}));
    return;
  }
  m_pending.insert(id, message);
  m_callers->addWatchedService(message.service());
  // The pick is taken: a caller that waits only so long for this (the GTK 3
  // module) then waits for the person, however long they take.
  QDBusMessage accepted = QDBusMessage::createTargetedSignal(message.service(), Path, Service, QStringLiteral("Accepted"));
  accepted << id;
  QDBusConnection::sessionBus().send(accepted);
  Q_EMIT requested(id, request);
}

// Nobody is left to answer: its pickers close, with no reply to send.
void FilePicker::callerLeft(const QString &caller) {
  m_callers->removeWatchedService(caller);
  const QStringList ids = m_pending.keys();
  for (const QString &id : ids) {
    if (m_pending.value(id).service() != caller) continue;
    m_pending.remove(id);
    Q_EMIT closeRequested(id);
  }
}

void FilePicker::close(const QString &id) {
  if (!m_pending.contains(id)) return;
  Q_EMIT closeRequested(id);
  finish(id, 1);
}

void FilePicker::finish(const QString &id, int response, const QVariantMap &result) {
  auto it = m_pending.find(id);
  if (it == m_pending.end()) return;
  const QDBusMessage message = it.value();
  m_pending.erase(it);
  const QString json = response == 0 ? QString::fromUtf8(QJsonDocument(QJsonObject::fromVariantMap(result)).toJson(QJsonDocument::Compact)) : QString();
  QDBusConnection::sessionBus().send(message.createReply(QVariantList{uint(response), json}));
}

#include "filepicker.moc"
