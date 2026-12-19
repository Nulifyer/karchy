#pragma once

#include <QByteArray>
#include <QSet>

// Which folders under a folder are on its own drive, for a walk through it
// (Disk usage, search): what the mount table names as another device is
// another drive, a USB stick, a share or /proc, and isn't opened at all, as
// opening one can wait for a server (an automount). Subvolumes of the same
// btrfs filesystem (/ and /home) are one device there and the same drive.
namespace Drive {

// The mounts that aren't `root`'s own drive, by folder.
struct Mounts {
  QSet<QByteArray> others;
};
Mounts mountsFor(const QByteArray &root);

// A read-only btrfs subvolume: a snapshot. Its files are the ones already
// found where they are now.
bool isSnapshot(int fd);

// Whether `path` is `folder` or in it.
bool under(const QByteArray &path, const QByteArray &folder);

}
