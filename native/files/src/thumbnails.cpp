#include "thumbnails.h"

#include <QCoreApplication>
#include <QCryptographicHash>
#include <QDBusConnection>
#include <QDBusPendingCallWatcher>
#include <QDBusPendingReply>
#include <QDir>
#include <QFile>
#include <QtEndian>
#include <QFileInfo>
#include <QHash>
#include <QImageReader>
#include <QImageWriter>
#include <QMimeDatabase>
#include <QMutex>
#include <QPointer>
#include <QSaveFile>
#include <QSet>
#include <QStandardPaths>
#include <QThreadPool>
#include <QTimer>
#include <QUrl>
#include <functional>

namespace {

QThreadPool *pool() {
  // Two threads: thumbnails fill in while the listing threads stay free.
  // First asked for on the image loader's thread: no parent of the GUI's.
  static QThreadPool *p = [] {
    auto *t = new QThreadPool;
    t->setMaxThreadCount(2);
    return t;
  }();
  return p;
}

const QSet<QByteArray> &readable() {
  static const QSet<QByteArray> set = [] {
    QSet<QByteArray> s;
    for (const auto &m : QImageReader::supportedMimeTypes()) s.insert(m);
    return s;
  }();
  return set;
}

QString cacheRoot() { return QStandardPaths::writableLocation(QStandardPaths::GenericCacheLocation) + "/thumbnails"; }

QString flavorFor(int size) {
  return size <= 128 ? QStringLiteral("normal") : size <= 256 ? QStringLiteral("large") : QStringLiteral("x-large");
}

int flavorSize(const QString &flavor) { return flavor == "normal" ? 128 : flavor == "large" ? 256 : 512; }

QString cachePath(const QString &uri, const QString &flavor) {
  const QByteArray md5 = QCryptographicHash::hash(uri.toUtf8(), QCryptographicHash::Md5).toHex();
  return cacheRoot() + '/' + flavor + '/' + QString::fromLatin1(md5) + ".png";
}

QImage loadScaled(const QString &file, const QSize &want) {
  QImageReader r(file);
  r.setAutoTransform(true);
  QSize s = r.size();
  if (s.isValid() && want.isValid() && (s.width() > want.width() || s.height() > want.height())) {
    s.scale(want, Qt::KeepAspectRatio);
    r.setScaledSize(s);
  }
  return r.read();
}

// A PNG's tEXt value for `key`, read from its chunks. Not QImageReader's
// text(): it splits keys at the first colon, so "Thumb::MTime" comes back as
// "Thumb" and no cached thumbnail would ever match.
QByteArray pngText(const QString &path, const QByteArray &key) {
  QFile f(path);
  if (!f.open(QIODevice::ReadOnly) || f.read(8) != QByteArray("\x89PNG\r\n\x1a\n", 8)) return {};
  for (;;) {
    const QByteArray head = f.read(8);
    if (head.size() < 8) return {};
    const quint32 length = qFromBigEndian<quint32>(head.constData());
    const QByteArray type = head.mid(4, 4);
    if (type == "IEND") return {};
    if (type != "tEXt" || length > (1u << 20)) {
      if (!f.skip(qint64(length) + 4)) return {};
      continue;
    }
    const QByteArray body = f.read(length);
    f.skip(4);
    const int nul = body.indexOf('\0');
    if (nul > 0 && body.left(nul) == key) return body.mid(nul + 1);
  }
}

// A cached thumbnail is current when it names the file's modification time.
QImage fromCache(const QString &uri, qint64 mtime, const QSize &want) {
  const int size = qMax(want.width(), want.height());
  QStringList flavors{flavorFor(size), QStringLiteral("large"), QStringLiteral("x-large"), QStringLiteral("normal")};
  flavors.removeDuplicates();
  for (const auto &f : flavors) {
    if (flavorSize(f) < size && f != flavors.last()) continue;
    const QString path = cachePath(uri, f);
    if (!QFileInfo::exists(path)) continue;
    // Seconds, which tumbler 4.20 writes with a fraction ("1796048031.85").
    if (qint64(pngText(path, "Thumb::MTime").toDouble()) != mtime) continue;
    QImage img = loadScaled(path, want);
    if (!img.isNull()) return img;
  }
  return {};
}

void writeCache(const QImage &img, const QString &uri, qint64 mtime, qint64 bytes, const QString &flavor) {
  const QString path = cachePath(uri, flavor);
  // The cache's folders are the person's alone (the thumbnail spec).
  const QString dir = QFileInfo(path).absolutePath();
  QDir().mkpath(dir);
  QFile::setPermissions(dir, QFileDevice::ReadOwner | QFileDevice::WriteOwner | QFileDevice::ExeOwner);
  QImage out = img;
  out.setText("Thumb::URI", uri);
  out.setText("Thumb::MTime", QString::number(mtime));
  out.setText("Thumb::Size", QString::number(bytes));
  out.setText("Software", "karchy files");
  QSaveFile f(path);
  if (!f.open(QIODevice::WriteOnly)) return;
  f.setPermissions(QFileDevice::ReadOwner | QFileDevice::WriteOwner);
  QImageWriter w(&f, "png");
  if (w.write(out)) f.commit();
}

}

namespace thumbs {

// tumbler on the session bus. Lives on the GUI thread; responses ask it and
// are called back when their file is ready or failed.
class Tumbler : public QObject {
  Q_OBJECT
public:
  static Tumbler *get() {
    // First asked for on whichever thread (the QML type loader's, or the
    // image loader's): it lives on the GUI thread, where its D-Bus calls
    // and replies run.
    static Tumbler *t = [] {
      auto *x = new Tumbler(nullptr);
      x->moveToThread(qApp->thread());
      return x;
    }();
    return t;
  }

  // Ask for `uri` (of `mime`) in `flavor`; `done(true)` once the cache has it.
  void request(const QString &uri, const QString &mime, const QString &flavor, std::function<void(bool)> done) {
    QMetaObject::invokeMethod(this, [=, this] {
      if (!m_ready) {
        m_waiting.push_back([=, this](bool up) { if (up) request(uri, mime, flavor, done); else done(false); });
        start();
        return;
      }
      if (!m_supported.contains(mime)) { done(false); return; }
      m_pending[uri].push_back(done);
      if (m_pending[uri].size() > 1) return;
      QDBusMessage queue = call(QStringLiteral("Queue"));
      queue << QStringList{uri} << QStringList{mime} << flavor << QStringLiteral("foreground") << 0u;
      QDBusConnection::sessionBus().asyncCall(queue);
      // A thumbnailer that never answers doesn't keep the icon waiting; the
      // timer is this request's, so it can't end a later one for the file.
      const quint64 serial = ++m_serial[uri];
      QTimer::singleShot(15000, this, [this, uri, serial] { if (m_serial.value(uri) == serial) finish(uri, false); });
    }, Qt::QueuedConnection);
  }

private:
  explicit Tumbler(QObject *parent) : QObject(parent) {}

  static QDBusMessage call(const QString &method) {
    return QDBusMessage::createMethodCall(QStringLiteral("org.freedesktop.thumbnails.Thumbnailer1"),
      QStringLiteral("/org/freedesktop/thumbnails/Thumbnailer1"), QStringLiteral("org.freedesktop.thumbnails.Thumbnailer1"),
      method);
  }

  // Plain messages, no QDBusInterface: tumbler is started by the first call
  // (D-Bus activation), and an interface that introspects it while it starts
  // can fail and stay failed. A failed GetSupported is asked again next time.
  void start() {
    if (m_starting) return;
    m_starting = true;
    auto bus = QDBusConnection::sessionBus();
    if (!m_connected) {
      m_connected = bus.connect(QStringLiteral("org.freedesktop.thumbnails.Thumbnailer1"),
        QStringLiteral("/org/freedesktop/thumbnails/Thumbnailer1"), QStringLiteral("org.freedesktop.thumbnails.Thumbnailer1"),
        QStringLiteral("Ready"), this, SLOT(onReady(uint, QStringList)));
      bus.connect(QStringLiteral("org.freedesktop.thumbnails.Thumbnailer1"),
        QStringLiteral("/org/freedesktop/thumbnails/Thumbnailer1"), QStringLiteral("org.freedesktop.thumbnails.Thumbnailer1"),
        QStringLiteral("Error"), this, SLOT(onError(uint, QStringList, int, QString)));
    }
    auto *w = new QDBusPendingCallWatcher(bus.asyncCall(call(QStringLiteral("GetSupported")), 30000), this);
    connect(w, &QDBusPendingCallWatcher::finished, this, [this, w] {
      QDBusPendingReply<QStringList, QStringList> r = *w;
      w->deleteLater();
      m_starting = false;
      const auto waiting = std::exchange(m_waiting, {});
      if (!r.isValid()) {
        // No thumbnails this time; the next icon asks again.
        for (auto &f : waiting) f(false);
        return;
      }
      for (const auto &m : r.argumentAt<1>()) m_supported.insert(m);
      m_ready = true;
      for (auto &f : waiting) f(true);
    });
  }

  void finish(const QString &uri, bool ok) {
    const auto callbacks = m_pending.take(uri);
    for (const auto &cb : callbacks) cb(ok);
  }

public Q_SLOTS:
  void onReady(uint, const QStringList &uris) {
    for (const auto &u : uris) finish(u, true);
  }
  // Files tumbler can't make a thumbnail of: their icon stays, at once.
  void onError(uint, const QStringList &uris, int, const QString &) {
    for (const auto &u : uris) finish(u, false);
  }

private:
  bool m_starting = false;
  bool m_ready = false;
  bool m_connected = false;
  QSet<QString> m_supported;
  QHash<QString, QList<std::function<void(bool)>>> m_pending;
  QHash<QString, quint64> m_serial;
  QList<std::function<void(bool)>> m_waiting;
};

}

namespace {

using thumbs::Tumbler;

class Response : public QQuickImageResponse {
public:
  Response(const QString &id, const QSize &size) : m_size(size.isValid() ? size : QSize(128, 128)) {
    const QString plain = id.section('?', 0, 0);
    m_path = QUrl::fromPercentEncoding(plain.toUtf8());
    QPointer<Response> self(this);
    pool()->start([self, this] { if (self) run(); });
  }

  QQuickTextureFactory *textureFactory() const override {
    return QQuickTextureFactory::textureFactoryForImage(m_image);
  }
  QString errorString() const override { return m_image.isNull() ? QStringLiteral("no thumbnail") : QString(); }

private:
  void run() {
    QFileInfo fi(m_path);
    if (!fi.isFile()) return done();
    m_uri = QUrl::fromLocalFile(m_path).toString(QUrl::FullyEncoded);
    m_mtime = fi.lastModified().toSecsSinceEpoch();
    // The cache's own files are never thumbnailed again.
    if (m_path.startsWith(cacheRoot())) return done();
    m_image = fromCache(m_uri, m_mtime, m_size);
    if (!m_image.isNull()) return done();
    const QString mime = QMimeDatabase().mimeTypeForFile(fi, QMimeDatabase::MatchExtension).name();
    if (readable().contains(mime.toUtf8()) && fi.size() < 200 * 1024 * 1024) {
      const QString flavor = flavorFor(qMax(m_size.width(), m_size.height()));
      const int edge = flavorSize(flavor);
      QImage img = loadScaled(m_path, QSize(edge, edge));
      if (!img.isNull()) {
        writeCache(img, m_uri, m_mtime, fi.size(), flavor);
        m_image = img.size().width() > m_size.width() || img.size().height() > m_size.height()
          ? img.scaled(m_size, Qt::KeepAspectRatio, Qt::SmoothTransformation) : img;
      }
      return done();
    }
    QPointer<Response> self(this);
    const QString flavor = flavorFor(qMax(m_size.width(), m_size.height()));
    Tumbler::get()->request(m_uri, mime, flavor, [self](bool ok) {
      if (!self) return;
      if (!ok) { self->done(); return; }
      pool()->start([self] {
        if (!self) return;
        self->m_image = fromCache(self->m_uri, self->m_mtime, self->m_size);
        self->done();
      });
    });
  }

  void done() { Q_EMIT finished(); }

  QString m_path, m_uri;
  qint64 m_mtime = 0;
  QSize m_size;
  QImage m_image;
};

}

ThumbnailProvider::ThumbnailProvider() { Tumbler::get(); }

QQuickImageResponse *ThumbnailProvider::requestImageResponse(const QString &id, const QSize &requestedSize) {
  return new Response(id, requestedSize);
}

#include "thumbnails.moc"
