#pragma once

#include <QObject>
#include <QVariant>
#include <QtQml/qqmlregistration.h>

typedef struct _GAppInfoMonitor GAppInfoMonitor;

// The apps that open files, as GIO knows them from the desktop entries and
// mimeapps.list: what opens a type, what else can, and making one the
// default (written to ~/.config/mimeapps.list, the file Settings › Default
// apps and xdg-mime use). Starting an app is the window's: it goes through
// uwsm-app and gtk-launch as the launcher does.
class Apps : public QObject {
  Q_OBJECT
  QML_ELEMENT
  QML_SINGLETON

  // The desktop entry that opens folders ("karchy-files.desktop"), read
  // again whenever the installed apps or the defaults change.
  Q_PROPERTY(QString folderApp READ folderApp NOTIFY changed)

public:
  explicit Apps(QObject *parent = nullptr);
  ~Apps() override;

  QString folderApp() const { return m_folderApp; }

  // { id, name, icon, terminal } of the app that opens `mime`, or {}.
  Q_INVOKABLE QVariantMap defaultFor(const QString &mime) const;
  // The apps that say they open `mime`, the default first, then the
  // recommended ones, then those that open a type it is a kind of. Each
  // { id, name, icon, isDefault }.
  Q_INVOKABLE QVariantList forType(const QString &mime) const;
  // Every app a person would start from the launcher, by name.
  Q_INVOKABLE QVariantList all() const;
  // Makes `id` open `mime` from now on. "" or what went wrong.
  Q_INVOKABLE QString setDefault(const QString &mime, const QString &id);
  // The program is on the PATH (an optional app such as VS Code).
  Q_INVOKABLE bool installed(const QString &program) const;
  // A type in words: "PNG image".
  Q_INVOKABLE QString describe(const QString &mime) const;

Q_SIGNALS:
  void changed();

private:
  void refresh();

  GAppInfoMonitor *m_monitor = nullptr;
  QString m_folderApp;
};
