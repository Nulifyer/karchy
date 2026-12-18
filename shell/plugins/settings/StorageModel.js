.import "../../Commons/Words.js" as Words

// The sums and the words of Settings › Storage, apart from the page so they
// can be checked on their own (tests/storage-model.js). Everything here works
// on what `karchy-settings-storage status`, `shares` and `bees` print.

// A size as karchy writes one: Commons/Format.js.
function bytes(value) {
  return Words.bytes(value)
}

// A whole disk's size the way its box says it: "1 TB", "500 GB", "43 GB".
function diskSize(value) {
  var n = Number(value)
  if (!isFinite(n) || n <= 0) return ""
  var units = ["B", "kB", "MB", "GB", "TB", "PB"]
  var unit = 0
  while (n >= 999.5 && unit < units.length - 1) { n /= 1000; unit++ }
  var text = n < 9.95 ? n.toFixed(1).replace(/\.0$/, "") : String(Math.round(n))
  return Words.number(Number(text)) + " " + Words.unit(units[unit])
}

// A mounted volume's space as it is now, from the filesystem itself: `space`
// is the newest reading (`karchy-settings-storage usage`, by UUID), and the
// volume's own figures from `status` stand in until one arrives. null when
// it is not mounted.
//   size      the filesystem's size
//   used      bytes taken on the disk. On btrfs that is its own total of
//             data and metadata as written (compressed, shared data once,
//             a second metadata copy counted), snapshots included; elsewhere
//             what the filesystem reports as used.
//   free      room left for files; on btrfs an estimate, because how much
//             fits depends on how well it compresses and on metadata
//   share     used / size, 0 to 1
function live(volume, space) {
  var v = space && typeof space === "object" ? space : volume
  if (!v) return null
  var size = Number(v.fsSize)
  if (!isFinite(size) || size <= 0) return null
  var d = v.onDisk
  var data = d ? Number(d.data) : NaN, metadata = d ? Number(d.metadata) : NaN
  var parts = isFinite(data) && isFinite(metadata) && data >= 0 && metadata >= 0
  var used = parts ? data + metadata : Number(v.fsUsed)
  if (!isFinite(used) || used < 0) used = 0
  var free = Number(v.fsAvail)
  return {
    size: size, used: used,
    free: isFinite(free) && free >= 0 ? free : null,
    share: Math.min(1, Math.max(0, used / size))
  }
}

// "1.6 GB used of 4.3 GB" under every bar.
function liveLine(figures) {
  if (!figures) return ""
  return usedOf(figures.used, figures.size)
}

function usedOf(used, size) {
  return Words.fill(Words.t("storage.usedOf", "%1 used of %2"), [bytes(used), bytes(size)])
}

function fsName(fstype) {
  var names = { vfat: "FAT", exfat: "exFAT", ntfs: "NTFS", ntfs3: "NTFS", swap: Words.t("storage.swapSpace", "swap space") }
  return names[fstype] || String(fstype || "")
}

// "/ and /home", "/, /home and 6 more": the root first, then /home, then the
// shortest.
function mountsText(mounts) {
  var rank = function(path) { return path === "/" ? 0 : path === "/home" ? 1 : 2 }
  var list = (mounts || []).slice().sort(function(a, b) {
    return rank(a) - rank(b) || a.length - b.length || (a < b ? -1 : a > b ? 1 : 0)
  })
  if (list.length === 0) return ""
  if (list.length === 1) return list[0]
  if (list.length === 2) return Words.fill(Words.t("common.listAnd", "%1 and %2"), [list[0], list[1]])
  return Words.fill(Words.tn("storage.mountsMore", list.length - 2, "%1, %2 and %3 more", "%1, %2 and %3 more"),
    [list[0], list[1], list.length - 2])
}

// The mount point a volume is opened at in the file manager: the shortest.
function mainMount(volume) {
  var list = ((volume && volume.mounts) || []).slice().sort(function(a, b) { return a.length - b.length })
  return list.length ? list[0] : ""
}

function volumeName(volume) {
  if (!volume) return ""
  if (volume.role === "free") return Words.t("storage.unallocated", "Unallocated")
  if (volume.role === "system") return Words.t("storage.system", "System")
  if (volume.role === "boot") return Words.t("storage.boot", "Boot")
  if (volume.role === "swap") return Words.t("storage.swap", "Swap")
  // The name given to a kept disk (the installer's, as Files shows it), then
  // its own label.
  if (volume.keptName) return String(volume.keptName)
  if (volume.label) return String(volume.label)
  var mount = mainMount(volume)
  if (mount) return mount.split("/").pop() || mount
  if (volume.locked) return Words.t("storage.encryptedVolume", "Encrypted volume")
  if (volume.partType === "recovery") return Words.t("storage.partRecovery", "Recovery")
  if (volume.partType === "reserved") return Words.t("storage.partReserved", "Reserved")
  if (volume.partType === "efi") return Words.t("storage.partEfi", "Startup files")
  return Words.fill(Words.t("storage.sizedVolume", "%1 volume"), [bytes(volume.size)])
}

// "btrfs, encrypted · / and /home", "ext4 · not mounted", "locked".
function volumeDetail(volume) {
  if (!volume || volume.role === "free") return ""
  if (volume.role === "other") return Words.t("storage.unknownContent", "no file system")
  if (volume.locked) return Words.t("storage.encryptedLocked", "encrypted, locked")
  var kind = volume.encrypted ? Words.fill(Words.t("storage.fsEncrypted", "%1, encrypted"), [fsName(volume.fstype)]) : fsName(volume.fstype)
  if (volume.role === "swap") return kind
  var where = mountsText(volume.mounts)
  return kind + " · " + (where !== "" ? where : Words.t("storage.notMountedLower", "not mounted"))
}

function diskTitle(disk) {
  if (!disk) return ""
  if (disk.model) return String(disk.model)
  if (disk.transport === "virtio") return Words.t("storage.virtualDisk", "Virtual disk")
  return Words.fill(Words.t("storage.diskNamed", "Disk %1"), [disk.name])
}

// "NVMe, 1 TB".
function diskKind(disk) {
  var names = { nvme: "NVMe", sata: "SATA", ata: "SATA", usb: "USB", mmc: Words.t("storage.transportCard", "Card"),
    virtio: Words.t("storage.transportVirtual", "Virtual"), sas: "SAS", scsi: "SCSI" }
  var kind = names[disk && disk.transport] || ""
  var size = diskSize(disk && disk.size)
  return kind !== "" ? Words.fill(Words.t("storage.diskKindSize", "%1, %2"), [kind, size]) : size
}

// What a health problem code means, as a clause: the clauses are joined
// with "; " and the first is capitalized.
function problemText(code) {
  var problems = {
    "failing": Words.t("storage.problem.failing", "the disk reports that it is failing"),
    "critical": Words.t("storage.problem.critical", "the disk raised a critical warning"),
    "media-errors": Words.t("storage.problem.mediaErrors", "data could not be read or written"),
    "spare-low": Words.t("storage.problem.spareLow", "its spare blocks are nearly used up"),
    "reallocated": Words.t("storage.problem.reallocated", "damaged blocks were replaced by spares"),
    "pending": Words.t("storage.problem.pending", "blocks are waiting to be replaced"),
    "unreadable": Words.t("storage.problem.unreadable", "blocks can't be read"),
    "worn": Words.t("storage.problem.worn", "it is near the end of its rated life")
  }
  return problems.hasOwnProperty(code) ? problems[code] : ""
}

// The entry of `karchy-settings-storage health` that is this disk's: the same
// kernel name, and the same serial when both give one (a USB stick can take
// over a name another disk had).
function healthFor(disk, list) {
  var found = null
  ;(list || []).forEach(function(h) {
    if (found || !h || !disk || h.name !== disk.name) return
    if (!h.serial || !disk.serial || h.serial === disk.serial) found = h
  })
  return found
}

// A disk's health from its entry ({health, problems, wear, temperature}; on
// the disk as `health`): `state` is "good", "warning", "asleep", "unknown"
// (no SMART data) or "" (not read yet); `text` is what follows "Health";
// `details` is what makes it a warning, as a sentence.
function health(disk) {
  var h = disk && disk.health
  if (!h) return { state: "", text: "", facts: "", details: "" }
  var facts = []
  if (typeof h.wear === "number") facts.push(Words.fill(Words.t("storage.worn", "%1% worn"), [Math.round(h.wear)]))
  if (typeof h.temperature === "number") facts.push(Words.fill(Words.t("storage.celsius", "%1 °C"), [Math.round(h.temperature)]))
  var found = (h.problems || []).map(problemText).filter(function(text) { return !!text })
  var details = found.length ? found.join(Words.t("storage.problemJoin", "; ")) : ""
  if (details !== "") details = Words.fill(Words.t("storage.backUpDisk", "%1. Back up what is on this disk."),
    [details.charAt(0).toUpperCase() + details.slice(1)])
  var state = ["good", "warning", "asleep"].indexOf(h.health) !== -1 ? h.health : "unknown"
  var words = { good: Words.t("storage.health.good", "good"), warning: Words.t("storage.health.warning", "warning"),
    unknown: Words.t("storage.health.unknown", "unknown"), asleep: "" }
  return { state: state, text: words[state], facts: Words.list(facts), details: details }
}

function two(n) { return (n < 10 ? "0" : "") + n }
function clock(date) { return two(date.getHours()) + ":" + two(date.getMinutes()) }

var months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]

// A scan that covers no more filesystem transactions than this is bees
// keeping up with what is being written (a transaction is at most 30 seconds
// of writing, and bees starts a new scan for each one or two); more is a
// backlog from a time it was not running.
var beesKeepingUp = 60

// The state under "Background deduplication", one word where it can be
// (from `karchy-settings-storage bees`): Off, Idle, Running (the first pass,
// or catching up on a backlog), On (keeping up with what is written),
// Paused (a laptop on battery), Stopped (by hand) or "Stopped with an
// error", beside which the page offers the log.
function beesLine(bees) {
  if (!bees || !bees.available) return ""
  var off = Words.t("common.off", "Off"), on = Words.t("common.on", "On"), running = Words.t("storage.bees.running", "Running")
  if (bees.lockedOff) return Words.t("storage.bees.lockedOff", "Off in this release")
  if (!bees.on && !bees.active) return off
  if (!bees.active)
    return bees.failed ? Words.t("storage.bees.failed", "Stopped with an error")
      : bees.waitsForPower ? Words.t("storage.bees.paused", "Paused") : Words.t("storage.bees.stopped", "Stopped")
  if (bees.state === "idle") return Words.t("storage.bees.idle", "Idle")
  if (bees.state === "starting") return running
  if (bees.state === "scanning")
    return bees.firstPass || !(bees.backlog >= 0 && bees.backlog <= beesKeepingUp) ? running : on
  return on
}

// "media" and "truenas" from "//truenas/media".
function shareName(share) {
  var parts = String((share && share.source) || "").replace(/^\/+/, "").split("/")
  return { server: parts[0] || "", name: parts.slice(1).join("/") || String((share && share.target) || "") }
}

function shareState(share) {
  var state = share && share.state
  if (state === "private")
    return share.keeper ? Words.fill(Words.t("storage.share.privateTo", "only %1 can open it"), [share.keeper])
      : Words.t("storage.share.privateKeeper", "only the person who set it up can open it")
  return state === "connected" ? Words.t("storage.share.connected", "connected")
    : state === "unreachable" ? Words.t("storage.share.unreachable", "not reachable")
    : Words.t("storage.share.whenOpened", "connects when opened")
}

// "Who can use it" (D-203), for a kept data disk and a kept share: the
// choices, the one in effect, and whether this person may change it.
//   { value, options: [{ value, label }], canChange, note }
// `value` is "everyone" or "me", or a state that is shown but can't be
// chosen: "other" (a disk that is only someone else's) and "read" (its owner
// changes files, the rest only open them: how disks were kept before).
// A disk is the computer's: everyone's by default, and an administrator's to
// change; "Only me" makes it the administrator's own.
function diskAccess(volume, administrator) {
  var access = volume && volume.kept ? String(volume.access || "") : ""
  if (access !== "everyone" && access !== "me" && access !== "read") return null
  var owner = String(volume.accessOwner || "")
  var options = [{ value: "everyone", label: everyoneLabel() }, { value: "me", label: onlyMeLabel() }]
  var value = access
  if (access === "me" && !volume.accessMine) {
    value = "other"
    options.push({ value: "other", label: owner ? onlyLabel(owner) : Words.t("storage.access.onlyOwner", "Only its owner") })
  } else if (access === "read") {
    options.push({ value: "read", label: owner ? Words.fill(Words.t("storage.access.ownerChanges", "Only %1 can change files"), [owner])
      : Words.t("storage.access.readOnly", "Everyone can open, not change") })
  }
  return { value: value, options: options, canChange: administrator === true,
    note: administrator === true ? "" : Words.t("storage.access.adminChanges", "An administrator can change this.") }
}

// A share is its keeper's, as a mapped drive is: theirs alone by default.
// For everyone, the others use it with the keeper's sign-in on the server.
function shareAccess(share) {
  var access = String((share && share.access) || "")
  if (access !== "everyone" && access !== "me" && access !== "read") return null
  var keeper = String(share.keeper || "")
  var names = shareName(share)
  var options = [{ value: "me", label: share.mine || !keeper ? onlyMeLabel() : onlyLabel(keeper) },
    { value: "everyone", label: everyoneLabel() }]
  if (access === "read") options.push({ value: "read", label: Words.t("storage.access.everyoneOpens", "Everyone can open") })
  var note = ""
  if (access === "everyone")
    note = share.mine ? Words.fill(Words.t("storage.access.usesYours", "Everyone uses your account on %1."), [names.server])
      : keeper ? Words.fill(Words.t("storage.access.usesKeepers", "Everyone uses %1's account on %2."), [keeper, names.server])
      : Words.fill(Words.t("storage.access.usesItsKeepers", "Everyone uses the account of the person who set it up, on %1."), [names.server])
  else if (share.manage !== true)
    note = keeper ? Words.fill(Words.t("storage.access.keeperChanges", "%1 or an administrator can change this."), [keeper])
      : Words.t("storage.access.keeperOrAdmin", "The person who set it up or an administrator can change this.")
  return { value: access, options: options, canChange: share.manage === true, note: note }
}

function everyoneLabel() { return Words.t("storage.access.everyone", "Everyone on this computer") }
function onlyMeLabel() { return Words.t("storage.access.onlyMe", "Only me") }
function onlyLabel(name) { return Words.fill(Words.t("storage.access.only", "Only %1"), [name]) }

function accessLabel(choice) {
  if (!choice) return ""
  for (var i = 0; i < choice.options.length; i++)
    if (choice.options[i].value === choice.value) return choice.options[i].label
  return ""
}

// What can be done with a volume, in the order the buttons are shown.
//   open       show it in the file manager
//   mount, unmount, unlock
//   keep       mount it at /mnt from now on (internal data disks)
//   unkeep     stop doing that
//   check      check a btrfs filesystem for errors
//   speedtest  measure read and write speed (needs a folder it may write to)
//   password   change the encryption password (the system disk)
// Keeping a disk changes the computer's fstab, which only an administrator
// may do (karchy-disk-keep runs sudo): `administrator` false leaves keep and
// unkeep out, as Windows shows a standard user no drive letter controls.
function volumeActions(volume, disk, administrator) {
  var out = []
  if (!volume || ["swap", "free", "other"].indexOf(volume.role) !== -1) return out
  if (volume.locked) return ["unlock"]
  var mounted = (volume.mounts || []).length > 0
  var system = volume.role === "system" || volume.role === "boot"
  if (!system) {
    if (mounted) out.push("open", "unmount")
    else out.push("mount")
    if (!(disk && disk.removable) && administrator !== false) {
      if (volume.kept) out.push("unkeep")
      // karchy-disk-fstab decides which volumes count as data disks; one the
      // file manager has mounted counts once it is unmounted.
      else if (volume.keepable || (mounted && isDataPartition(volume))) out.push("keep")
    }
  }
  if (volume.role === "boot") return out
  if (mounted && volume.fstype === "btrfs") out.push("check")
  if (volume.role === "system" || volume.writable) out.push("speedtest")
  if (volume.role === "system" && volume.encrypted) out.push("password")
  return out
}

// What karchy-disk-fstab counts as a data partition, less "not mounted".
function isDataPartition(volume) {
  var efi = "c12a7328-f81f-11d2-ba4b-00a0c93ec93b", recovery = "de94bba4-06d1-4d40-a16a-bfd50179d6ac"
  return ["ntfs", "exfat", "vfat", "ext4", "btrfs", "xfs"].indexOf(volume.fstype) !== -1
    && !volume.encrypted && Number(volume.size) >= 1073741824
    && volume.parttype !== efi && volume.parttype !== recovery
}

// The device a volume is on, for its (i): its partition ("/dev/nvme0n1p2",
// also for the system inside LUKS), or the volume's own device where it
// fills a disk.
function deviceText(volume) {
  if (!volume || volume.role === "free") return ""
  return String(volume.partition || volume.path || "")
}

// ------------------------------------------------------------ the overview

// A filesystem the file manager can show, on a partition that is not a
// boot or recovery one. Removable drives count whatever their size.
function opensAsPlace(volume, disk) {
  var efi = "c12a7328-f81f-11d2-ba4b-00a0c93ec93b", recovery = "de94bba4-06d1-4d40-a16a-bfd50179d6ac"
  if (!volume || volume.role !== "data") return false
  if (volume.locked || (volume.mounts || []).length > 0) return true
  if (["ntfs", "ntfs3", "exfat", "vfat", "ext2", "ext3", "ext4", "btrfs", "xfs", "f2fs", "udf", "iso9660", "hfsplus"].indexOf(volume.fstype) === -1) return false
  if (volume.parttype === efi || volume.parttype === recovery) return false
  return !!(disk && disk.removable) || Number(volume.size) >= 1073741824
}

// The tiles at the top of the page: every place files are opened from. The
// system first, then the other volumes of the internal disks, the USB
// drives, and the kept network shares. Each is
//   { key, kind: "system" | "disk" | "usb" | "share", name,
//     state: "open" | "mount" | "unlock" | "unreachable",
//     target (the folder it opens at, "" until it is mounted),
//     path (the device), space: { free, size, share } | null, line }
// `line` is what the tile says under the name: the room left, or its state.
// `usage` is the newest reading by UUID, as live() takes it.
function places(disks, shares, usage) {
  var out = []
  var parts = split(disks)
  // `wantSystem` picks the pass: the system's tile leads, wherever its disk
  // is, and the rest follow in the disks' own order.
  var add = function(disk, kind, wantSystem) {
    ;(disk.volumes || []).forEach(function(volume) {
      var system = volume.role === "system"
      if (system !== wantSystem) return
      if (!system && !opensAsPlace(volume, disk)) return
      var figures = live(volume, usage && volume.uuid ? usage[volume.uuid] : null)
      var mounted = (volume.mounts || []).length > 0
      var state = volume.locked ? "unlock" : mounted ? "open" : "mount"
      var space = mounted && figures && figures.free !== null ? { free: figures.free, size: figures.size, share: figures.share } : null
      out.push({
        key: volume.path, kind: system ? "system" : kind, name: volumeName(volume), state: state,
        target: !mounted ? "" : system ? "/" : mainMount(volume), path: volume.path, space: space,
        line: space ? usedOf(space.share * space.size, space.size)
          : state === "unlock" ? Words.fill(Words.t("storage.place.locked", "Locked · %1"), [bytes(volume.size)])
          : state === "mount" ? Words.fill(Words.t("storage.place.notMounted", "Not mounted · %1"), [bytes(volume.size)]) : bytes(volume.size)
      })
    })
  }
  parts.internal.concat(parts.removable).forEach(function(disk) { add(disk, "disk", true) })
  parts.internal.forEach(function(disk) { add(disk, "disk", false) })
  parts.removable.forEach(function(disk) { add(disk, "usb", false) })
  ;(shares || []).forEach(function(share) {
    // Someone else's, for them only: not a place this person can open.
    if (share.state === "private") return
    var names = shareName(share)
    var connected = share.state === "connected" && Number(share.size) > 0
    var space = connected ? { free: Number(share.avail), size: Number(share.size),
      share: Math.min(1, Math.max(0, 1 - Number(share.avail) / Number(share.size))) } : null
    out.push({
      key: "share:" + share.target, kind: "share", name: names.name,
      state: share.state === "unreachable" ? "unreachable" : "open", target: share.target, path: "", space: space,
      line: space ? usedOf(space.share * space.size, space.size)
        : share.state === "unreachable" ? Words.t("storage.place.unreachable", "Not reachable")
        : share.state === "connected" ? Words.fill(Words.t("storage.place.onServer", "On %1"), [names.server])
        : Words.t("storage.place.whenOpened", "Connects when opened")
    })
  })
  return out
}

// What activating a tile does, as its button says it.
function placeAction(place) {
  if (!place) return ""
  if (place.state === "unlock") return Words.fill(Words.t("storage.place.unlock", "Unlock %1…"), [place.name])
  if (place.state === "mount") return Words.fill(Words.t("storage.place.mount", "Mount %1"), [place.name])
  if (place.state === "unreachable") return Words.fill(Words.t("storage.place.cantReach", "%1 can't be reached"), [place.name])
  return Words.fill(Words.t("storage.openInFilesNamed", "Open %1 in Files"), [place.name])
}

// Internal disks first, as the system sees them; removable ones apart.
function split(disks) {
  var internal = [], removable = []
  ;(disks || []).forEach(function(disk) { (disk.removable ? removable : internal).push(disk) })
  return { internal: internal, removable: removable }
}

// ------------------------------------------------- changing volumes (D-376)

// A disk's rows: its volumes, each with what `disk-manage list` says of its
// partition (`can`, `partType`), then the partitions with nothing known on
// them (role "other") and the unallocated space (role "free"), as they lie
// on the disk. Volumes keep their own order, the system first.
function diskRows(disk) {
  var parts = (disk && disk.parts) || []
  var volumes = ((disk && disk.volumes) || []).map(function(volume) {
    var part = partOf(volume, parts)
    var out = {}
    for (var key in volume) out[key] = volume[key]
    out.can = part ? part.can || [] : []
    out.partType = part ? part.type || "" : ""
    return out
  })
  var others = parts.filter(function(part) { return part.kind === "free" || (!part.known && !volumes.some(function(v) { return partOf(v, [part]) })) })
  return volumes.concat(others.map(function(part) {
    if (part.kind === "free")
      return { path: "free:" + part.offset, role: "free", size: part.size, offset: part.offset, create: part.create !== false, mounts: [], can: [] }
    return { path: part.partition, partition: part.partition, role: "other", size: part.size, mounts: [], can: part.can || [], partType: part.type || "" }
  }))
}

function partOf(volume, parts) {
  for (var i = 0; i < parts.length; i++)
    if (parts[i].kind === "volume" && (parts[i].path === volume.path || parts[i].partition === (volume.partition || volume.path))) return parts[i]
  return null
}

// The strip over a disk's rows: { name, size, free } for each part, as they
// lie on the disk. Empty for a disk that is one volume.
function diskLayout(disk) {
  var parts = (disk && disk.parts) || []
  if (parts.length < 2 && !(parts.length === 1 && parts[0].kind === "free")) return []
  var rows = diskRows(disk)
  return parts.map(function(part) {
    if (part.kind === "free") return { name: volumeName({ role: "free" }), size: part.size, free: true }
    var row = null
    rows.forEach(function(r) { if (!row && r.role !== "free" && partOf(r, [part])) row = r })
    return { name: row ? volumeName(row) : Words.t("storage.partInUse", "In use"), size: part.size, free: false }
  })
}

// The file systems a volume can be made with, and what each is for.
function fileSystems(bytes) {
  var list = [
    { value: "btrfs", label: "btrfs", detail: Words.t("storage.fs.btrfs", "For this computer. Compresses files to save space.") },
    { value: "ext4", label: "ext4", detail: Words.t("storage.fs.ext4", "For this computer and other Linux systems.") },
    { value: "exfat", label: "exFAT", detail: Words.t("storage.fs.exfat", "Opens on Windows, macOS and Linux.") },
    { value: "ntfs", label: "NTFS", detail: Words.t("storage.fs.ntfs", "For Windows.") },
    { value: "fat32", label: "FAT32", detail: Words.t("storage.fs.fat32", "For cameras, consoles and firmware. Files up to 4 GB.") }
  ]
  // FAT32 ends at 2 TB.
  return list.filter(function(fs) { return fs.value !== "fat32" || !(Number(bytes) > 2e12) })
}

function canEncrypt(fs) { return fs === "btrfs" || fs === "ext4" }

// What a new volume starts as: what it is now, else exFAT on a drive that
// goes to other computers and btrfs on a disk that stays in this one.
function defaultFs(volume, disk) {
  var now = { btrfs: "btrfs", ext4: "ext4", exfat: "exfat", ntfs: "ntfs", ntfs3: "ntfs", vfat: "fat32" }[volume && volume.fstype]
  return now || (disk && disk.removable ? "exfat" : "btrfs")
}

// The menu of a volume and of a disk, as groups for Util.menuEntries:
// { id, label, enabled, destructive }. An internal disk is an
// administrator's to change. None where nothing can be done.
function volumeMenu(volume, disk, administrator) {
  var can = (volume && volume.can) || []
  if (!can.length || !(disk && (disk.removable || administrator === true))) return []
  var first = [], second = []
  if (can.indexOf("rename") !== -1) {
    first.push({ id: "rename", label: Words.t("storage.renameMore", "Rename…") })
    if (can.indexOf("resize") !== -1) first.push({ id: "resize", label: Words.t("storage.resizeMore", "Change size…") })
    else if (can.indexOf("delete") !== -1)
      first.push({ id: "resize", enabled: false, label: Words.fill(Words.t("storage.resizeNot", "Change size (not with %1)"), [fsName(volume.fstype)]) })
  }
  if (can.indexOf("format") !== -1) second.push({ id: "format", label: Words.t("storage.formatMore", "Format…") })
  if (can.indexOf("delete") !== -1) second.push({ id: "delete", label: Words.t("storage.deleteMore", "Delete…"), destructive: true })
  return [first, second]
}

function diskMenu(disk, administrator) {
  if (!disk || disk.erase !== true || !(disk.removable || administrator === true)) return []
  return [[{ id: "erase", label: Words.t("storage.eraseMore", "Erase disk…"), destructive: true }]]
}

// What the dialog is asked about (StorageVolumeDialog): a volume, a stretch
// of unallocated space or a whole disk.
function volumeTarget(volume, disk, space) {
  var figures = live(volume, space)
  return { path: volume.path, name: volumeName(volume), label: String(volume.label || ""), size: Number(volume.size) || 0,
    used: figures ? figures.used : 0, fs: defaultFs(volume, disk), starts: volume.partType === "efi", offset: volume.offset || 0,
    disk: disk ? disk.path : "", removable: !!disk && disk.removable === true }
}

function diskTarget(disk, usage) {
  var used = 0, names = []
  diskRows(disk).forEach(function(volume) {
    if (volume.role === "free" || volume.role === "other") return
    var figures = live(volume, usage && volume.uuid ? usage[volume.uuid] : null)
    if (figures) used += figures.used
    names.push(volumeName(volume))
  })
  return { path: disk.path, name: diskTitle(disk), label: "", size: Number(disk.size) || 0, used: used, names: names,
    fs: defaultFs(null, disk), offset: 0, disk: disk.path, removable: disk.removable === true }
}

function askTitle(mode, target) {
  var name = [target ? target.name : ""]
  switch (mode) {
    case "create": return Words.t("storage.createTitle", "Create volume")
    case "erase": return Words.fill(Words.t("storage.eraseTitle", "Erase %1"), name)
    case "rename": return Words.fill(Words.t("storage.renameTitle", "Rename %1"), name)
    case "resize": return Words.fill(Words.t("storage.resizeTitle", "Change size of %1"), name)
    case "delete": return Words.fill(Words.t("storage.deleteTitle", "Delete %1"), name)
    default: return Words.fill(Words.t("storage.formatTitle", "Format %1"), name)
  }
}

// What is lost, said before it is: the files there now, and for a disk the
// volumes by name.
function askWarning(mode, target) {
  if (!target || ["format", "erase", "delete"].indexOf(mode) === -1) return ""
  var what = mode === "erase" && target.names && target.names.length > 0 ? Words.list(target.names) : target.name
  var lost = target.used > 0
    ? Words.fill(Words.t("storage.losesUsed", "This erases everything on %1 (%2)."), [what, bytes(target.used)])
    : Words.fill(Words.t("storage.loses", "This erases everything on %1."), [what])
  return target.starts ? lost + " " + Words.t("storage.losesStart", "Another system on this computer may not start without it.") : lost
}

function askButton(mode) {
  return { create: Words.t("storage.create", "Create"), erase: Words.t("storage.erase", "Erase"), rename: Words.t("storage.rename", "Rename"),
    resize: Words.t("storage.resize", "Change size"), "delete": Words.t("common.delete", "Delete") }[mode] || Words.t("storage.format", "Format")
}

// Why a name can't be used with a file system ("" when it can), as
// disk-manage judges it. FAT32 keeps names in capitals.
function nameError(name, fs) {
  var text = String(name || "")
  if (text.trim() === "") return Words.t("storage.nameEmpty", "Enter a name.")
  // The label tools would take it for an option.
  if (text.trim().charAt(0) === "-") return Words.t("storage.nameStart", "A name can't start with a hyphen (-).")
  var longest = { btrfs: 255, ext4: 16, exfat: 11, ntfs: 32, fat32: 11, vfat: 11 }[fs] || 255
  var fat = fs === "fat32" || fs === "vfat"
  var length = fs === "btrfs" || fs === "ext4" ? unescape(encodeURIComponent(text.trim())).length : text.trim().length
  if (length > longest) return Words.fill(Words.t("storage.nameLong", "Use a shorter name. This file system takes up to %1 characters."), [longest])
  var not = fat ? /["*\/:<>?\\|+,.;=\[\]]|[^\x20-\x7e]/ : fs === "exfat" || fs === "ntfs" ? /["*\/:<>?\\|]/ : fs === "btrfs" ? /\// : null
  var bad = not ? not.exec(text) : null
  return bad ? Words.fill(Words.t("storage.nameCharacter", "This file system doesn't allow %1 in a name."), [bad[0]]) : ""
}

// A size typed as GB, in this language's or the plain way: bytes, or NaN.
function typedSize(text) {
  var plain = String(text || "").replace(/[\s\u00a0\u202f]/g, "").replace(/GB$/i, "")
  if (/^\d{1,3}([.,]\d{3})+$/.test(plain) && Number(plain.replace(/[.,]/g, "")) >= 1000 && plain.split(/[.,]/).length > 2) plain = plain.replace(/[.,]/g, "")
  plain = plain.replace(",", ".")
  return /^\d+(\.\d+)?$/.test(plain) ? Number(plain) * 1e9 : NaN
}

// Bytes as the size field shows them, in GB without grouping: never more
// than there is, so the largest size reads as one that can be typed back.
function sizeText(value) {
  var gb = Number(value) / 1e9
  var places = gb < 100 ? 2 : 1
  var factor = Math.pow(10, places)
  return String(Math.floor(gb * factor + 1e-6) / factor)
}

// The size to ask for: what was typed, kept to the limits it was shown as.
function askedSize(text, limits) {
  if (sizeText(limits.max) === String(text).trim()) return limits.max
  if (sizeText(limits.min) === String(text).trim()) return limits.min
  return Math.round(typedSize(text))
}

function sizeError(text, limits) {
  var size = askedSize(text, limits)
  if (isNaN(size)) return Words.t("storage.sizeNumber", "Enter a size in GB.")
  if (size < limits.min) return Words.fill(Words.t("storage.sizeSmall", "It needs at least %1."), [bytes(limits.min)])
  if (size > limits.max) return Words.fill(Words.t("storage.sizeLarge", "There is room for %1."), [bytes(limits.max)])
  return ""
}

// The line under the size: the range, or why one end of it is where it is.
function sizeHint(mode, limits) {
  if (!limits) return ""
  if (mode === "create") return Words.fill(Words.t("storage.sizeUpTo", "Up to %1"), [bytes(limits.max)])
  var range = Words.fill(Words.t("storage.sizeRange", "%1 to %2"), [bytes(limits.min), bytes(limits.max)])
  if (limits.shrinks && !limits.mounted)
    return (limits.max > limits.min ? range + ". " : "") + Words.t("storage.sizeMountFirst", "Mount it first to make it smaller.")
  if (limits.max <= limits.min) return Words.t("storage.sizeFixed", "Its files need all of it, and there is no unallocated space right after it.")
  return range
}

// The command of an answer: karchy-settings-storage's arguments.
function askArgs(mode, target, answer) {
  var secret = answer.password ? [mode === "resize" ? "password" : "encrypt"] : []
  switch (mode) {
    case "create": return ["create", target.disk, String(target.offset), String(answer.size), answer.fs, answer.name].concat(secret)
    case "erase": return ["erase", target.path, answer.fs, answer.name].concat(secret)
    case "format": return ["format", target.path, answer.fs, answer.name].concat(secret)
    case "rename": return ["rename", target.path, answer.name]
    case "resize": return ["resize", target.path, String(answer.size)].concat(secret)
    case "delete": return ["delete", target.path]
  }
  return []
}

// --------------------------------------------------- cleanup recommendations

// The rows of "Cleanup recommendations", in the order shown, from
// `karchy-storage-cleanup scan` (one JSON object per line, each as it is
// counted). `picked` is the person's own ticks by id; a row they haven't
// touched has its default: on for what comes back by itself (the package
// cache, temporary files), off for what is theirs to judge (the Trash,
// packages). A row with nothing to remove can't be ticked.
//   { id, title, info, bytes, size, known, empty, checked, packages }
// size is "Empty" (the Trash) or "None" with nothing to remove.
// known is false until that row's line has arrived.
var cleanupOrder = ["cache", "temp", "trash", "orphans"]
function cleanupTitle(id) {
  if (id === "cache") return Words.t("storage.cleanup.cache", "Package cache")
  if (id === "temp") return Words.t("storage.cleanup.temp", "Temporary files")
  if (id === "trash") return Words.t("storage.cleanup.trash", "Trash")
  return Words.t("storage.cleanup.orphans", "Unneeded packages")
}
var cleanupOnByDefault = { cache: true, temp: true }

function cleanupItems(text) {
  var items = {}
  String(text || "").split("\n").forEach(function(line) {
    try {
      var item = JSON.parse(line)
      if (item && typeof item.id === "string" && cleanupOrder.indexOf(item.id) >= 0) items[item.id] = item
    } catch (e) {}
  })
  return items
}

// What a row is, read once behind its (i). The Trash needs none.
function cleanupInfo(id) {
  if (id === "cache") return Words.t("storage.cleanup.cacheInfo", "Downloaded copies of older package versions and of packages no longer installed. The newest version of each installed package is kept.")
  if (id === "temp") return Words.t("storage.cleanup.tempInfo", "Files apps keep to start and load faster; they make them again when needed. What open apps are using stays.")
  if (id === "orphans") return Words.t("storage.cleanup.orphansInfo", "Packages that came with something else and that nothing needs any more. They are listed by name before anything is removed.")
  return ""
}

// The size, or a word for nothing to remove.
function cleanupSize(id, item) {
  if (!item) return ""
  if ((Number(item.count) || 0) === 0) return id === "trash" ? Words.t("storage.cleanup.empty", "Empty") : Words.t("storage.cleanup.none", "None")
  return bytes(Number(item.bytes) || 0)
}

function cleanupRows(items, picked) {
  return cleanupOrder.map(function(id) {
    var item = items ? items[id] : null
    var bytesNow = item ? Number(item.bytes) || 0 : 0
    var empty = !item || (Number(item.count) || 0) === 0
    var choice = picked && picked[id] !== undefined ? picked[id] === true : cleanupOnByDefault[id] === true
    return {
      id: id, title: cleanupTitle(id), info: cleanupInfo(id),
      bytes: bytesNow, size: cleanupSize(id, item), known: !!item, empty: empty,
      checked: !empty && choice, packages: item && Array.isArray(item.packages) ? item.packages : []
    }
  })
}

function cleanupChecked(rows) {
  return (rows || []).filter(function(row) { return row.checked })
}

function cleanupTotal(rows) {
  return cleanupChecked(rows).reduce(function(sum, row) { return sum + row.bytes }, 0)
}

// The button: "Clean up 1.25 GB", or "Clean up" with nothing ticked (it is
// disabled then). Packages are counted by their installed size.
function cleanupLabel(rows) {
  return cleanupChecked(rows).length === 0 ? Words.t("storage.cleanUp", "Clean up")
    : Words.fill(Words.t("storage.cleanUpSize", "Clean up %1"), [bytes(cleanupTotal(rows))])
}

// `karchy-storage-cleanup clean`'s arguments for the ticked rows. The
// packages go by name: the ones listed are the ones removed.
function cleanupArgs(rows) {
  return cleanupChecked(rows).map(function(row) {
    return row.id === "orphans" ? "orphans=" + row.packages.map(function(p) { return p.name }).join(",") : row.id
  })
}

// What can't be taken back is asked first: "" when the ticked rows need no
// question (the cache and temporary files come back by themselves).
function cleanupQuestion(rows) {
  var parts = []
  cleanupChecked(rows).forEach(function(row) {
    if (row.id === "trash") parts.push(Words.t("storage.cleanup.trashGone", "everything in the Trash is deleted for good"))
    if (row.id === "orphans")
      parts.push(Words.fill(Words.tn("storage.cleanup.packagesGone", row.packages.length, "%1 package is removed (%2)", "%1 packages are removed (%2)"),
        [row.packages.length, row.packages.map(function(p) { return p.name }).join(", ")]))
  })
  if (parts.length === 0) return ""
  var text = parts.join(Words.t("storage.cleanup.join", ", and "))
  return Words.fill(Words.t("storage.cleanup.ask", "Clean up %1? %2."), [bytes(cleanupTotal(rows)), text.charAt(0).toUpperCase() + text.slice(1)])
}

// What `clean` printed, as the page says it:
//   { cancelled, freed, failures: ["…"], text, kind }
// text is "" for a cancel (the password prompt was closed: nothing happened,
// nothing to say).
function cleanupOutcome(text) {
  var freed = 0, failures = [], cancelled = false, done = 0
  String(text || "").split("\n").forEach(function(line) {
    var words = line.split(" ")
    if (words[0] === "cancelled") cancelled = true
    else if (words[0] === "done" && words.length === 3) { done++; freed += Number(words[2]) || 0 }
    else if (words[0] === "failed" && words.length > 2) failures.push(words.slice(2).join(" "))
  })
  var said = cancelled ? "" : done > 0 ? Words.fill(Words.t("storage.cleanup.freed", "Freed %1."), [bytes(freed)]) : ""
  return { cancelled: cancelled, freed: freed, failures: failures,
    text: failures.length > 0 ? (said !== "" ? said + " " : "") + failures.join(" ") : said,
    kind: failures.length > 0 ? "error" : "info" }
}

// What `karchy-snapshot-list --json` printed, as the list of restore points
// (newest first), or null when it said none can be listed in this session.
function restorePoints(text) {
  var data
  try { data = JSON.parse(text) } catch (e) { return null }
  return data && Array.isArray(data.restorePoints) ? data.restorePoints : null
}

// The description a restore point gets for what was typed, as
// karchy-snapshot-create makes it: "Before " in front unless it is there.
// "" for nothing typed (the page makes none without a description).
function restorePointName(typed) {
  var text = String(typed || "").trim()
  if (text === "") return ""
  if (/^before /i.test(text)) return "B" + text.slice(1)
  // The name karchy-snapshot-create gives it, stored with the snapshot.
  return "Before " + text
}

// The line under the description box: what the boot menu will call it.
function restorePointHint(typed) {
  var name = restorePointName(typed)
  if (name === "") return Words.t("storage.point.hint", "Say what you are about to change. The date and time are added automatically.")
  return Words.fill(Words.t("storage.point.listedAs", "Listed as “%1”, with the date and time."), [name])
}

// "Today 04:12", "Yesterday 04:12", "12 Nov 04:12", and "12 Nov 2025" for
// another year: a restore point's date in the list. With `shortDate`
// (I18n.shortDate, the regional format's), an older one is that date and
// its time, as Files writes a date.
function restorePointDate(seconds, nowMs, shortDate) {
  var then = new Date(Number(seconds) * 1000)
  var now = new Date(nowMs)
  if (!isFinite(then.getTime()) || Number(seconds) <= 0) return ""
  var day = function(d) { return new Date(d.getFullYear(), d.getMonth(), d.getDate()).getTime() }
  var days = Math.round((day(now) - day(then)) / 86400000)
  if (days === 0) return Words.fill(Words.t("storage.point.today", "Today %1"), [clock(then)])
  if (days === 1) return Words.fill(Words.t("storage.point.yesterday", "Yesterday %1"), [clock(then)])
  if (shortDate) return shortDate(then) + " " + clock(then)
  var date = then.getDate() + " " + months[then.getMonth()]
  return then.getFullYear() === now.getFullYear() ? date + " " + clock(then) : date + " " + then.getFullYear()
}

function restorePointKind(kind) {
  if (kind === "update") return Words.t("storage.point.kindUpdate", "Update")
  if (kind === "apps") return Words.t("storage.point.kindApps", "Apps")
  if (kind === "manual") return Words.t("storage.point.kindManual", "Manual")
  if (kind === "package") return Words.t("storage.point.kindPackage", "Package change")
  return ""
}

// A package change's description in words. snap-pac describes the restore
// point it takes before pacman runs by pacman's own command line, cut at 72
// characters ("pacman --color auto -S --noconfirm -- cachyos/claude-code"):
// that becomes "Installed claude-code", "Removed htop", "Updated all
// packages". Anything else, or a command it can't read for sure, stays as it
// was.
var pacmanDescriptionLimit = 72
var pacmanOptionsWithValue = ["--color", "--config", "--dbpath", "-b", "--root", "-r", "--cachedir", "--gpgdir",
  "--hookdir", "--logfile", "--arch", "--sysroot", "--assume-installed", "--ignore", "--ignoregroup",
  "--overwrite", "--print-format"]
function packageChangeWords(text) {
  var raw = String(text || "")
  var words = raw.trim().split(/\s+/)
  if (!/^(\S*\/)?(pacman|paru|yay)$/.test(words[0] || "")) return raw
  var op = "", upgrade = false, targets = []
  var onlyTargets = false
  for (var i = 1; i < words.length; i++) {
    var w = words[i]
    if (onlyTargets || w.charAt(0) !== "-") { targets.push(w); continue }
    if (w === "--") { onlyTargets = true; continue }
    if (pacmanOptionsWithValue.indexOf(w) !== -1) { i++; continue }
    if (w.slice(0, 2) === "--") {
      var long = { "--sync": "S", "--remove": "R", "--upgrade": "U" }[w]
      if (long) { if (op !== "" && op !== long) return raw; op = long }
      else if (w === "--sysupgrade") upgrade = true
      // An operation it doesn't change packages with: as it was.
      else if (["--database", "--query", "--deptest", "--files"].indexOf(w) !== -1) return raw
      continue
    }
    // A cluster of short options, "-Syu".
    for (var c = 1; c < w.length; c++) {
      var letter = w.charAt(c)
      if ("SRU".indexOf(letter) !== -1) { if (op !== "" && op !== letter) return raw; op = letter }
      else if ("DQTF".indexOf(letter) !== -1) return raw
      else if (letter === "u" && op === "S") upgrade = true
    }
  }
  if (op === "") return raw
  // snap-pac cut the line short: its last word may be half a name.
  var cut = raw.length >= pacmanDescriptionLimit
  if (cut) targets.pop()
  var names = targets.map(function(t) {
    var name = t.slice(t.lastIndexOf("/") + 1)
    // A package file: its name without the version, release and architecture.
    return op === "U" ? name.replace(/-[^-]+-[^-]+-[^-]+\.pkg\.tar(\.[a-z0-9]+)?$/, "") : name
  }).filter(function(n) { return n !== "" })
  // "a", "a and b", "a, b and c", "a, b and 3 more"; "a, b and more" where
  // the line was cut.
  var list = function() {
    if (names.length === 0) return ""
    if (names.length === 1 && !cut) return names[0]
    var head = names.slice(0, 2)
    if (cut) return Words.fill(Words.t("storage.point.namesAndMore", "%1 and more"), [head.join(", ")])
    if (names.length > 3) return Words.fill(Words.tn("storage.point.namesMore", names.length - 2, "%1 and %2 more", "%1 and %2 more"), [head.join(", "), names.length - 2])
    return Words.fill(Words.t("common.listAnd", "%1 and %2"), [names.slice(0, -1).join(", "), names[names.length - 1]])
  }
  var said = list()
  if (op === "S" && upgrade)
    return said !== "" ? Words.fill(Words.t("storage.point.updatedAllAnd", "Updated all packages and installed %1"), [said])
      : Words.t("storage.point.updatedAll", "Updated all packages")
  if (said === "") return raw
  return Words.fill(op === "R" ? Words.t("storage.point.removed", "Removed %1") : Words.t("storage.point.installed", "Installed %1"), [said])
}

// The list's rows, newest first: { number, date, description, kind }. All of
// them when `all`, else the newest `restorePointsShown`.
var restorePointsShown = 5
function restorePointRows(points, nowMs, all, shortDate) {
  if (!Array.isArray(points)) return []
  var rows = points.filter(function(p) { return p && typeof p === "object" }).map(function(p) {
    return { number: Number(p.number), date: restorePointDate(p.date, nowMs, shortDate),
      description: p.kind === "package" ? packageChangeWords(p.description) : String(p.description || ""),
      kind: restorePointKind(p.kind) }
  })
  return all ? rows : rows.slice(0, restorePointsShown)
}

// How `restore-point check` judged the description: "" when it may be used,
// else the sentence to show under the box.
function restorePointRefusal(exitCode, stderr) {
  if (exitCode === 0) return ""
  var said = lastLine(stderr)
  if (exitCode === 65 && said !== "") return said
  return said !== "" ? said : Words.t("storage.point.notChecked", "The description could not be checked.")
}

function lastLine(text) {
  var lines = String(text || "").split("\n").map(function(l) { return l.trim() }).filter(function(l) { return l !== "" })
  return lines.length > 0 ? lines[lines.length - 1] : ""
}

// How `karchy-snapshot-create --json` ended, as the page says it:
//   { state: "created" | "cancelled" | "refused" | "failed", text }
// A closed password prompt (130) says nothing: nothing happened. A refused
// description (65) is shown under the box; a failure above it.
function restorePointOutcome(exitCode, stdout, stderr) {
  if (exitCode === 130) return { state: "cancelled", text: "" }
  var said = lastLine(stderr)
  if (exitCode === 65) return { state: "refused", text: said !== "" ? said : Words.t("storage.point.refused", "That description can't be used.") }
  if (exitCode !== 0) return { state: "failed", text: said !== "" ? said : Words.t("storage.point.failed", "No restore point was made.") }
  var made
  try { made = JSON.parse(stdout) } catch (e) { made = null }
  return { state: "created", text: made && made.description
    ? Words.fill(Words.t("storage.point.createdNamed", "The restore point “%1” was created."), [made.description])
    : Words.t("storage.point.created", "The restore point was created.") }
}

if (typeof module !== "undefined") {
  module.exports = {
    bytes: bytes, diskSize: diskSize, live: live, liveLine: liveLine, fsName: fsName,
    mountsText: mountsText, mainMount: mainMount, volumeName: volumeName, volumeDetail: volumeDetail,
    diskTitle: diskTitle, diskKind: diskKind, healthFor: healthFor, health: health,
    beesLine: beesLine, shareName: shareName, shareState: shareState,
    diskAccess: diskAccess, shareAccess: shareAccess, accessLabel: accessLabel,
    volumeActions: volumeActions, split: split, deviceText: deviceText,
    diskRows: diskRows, diskLayout: diskLayout, fileSystems: fileSystems, canEncrypt: canEncrypt, defaultFs: defaultFs,
    volumeMenu: volumeMenu, diskMenu: diskMenu, volumeTarget: volumeTarget, diskTarget: diskTarget,
    askTitle: askTitle, askWarning: askWarning, askButton: askButton, nameError: nameError, typedSize: typedSize,
    sizeText: sizeText, askedSize: askedSize, sizeError: sizeError, sizeHint: sizeHint, askArgs: askArgs,
    opensAsPlace: opensAsPlace, places: places, placeAction: placeAction,
    cleanupItems: cleanupItems, cleanupRows: cleanupRows, cleanupTotal: cleanupTotal, cleanupLabel: cleanupLabel,
    cleanupArgs: cleanupArgs, cleanupQuestion: cleanupQuestion, cleanupOutcome: cleanupOutcome,
    restorePoints: restorePoints, restorePointName: restorePointName, restorePointHint: restorePointHint,
    restorePointDate: restorePointDate, restorePointRows: restorePointRows, restorePointsShown: restorePointsShown,
    restorePointRefusal: restorePointRefusal, restorePointOutcome: restorePointOutcome,
    packageChangeWords: packageChangeWords
  }
}
