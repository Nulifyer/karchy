#include "files.h"

#include <cerrno>
#include <cstdlib>
#include <cstring>
#include <fcntl.h>
#include <unistd.h>

namespace kt {

const QByteArray &root() {
  static const QByteArray value = [] {
    QByteArray r = qgetenv("KARCHY_TASK_MANAGER_ROOT");
    while (r.endsWith('/')) r.chop(1);
    return r;
  }();
  return value;
}

void rooted(QByteArray &out, const char *path) {
  out.clear();
  out.append(root());
  out.append(path);
}

void rooted(QByteArray &out, const QByteArray &path) {
  out.clear();
  out.append(root());
  out.append(path);
}

qsizetype readFile(const char *path, QByteArray &buf) {
  int fd = ::open(path, O_RDONLY | O_CLOEXEC);
  if (fd < 0) return -1;
  if (buf.size() < 4096) buf.resize(4096);
  qsizetype len = 0;
  for (;;) {
    if (len + 1 >= buf.size()) buf.resize(buf.size() * 2);
    ssize_t n = ::read(fd, buf.data() + len, size_t(buf.size() - len - 1));
    if (n < 0) {
      if (errno == EINTR) continue;
      ::close(fd);
      return -1;
    }
    if (n == 0) break;
    len += n;
  }
  ::close(fd);
  buf.data()[len] = 0;
  return len;
}

QString writeFile(const char *path, const QByteArray &text) {
  int fd = ::open(path, O_WRONLY | O_TRUNC | O_CLOEXEC);
  if (fd < 0) return QString::fromLocal8Bit(strerror(errno));
  ssize_t n;
  do n = ::write(fd, text.constData(), size_t(text.size()));
  while (n < 0 && errno == EINTR);
  QString error = n < 0 ? QString::fromLocal8Bit(strerror(errno)) : QString();
  ::close(fd);
  return error;
}

int64_t field(const char *text, qsizetype len, const char *key) {
  const size_t klen = strlen(key);
  const char *p = text, *end = text + len;
  while (p < end) {
    if (size_t(end - p) > klen && memcmp(p, key, klen) == 0) {
      const char *v = p + klen;
      if (*v == ':' || *v == ' ' || *v == '\t' || *v == '=') {
        while (v < end && (*v == ':' || *v == ' ' || *v == '\t' || *v == '=')) v++;
        char *stop = nullptr;
        long long n = strtoll(v, &stop, 10);
        return stop == v ? -1 : n;
      }
    }
    const char *nl = static_cast<const char *>(memchr(p, '\n', size_t(end - p)));
    if (!nl) break;
    p = nl + 1;
  }
  return -1;
}

int64_t readNumber(const char *path, QByteArray &buf) {
  qsizetype len = readFile(path, buf);
  if (len <= 0) return -1;
  char *stop = nullptr;
  long long n = strtoll(buf.constData(), &stop, 10);
  return stop == buf.constData() ? -1 : n;
}

QString readLine(const char *path, QByteArray &buf) {
  qsizetype len = readFile(path, buf);
  if (len <= 0) return {};
  const char *nl = static_cast<const char *>(memchr(buf.constData(), '\n', size_t(len)));
  return QString::fromUtf8(buf.constData(), nl ? nl - buf.constData() : len).trimmed();
}

QString unescapeUnit(const QString &name) {
  if (!name.contains(QLatin1String("\\x"))) return name;
  QString out;
  out.reserve(name.size());
  for (qsizetype i = 0; i < name.size(); i++) {
    if (name[i] == u'\\' && i + 3 < name.size() && name[i + 1] == u'x') {
      bool ok = false;
      int c = name.mid(i + 2, 2).toInt(&ok, 16);
      if (ok) {
        out.append(QChar(c));
        i += 3;
        continue;
      }
    }
    out.append(name[i]);
  }
  return out;
}

} // namespace kt
