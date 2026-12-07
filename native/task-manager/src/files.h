#pragma once

#include <QByteArray>
#include <QString>
#include <cstdint>

// Reading the kernel's files without waiting on anything but the file. The
// sampler reads a few thousand small files a second, so these read into a
// buffer the caller keeps, and parse it in place. Every path goes through
// root(): KARCHY_TASK_MANAGER_ROOT, so a test points the whole sampler at a
// tree of fixture files. A file that is missing or can't be read is -1 or
// false, never an exception.
namespace kt {

// The prefix every path is read under: "" on a real computer.
const QByteArray &root();
// root() + path, in a buffer that is reused by the caller.
void rooted(QByteArray &out, const char *path);
void rooted(QByteArray &out, const QByteArray &path);

// The whole file into buf (grown as needed, never shrunk). The length read,
// or -1. buf is NUL-terminated after the content.
qsizetype readFile(const char *path, QByteArray &buf);
// Writes text; "" when it worked, else why not (strerror).
QString writeFile(const char *path, const QByteArray &text);

// The number after `key` in a "key value" or "key: value" listing, as
// /proc/meminfo, memory.stat and cpu.stat are, or -1 when it isn't there.
// The key must start a line.
int64_t field(const char *text, qsizetype len, const char *key);
// The first number in the file, or -1.
int64_t readNumber(const char *path, QByteArray &buf);
// The first line of a file, trimmed, or "".
QString readLine(const char *path, QByteArray &buf);

// systemd's escaping in unit names: \x2d is "-", \x20 a space.
QString unescapeUnit(const QString &name);

} // namespace kt
