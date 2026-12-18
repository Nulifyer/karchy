#!/usr/bin/env python3
"""/usr/lib/karchy/disk-manage's rules without a disk or a bus (D-376): what
an approved caller can send it, and what it judges a volume to be.
tests/disk-manage.sh proves the changes themselves on a VM's disks.

  requests   argument attacks a hostile program could send through pkexec:
             each ends in exit 64 (no request this takes) or in a refusal of
             the name, and never reaches the bus (the bus here fails the test)
  volumes    the Disks logic over a made-up udisks objects table: in_use,
             can and is_volume for a system partition, a data partition,
             LUKS locked and open, LVM, RAID, a btrfs pool member and its
             copy, swap, a disk with partitions, an extended partition and a
             loop device

Run: python3 tests/disk-manage-rules.py [repository]
"""
import contextlib
import fcntl
import importlib.machinery
import importlib.util
import io
import os
import sys
import tempfile
import threading
import time
import types

REPO = os.path.realpath(sys.argv[1] if len(sys.argv) > 1 else os.path.join(os.path.dirname(__file__), ".."))
HELPER = os.path.join(REPO, "system/storage/disk-manage")
fails = 0


def check(name, got, want):
    global fails
    if got == want:
        print(f"ok   {name}")
    else:
        print(f"FAIL {name}: got {got!r}, want {want!r}")
        fails = 1


# ------------------------------------------------- a gi without a bus

class BusTouched(Exception):
    pass


class Variant:
    def __init__(self, signature, value):
        self.signature, self.value = signature, value

    def unpack(self):
        return self.value


def no_bus(*_):
    raise BusTouched("the bus was reached")


gi = types.ModuleType("gi")
repository = types.ModuleType("gi.repository")
repository.GLib = types.SimpleNamespace(Variant=Variant, Error=type("GLibError", (Exception,), {}))
repository.Gio = types.SimpleNamespace(bus_get_sync=no_bus, BusType=types.SimpleNamespace(SYSTEM=1),
                                       DBusCallFlags=types.SimpleNamespace(NONE=0, ALLOW_INTERACTIVE_AUTHORIZATION=1))
gi.repository = repository
sys.modules["gi"] = gi
sys.modules["gi.repository"] = repository

loader = importlib.machinery.SourceFileLoader("disk_manage", HELPER)
spec = importlib.util.spec_from_loader("disk_manage", loader)
dm = importlib.util.module_from_spec(spec)
loader.exec_module(dm)


# ------------------------------------------------------------- requests

def request(argv, stdin=b""):
    """(exit status, stderr) of disk-manage run with argv, as pkexec would."""
    err = io.StringIO()
    old = sys.argv, sys.stdin
    sys.argv = ["disk-manage", *argv]
    sys.stdin = io.TextIOWrapper(io.BytesIO(stdin))
    try:
        with contextlib.redirect_stderr(err):
            dm.run()
        code = 0
    except SystemExit as stop:
        code = stop.code
    except BusTouched:
        code = "bus"
    finally:
        sys.argv, sys.stdin = old
    return code, err.getvalue()


V = "/dev/sdb1"
D = "/dev/sdb"
long = "a" * 5000
hostile_devices = ["", " ", "-h", "--help", "--", "sdb1", "/etc/fstab", "/dev/../etc/shadow", "/dev/sdb1/../../etc",
                   "/dev/sd b", "/dev/sdb\n", "/dev/sdb;id", "/dev/sdb$(id)", "/dev/*", "/dev/sd?", "/dev/sdb\x00x",
                   "/dev/" + long, "dev/sdb", "//dev/sdb", "/devices/sdb"]
for device in hostile_devices:
    for argv in (["admin", device], ["sizes", device], ["format", device, "btrfs", "x"], ["rename", device, "x"],
                 ["delete", device], ["resize", device, "1048576"], ["erase", device, "ext4", "x"],
                 ["create", device, "1048576", "1048576", "btrfs", "x"]):
        check(f"{argv[0]} of the device {device[:30]!r}", request(argv)[0], 64)
for argv in ([], ["List"], ["list", "x"], ["--help"], ["format"], ["format", V], ["format", V, "btrfs"],
             ["format", V, "btrfs", "x", "y"], ["format", V, "zfs", "x"], ["format", V, "vfat", "x"],
             ["format", V, "BTRFS", "x"], ["format", V, "-t", "x"], ["format", V, "btrfs", "x", "encrypt", "more"],
             ["format", V, "btrfs", "x", "password"], ["resize", V, "1048576", "encrypt"],
             ["create", D, "0x10", "1048576", "btrfs", "x"], ["create", D, "-1", "1048576", "btrfs", "x"],
             ["create", D, "1048576", "1e9", "btrfs", "x"], ["create", D, "1048576", "", "btrfs", "x"],
             ["create", D, "1048576", "9" * 20, "btrfs", "x"], ["create", D, " 1", "1048576", "btrfs", "x"],
             ["resize", V, "1.5"], ["resize", V, "+1"], ["resize", V, "1 2"], ["resize", V, long],
             ["rename", V], ["rename", V, "x", "y"], ["delete", V, "x"], ["admin", D, "x"], ["sizes"],
             ["erase", D, "fat32"], ["unlock", V], ["mount", V]):
    check(f"the request {' '.join(argv)[:60]!r}", request(argv)[0], 64)
for kind in ("exfat", "ntfs", "fat32"):
    check(f"an encrypted {kind} volume", request(["format", V, kind, "X", "encrypt"], b"secret\n")[0], 64)
check("a password that isn't UTF-8", request(["format", V, "btrfs", "x", "encrypt"], b"\xff\xfe\n")[0], 64)
check("an empty password", request(["format", V, "btrfs", "x", "encrypt"], b"\n"), (1, "password\t\n"))

# Names are judged before the bus too: one line on stderr, the word first.
for kind, name, word in (("btrfs", "", "name"), ("btrfs", " ", "name"), ("btrfs", " x", "name"), ("btrfs", "x ", "name"),
                         ("btrfs", "a\nb", "name"), ("btrfs", "a\tb", "name"), ("btrfs", "a\x1bb", "name"),
                         ("btrfs", "a\x7fb", "name"), ("btrfs", "a/b", "nameCharacters"), ("ext4", "a" * 17, "nameLong"),
                         ("ext4", "ä" * 9, "nameLong"), ("exfat", "a" * 12, "nameLong"), ("fat32", "TWELVE CHARS", "nameLong"),
                         ("fat32", "a+b", "nameCharacters"), ("fat32", "ä", "nameCharacters"), ("ntfs", "a:b", "nameCharacters"),
                         ("exfat", "a*b", "nameCharacters"), ("btrfs", long, "nameLong"), ("ntfs", "--new-serial", "nameStart"),
                         ("btrfs", "-", "nameStart"), ("ext4", "-L", "nameStart"), ("exfat", "--help", "nameStart"),
                         ("fat32", "-X", "nameStart")):
    for verb in (["format", V], ["erase", D], ["create", D, "1048576", "1048576"]):
        code, said = request([*verb, kind, name])
        check(f"{verb[0]} named {name[:20]!r} on {kind}", (code, said.split("\t")[0]), (1, word))

check("a hyphen inside a name", dm.check_name("ntfs", "a-b"), None)
# A rename is judged once the volume's file system is known.
for kind in ("btrfs", "ext4", "exfat", "ntfs", "vfat"):
    try:
        dm.check_name(kind, "--new-serial")
        check(f"rename on {kind} to --new-serial", "taken", "nameStart")
    except dm.Refused as refused:
        check(f"rename on {kind} to --new-serial", refused.word, "nameStart")

# What passes the request is looked up on the bus, and only then.
check("a whole request reaches the bus", request(["format", V, "btrfs", "Data"])[0], "bus")
check("list reaches the bus", request(["list"])[0], "bus")


# A caller's low limits (pkexec hands them on) are lifted before anything is done.
import resource  # noqa: E402
for limit, low in ((resource.RLIMIT_CPU, 30), (resource.RLIMIT_FSIZE, 4096), (resource.RLIMIT_DATA, 1 << 32),
                   (resource.RLIMIT_AS, 1 << 33), (resource.RLIMIT_NOFILE, 64)):
    resource.setrlimit(limit, (low, resource.getrlimit(limit)[1]))
dm.lift_limits()
check("the caller's low limits are lifted",
      [resource.getrlimit(limit)[0] == resource.getrlimit(limit)[1] for limit in
       (resource.RLIMIT_CPU, resource.RLIMIT_FSIZE, resource.RLIMIT_DATA, resource.RLIMIT_AS, resource.RLIMIT_NOFILE)], [True] * 5)
check("…and what has no ceiling is unlimited", resource.getrlimit(resource.RLIMIT_CPU)[1] != resource.RLIM_INFINITY
      or resource.getrlimit(resource.RLIMIT_CPU)[0] == resource.RLIM_INFINITY, True)


# ------------------------------------------------------------- volumes

def text_bytes(value):
    return value.encode() + b"\0"


class Table:
    """A made-up udisks: build blocks and drives, then judge them."""

    def __init__(self):
        self.objects = {}
        self.holders_of = {}
        self.members = {}
        self.calls = []

    def drive(self, name, optical=False):
        path = f"/org/freedesktop/UDisks2/drives/{name}"
        self.objects[path] = {"Drive": {"Optical": optical, "MediaCompatibility": ["optical_cd"] if optical else []}}
        return path

    def block(self, name, drive="/", size=10 << 30, kind="", usage="", uuid="", label="", table=None, offset=0,
              mounts=(), swap=None, encrypted=False, backing="/", container=False, contained=False, ptable=False,
              part_uuid="", part_name="", part_type="", read_only=False, system=True, configuration=()):
        path = f"/org/freedesktop/UDisks2/block_devices/{name}"
        device = f"/dev/{name}"
        o = {"Block": {"Device": text_bytes(device), "PreferredDevice": text_bytes(device), "Drive": drive, "Size": size,
                       "IdType": kind, "IdUsage": usage, "IdUUID": uuid, "IdLabel": label, "ReadOnly": read_only,
                       "HintSystem": system, "CryptoBackingDevice": backing, "Configuration": list(configuration),
                       "Symlinks": [text_bytes(f"/dev/disk/by-uuid/{uuid}")] if uuid else []}}
        if table:
            o["Partition"] = {"Table": table, "Offset": offset, "Size": size, "IsContainer": container,
                              "IsContained": contained, "UUID": part_uuid, "Name": part_name, "Type": part_type}
        if ptable:
            o["PartitionTable"] = {"Type": "gpt"}
        if mounts or kind in ("btrfs", "ext4", "ntfs", "exfat", "vfat"):
            o["Filesystem"] = {"MountPoints": [text_bytes(m) for m in mounts]}
        if swap is not None:
            o["Swapspace"] = {"Active": swap}
        if encrypted:
            o["Encrypted"] = {}
        self.objects[path] = o
        return path

    def disks(self):
        table = self

        class Fake(dm.Disks):
            def __init__(self):
                self.objects = table.objects
                self.blocks = {p: o for p, o in self.objects.items() if "Block" in o}

            def read(self):
                pass

            def holders(self, path):
                return table.holders_of.get(self.name(path), [])

            def member(self, path):
                return table.members.get(self.name(path), "")

            def resize_flags(self, kind):
                return dm.OFFLINE_GROW | dm.ONLINE_GROW if kind in ("btrfs", "ext4") else 0

            def call(self, path, interface, method, signature, *args):
                table.calls.append((self.name(path), interface, method))
                return ()

        return Fake()


G = 1 << 30
t = Table()
# The system disk: EFI, the system, swap in use.
sda = t.block("sda", drive=t.drive("system"), size=500 * G, ptable=True)
efi = t.block("sda1", table=sda, offset=1 << 20, size=G, kind="vfat", mounts=["/boot"], part_type="c12a7328-f81f-11d2-ba4b-00a0c93ec93b")
root = t.block("sda2", table=sda, offset=2 * G, size=400 * G, kind="btrfs", uuid="root", mounts=["/", "/home"])
swap = t.block("sda3", table=sda, offset=402 * G, size=8 * G, kind="swap", swap=True)
# A data disk: a mounted data partition, an idle one, swap not in use, a
# locked LUKS volume, an open one, a volume the system has opened, an
# extended partition with one inside.
sdb = t.block("sdb", drive=t.drive("data"), size=2000 * G, ptable=True)
data = t.block("sdb1", table=sdb, offset=1 << 20, size=100 * G, kind="btrfs", uuid="data", label="Data", mounts=["/mnt/Data"])
idle = t.block("sdb2", table=sdb, offset=101 * G, size=100 * G, kind="ext4", uuid="idle")
spare_swap = t.block("sdb3", table=sdb, offset=201 * G, size=8 * G, kind="swap", swap=False)
locked = t.block("sdb4", table=sdb, offset=210 * G, size=100 * G, kind="crypto_LUKS", usage="crypto", uuid="luks-l", encrypted=True)
opened = t.block("sdb5", table=sdb, offset=310 * G, size=100 * G, kind="crypto_LUKS", usage="crypto", uuid="luks-o", encrypted=True)
inside = t.block("dm-0", size=100 * G - (16 << 20), kind="ext4", uuid="inner", mounts=["/run/media/ada/Inner"], backing=opened)
t.holders_of["sdb5"] = ["dm-0"]
home_crypt = t.block("sdb6", table=sdb, offset=410 * G, size=100 * G, kind="crypto_LUKS", usage="crypto", uuid="luks-h", encrypted=True)
home_inside = t.block("dm-1", size=100 * G, kind="ext4", uuid="home", mounts=["/home/ada"], backing=home_crypt)
t.holders_of["sdb6"] = ["dm-1"]
extended = t.block("sdb7", table=sdb, offset=600 * G, size=200 * G, container=True)
logical = t.block("sdb8", table=sdb, offset=601 * G, size=100 * G, kind="ntfs", uuid="nt", contained=True)
# LVM and RAID members, and a partition something else is built on.
sdc = t.block("sdc", drive=t.drive("lvm"), size=1000 * G, ptable=True)
lvm = t.block("sdc1", table=sdc, offset=1 << 20, size=100 * G, kind="LVM2_member", usage="raid")
raid = t.block("sdc2", table=sdc, offset=101 * G, size=100 * G, kind="linux_raid_member", usage="raid")
built_on = t.block("sdc3", table=sdc, offset=201 * G, size=100 * G, kind="ext4", uuid="bcache-ish")
t.holders_of["sdc3"] = ["bcache0"]
# A btrfs pool over two disks, and a copy of a filesystem on two more.
sdd = t.block("sdd", drive=t.drive("pool1"), size=100 * G, kind="btrfs", uuid="pool")
sde = t.block("sde", drive=t.drive("pool2"), size=100 * G, kind="btrfs", uuid="pool")
t.members.update(sdd="m1", sde="m2")
sdf = t.block("sdf", drive=t.drive("copy1"), size=100 * G, kind="btrfs", uuid="copy")
sdg = t.block("sdg", drive=t.drive("copy2"), size=100 * G, kind="btrfs", uuid="copy")
t.members.update(sdf="c1", sdg="c1")
# Not disks: a loop device, a logical volume, a CD.
loop = t.block("loop0", size=G, kind="ext4", uuid="loop")
lv = t.block("dm-2", size=G, kind="ext4", uuid="lv")
cd = t.block("sr0", drive=t.drive("cd", optical=True), size=G, kind="iso9660")
disks = t.disks()

for name, path, used in (("the EFI partition (/boot)", efi, True), ("the system partition (/)", root, True),
                         ("swap in use", swap, True), ("a data partition under /mnt", data, False),
                         ("an idle partition", idle, False), ("swap not in use", spare_swap, False),
                         ("a locked LUKS volume", locked, False), ("an open LUKS volume under /run/media", opened, False),
                         ("LUKS the system opened for /home", home_crypt, True), ("what is inside it", home_inside, True),
                         ("an LVM member", lvm, True), ("a RAID member", raid, True),
                         ("a partition the kernel built on", built_on, True), ("a btrfs pool member", sdd, True),
                         ("the pool's other member", sde, True), ("a copy of a btrfs filesystem", sdf, False),
                         ("a logical partition", logical, False)):
    check(f"in_use: {name}", disks.in_use(path), used)

for name, path, volume in (("a partition", idle, True), ("a logical partition", logical, True),
                           ("an extended partition", extended, False), ("a disk with partitions", sdb, False),
                           ("a disk that is one volume", sdf, True), ("a loop device", loop, False),
                           ("a logical volume", lv, False), ("a CD", cd, False), ("what is inside open LUKS", inside, False)):
    check(f"is_volume: {name}", disks.is_volume(path), volume)

for name, path, can in (("the system partition", root, []), ("swap in use", swap, []),
                        ("a data partition", data, ["rename", "resize", "format", "delete"]),
                        ("an idle ext4 partition", idle, ["rename", "resize", "format", "delete"]),
                        ("swap not in use", spare_swap, ["format", "delete"]),
                        ("a locked LUKS volume", locked, ["format", "delete"]),
                        ("an open LUKS volume", opened, ["rename", "resize", "format", "delete"]),
                        ("LUKS the system opened", home_crypt, []), ("an LVM member", lvm, []), ("a RAID member", raid, []),
                        ("a pool member", sdd, []), ("a copy of a btrfs filesystem", sdf, ["rename", "format"]),
                        ("an NTFS logical partition", logical, ["rename", "format", "delete"]),
                        ("an extended partition", extended, []), ("a loop device", loop, []), ("a CD", cd, []),
                        ("a disk with partitions", sdb, [])):
    check(f"can: {name}", disks.can(path), can)

check("disk_in_use: the system disk", disks.disk_in_use(sda), True)
check("disk_in_use: a disk with a volume the system opened", disks.disk_in_use(sdb), True)
check("disk_in_use: a disk of a pool", disks.disk_in_use(sdd), True)
check("disk_in_use: a copy's disk", disks.disk_in_use(sdf), False)
check("disks: no CD, loop device or logical volume", sorted(disks.name(p) for p in disks.disks()),
      ["sda", "sdb", "sdc", "sdd", "sde", "sdf", "sdg"])
check("find: a device by its name", disks.find("/dev/sdb2"), idle)
with contextlib.suppress(dm.Refused):
    disks.find("/dev/nothing")
    check("find: a device udisks doesn't know", "found", "refused")


# ---------------------------------------------------------- /etc/fstab

scratch = tempfile.mkdtemp(prefix="disk-manage-rules-")
dm.FSTAB = os.path.join(scratch, "fstab")
dm.LOCK = os.path.join(scratch, "lock")


class Work(dm.Work):
    """disk-manage's Work as root, with the programs it runs recorded and /etc/fstab's ownership not asked of a test's file."""

    answers = {}

    def run(self, *command, env=None):
        self.ran.append(" ".join(command))
        return types.SimpleNamespace(returncode=0, stdout=self.answers.get(command[0], ""), stderr="")

    def write_fstab(self, lines):
        with open(dm.FSTAB, "w") as file:
            file.write("".join(lines))


def work_on(table):
    work = Work.__new__(Work)
    work.ran = []
    work.disks, work.root, work.uid = table.disks(), True, os.getuid()
    work.person = types.SimpleNamespace(pw_name="ada", pw_gid=os.getgid())
    return work


def fstab(*lines):
    with open(dm.FSTAB, "w") as file:
        file.write("".join(line + "\n" for line in lines))


def by_hand(work, path):
    try:
        work.by_hand(path)
        return "kept to"
    except dm.Refused as refused:
        return f"{refused.word} {refused.detail}"


f = Table()
fdisk = f.block("vdb", drive=f.drive("spare"), size=500 * G, ptable=True)
games = f.block("vdb1", table=fdisk, offset=1 << 20, size=100 * G, kind="ext4", uuid="1a2b", label="My Disk",
                part_uuid="9f8e", part_name="Games")
vault = f.block("vdb2", table=fdisk, offset=101 * G, size=100 * G, kind="crypto_LUKS", usage="crypto", uuid="c0de",
                encrypted=True, configuration=[("crypttab", {"name": b"vault", "device": b"UUID=c0de",
                                                             "passphrase-path": b"/etc/cryptsetup-keys.d/luks-c0de.key"})])
other = f.block("vdb3", table=fdisk, offset=201 * G, size=100 * G, kind="btrfs", uuid="0th3r", label="Other")
work = work_on(f)
for line, path, want in (
        ("PARTLABEL=Games /srv/games ext4 defaults 0 2", games, "byHand /srv/games"),
        ("PARTUUID=9F8E /srv/games ext4 defaults 0 2", games, "byHand /srv/games"),
        ("LABEL=My\\040Disk /srv/my ext4 defaults 0 2", games, "byHand /srv/my"),
        ('LABEL="My\\040Disk" /srv/my ext4 defaults 0 2', games, "byHand /srv/my"),
        ('UUID="1A2B" /srv/u ext4 defaults 0 2', games, "byHand /srv/u"),
        ("/dev/vdb1 /srv/d ext4 defaults 0 2", games, "byHand /srv/d"),
        ("/dev/mapper/vault /srv/vault ext4 defaults 0 2", vault, "byHand /srv/vault"),
        ("/dev/disk/by-id/dm-name-vault /srv/vault ext4 defaults 0 2", vault, "byHand /srv/vault"),
        ("# PARTLABEL=Games /srv/games ext4 defaults 0 2", games, "kept to"),
        ("PARTLABEL=Games /srv/games ext4 defaults 0 2", other, "kept to"),
        ("/dev/mapper/vault /srv/vault ext4 defaults 0 2", games, "kept to"),
        ("LABEL=My\\040Disk /srv/my ext4 defaults 0 2", other, "kept to"),
        ("UUID=1a2b /mnt/Games ext4 nofail,x-gvfs-show 0 2 # karchy-data-disk", games, "kept to")):
    fstab("UUID=root / btrfs defaults 0 0", line)
    check(f"by_hand: {line[:48]!r} for {f.objects[path]['Block']['Device'][:-1].decode()}", by_hand(work, path), want)
fstab("UUID=root / btrfs defaults 0 0", "UUID=1A2B /mnt/Games ext4 nofail 0 2 # karchy-data-disk")
check("kept: karchy's line, whatever case its UUID is in", (work.kept(games) or "").split()[:2], ["UUID=1A2B", "/mnt/Games"])
check("kept: not another volume's", work.kept(other), None)

# A copy of a volume (dd: the same UUID on another device) keeps what it
# shares when the volume is formatted or deleted: the fstab line, its
# monthly check, the key file and udisks' tear-down of its crypttab line.
c = Table()
cdisk = c.block("vdb", drive=c.drive("one"), size=500 * G, ptable=True)
copy_disk = c.block("vdc", drive=c.drive("two"), size=500 * G, ptable=True)
key = [("crypttab", {"name": b"luks-lk", "passphrase-path": b"/etc/cryptsetup-keys.d/luks-lk.key"})]
lone_key = [("crypttab", {"name": b"luks-solo", "passphrase-path": b"/etc/cryptsetup-keys.d/luks-solo.key"})]
original = c.block("vdb1", table=cdisk, offset=1 << 20, size=100 * G, kind="btrfs", uuid="dup")
c.block("vdc1", table=copy_disk, offset=1 << 20, size=100 * G, kind="btrfs", uuid="dup")
c.members.update(vdb1="d1", vdc1="d1")
locked_original = c.block("vdb2", table=cdisk, offset=101 * G, size=100 * G, kind="crypto_LUKS", usage="crypto", uuid="lk",
                          encrypted=True, configuration=key)
c.block("vdc2", table=copy_disk, offset=101 * G, size=100 * G, kind="crypto_LUKS", usage="crypto", uuid="lk",
        encrypted=True, configuration=key)
lone = c.block("vdb3", table=cdisk, offset=201 * G, size=100 * G, kind="btrfs", uuid="solo")
lone_locked = c.block("vdb4", table=cdisk, offset=301 * G, size=100 * G, kind="crypto_LUKS", usage="crypto", uuid="solo-luks",
                      encrypted=True, configuration=lone_key)
work = work_on(c)
check("twins: a dd copy", [work.disks.name(p) for p in work.disks.twins(original)], ["vdc1"])
check("twins: none", work.disks.twins(lone), [])
lines = ["UUID=root / btrfs defaults 0 0\n", "UUID=dup /mnt/Data btrfs nofail 0 0 # karchy-data-disk\n",
         "UUID=solo /mnt/Solo btrfs nofail 0 0 # karchy-data-disk\n"]
fstab(*[line.rstrip("\n") for line in lines])
check("a copy: no tear-down", work.tear_down(original), {})
check("a copy: its key isn't burnt", work.take_down(locked_original), [])
work.take_down(original)
check("a copy: its fstab line stays", open(dm.FSTAB).readlines(), lines)
check("a copy: its monthly check stays", [r for r in work.ran if "btrfs-scrub" in r], [])
check("no copy: udisks tears down", list(work.tear_down(lone)), ["tear-down"])
check("no copy: its key is burnt", work.take_down(lone_locked), ["/etc/cryptsetup-keys.d/luks-solo.key"])
work.take_down(lone)
check("no copy: its fstab line goes", open(dm.FSTAB).readlines(), lines[:2])
check("no copy: its monthly check goes", [r for r in work.ran if "btrfs-scrub" in r],
      ["/usr/bin/systemctl disable --now btrfs-scrub@mnt-Solo.timer"])

# kept-storage's lock is held from the read of /etc/fstab to its rename, so a
# line kept-storage writes meanwhile stays.
fstab("UUID=root / btrfs defaults 0 0")
held, release = threading.Event(), threading.Event()


def kept_storage():
    with open(dm.LOCK, "a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        held.set()
        release.wait()
        with open(dm.FSTAB, "a") as file:
            file.write("//nas/share /mnt/share cifs nofail 0 0 # karchy-kept-mount\n")


other_change = threading.Thread(target=kept_storage)
other_change.start()
held.wait()
threading.Timer(0.3, release.set).start()
started = time.monotonic()
work.change_fstab(lambda lines: lines + ["UUID=new /mnt/New btrfs nofail 0 0 # karchy-data-disk\n"])
other_change.join()
check("the lock: disk-manage waits for kept-storage's change", time.monotonic() - started >= 0.25, True)
check("the lock: and keeps the line written meanwhile", [line.split()[1] for line in open(dm.FSTAB)], ["/", "/mnt/share", "/mnt/New"])
dm.LOCK_WAIT = 1
with open(dm.LOCK, "a") as lock:
    fcntl.flock(lock, fcntl.LOCK_EX)
    try:
        work.change_fstab(lambda lines: [])
        check("the lock: held too long", "changed", "storageBusy")
    except dm.Refused as refused:
        check("the lock: held too long", refused.word, "storageBusy")
check("the lock: …and nothing changed", len(open(dm.FSTAB).readlines()), 3)
os.symlink(os.path.join(scratch, "elsewhere"), os.path.join(scratch, "link"))
dm.LOCK = os.path.join(scratch, "link")
try:
    work.change_fstab(lambda lines: [])
    check("the lock: a link in its place isn't followed", "followed", "refused")
except OSError:
    check("the lock: a link in its place isn't followed", os.path.exists(os.path.join(scratch, "elsewhere")), False)
dm.LOCK = os.path.join(scratch, "lock")

# A new internal volume karchy keeps: its top folder is the person's who made
# it, a standard user too (kept-storage's disk-access is an administrator's),
# and as open as asked. The mount here is a folder of the test's.
def acl(path):
    try:
        return os.getxattr(path, "system.posix_acl_default")
    except OSError:
        return None


for access, mode, default in (("everyone", 0o777, dm.EVERYONE_ACL), ("me", 0o700, None)):
    top = os.path.join(scratch, f"mnt-{access}")
    Work.answers = {"/usr/bin/karchy-disk-fstab": f"UUID=new{access} {top} btrfs nofail 0 0 # karchy-data-disk\n"}
    work.ran = []
    fstab("UUID=root / btrfs defaults 0 0")
    os.mkdir(top, 0o755)
    try:
        os.setxattr(top, "system.posix_acl_default", dm.EVERYONE_ACL)
        os.removexattr(top, "system.posix_acl_default")
    except OSError:
        print(f"skip keep() for {access}: this file system has no ACLs")
        continue
    kept_it = work.keep(original, "Data", access)
    info = os.stat(top)
    check(f"keep for {access}: kept, its top folder the person's", (kept_it, info.st_uid, info.st_gid),
          (True, os.getuid(), os.getgid()))
    check(f"keep for {access}: its mode", oct(info.st_mode & 0o7777), oct(mode))
    check(f"keep for {access}: its default ACL", acl(top), default)
    check(f"keep for {access}: kept-storage isn't asked", [r for r in work.ran if "kept-storage" in r], [])
Work.answers = {}
link = os.path.join(scratch, "top-link")
os.symlink(scratch, link)
try:
    work.give_top(link, "everyone")
    check("give_top: a link where the folder was isn't followed", "followed", "refused")
except OSError:
    check("give_top: a link where the folder was isn't followed", oct(os.stat(scratch).st_mode & 0o777) != "0o777", True)

sys.exit(fails)
