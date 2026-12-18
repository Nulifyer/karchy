#!/usr/bin/env python3
"""A copy of the person's settings for one agent's screen: their home with
what programs change there kept aside, in a mount namespace that only the
screen's programs are in. Reads go to the person's own files, so it starts
at once; a file is copied the first time a program writes to it.

    layer.py <home> <folder> [<kept>...]

The hidden files and folders of <home> are copied on write, into <folder>.
Everything else in it, and each <kept> folder, stays the person's own: their
projects and documents, and the cache, where the screen keeps its files.
It says "ready" once the copy is in place, then holds the namespace open for
`nsenter` until its input closes, which it does when the keeper ends.
"""

import ctypes
import os
import sys

MS_BIND, MS_REC, MS_PRIVATE = 4096, 1 << 14, 1 << 18
libc = ctypes.CDLL(None, use_errno=True)


def mount(source, target, kind=None, flags=0, data=None):
    if libc.mount(os.fsencode(source), os.fsencode(target), kind and kind.encode(), flags, data and os.fsencode(data)):
        error = ctypes.get_errno()
        raise OSError(error, f"{os.strerror(error)}: {target}")


def main():
    home, folder, kept = os.path.realpath(sys.argv[1]), sys.argv[2], sys.argv[3:]
    uid, gid = os.getuid(), os.getgid()
    os.unshare(os.CLONE_NEWUSER | os.CLONE_NEWNS)
    for name, text in (("setgroups", "deny"), ("uid_map", f"{uid} {uid} 1"), ("gid_map", f"{gid} {gid} 1")):
        with open(f"/proc/self/{name}", "w") as file:
            file.write(text)
    mount("none", "/", flags=MS_REC | MS_PRIVATE)
    for name in ("upper", "work"):
        os.makedirs(f"{folder}/{name}", mode=0o700, exist_ok=True)
    real = os.open(home, os.O_PATH | os.O_DIRECTORY)
    names = [n for n in os.listdir(home) if not n.startswith(".")]
    for path in kept:
        relative = os.path.relpath(os.path.realpath(path), home)
        if not relative.startswith(".."):
            names.append(relative)
    mount("overlay", home, "overlay", data=f"lowerdir={home},upperdir={folder}/upper,workdir={folder}/work,userxattr")
    for name in sorted(set(names), key=lambda n: n.count("/")):
        source = f"/proc/self/fd/{real}/{name}"
        # A link leads to where it points, which is real already or copied.
        if name != "." and not os.path.islink(source) and os.path.lexists(source):
            mount(source, f"{home}/{name}", flags=MS_BIND | MS_REC)
    os.close(real)
    print("ready", flush=True)
    while os.read(0, 1024):
        pass


if __name__ == "__main__":
    try:
        main()
    except OSError as error:
        print(f"{type(error).__name__}: {error}", file=sys.stderr, flush=True)
        sys.exit(1)
