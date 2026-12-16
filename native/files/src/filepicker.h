#pragma once

#include <QDBusMessage>
#include <QHash>
#include <QObject>
#include <QVariant>
#include <QtQml/qqmlregistration.h>

class FilePickerAdaptor;
class QDBusServiceWatcher;

// Files as the Open and Save dialog of other apps (D-207). Apps ask the
// desktop portal; karchy's portal backend (bin/karchy-files-portal) passes
// the request here, on the session bus as org.karchy.FilePicker, while the
// shell runs, and falls back to GTK's dialog when it doesn't.
//
//   Pick(s request) -> (u response, s result)   answered when the person is
//                                               done (0 chosen, 1 canceled)
//   Close(s id)                                 the app gave up waiting
//   signal Accepted(s id)                       sent to the caller alone
//                                               when Pick takes the request
//
// A caller that leaves the bus (an app that quit or crashed during the
// pick; the GTK 3 module calls from inside the app, D-209) takes its
// pickers with it.
//
// `request` and `result` are JSON (the backend turns the portal's types
// into it and back): request { id, kind: "open" | "save" | "savefiles",
// title, app, multiple, directory, acceptLabel, filters: [{ name, rules:
// [{ type: 0 glob | 1 mime, pattern }] }], currentFilter, currentName,
// currentFolder, files, choices: [{ id, label, options: [{ id, label }],
// value }] }; result { uris, choices: [[id, value]], currentFilter }.
class FilePicker : public QObject {
  Q_OBJECT
  QML_ELEMENT
  QML_SINGLETON

  // The name is held: requests come here. Set by the shell's Files service.
  Q_PROPERTY(bool active READ active WRITE setActive NOTIFY activeChanged)

public:
  explicit FilePicker(QObject *parent = nullptr);
  ~FilePicker() override;

  bool active() const { return m_active; }
  void setActive(bool active);

  // The person chose (response 0, with result) or canceled (1).
  Q_INVOKABLE void finish(const QString &id, int response, const QVariantMap &result = {});
  // Still waited for: a window that closes without finishing cancels.
  Q_INVOKABLE bool pending(const QString &id) const { return m_pending.contains(id); }

  // From the adaptor.
  void pick(const QString &json, const QDBusMessage &message);
  void close(const QString &id);

Q_SIGNALS:
  void activeChanged();
  // A request to show: the parsed JSON above.
  void requested(const QString &id, const QVariantMap &request);
  // The app closed its request: the picker goes without an answer.
  void closeRequested(const QString &id);

private:
  void callerLeft(const QString &caller);

  FilePickerAdaptor *m_adaptor = nullptr;
  QDBusServiceWatcher *m_callers = nullptr;
  bool m_active = false;
  QHash<QString, QDBusMessage> m_pending;
};
