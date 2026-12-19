#include "drive.h"

#include <QFile>
#include <QHash>

#include <linux/btrfs.h>
#include <sys/ioctl.h>

namespace {

QByteArray unescaped(const QByteArray &s) {
  QByteArray out;
  for (int i = 0; i < s.size(); ++i) {
    if (s[i] == '\\' && i + 3 < s.size()) {
      bool ok = false;
      const int c = s.mid(i + 1, 3).toInt(&ok, 8);
      if (ok) { out += char(c); i += 3; continue; }
    }
    out += s[i];
  }
  return out;
}

}

namespace Drive {

bool under(const QByteArray &path, const QByteArray &folder) {
  return path == folder || folder == "/" || (path.startsWith(folder) && path.size() > folder.size() && path[folder.size()] == '/');
}

Mounts mountsFor(const QByteArray &root) {
  Mounts m;
  QFile f(QStringLiteral("/proc/self/mountinfo"));
  if (!f.open(QIODevice::ReadOnly)) return m;
  // The last mount on a folder is the one seen there.
  QHash<QByteArray, QByteArray> device;
  QByteArray own;
  int longest = -1;
  for (const auto &line : f.readAll().split('\n')) {
    const auto parts = line.split(' ');
    if (parts.size() < 5) continue;
    const QByteArray point = unescaped(parts[4]);
    device.insert(point, parts[2]);
    if (under(root, point) && point.size() >= longest) { longest = point.size(); own = parts[2]; }
  }
  for (auto it = device.begin(); it != device.end(); ++it)
    if (it.value() != own) m.others.insert(it.key());
  return m;
}

bool isSnapshot(int fd) {
  __u64 flags = 0;
  return ioctl(fd, BTRFS_IOC_SUBVOL_GETFLAGS, &flags) == 0 && (flags & BTRFS_SUBVOL_RDONLY);
}

}
