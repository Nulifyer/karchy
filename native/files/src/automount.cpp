#include "automount.h"

#include <QPointer>
#include <QStorageInfo>

#include <gio/gio.h>

namespace {

QString deviceOf(GVolume *v) {
  char *dev = g_volume_get_identifier(v, G_VOLUME_IDENTIFIER_KIND_UNIX_DEVICE);
  QString out = dev ? QString::fromUtf8(dev) : QString();
  g_free(dev);
  return out;
}

// The whole disk the volume is on ("/dev/sdb"), which Eject powers off.
QString driveOf(GVolume *v) {
  GDrive *d = g_volume_get_drive(v);
  if (!d) return {};
  char *dev = g_drive_get_identifier(d, G_DRIVE_IDENTIFIER_KIND_UNIX_DEVICE);
  QString out = dev ? QString::fromUtf8(dev) : QString();
  g_free(dev);
  g_object_unref(d);
  return out;
}

QString nameOf(GVolume *v) {
  char *name = g_volume_get_name(v);
  QString out = QString::fromUtf8(name ? name : "");
  g_free(name);
  return out;
}

// A disk udisks backs (not a phone or a camera, which GIO lists too) that
// udisks says to mount when it appears: a removable drive's filesystem or
// encrypted volume, never an internal disk.
bool automountable(GVolume *v) {
  if (!deviceOf(v).startsWith("/dev/") || deviceOf(v).startsWith("/dev/bus/")) return false;
  if (!g_volume_should_automount(v) || !g_volume_can_mount(v)) return false;
  GMount *m = g_volume_get_mount(v);
  if (m) { g_object_unref(m); return false; }
  return true;
}

struct MountCtx {
  QPointer<AutoMount> self;
  GVolume *volume;
  // The device it was asked for: an encrypted volume's changes once unlocked.
  QString device;
  GMountOperation *op;
  bool plugged;
  bool ask;
  bool answered = false;
  ~MountCtx() {
    g_object_unref(volume);
    if (op) {
      g_object_set_data(G_OBJECT(op), "karchy-ctx", nullptr);
      g_object_unref(op);
    }
  }
};

struct AskCtx {
  QPointer<AutoMount> self;
  GVolume *volume;
  bool retry;
  ~AskCtx() { g_object_unref(volume); }
};

// GMountOperation's own handler answers "unhandled" at once; the shell's
// prompt answers instead, so the default is stopped.
void askPassword(GMountOperation *op, const char *, const char *, const char *, GAskPasswordFlags flags, gpointer data) {
  g_signal_stop_emission_by_name(op, "ask-password");
  auto *ctx = static_cast<AskCtx *>(data);
  if (!ctx->self) { g_mount_operation_reply(op, G_MOUNT_OPERATION_ABORTED); return; }
  ctx->self->ask(op, ctx->volume, ctx->retry, flags & G_ASK_PASSWORD_SAVING_SUPPORTED);
}

// udisks' answer to a wrong passphrase, as gvfs passes it on.
bool isWrongPassword(const GError *err) {
  if (!err) return false;
  const QString m = QString::fromUtf8(err->message);
  return m.contains("No key available with this passphrase") || m.contains("Failed to activate device")
    || m.contains("Incorrect passphrase") || m.contains("wrong passphrase", Qt::CaseInsensitive);
}

void mountDone(GObject *source, GAsyncResult *res, gpointer data) {
  auto *ctx = static_cast<MountCtx *>(data);
  GError *err = nullptr;
  bool ok = g_volume_mount_finish(G_VOLUME(source), res, &err);
  if (!ok && g_error_matches(err, G_IO_ERROR, G_IO_ERROR_ALREADY_MOUNTED)) ok = true;
  QString error;
  if (!ok && g_error_matches(err, G_IO_ERROR, G_IO_ERROR_FAILED_HANDLED)) error = QStringLiteral("canceled");
  else if (!ok && err) error = QString::fromUtf8(err->message);
  const bool wrong = !ok && ctx->answered && isWrongPassword(err);
  if (err) g_error_free(err);
  if (ctx->self) ctx->self->finish(ctx->volume, ctx->device, ctx->plugged, ctx->ask, ok, error, wrong);
  delete ctx;
}

void questionAborted(GMountOperation *op, gpointer data) {
  auto *self = static_cast<QPointer<AutoMount> *>(data);
  if (*self) (*self)->questionGone(op);
}

void volumeAddedCb(GVolumeMonitor *, GVolume *volume, gpointer data) {
  static_cast<AutoMount *>(data)->volumeAdded(volume);
}

struct ActiveCtx {
  QPointer<AutoMount> self;
  GVolume *volume;
};

// logind's State for this person: "active" while one of their sessions is
// the one on screen.
void stateRead(GObject *source, GAsyncResult *res, gpointer data) {
  auto *ctx = static_cast<ActiveCtx *>(data);
  GVariant *reply = source ? g_dbus_connection_call_finish(G_DBUS_CONNECTION(source), res, nullptr) : nullptr;
  bool active = true;
  if (reply) {
    GVariant *value = nullptr;
    g_variant_get(reply, "(v)", &value);
    if (value && g_variant_is_of_type(value, G_VARIANT_TYPE_STRING))
      active = QString::fromUtf8(g_variant_get_string(value, nullptr)) == "active";
    if (value) g_variant_unref(value);
    g_variant_unref(reply);
  }
  // Without logind's answer the drive is still opened, as before (D-24).
  if (ctx->self && active && automountable(ctx->volume)) ctx->self->mountVolume(ctx->volume, true, true, false);
  g_object_unref(ctx->volume);
  delete ctx;
}

}

AutoMount::AutoMount(QObject *parent) : QObject(parent) {}

AutoMount::~AutoMount() {
  for (auto *op : std::as_const(m_requests)) {
    g_mount_operation_reply(op, G_MOUNT_OPERATION_ABORTED);
    g_object_unref(op);
  }
  if (m_monitor) {
    g_signal_handlers_disconnect_by_data(m_monitor, this);
    g_object_unref(m_monitor);
  }
  if (m_system) g_object_unref(m_system);
}

void AutoMount::setActive(bool active) {
  if (active == m_active) return;
  m_active = active;
  Q_EMIT activeChanged();
  if (!active) {
    if (m_monitor) g_signal_handlers_disconnect_by_data(m_monitor, this);
    return;
  }
  if (!m_monitor) m_monitor = g_volume_monitor_get();
  if (!m_system) m_system = g_bus_get_sync(G_BUS_TYPE_SYSTEM, nullptr, nullptr);
  g_signal_connect(m_monitor, "volume-added", G_CALLBACK(volumeAddedCb), this);
  // What was plugged in before: mounted without a question, as at sign-in
  // nobody asked for it yet.
  GList *volumes = g_volume_monitor_get_volumes(m_monitor);
  for (GList *l = volumes; l; l = l->next) {
    GVolume *v = G_VOLUME(l->data);
    if (automountable(v)) mountVolume(v, false, false, false);
  }
  g_list_free_full(volumes, g_object_unref);
}

void AutoMount::volumeAdded(GVolume *volume) {
  if (!m_active || !automountable(volume)) return;
  auto *ctx = new ActiveCtx{this, G_VOLUME(g_object_ref(volume))};
  if (!m_system) { stateRead(nullptr, nullptr, ctx); return; }
  g_dbus_connection_call(m_system, "org.freedesktop.login1", "/org/freedesktop/login1/user/self",
    "org.freedesktop.DBus.Properties", "Get", g_variant_new("(ss)", "org.freedesktop.login1.User", "State"),
    G_VARIANT_TYPE("(v)"), G_DBUS_CALL_FLAGS_NONE, 5000, nullptr, stateRead, ctx);
}

void AutoMount::mountVolume(GVolume *volume, bool plugged, bool ask, bool retry) {
  auto *ctx = new MountCtx{this, G_VOLUME(g_object_ref(volume)), deviceOf(volume), nullptr, plugged, ask};
  if (ask) {
    ctx->op = g_mount_operation_new();
    auto *askCtx = new AskCtx{this, G_VOLUME(g_object_ref(ctx->volume)), retry};
    g_signal_connect_data(ctx->op, "ask-password", G_CALLBACK(askPassword), askCtx,
      [](gpointer d, GClosure *) { delete static_cast<AskCtx *>(d); }, GConnectFlags(0));
    auto *guard = new QPointer<AutoMount>(this);
    g_signal_connect_data(ctx->op, "aborted", G_CALLBACK(questionAborted), guard,
      [](gpointer d, GClosure *) { delete static_cast<QPointer<AutoMount> *>(d); }, GConnectFlags(0));
    // The answer marks the mount as answered, so a failure can be told
    // apart as a wrong password.
    g_object_set_data(G_OBJECT(ctx->op), "karchy-ctx", ctx);
  }
  g_volume_mount(volume, G_MOUNT_MOUNT_NONE, ctx->op, nullptr, mountDone, ctx);
}

void AutoMount::finish(GVolume *volume, const QString &device, bool plugged, bool ask, bool ok, const QString &error, bool wrongPassword) {
  // A wrong password asks again, as a login prompt does.
  if (wrongPassword) { mountVolume(volume, plugged, ask, true); return; }
  // Mounted without being asked (at start): only a success is news, and
  // not even that is said.
  if (!ask) return;
  QVariantMap r;
  r["device"] = device;
  r["drive"] = driveOf(volume);
  r["name"] = nameOf(volume);
  r["plugged"] = plugged;
  r["ok"] = ok;
  r["error"] = error;
  if (ok) {
    if (GMount *m = g_volume_get_mount(volume)) {
      GFile *root = g_mount_get_root(m);
      char *path = g_file_get_path(root);
      const QString location = QString::fromUtf8(path ? path : "");
      r["location"] = location;
      // The mount is a local filesystem the kernel just mounted: statfs
      // answers at once.
      if (!location.isEmpty()) r["size"] = double(QStorageInfo(location).bytesTotal());
      char *name = g_mount_get_name(m);
      if (name && *name) r["name"] = QString::fromUtf8(name);
      g_free(name);
      g_free(path);
      g_object_unref(root);
      g_object_unref(m);
    }
  }
  Q_EMIT mounted(r);
}

void AutoMount::unlock(const QString &device) {
  if (!m_monitor) m_monitor = g_volume_monitor_get();
  GList *volumes = g_volume_monitor_get_volumes(m_monitor);
  GVolume *found = nullptr;
  for (GList *l = volumes; l && !found; l = l->next)
    if (deviceOf(G_VOLUME(l->data)) == device) found = G_VOLUME(g_object_ref(l->data));
  g_list_free_full(volumes, g_object_unref);
  if (!found) {
    QVariantMap r;
    r["device"] = device;
    r["plugged"] = false;
    r["ok"] = false;
    r["error"] = QStringLiteral("It isn't connected anymore.");
    Q_EMIT mounted(r);
    return;
  }
  mountVolume(found, false, true, false);
  g_object_unref(found);
}

void AutoMount::ask(GMountOperation *op, GVolume *volume, bool retry, bool canRemember) {
  const int id = m_nextRequest++;
  g_object_ref(op);
  m_requests.insert(id, op);
  QVariantMap q;
  q["request"] = id;
  q["device"] = deviceOf(volume);
  q["name"] = nameOf(volume);
  q["retry"] = retry;
  q["canRemember"] = canRemember;
  Q_EMIT asked(q);
}

void AutoMount::answer(int request, const QString &password, bool remember) {
  GMountOperation *op = m_requests.take(request);
  if (!op) return;
  if (auto *ctx = static_cast<MountCtx *>(g_object_get_data(G_OBJECT(op), "karchy-ctx"))) ctx->answered = true;
  g_mount_operation_set_password(op, password.toUtf8().constData());
  g_mount_operation_set_password_save(op, remember ? G_PASSWORD_SAVE_PERMANENTLY : G_PASSWORD_SAVE_NEVER);
  g_mount_operation_reply(op, G_MOUNT_OPERATION_HANDLED);
  g_object_unref(op);
}

void AutoMount::abort(int request) {
  GMountOperation *op = m_requests.take(request);
  if (!op) return;
  g_mount_operation_reply(op, G_MOUNT_OPERATION_ABORTED);
  g_object_unref(op);
}

void AutoMount::questionGone(GMountOperation *op) {
  for (auto it = m_requests.begin(); it != m_requests.end(); ++it) {
    if (it.value() != op) continue;
    const int id = it.key();
    g_object_unref(it.value());
    m_requests.erase(it);
    Q_EMIT questionClosed(id);
    return;
  }
}
