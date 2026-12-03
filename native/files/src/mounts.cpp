#include "mounts.h"

#include <QUrl>

#include <cstring>

#include <gio/gio.h>
#include <gio/gunixmounts.h>

namespace {

Mounts *self = nullptr;

// Tied to its own instance: a reload can make the next one before this one
// goes, and the monitor is shared.
void changed(GVolumeMonitor *, gpointer, gpointer data) {
  static_cast<Mounts *>(data)->refresh();
}

QString iconName(GIcon *icon) {
  if (!icon || !G_IS_THEMED_ICON(icon)) return {};
  const gchar *const *names = g_themed_icon_get_names(G_THEMED_ICON(icon));
  return names && names[0] ? QString::fromUtf8(names[0]) : QString();
}

QString kindOf(const QString &uri, const QString &icon) {
  const QString scheme = QUrl(uri).scheme();
  if (scheme == "mtp" || scheme == "gphoto2" || scheme == "afc" || icon.contains("phone")) return QStringLiteral("phone");
  if (scheme == "smb" || scheme == "sftp" || scheme == "ftp" || scheme == "ftps" || scheme == "dav" || scheme == "davs"
      || scheme == "nfs" || scheme == "afp" || scheme == "ssh")
    return QStringLiteral("network");
  return QStringLiteral("other");
}

// The names of the fstab lines gvfs shows (x-gvfs-show, as karchy writes for
// every disk it mounts): gvfs can list such a line as a volume of its own,
// without a drive or a device, beside the disk's own. Settings › Storage
// lists those disks already.
QSet<QString> fstabNames() {
  QSet<QString> names;
  GList *points = g_unix_mount_points_get(nullptr);
  for (GList *l = points; l; l = l->next) {
    char *name = g_unix_mount_point_guess_name(static_cast<GUnixMountPoint *>(l->data));
    names.insert(QString::fromUtf8(name));
    g_free(name);
  }
  g_list_free_full(points, reinterpret_cast<GDestroyNotify>(g_unix_mount_point_free));
  return names;
}

// A volume that udisks backs is a disk Settings › Storage already lists.
bool isDisk(GVolume *v) {
  char *dev = g_volume_get_identifier(v, G_VOLUME_IDENTIFIER_KIND_UNIX_DEVICE);
  const bool disk = dev && QString::fromUtf8(dev).startsWith("/dev/") && !QString::fromUtf8(dev).startsWith("/dev/bus/");
  g_free(dev);
  return disk;
}

struct ConnectCtx {
  QString location;
  GMountOperation *op;
};

// GMountOperation's own handler runs after a connected one and answers
// "unhandled" at once, which gvfs takes as a refused password: the window
// answers instead, so the default is stopped.
void askPassword(GMountOperation *op, const char *message, const char *user, const char *domain, GAskPasswordFlags flags, gpointer) {
  g_signal_stop_emission_by_name(op, "ask-password");
  if (!self) { g_mount_operation_reply(op, G_MOUNT_OPERATION_ABORTED); return; }
  QVariantMap q;
  q["kind"] = QStringLiteral("password");
  q["message"] = QString::fromUtf8(message ? message : "");
  q["user"] = QString::fromUtf8(user ? user : "");
  q["domain"] = QString::fromUtf8(domain ? domain : "");
  q["needUser"] = bool(flags & G_ASK_PASSWORD_NEED_USERNAME);
  q["needDomain"] = bool(flags & G_ASK_PASSWORD_NEED_DOMAIN);
  q["needPassword"] = bool(flags & G_ASK_PASSWORD_NEED_PASSWORD);
  q["anonymousAllowed"] = bool(flags & G_ASK_PASSWORD_ANONYMOUS_SUPPORTED);
  q["canRemember"] = bool(flags & G_ASK_PASSWORD_SAVING_SUPPORTED);
  self->ask(op, q);
}

void askQuestion(GMountOperation *op, const char *message, const char **choices, gpointer) {
  g_signal_stop_emission_by_name(op, "ask-question");
  if (!self) { g_mount_operation_reply(op, G_MOUNT_OPERATION_ABORTED); return; }
  QVariantMap q;
  q["kind"] = QStringLiteral("choice");
  q["message"] = QString::fromUtf8(message ? message : "");
  QStringList list;
  for (int i = 0; choices && choices[i]; ++i) list << QString::fromUtf8(choices[i]);
  q["choices"] = list;
  self->ask(op, q);
}

GMountOperation *newOperation() {
  GMountOperation *op = g_mount_operation_new();
  g_signal_connect(op, "ask-password", G_CALLBACK(askPassword), nullptr);
  g_signal_connect(op, "ask-question", G_CALLBACK(askQuestion), nullptr);
  return op;
}

void mounted(GObject *source, GAsyncResult *res, gpointer data) {
  auto *ctx = static_cast<ConnectCtx *>(data);
  GError *err = nullptr;
  bool ok = g_file_mount_enclosing_volume_finish(G_FILE(source), res, &err);
  QString error;
  // gvfs-smb reports a refused password as G_IO_ERROR_FAILED with the
  // system's "Permission denied" in its message, not as PERMISSION_DENIED.
  const bool denied = !ok && err && (g_error_matches(err, G_IO_ERROR, G_IO_ERROR_PERMISSION_DENIED)
    || (err->domain == G_IO_ERROR && strstr(err->message, "Permission denied")));
  if (!ok && err && qEnvironmentVariableIsSet("KARCHY_FILES_PROFILE"))
    qWarning("files: mount failed: %s %d %s", g_quark_to_string(err->domain), err->code, err->message);
  if (!ok && g_error_matches(err, G_IO_ERROR, G_IO_ERROR_ALREADY_MOUNTED)) ok = true;
  else if (!ok && g_error_matches(err, G_IO_ERROR, G_IO_ERROR_FAILED_HANDLED)) error = QStringLiteral("canceled");
  else if (!ok && err) error = QString::fromUtf8(err->message);
  if (err) g_error_free(err);
  if (self) self->finishConnect(ctx->location, ok, error, denied);
  g_object_unref(ctx->op);
  delete ctx;
}

void volumeMountDone(GObject *source, GAsyncResult *res, gpointer data) {
  auto *ctx = static_cast<ConnectCtx *>(data);
  GError *err = nullptr;
  const bool ok = g_volume_mount_finish(G_VOLUME(source), res, &err);
  QString error = !ok && err ? QString::fromUtf8(err->message) : QString();
  if (err) g_error_free(err);
  QString location = ctx->location;
  if (ok) {
    if (GMount *m = g_volume_get_mount(G_VOLUME(source))) {
      GFile *root = g_mount_get_root(m);
      char *p = g_file_get_path(root);
      char *u = g_file_get_uri(root);
      location = QString::fromUtf8(p ? p : u);
      g_free(p);
      g_free(u);
      g_object_unref(root);
      g_object_unref(m);
    }
  }
  if (self) {
    self->refresh();
    Q_EMIT self->volumeMounted(ctx->location, location, ok, error);
  }
  g_object_unref(ctx->op);
  delete ctx;
}

void spaceRead(GObject *source, GAsyncResult *res, gpointer data) {
  auto *uri = static_cast<QString *>(data);
  GFileInfo *info = g_file_query_filesystem_info_finish(G_FILE(source), res, nullptr);
  QVariantMap space;
  if (info) {
    const quint64 size = g_file_info_get_attribute_uint64(info, G_FILE_ATTRIBUTE_FILESYSTEM_SIZE);
    if (size > 0) {
      space["size"] = double(size);
      space["free"] = double(g_file_info_get_attribute_uint64(info, G_FILE_ATTRIBUTE_FILESYSTEM_FREE));
    }
    g_object_unref(info);
  }
  if (self) self->setSpace(*uri, space);
  delete uri;
}

struct UnmountCtx {
  QString location;
  GMountOperation *op;
  ~UnmountCtx() { if (op) g_object_unref(op); }
};

void unmounted(GObject *source, GAsyncResult *res, gpointer data) {
  auto *ctx = static_cast<UnmountCtx *>(data);
  GError *err = nullptr;
  bool ok = g_mount_unmount_with_operation_finish(G_MOUNT(source), res, &err);
  if (!ok && err && g_error_matches(err, G_IO_ERROR, G_IO_ERROR_NOT_SUPPORTED)) ok = false;
  QString error = !ok && err ? QString::fromUtf8(err->message) : QString();
  if (err) g_error_free(err);
  if (self) Q_EMIT self->disconnected(ctx->location, ok, error);
  delete ctx;
}

void ejected(GObject *source, GAsyncResult *res, gpointer data) {
  auto *ctx = static_cast<UnmountCtx *>(data);
  GError *err = nullptr;
  const bool ok = g_mount_eject_with_operation_finish(G_MOUNT(source), res, &err);
  QString error = !ok && err ? QString::fromUtf8(err->message) : QString();
  if (err) g_error_free(err);
  if (self) Q_EMIT self->disconnected(ctx->location, ok, error);
  delete ctx;
}

}

Mounts::Mounts(QObject *parent) : QObject(parent) {
  self = this;
  m_monitor = g_volume_monitor_get();
  for (const char *sig : {"mount-added", "mount-removed", "mount-changed", "volume-added", "volume-removed", "volume-changed"})
    g_signal_connect(m_monitor, sig, G_CALLBACK(changed), this);
  refresh();
}

Mounts::~Mounts() {
  if (self == this) self = nullptr;
  for (auto *op : std::as_const(m_requests)) g_mount_operation_reply(op, G_MOUNT_OPERATION_ABORTED);
  if (m_monitor) {
    g_signal_handlers_disconnect_by_data(m_monitor, this);
    g_object_unref(m_monitor);
  }
}

void Mounts::refresh() {
  QVariantList out;
  QSet<QString> seen;
  GList *mounts = g_volume_monitor_get_mounts(m_monitor);
  for (GList *l = mounts; l; l = l->next) {
    GMount *m = G_MOUNT(l->data);
    GFile *root = g_mount_get_root(m);
    char *uri = g_file_get_uri(root);
    char *path = g_file_get_path(root);
    const QString u = QString::fromUtf8(uri);
    GVolume *vol = g_mount_get_volume(m);
    // Kernel mounts (disks, USB drives, kept shares) are Settings › Storage's.
    const bool native = u.startsWith("file://");
    const bool skip = g_mount_is_shadowed(m) || native || (vol && isDisk(vol));
    if (!skip) {
      GIcon *icon = g_mount_get_icon(m);
      char *name = g_mount_get_name(m);
      QVariantMap p;
      p["name"] = QString::fromUtf8(name);
      p["uri"] = u;
      p["location"] = u;
      p["path"] = path ? QString::fromUtf8(path) : QString();
      p["icon"] = iconName(icon);
      p["kind"] = kindOf(u, p["icon"].toString());
      p["server"] = QUrl(u).host();
      p["mounted"] = true;
      p["canUnmount"] = bool(g_mount_can_unmount(m));
      p["canEject"] = bool(g_mount_can_eject(m));
      seen.insert(u);
      if (m_space.contains(u)) p["space"] = m_space.value(u);
      else if (!m_asking.contains(u)) {
        m_asking.insert(u);
        g_file_query_filesystem_info_async(root, G_FILE_ATTRIBUTE_FILESYSTEM_SIZE "," G_FILE_ATTRIBUTE_FILESYSTEM_FREE,
          G_PRIORITY_DEFAULT, nullptr, spaceRead, new QString(u));
      }
      out << p;
      g_free(name);
      if (icon) g_object_unref(icon);
    }
    if (vol) g_object_unref(vol);
    g_free(uri);
    g_free(path);
    g_object_unref(root);
  }
  g_list_free_full(mounts, g_object_unref);

  // Phones and cameras plugged in but not opened yet.
  const QSet<QString> fstabList = fstabNames();
  GList *volumes = g_volume_monitor_get_volumes(m_monitor);
  for (GList *l = volumes; l; l = l->next) {
    GVolume *v = G_VOLUME(l->data);
    GMount *m = g_volume_get_mount(v);
    if (m) { g_object_unref(m); continue; }
    if (isDisk(v)) continue;
    GDrive *drive = g_volume_get_drive(v);
    if (drive) g_object_unref(drive);
    else {
      char *volumeName = g_volume_get_name(v);
      const bool fstab = fstabList.contains(QString::fromUtf8(volumeName));
      g_free(volumeName);
      if (fstab) continue;
    }
    GIcon *icon = g_volume_get_icon(v);
    char *name = g_volume_get_name(v);
    GFile *activation = g_volume_get_activation_root(v);
    char *uri = activation ? g_file_get_uri(activation) : nullptr;
    QVariantMap p;
    p["name"] = QString::fromUtf8(name);
    p["uri"] = QString::fromUtf8(uri ? uri : "");
    p["location"] = QString::fromUtf8(name);
    p["icon"] = iconName(icon);
    p["kind"] = kindOf(p["uri"].toString(), p["icon"].toString());
    p["mounted"] = false;
    p["canUnmount"] = false;
    p["canEject"] = bool(g_volume_can_eject(v));
    out << p;
    g_free(uri);
    if (activation) g_object_unref(activation);
    g_free(name);
    if (icon) g_object_unref(icon);
  }
  g_list_free_full(volumes, g_object_unref);

  // A share that went away is asked again when it comes back.
  for (auto it = m_space.begin(); it != m_space.end();)
    it = seen.contains(it.key()) ? std::next(it) : m_space.erase(it);

  if (out == m_places) return;
  m_places = out;
  Q_EMIT placesChanged();
}

void Mounts::connectTo(const QString &location) {
  GFile *f = g_file_new_for_commandline_arg(location.toUtf8().constData());
  auto *ctx = new ConnectCtx{location, newOperation()};
  g_file_mount_enclosing_volume(f, G_MOUNT_MOUNT_NONE, ctx->op, nullptr, mounted, ctx);
  g_object_unref(f);
}

void Mounts::mountVolume(const QString &nameOrUri) {
  GList *volumes = g_volume_monitor_get_volumes(m_monitor);
  for (GList *l = volumes; l; l = l->next) {
    GVolume *v = G_VOLUME(l->data);
    char *name = g_volume_get_name(v);
    const bool match = QString::fromUtf8(name) == nameOrUri;
    g_free(name);
    if (!match) continue;
    auto *ctx = new ConnectCtx{nameOrUri, newOperation()};
    g_volume_mount(v, G_MOUNT_MOUNT_NONE, ctx->op, nullptr, volumeMountDone, ctx);
    g_list_free_full(volumes, g_object_unref);
    return;
  }
  g_list_free_full(volumes, g_object_unref);
  // Gone between the list and the click: said, so nothing waits on it.
  Q_EMIT volumeMounted(nameOrUri, QString(), false, QStringLiteral("“%1” isn't connected anymore.").arg(nameOrUri));
}

void Mounts::disconnect(const QString &location, bool eject) {
  GFile *f = g_file_new_for_commandline_arg(location.toUtf8().constData());
  GMount *m = g_file_find_enclosing_mount(f, nullptr, nullptr);
  g_object_unref(f);
  if (!m) { Q_EMIT disconnected(location, false, QStringLiteral("It isn't connected.")); return; }
  GMountOperation *op = newOperation();
  if (eject && g_mount_can_eject(m))
    g_mount_eject_with_operation(m, G_MOUNT_UNMOUNT_NONE, op, nullptr, ejected, new UnmountCtx{location, op});
  else
    g_mount_unmount_with_operation(m, G_MOUNT_UNMOUNT_NONE, op, nullptr, unmounted, new UnmountCtx{location, op});
  g_object_unref(m);
}

void Mounts::ask(GMountOperation *op, const QVariantMap &question) {
  const int id = m_nextRequest++;
  g_object_ref(op);
  m_requests.insert(id, op);
  QVariantMap q = question;
  q["request"] = id;
  Q_EMIT asked(q);
}

void Mounts::answer(int request, const QVariantMap &f) {
  GMountOperation *op = m_requests.take(request);
  if (!op) return;
  if (f.contains("choice")) {
    g_mount_operation_set_choice(op, f.value("choice").toInt());
  } else {
    if (f.value("anonymous").toBool()) g_mount_operation_set_anonymous(op, TRUE);
    else {
      g_mount_operation_set_username(op, f.value("user").toString().toUtf8().constData());
      if (f.contains("domain")) g_mount_operation_set_domain(op, f.value("domain").toString().toUtf8().constData());
      g_mount_operation_set_password(op, f.value("password").toString().toUtf8().constData());
    }
    const QString r = f.value("remember").toString();
    g_mount_operation_set_password_save(op, r == "always" ? G_PASSWORD_SAVE_PERMANENTLY
      : r == "session" ? G_PASSWORD_SAVE_FOR_SESSION : G_PASSWORD_SAVE_NEVER);
  }
  g_mount_operation_reply(op, G_MOUNT_OPERATION_HANDLED);
  g_object_unref(op);
}

void Mounts::abort(int request) {
  GMountOperation *op = m_requests.take(request);
  if (!op) return;
  g_mount_operation_reply(op, G_MOUNT_OPERATION_ABORTED);
  g_object_unref(op);
}

void Mounts::finishConnect(const QString &location, bool ok, const QString &error, bool denied) {
  refresh();
  Q_EMIT connected(location, ok, error, denied);
}

void Mounts::setSpace(const QString &uri, const QVariantMap &space) {
  m_asking.remove(uri);
  m_space.insert(uri, space);
  refresh();
}
