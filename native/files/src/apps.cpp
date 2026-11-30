#include "apps.h"

#include <QCollator>
#include <QMimeDatabase>
#include <QSet>
#include <QStandardPaths>

#include <gio/gdesktopappinfo.h>
#include <gio/gio.h>

#include <algorithm>

namespace {

QString iconOf(GAppInfo *app) {
  GIcon *icon = g_app_info_get_icon(app);
  if (!icon) return {};
  if (G_IS_THEMED_ICON(icon)) {
    const char *const *names = g_themed_icon_get_names(G_THEMED_ICON(icon));
    return names && names[0] ? QString::fromUtf8(names[0]) : QString();
  }
  if (G_IS_FILE_ICON(icon)) {
    char *path = g_file_get_path(g_file_icon_get_file(G_FILE_ICON(icon)));
    QString out = path ? QString::fromUtf8(path) : QString();
    g_free(path);
    return out;
  }
  return {};
}

QVariantMap describeApp(GAppInfo *app, bool isDefault = false) {
  QVariantMap m;
  const char *id = g_app_info_get_id(app);
  m["id"] = id ? QString::fromUtf8(id) : QString();
  m["name"] = QString::fromUtf8(g_app_info_get_display_name(app));
  m["icon"] = iconOf(app);
  m["isDefault"] = isDefault;
  m["terminal"] = G_IS_DESKTOP_APP_INFO(app)
    && g_desktop_app_info_get_boolean(G_DESKTOP_APP_INFO(app), "Terminal");
  return m;
}

}

Apps::Apps(QObject *parent) : QObject(parent) {
  // Desktop entries installed or removed, and mimeapps.list rewritten: GIO
  // watches its own folders and says so on this thread's main context.
  m_monitor = g_app_info_monitor_get();
  g_signal_connect(m_monitor, "changed", G_CALLBACK(+[](GAppInfoMonitor *, gpointer data) {
    static_cast<Apps *>(data)->refresh();
  }), this);
  refresh();
}

Apps::~Apps() {
  if (m_monitor) {
    g_signal_handlers_disconnect_by_data(m_monitor, this);
    g_object_unref(m_monitor);
  }
}

void Apps::refresh() {
  GAppInfo *app = g_app_info_get_default_for_type("inode/directory", FALSE);
  const QString id = app && g_app_info_get_id(app) ? QString::fromUtf8(g_app_info_get_id(app)) : QString();
  if (app) g_object_unref(app);
  m_folderApp = id;
  Q_EMIT changed();
}

QVariantMap Apps::defaultFor(const QString &mime) const {
  GAppInfo *app = g_app_info_get_default_for_type(mime.toUtf8().constData(), FALSE);
  if (!app) return {};
  QVariantMap m = describeApp(app, true);
  g_object_unref(app);
  return m;
}

QVariantList Apps::forType(const QString &mime) const {
  const QByteArray type = mime.toUtf8();
  QVariantList out;
  QSet<QString> seen;
  GAppInfo *def = g_app_info_get_default_for_type(type.constData(), FALSE);
  if (def) {
    QVariantMap m = describeApp(def, true);
    seen.insert(m["id"].toString());
    out << m;
    g_object_unref(def);
  }
  auto add = [&](GList *list) {
    for (GList *l = list; l; l = l->next) {
      GAppInfo *app = G_APP_INFO(l->data);
      if (!g_app_info_should_show(app)) continue;
      QVariantMap m = describeApp(app);
      if (seen.contains(m["id"].toString())) continue;
      seen.insert(m["id"].toString());
      out << m;
    }
    g_list_free_full(list, g_object_unref);
  };
  add(g_app_info_get_recommended_for_type(type.constData()));
  add(g_app_info_get_fallback_for_type(type.constData()));
  return out;
}

QVariantList Apps::all() const {
  QList<QVariantMap> apps;
  GList *list = g_app_info_get_all();
  for (GList *l = list; l; l = l->next) {
    GAppInfo *app = G_APP_INFO(l->data);
    if (!g_app_info_should_show(app)) continue;
    apps << describeApp(app);
  }
  g_list_free_full(list, g_object_unref);
  QCollator collator;
  collator.setCaseSensitivity(Qt::CaseInsensitive);
  std::sort(apps.begin(), apps.end(), [&](const QVariantMap &a, const QVariantMap &b) {
    return collator.compare(a["name"].toString(), b["name"].toString()) < 0;
  });
  QVariantList out;
  for (const auto &m : apps) out << m;
  return out;
}

QString Apps::setDefault(const QString &mime, const QString &id) {
  GDesktopAppInfo *app = g_desktop_app_info_new(id.toUtf8().constData());
  if (!app) return QStringLiteral("That app isn't installed any more.");
  GError *err = nullptr;
  const bool ok = g_app_info_set_as_default_for_type(G_APP_INFO(app), mime.toUtf8().constData(), &err);
  QString error;
  if (!ok) error = err ? QString::fromUtf8(err->message) : QStringLiteral("The default couldn't be saved.");
  if (err) g_error_free(err);
  g_object_unref(app);
  return error;
}

bool Apps::installed(const QString &program) const {
  return !QStandardPaths::findExecutable(program).isEmpty();
}

QString Apps::describe(const QString &mime) const {
  if (mime == "inode/directory") return QStringLiteral("Folder");
  QString name = QMimeDatabase().mimeTypeForName(mime).comment();
  if (name.isEmpty()) return QStringLiteral("File");
  name[0] = name[0].toUpper();
  return name;
}
