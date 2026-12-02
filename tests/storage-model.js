// Settings › Storage's sums and words. Usage: node tests/storage-model.js "$PWD"
const assert = require("assert")
const M = require("./lib/qml-js.js").load(process.argv[2] + "/shell/plugins/settings/StorageModel.js")
const eq = (a, b) => assert.deepStrictEqual(a, b)
const GB = 1e9, MB = 1e6

// Sizes: decimal units, three significant digits, no trailing zeros.
eq(M.bytes(0), "0 B"); eq(M.bytes(999), "999 B"); eq(M.bytes(1000), "1 kB")
eq(M.bytes(1.21e12), "1.2 TB"); eq(M.bytes(819e9), "819 GB"); eq(M.bytes(70.34e9), "70.3 GB")
eq(M.bytes(2.6e9), "2.6 GB"); eq(M.bytes(4e9), "4 GB"); eq(M.bytes(999.6e6), "1 GB"); eq(M.bytes(727e6), "727 MB")
eq(M.bytes(-1), ""); eq(M.bytes("x"), ""); eq(M.bytes(null), "0 B")
eq(M.diskSize(1000204886016), "1 TB"); eq(M.diskSize(42949672960), "43 GB"); eq(M.diskSize(4000787030016), "4 TB")
eq(M.diskSize(500107862016), "500 GB"); eq(M.diskSize(0), "")

// The measured figures. Two files of 10 GB that share everything, stored
// compressed to 4 GB: 20 held, 10 saved by sharing, 6 by compression.
eq(M.figures({ referenced: 20 * GB, uncompressed: 10 * GB, disk: 4 * GB, snapshots: 3 * GB }),
  { files: 20 * GB, stored: 4 * GB, sharing: 10 * GB, overhead: 0, compression: 6 * GB, snapshots: 3 * GB })
// Nothing shared and nothing compressed.
eq(M.figures({ referenced: 5 * GB, uncompressed: 5 * GB, disk: 5 * GB, snapshots: 0 }),
  { files: 5 * GB, stored: 5 * GB, sharing: 0, overhead: 0, compression: 0, snapshots: 0 })
// Partly overwritten extents hold more than the files point at: that is a
// cost, shown apart, and sharing is never negative.
eq(M.figures({ referenced: 4761317261, uncompressed: 5006110605, disk: 5006110605, snapshots: null }),
  { files: 4761317261, stored: 5006110605, sharing: 0, overhead: 244793344, compression: 0, snapshots: null })
// The figures always add up: files = stored + compression + sharing - overhead.
for (const m of [{ referenced: 14138097734, uncompressed: 14007447622, disk: 12220905548, snapshots: 582424066 },
                 { referenced: 100, uncompressed: 300, disk: 200, snapshots: 0 }]) {
  const f = M.figures(m)
  eq(f.files, f.stored + f.compression + f.sharing - f.overhead)
}
// Never a number that was not measured.
eq(M.figures(null), null); eq(M.figures({ uuid: "x", error: "could not be counted" }), null)
eq(M.figures({ referenced: "x", uncompressed: 1, disk: 1 }), null); eq(M.figures({ referenced: -1, uncompressed: 1, disk: 1 }), null)
eq(M.figures({ referenced: 1, uncompressed: 1, disk: 1 }).snapshots, null)
eq(M.figures({ referenced: 1, uncompressed: 1, disk: 1, snapshots: -5 }).snapshots, null)

// The bars share one scale: the longest of the files and the disk.
eq(M.bars({ fsSize: 928 * GB, measured: { referenced: 1210 * GB, uncompressed: 961 * GB, disk: 819 * GB } }),
  { files: 1, stored: 819 / 1210, size: 928 / 1210 })
eq(M.bars({ fsSize: 40 * GB, measured: { referenced: 10 * GB, uncompressed: 10 * GB, disk: 8 * GB } }),
  { files: 0.25, stored: 0.2, size: 1 })
eq(M.bars({ fsSize: 40 * GB, measured: null }), null)
eq(M.bars({ fsSize: 0, measured: { referenced: 0, uncompressed: 0, disk: 0 } }), { files: 0, stored: 0, size: 0 })
// The live figures: the filesystem's own, the newest reading first.
eq(M.live({ fsSize: 4 * GB, fsUsed: 1 * GB, fsAvail: 3 * GB }),
  { size: 4 * GB, used: 1 * GB, data: null, metadata: null, free: 3 * GB, share: 0.25 })
eq(M.live({ fsSize: 0, fsUsed: 5 }), null); eq(M.live({ fsSize: 1, fsUsed: 5, fsAvail: 0 }).share, 1); eq(M.live(null), null)
// btrfs: what is on the disk is its data and metadata, not statfs's figure.
const btrfs = { fsSize: 40 * GB, fsUsed: 8.1 * GB, fsAvail: 31 * GB, onDisk: { data: 7 * GB, metadata: 1 * GB } }
eq(M.live(btrfs), { size: 40 * GB, used: 8 * GB, data: 7 * GB, metadata: 1 * GB, free: 31 * GB, share: 0.2 })
eq(M.liveLine(M.live(btrfs)), "8 GB used of 40 GB · data 7 GB, metadata 1 GB")
eq(M.liveLine(M.live({ fsSize: 4.29 * GB, fsUsed: 1.62 * GB, fsAvail: 2.6 * GB })), "1.6 GB used of 4.3 GB"); eq(M.liveLine(null), "")
// A newer reading replaces the volume's own figures, whole.
eq(M.live(btrfs, { fsSize: 40 * GB, fsUsed: 9 * GB, fsAvail: 30 * GB, onDisk: { data: 8 * GB, metadata: 1 * GB } }).used, 9 * GB)
eq(M.live(btrfs, { fsSize: 40 * GB, fsUsed: 9 * GB, fsAvail: 30 * GB, onDisk: null }).used, 9 * GB)
eq(M.live(btrfs, undefined).used, 8 * GB)
// Figures of the wrong kind are not shown as parts.
eq(M.live({ fsSize: 10, fsUsed: 4, fsAvail: "x", onDisk: { data: "x", metadata: 1 } }), { size: 10, used: 4, data: null, metadata: null, free: null, share: 0.4 })

// Names and where things are.
eq(M.mountsText(["/var/tmp", "/var/cache", "/var/log", "/srv", "/swap", "/home", "/root", "/"]), "/, /home and 6 more")
eq(M.mountsText(["/home", "/"]), "/ and /home"); eq(M.mountsText(["/mnt/big"]), "/mnt/big"); eq(M.mountsText([]), "")
eq(M.mainMount({ mounts: ["/home", "/"] }), "/"); eq(M.mainMount({ mounts: [] }), "")
eq(M.volumeName({ role: "system", label: "karchy" }), "System"); eq(M.volumeName({ role: "boot", label: "EFI" }), "Boot")
eq(M.volumeName({ role: "data", label: "BIG", mounts: ["/mnt/big"] }), "BIG")
eq(M.volumeName({ role: "data", label: null, mounts: ["/run/media/me/1234-ABCD"] }), "1234-ABCD")
eq(M.volumeName({ role: "data", label: null, mounts: [], size: 8 * GB }), "8 GB volume")
eq(M.volumeName({ role: "data", locked: true, label: null, mounts: [] }), "Encrypted volume")
eq(M.volumeDetail({ role: "system", fstype: "btrfs", encrypted: true, mounts: ["/home", "/"] }), "btrfs, encrypted · / and /home")
eq(M.volumeDetail({ role: "boot", fstype: "vfat", mounts: ["/boot"] }), "FAT · /boot")
eq(M.volumeDetail({ role: "data", fstype: "ext4", mounts: [] }), "ext4 · not mounted")
eq(M.volumeDetail({ role: "data", locked: true, mounts: [] }), "encrypted, locked")
eq(M.volumeDetail({ role: "swap", fstype: "swap", mounts: [] }), "swap space")
eq(M.diskTitle({ model: "Samsung SSD 970 EVO Plus 1TB", name: "nvme0n1" }), "Samsung SSD 970 EVO Plus 1TB")
eq(M.diskTitle({ model: "", name: "vda", transport: "virtio" }), "Virtual disk"); eq(M.diskTitle({ model: "", name: "sdb" }), "Disk sdb")
eq(M.diskKind({ transport: "nvme", size: 1000204886016 }), "NVMe, 1 TB"); eq(M.diskKind({ transport: "", size: 8 * GB }), "8 GB")

// Health: only what was measured, and in words. The entry is the measurement's.
eq(M.health({ health: null }), { state: "", text: "", facts: "", details: "" })
// A disk's entry among the ones read: by name, and by serial when both have one.
const read = [{ name: "sda", serial: "A1", health: "good" }, { name: "nvme0n1", serial: "", health: "warning" }]
eq(M.healthFor({ name: "sda", serial: "A1" }, read).health, "good"); eq(M.healthFor({ name: "sda", serial: "B2" }, read), null)
eq(M.healthFor({ name: "sda", serial: "" }, read).health, "good"); eq(M.healthFor({ name: "nvme0n1", serial: "S4" }, read).health, "warning")
eq(M.healthFor({ name: "sdb", serial: "A1" }, read), null); eq(M.healthFor({ name: "sda" }, null), null)
eq(M.health({ health: { name: "nvme0n1", serial: "S4EW", health: "good", problems: [], wear: 3, temperature: 41 } }),
  { state: "good", text: "good", facts: "3% worn, 41 °C", details: "" })
eq(M.health({ health: { health: "good", problems: [], wear: null, temperature: null } }).facts, "")
eq(M.health({ health: { health: "warning", problems: ["reallocated", "pending", "made-up"], wear: null, temperature: 38 } }),
  { state: "warning", text: "warning", facts: "38 °C", details: "Damaged blocks were replaced by spares; blocks are waiting to be replaced. Back up what is on this disk." })
eq(M.health({ health: { health: "asleep", problems: [] } }).text, ""); eq(M.health({ health: { health: "weird", problems: [] } }).state, "unknown")
eq(M.health({ health: { health: "unknown", problems: [], wear: null, temperature: null } }).state, "unknown")

// Times.
eq(M.roughly(30), "a minute"); eq(M.roughly(391), "7 minutes"); eq(M.roughly(3 * 3600 + 600), "3 hours")
eq(M.roughly(3600), "1 hour"); eq(M.roughly(3 * 86400), "3 days"); eq(M.roughly(-1), "")
const at = (y, m, d, h, min) => new Date(y, m, d, h, min).getTime()
const now = at(2026, 10, 18, 9, 30)
eq(M.when(at(2026, 10, 18, 4, 12) / 1000, now), "today at 04:12")
eq(M.when(at(2026, 10, 17, 23, 59) / 1000, now), "yesterday at 23:59")
eq(M.when(at(2026, 10, 12, 4, 5) / 1000, now), "on 12 Nov at 04:05")

// Background deduplication's line.
const bees = extra => Object.assign({ available: true, on: true, active: true, lockedOff: false, waitsForPower: false,
  state: "idle", firstPass: false, percent: 100, secondsLeft: -1, dedupBytes: 0, since: 0 }, extra)
eq(M.beesLine(bees({ state: "scanning", firstPass: true, percent: 64, secondsLeft: 3 * 3600 })), "Running: first pass 64%, about 3 hours left")
eq(M.beesLine(bees({ state: "scanning", firstPass: true, percent: 0, secondsLeft: -1 })), "Running: first pass 0%")
eq(M.beesLine(bees({ state: "scanning", firstPass: false, percent: 95, secondsLeft: 391, backlog: 1400 })), "Running: catching up on new data, about 7 minutes left")
eq(M.beesLine(bees({ state: "scanning", firstPass: false, percent: 95, secondsLeft: 1, backlog: -1 })), "Running: catching up on new data, about a minute left")
eq(M.beesLine(bees({ state: "scanning", firstPass: false, percent: 92, secondsLeft: 3, backlog: 1 })), "Up to date")
eq(M.beesLine(bees({ state: "scanning", firstPass: true, percent: 12, secondsLeft: -1, backlog: 226 })), "Running: first pass 12%")
eq(M.beesLine(bees({})), "Idle")
eq(M.beesLine(bees({ state: "starting" })), "Running: getting ready"); eq(M.beesLine(bees({ state: "unknown" })), "Running")
eq(M.beesLine(bees({ on: false, active: false, state: "stopped" })), "Off")
eq(M.beesLine(bees({ active: false, waitsForPower: true, state: "stopped" })), "Paused: it runs while plugged in")
eq(M.beesLine(bees({ active: false, state: "stopped" })), "Not running")
eq(M.beesLine(bees({ active: false, failed: true, state: "stopped" })), "Stopped with an error")
// An error is said before the charger: plugging in would not mend it.
eq(M.beesLine(bees({ active: false, failed: true, waitsForPower: true, state: "stopped" })), "Stopped with an error")
// Switched off after it failed: Off, as the switch says.
eq(M.beesLine(bees({ on: false, active: false, failed: true, state: "stopped" })), "Off")
eq(M.beesLine(bees({ lockedOff: true, on: false, active: false })), "Switched off by karchy in this release")
eq(M.beesLine({ available: false }), ""); eq(M.beesLine(null), "")
eq(M.beesTotal(bees({ dedupBytes: 12.3 * GB, since: at(2026, 10, 18, 8, 57) / 1000 }), now), "about 12.3 GB shared since today at 08:57")
eq(M.beesTotal(bees({ dedupBytes: 0 }), now), ""); eq(M.beesTotal(bees({ active: false, dedupBytes: 5 }), now), "")

// Shares.
eq(M.shareName({ source: "//truenas/tank-share", target: "/mnt/tank-share" }), { server: "truenas", name: "tank-share" })
eq(M.shareName({ source: "", target: "/mnt/x" }), { server: "", name: "/mnt/x" })
eq(M.shareState({ state: "connected" }), "connected"); eq(M.shareState({ state: "unreachable" }), "not reachable")
eq(M.shareState({ state: "idle" }), "connects when opened")

// Who can use it (D-203). A kept disk: everyone's by default, an
// administrator's to change; "Only me" is the administrator's own.
const everyone = { value: "everyone", label: "Everyone on this PC" }, onlyMe = { value: "me", label: "Only me" }
eq(M.diskAccess({ kept: "/mnt/data", access: "everyone", accessOwner: "Tess Ter", accessMine: true }, true),
  { value: "everyone", options: [everyone, onlyMe], canChange: true, note: "" })
eq(M.diskAccess({ kept: "/mnt/data", access: "me", accessOwner: "Tess Ter", accessMine: true }, true).value, "me")
// Someone else's alone: shown as theirs, never as "Only me".
const theirs = M.diskAccess({ kept: "/mnt/data", access: "me", accessOwner: "Alex Adult", accessMine: false }, true)
eq(theirs.value, "other"); eq(M.accessLabel(theirs), "Only Alex Adult"); eq(theirs.options.length, 3)
// Kept before: its owner changes files, the rest open them. Shown, not offered.
const before = M.diskAccess({ kept: "/mnt/data", access: "read", accessOwner: "Tess Ter", accessMine: true }, false)
eq(M.accessLabel(before), "Only Tess Ter can change files"); eq(before.canChange, false)
eq(before.note, "An administrator can change this.")
// Not kept, or not mounted (a Linux filesystem says it on its top folder): no row.
eq(M.diskAccess({ kept: "", access: "everyone" }, true), null); eq(M.diskAccess({ kept: "/mnt/data", access: "" }, true), null)
eq(M.diskAccess(null, true), null)
// A kept share: its keeper's alone by default; for everyone, with the keeper's sign-in.
const mine = { source: "//truenas.local/media", target: "/mnt/media", access: "me", keeper: "Tess Ter", mine: true, manage: true }
eq(M.shareAccess(mine), { value: "me", options: [onlyMe, everyone], canChange: true, note: "" })
eq(M.shareAccess(Object.assign({}, mine, { access: "everyone" })).note, "Everyone uses your account on truenas.local.")
const kids = { source: "//nas/school", target: "/mnt/school", access: "me", keeper: "Kim Kid", mine: false, manage: true, state: "private" }
eq(M.accessLabel(M.shareAccess(kids)), "Only Kim Kid"); eq(M.shareAccess(kids).canChange, true)
eq(M.shareState(kids), "only Kim Kid can open it")
eq(M.shareAccess(Object.assign({}, kids, { manage: false })).note, "Kim Kid or an administrator can change this.")
eq(M.shareAccess(Object.assign({}, kids, { access: "everyone", manage: false })).note, "Everyone uses Kim Kid's account on nas.")
eq(M.shareAccess({ source: "//nas/x", target: "/mnt/x" }), null); eq(M.accessLabel(null), "")
// Someone else's private share is not one of this person's places.
eq(M.places([], [kids, mine], {}).map(p => p.name), ["media"])

// What each volume offers.
const disk = { removable: false }, usb = { removable: true }
eq(M.volumeActions({ role: "system", fstype: "btrfs", encrypted: true, mounts: ["/"] }, disk), ["check", "speedtest", "password"])
eq(M.volumeActions({ role: "system", fstype: "ext4", encrypted: false, mounts: ["/"] }, disk), ["speedtest"])
eq(M.volumeActions({ role: "boot", fstype: "vfat", mounts: ["/boot"] }, disk), [])
eq(M.volumeActions({ role: "swap", fstype: "swap", mounts: [] }, disk), [])
eq(M.volumeActions({ role: "data", fstype: "ext4", mounts: ["/mnt/big"], kept: "/mnt/big", writable: "/mnt/big" }, disk), ["open", "unmount", "unkeep", "speedtest"])
eq(M.volumeActions({ role: "data", fstype: "ext4", mounts: [], kept: "/mnt/big" }, disk), ["mount", "unkeep"])
eq(M.volumeActions({ role: "data", fstype: "btrfs", mounts: [], kept: "", keepable: true }, disk), ["mount", "keep"])
eq(M.volumeActions({ role: "data", fstype: "btrfs", mounts: ["/run/media/me/x"], kept: "", keepable: false, size: 8 * GB, writable: "" }, disk), ["open", "unmount", "keep", "check"])
eq(M.volumeActions({ role: "data", fstype: "vfat", mounts: ["/run/media/me/x"], size: 0.5 * GB }, disk), ["open", "unmount"])
// A standard user isn't offered keeping a disk, or stopping: only an administrator changes fstab.
eq(M.volumeActions({ role: "data", fstype: "ext4", mounts: ["/mnt/big"], kept: "/mnt/big", writable: "/mnt/big" }, disk, false), ["open", "unmount", "speedtest"])
eq(M.volumeActions({ role: "data", fstype: "btrfs", mounts: [], kept: "", keepable: true }, disk, false), ["mount"])
eq(M.volumeActions({ role: "data", fstype: "btrfs", mounts: [], kept: "", keepable: true }, disk, true), ["mount", "keep"])
eq(M.volumeActions({ role: "data", fstype: "vfat", mounts: ["/efi2"], size: 2 * GB, parttype: "c12a7328-f81f-11d2-ba4b-00a0c93ec93b" }, disk), ["open", "unmount"])
eq(M.volumeActions({ role: "data", fstype: "exfat", mounts: ["/run/media/me/STICK"], size: 8 * GB, keepable: false, writable: "/run/media/me/STICK" }, usb), ["open", "unmount", "speedtest"])
eq(M.volumeActions({ role: "data", fstype: "exfat", mounts: [], size: 8 * GB, keepable: true }, usb), ["mount"])
eq(M.volumeActions({ role: "data", locked: true, mounts: [] }, usb), ["unlock"])
eq(M.volumeActions(null, disk), [])

eq(M.split([{ name: "a", removable: false }, { name: "b", removable: true }, { name: "c", removable: false }]),
  { internal: [{ name: "a", removable: false }, { name: "c", removable: false }], removable: [{ name: "b", removable: true }] })
eq(M.split(null), { internal: [], removable: [] })

// The stack a volume sits on, outermost first.
eq(M.stackText({ fstype: "btrfs", partition: { name: "vda2", kind: "" }, layers: ["luks"] }), "vda2 › LUKS encryption › btrfs")
eq(M.stackText({ fstype: "vfat", partition: { name: "nvme0n1p1", kind: "EFI System" }, layers: [] }), "nvme0n1p1, EFI system partition › FAT")
eq(M.stackText({ fstype: "ext4", partition: null, layers: [] }), "the whole disk › ext4")
eq(M.stackText({ fstype: "xfs", partition: { name: "sdb1", kind: "Linux LVM" }, layers: ["lvm"] }), "sdb1 › LVM › xfs")
// A type that only says a filesystem goes there adds nothing.
eq(M.stackText({ fstype: "ext4", partition: { name: "vdb2", kind: "Linux filesystem" }, layers: [] }), "vdb2 › ext4")
eq(M.stackText({ fstype: "exfat", partition: { name: "vdb4", kind: "Microsoft basic data" }, layers: [] }), "vdb4 › exFAT")
// A locked volume: what is inside isn't known.
eq(M.stackText({ fstype: null, locked: true, partition: { name: "sdc1", kind: "" }, layers: ["luks"] }), "sdc1 › LUKS encryption")
eq(M.otherPartitionText({ name: "sda3", kind: "Microsoft reserved", size: 16 * MB }), "sda3 · reserved by Windows · 16 MB")
eq(M.otherPartitionText({ name: "sdb2", kind: "", label: "", size: 2 * GB }), "sdb2 · nothing recognized on it · 2 GB")

// A btrfs filesystem's subvolumes: the system's first, then /home, the other
// mounted ones by path, then the ones that are not mounted.
const subs = { subvolumes: [{ name: "@swap", mounts: ["/swap"] }, { name: ".beeshome", mounts: [] }, { name: "@log", mounts: ["/var/log"] },
  { name: "@home", mounts: ["/home"] }, { name: "@", mounts: ["/"] }, { name: "@data", mounts: ["/mnt/data"] }], snapshots: 26, nested: 3 }
eq(M.subvolumeRows(subs).map(r => r.name), ["@", "@home", "@data", "@swap", "@log", ".beeshome"])
eq(M.subvolumeRows(subs)[0], { name: "@", where: "/", what: "the system" })
eq(M.subvolumeRows(subs)[2], { name: "@data", where: "/mnt/data", what: "" })
eq(M.subvolumeRows(subs)[5], { name: ".beeshome", where: "", what: "background deduplication's own data" })
eq(M.subvolumeSummary(subs), "6 subvolumes · 26 snapshots")
// Without root's list the snapshots are not counted, and no number stands in.
eq(M.subvolumeSummary({ subvolumes: [{ name: "@", mounts: ["/"] }], snapshots: null, nested: null }), "1 subvolume")
eq(M.subvolumeSummary(null), ""); eq(M.subvolumeRows(null), [])
// A filesystem mounted whole has its top level as the one row.
eq(M.subvolumeRows({ subvolumes: [{ name: "", mounts: ["/mnt/photos"] }] }), [{ name: "(top level)", where: "/mnt/photos", what: "" }])

// The overview's tiles: the system, data volumes, USB drives, kept shares;
// never the boot partition, swap, or a recovery partition.
const efiType = "c12a7328-f81f-11d2-ba4b-00a0c93ec93b"
const overviewDisks = [
  { name: "sdb", removable: false, volumes: [
    { path: "/dev/sdb1", role: "data", label: "Photos", fstype: "ext4", size: 500 * GB, uuid: "p", mounts: ["/mnt/photos"], fsSize: 500 * GB, fsUsed: 100 * GB, fsAvail: 380 * GB },
    { path: "/dev/sdb2", role: "data", label: "", fstype: "ntfs", size: 200 * GB, uuid: "w", mounts: [] },
    { path: "/dev/sdb3", role: "data", fstype: null, locked: true, encrypted: true, size: 100 * GB, mounts: [] },
    { path: "/dev/sdb4", role: "data", fstype: "ntfs", size: 600 * MB, mounts: [] },
    { path: "/dev/sdb5", role: "data", fstype: "vfat", size: 2 * GB, parttype: efiType, mounts: [] }] },
  { name: "nvme0n1", removable: false, volumes: [
    { path: "/dev/mapper/luks-1", role: "system", fstype: "btrfs", encrypted: true, size: 40 * GB, uuid: "s", mounts: ["/home", "/"], fsSize: 40 * GB, fsAvail: 27 * GB, onDisk: { data: 10 * GB, metadata: 1 * GB } },
    { path: "/dev/nvme0n1p1", role: "boot", fstype: "vfat", size: 4 * GB, mounts: ["/boot"], fsSize: 4 * GB, fsUsed: 1 * GB, fsAvail: 3 * GB },
    { path: "/dev/nvme0n1p3", role: "swap", fstype: "swap", size: 8 * GB, mounts: [] }] },
  { name: "sdc", removable: true, volumes: [
    { path: "/dev/sdc1", role: "data", label: "STICK", fstype: "vfat", size: 500 * MB, uuid: "u", mounts: [] }] }
]
const overviewShares = [
  { source: "//nas/media", target: "/mnt/media", state: "connected", size: 8000 * GB, avail: 2000 * GB },
  { source: "//nas/backup", target: "/mnt/backup", state: "idle" },
  { source: "//old/files", target: "/mnt/files", state: "unreachable" }]
const tiles = M.places(overviewDisks, overviewShares, {})
eq(tiles.map(t => t.name + ":" + t.kind + ":" + t.state), ["System:system:open", "Photos:disk:open", "200 GB volume:disk:mount",
  "Encrypted volume:disk:unlock", "STICK:usb:mount", "media:share:open", "backup:share:open", "files:share:unreachable"])
eq(tiles[0].target, "/"); eq(tiles[0].line, "11 GB used of 40 GB"); eq(tiles[0].space.share, 11 / 40)
eq(tiles[1].target, "/mnt/photos"); eq(tiles[1].line, "100 GB used of 500 GB")
eq(tiles[2].line, "Not mounted · 200 GB"); eq(tiles[2].space, null); eq(tiles[2].target, "")
eq(tiles[3].line, "Locked · 100 GB")
eq(tiles[5].line, "6 TB used of 8 TB"); eq(tiles[5].space.share, 0.75)
eq(tiles[6].line, "Connects when opened"); eq(tiles[7].line, "Not reachable")
// The newest reading replaces the figures status came with.
eq(M.places(overviewDisks, [], { p: { fsSize: 500 * GB, fsUsed: 300 * GB, fsAvail: 180 * GB } })[1].line, "300 GB used of 500 GB")
eq(M.placeAction(tiles[0]), "Open System in Files"); eq(M.placeAction(tiles[2]), "Mount 200 GB volume")
eq(M.placeAction(tiles[3]), "Unlock Encrypted volume…"); eq(M.placeAction(tiles[7]), "files can't be reached")
eq(M.places([], [], {}), []); eq(M.places(null, null, null), [])

// Cleanup recommendations (karchy-storage-cleanup, D-199).
const scanned = M.cleanupItems([
  '{"id":"cache","bytes":1132468433,"count":280}',
  '{"id":"orphans","bytes":48200000,"count":2,"packages":[{"name":"gtest","version":"1.17.0-1","bytes":2200000},{"name":"lua51","version":"5.1.5-12","bytes":46000000}]}',
  '{"id":"trash","bytes":734003200,"count":34}',
  'not json', '{"id":"other","bytes":1}'].join("\n"))
eq(Object.keys(scanned).sort(), ["cache", "orphans", "trash"])
// The rows keep their order; one not counted yet is not known, and what
// comes back by itself is ticked while what is the person's to judge is not.
let rows = M.cleanupRows(scanned, {})
eq(rows.map(r => r.id), ["cache", "temp", "trash", "orphans"])
eq(rows.map(r => r.known), [true, false, true, true])
eq(rows.map(r => r.checked), [true, false, false, false])
eq(rows.map(r => r.size), ["1.1 GB", "", "734 MB", "48.2 MB"])
eq(M.cleanupLabel(rows), "Clean up 1.1 GB"); eq(M.cleanupArgs(rows), ["cache"]); eq(M.cleanupQuestion(rows), "")
// The person's ticks win; the packages go by the names that were listed.
rows = M.cleanupRows(scanned, { cache: false, trash: true, orphans: true })
eq(rows.map(r => r.checked), [false, false, true, true])
eq(M.cleanupTotal(rows), 734003200 + 48200000); eq(M.cleanupLabel(rows), "Clean up 782 MB")
eq(M.cleanupArgs(rows), ["trash", "orphans=gtest,lua51"])
eq(M.cleanupQuestion(rows), "Clean up 782 MB? Everything in the Trash is deleted for good, and 2 packages are removed (gtest, lua51).")
// Nothing to remove can't be ticked, whatever was ticked before.
rows = M.cleanupRows({ trash: { id: "trash", bytes: 0, count: 0 }, temp: { id: "temp", bytes: 0, count: 0, inUse: [] } }, { trash: true })
eq(rows.map(r => r.checked), [false, false, false, false]); eq(rows.map(r => r.size), ["", "None", "Empty", ""])
eq(M.cleanupLabel(rows), "Clean up"); eq(M.cleanupArgs(rows), [])
// What each row is waits behind its (i); the Trash needs none.
eq(M.cleanupRows({}, {}).map(r => r.info !== ""), [true, true, false, true])
// How a clean went: the total freed, the reasons of what failed, and
// nothing at all for a closed password prompt.
eq(M.cleanupOutcome("done cache 1132468433\ndone temp 2000000000\n"), { cancelled: false, freed: 3132468433, failures: [], text: "Freed 3.1 GB.", kind: "info" })
eq(M.cleanupOutcome("done trash 5000000\nfailed orphans The list of unneeded packages changed since it was shown.").text,
  "Freed 5 MB. The list of unneeded packages changed since it was shown.")
eq(M.cleanupOutcome("failed cache Another install or update is running. Try again when it's done.").kind, "error")
eq(M.cleanupOutcome("cancelled\n"), { cancelled: true, freed: 0, failures: [], text: "", kind: "info" })
// The snapshots' line: how many, and what they hold once it was measured.
const noon = new Date(2026, 10, 29, 12, 0).getTime(), measuredAt = new Date(2026, 10, 29, 4, 12).getTime() / 1000
eq(M.snapshotsLine(null, null, null, noon), ""); eq(M.snapshotsLine([], null, null, noon), "")
eq(M.snapshotsLine([{}, {}, { type: "post" }], null, null, noon), "")
eq(M.snapshotsLine([{ type: "post" }], null, null, noon), "")
eq(M.snapshotsLine([{}], { referenced: 9, uncompressed: 9, disk: 9, snapshots: 2.1e9 }, measuredAt, noon),
  "2.1 GB is held only by snapshots (measured today at 04:12).")

// Restore points (D-223). The list of `karchy-snapshot-list --json`, or null
// when the session may not ask or the answer is no list.
const taken = (y, mo, d, h, mi) => new Date(y, mo, d, h, mi).getTime() / 1000
const listed = { restorePoints: [
  { number: 52, date: taken(2026, 10, 29, 9, 5), description: "Before editing /etc/fstab", important: true, kind: "manual" },
  { number: 51, date: taken(2026, 10, 28, 21, 40), description: "Before installing Blender, Krita", important: false, kind: "apps" },
  { number: 49, date: taken(2026, 10, 12, 4, 12), description: "Before update: karchy 0.1.0rc22", important: true, kind: "update" },
  { number: 47, date: taken(2025, 11, 30, 23, 59), description: "pacman -S htop", important: false, kind: "package" },
  { number: 46, date: taken(2025, 11, 1, 8, 0), description: "Before update: karchy 0.1.0rc20", important: true, kind: "update" },
  { number: 44, date: taken(2025, 10, 2, 8, 0), description: "Before update: karchy 0.1.0rc19", important: true, kind: "new" }] }
eq(M.restorePoints(JSON.stringify(listed)).length, 6); eq(M.restorePoints('{"restorePoints":[]}'), [])
eq(M.restorePoints('{"restorePoints":null}'), null); eq(M.restorePoints(""), null); eq(M.restorePoints("[]"), null)
// The rows: the newest five unless all are asked for; the date as a person
// says it, the year only when it is another one; a kind it doesn't know has
// no word.
let points = M.restorePointRows(listed.restorePoints, noon, false)
eq(points.length, 5); eq(M.restorePointsShown, 5)
eq(points.map(r => r.date), ["Today 09:05", "Yesterday 21:40", "12 Nov 04:12", "30 Dec 2025", "1 Dec 2025"])
eq(points.map(r => r.kind), ["Manual", "Apps", "Update", "Package change", "Update"])
eq(points[0], { number: 52, date: "Today 09:05", description: "Before editing /etc/fstab", kind: "Manual" })
eq(points[3].description, "Installed htop")
points = M.restorePointRows(listed.restorePoints, noon, true)
eq(points.length, 6); eq(points[5].kind, "")
// snap-pac's description is pacman's command line, cut at 72 characters: it
// is said in words; what it can't read for sure stays as it was.
const said = M.packageChangeWords
eq(said("pacman --color auto -S --noconfirm -- cachyos/claude-code"), "Installed claude-code")
eq(said("/usr/bin/pacman -S --needed extra/htop extra/btop"), "Installed htop and btop")
eq(said("pacman -S a b c"), "Installed a, b and c")
eq(said("pacman -S a b c d e"), "Installed a, b and 3 more")
eq(said("pacman -Rns --noconfirm firefox"), "Removed firefox")
eq(said("pacman --remove gimp"), "Removed gimp")
eq(said("pacman -Syu"), "Updated all packages")
eq(said("pacman -Syu --noconfirm blender"), "Updated all packages and installed blender")
eq(said("pacman --sync --sysupgrade --refresh"), "Updated all packages")
eq(said("pacman -U ./foo-bin-1:1.2.3-1-x86_64.pkg.tar.zst"), "Installed foo-bin")
eq(said("pacman --config /etc/pacman.conf -S --asdeps -- aur/python-foo"), "Installed python-foo")
eq(said("pacman -U /home/me/.cache/paru/clone/foo-bin/foo-bin-1.2.3-1-x86_64.pkg.tar.zst").slice(0, 9), "pacman -U")
// Cut short: the half name at the end is left out.
const cut = "pacman --color auto -S --noconfirm -- extra/blender extra/krita extra/gi"
eq(cut.length, 72); eq(said(cut), "Installed blender, krita and more")
const lone = "pacman --color auto -S --noconfirm -- extra/blender-and-a-very-long-name"
eq(lone.length, 72); eq(said(lone), lone)
// Not a package change it can read: as it was.
eq(said("pacman -Qi htop"), "pacman -Qi htop"); eq(said("pacman -Sc"), "pacman -Sc")
eq(said("pacman -S -R x"), "pacman -S -R x"); eq(said("pacman"), "pacman")
eq(said("snapper create"), "snapper create"); eq(said(""), ""); eq(said(null), "")
// Only a package change's description is read as a command.
eq(M.restorePointRows([{ number: 9, date: 0, description: "pacman -S x", kind: "manual" }], noon, true)[0].description, "pacman -S x")
eq(M.restorePointRows(null, noon, true), []); eq(M.restorePointRows([null, { number: 1, date: 0 }], noon, true)[0].date, "")
// The description as karchy-snapshot-create makes it, and the line that
// says so while it is typed.
eq(M.restorePointName("editing /etc/fstab"), "Before editing /etc/fstab")
eq(M.restorePointName("  before the NVIDIA driver change "), "Before the NVIDIA driver change")
eq(M.restorePointName("Beforehand"), "Before Beforehand"); eq(M.restorePointName("   "), ""); eq(M.restorePointName(null), "")
eq(M.restorePointHint(""), "Say what you are about to change. The date and time are added automatically.")
eq(M.restorePointHint("new kernel"), "Listed as “Before new kernel”, with the date and time.")
// The check: its own sentence for a refusal, never silence for a failure.
eq(M.restorePointRefusal(0, ""), ""); eq(M.restorePointRefusal(65, "Use a shorter description.\n"), "Use a shorter description.")
eq(M.restorePointRefusal(127, ""), "The description could not be checked.")
// How creating ended: made, the prompt closed (nothing to say), refused,
// failed with the command's last line.
eq(M.restorePointOutcome(0, '{"number":53,"description":"Before editing /etc/fstab"}\n', "Creating a restore point…\n"),
  { state: "created", text: "The restore point “Before editing /etc/fstab” was created." })
eq(M.restorePointOutcome(0, "", ""), { state: "created", text: "The restore point was created." })
eq(M.restorePointOutcome(130, "", "Cancelled: no restore point was made.\n"), { state: "cancelled", text: "" })
eq(M.restorePointOutcome(65, "", "Use a description of one line.\n"), { state: "refused", text: "Use a description of one line." })
eq(M.restorePointOutcome(1, "", "Creating a restore point: \"Before x\". An administrator's password is asked for.\nThe password wasn't accepted: no restore point was made.\n"),
  { state: "failed", text: "The password wasn't accepted: no restore point was made." })
eq(M.restorePointOutcome(1, "", ""), { state: "failed", text: "No restore point was made." })
console.log("storage model ok")
