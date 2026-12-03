.import "../../Commons/Format.js" as Format

// The sums and the words of Settings › Storage, apart from the page so they
// can be checked on their own (tests/storage-model.js). Everything here works
// on what `karchy-settings-storage status`, `shares` and `bees` print.

// A size as karchy writes one: Commons/Format.js.
function bytes(value) {
  return Format.bytes(value)
}

// A whole disk's size the way its box says it: "1 TB", "500 GB", "43 GB".
function diskSize(value) {
  var n = Number(value)
  if (!isFinite(n) || n <= 0) return ""
  var units = ["B", "kB", "MB", "GB", "TB", "PB"]
  var unit = 0
  while (n >= 999.5 && unit < units.length - 1) { n /= 1000; unit++ }
  var text = n < 9.95 ? n.toFixed(1).replace(/\.0$/, "") : String(Math.round(n))
  return text + " " + units[unit]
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
  return bytes(figures.used) + " used of " + bytes(figures.size)
}

function fsName(fstype) {
  var names = { vfat: "FAT", exfat: "exFAT", ntfs: "NTFS", ntfs3: "NTFS", swap: "swap space" }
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
  if (list.length === 2) return list[0] + " and " + list[1]
  return list[0] + ", " + list[1] + " and " + (list.length - 2) + " more"
}

// The mount point a volume is opened at in the file manager: the shortest.
function mainMount(volume) {
  var list = ((volume && volume.mounts) || []).slice().sort(function(a, b) { return a.length - b.length })
  return list.length ? list[0] : ""
}

function volumeName(volume) {
  if (!volume) return ""
  if (volume.role === "system") return "System"
  if (volume.role === "boot") return "Boot"
  if (volume.role === "swap") return "Swap"
  // The name given to a kept disk (the installer's, as Files shows it), then
  // its own label.
  if (volume.keptName) return String(volume.keptName)
  if (volume.label) return String(volume.label)
  var mount = mainMount(volume)
  if (mount) return mount.split("/").pop() || mount
  if (volume.locked) return "Encrypted volume"
  return bytes(volume.size) + " volume"
}

// "btrfs, encrypted · / and /home", "ext4 · not mounted", "locked".
function volumeDetail(volume) {
  if (!volume) return ""
  if (volume.locked) return "encrypted, locked"
  var kind = fsName(volume.fstype) + (volume.encrypted ? ", encrypted" : "")
  if (volume.role === "swap") return kind
  var where = mountsText(volume.mounts)
  return kind + " · " + (where !== "" ? where : "not mounted")
}

function diskTitle(disk) {
  if (!disk) return ""
  if (disk.model) return String(disk.model)
  if (disk.transport === "virtio") return "Virtual disk"
  return "Disk " + disk.name
}

// "NVMe, 1 TB".
function diskKind(disk) {
  var names = { nvme: "NVMe", sata: "SATA", ata: "SATA", usb: "USB", mmc: "Card", virtio: "Virtual", sas: "SAS", scsi: "SCSI" }
  var kind = names[disk && disk.transport] || ""
  var size = diskSize(disk && disk.size)
  return kind !== "" ? kind + ", " + size : size
}

var problems = {
  "failing": "the disk reports that it is failing",
  "critical": "the disk raised a critical warning",
  "media-errors": "data could not be read or written",
  "spare-low": "its spare blocks are nearly used up",
  "reallocated": "damaged blocks were replaced by spares",
  "pending": "blocks are waiting to be replaced",
  "unreadable": "blocks can't be read",
  "worn": "it is near the end of its rated life"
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
  if (typeof h.wear === "number") facts.push(Math.round(h.wear) + "% worn")
  if (typeof h.temperature === "number") facts.push(Math.round(h.temperature) + " °C")
  var found = (h.problems || []).map(function(code) { return problems[code] }).filter(function(text) { return !!text })
  var details = found.length ? found.join("; ") : ""
  if (details !== "") details = details.charAt(0).toUpperCase() + details.slice(1) + ". Back up what is on this disk."
  var state = ["good", "warning", "asleep"].indexOf(h.health) !== -1 ? h.health : "unknown"
  return { state: state, text: state === "asleep" ? "" : state, facts: facts.join(", "), details: details }
}

function plural(n, unit) { return n + " " + unit + (n === 1 ? "" : "s") }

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
  if (bees.lockedOff) return "Off in this release"
  if (!bees.on && !bees.active) return "Off"
  if (!bees.active) return bees.failed ? "Stopped with an error" : bees.waitsForPower ? "Paused" : "Stopped"
  if (bees.state === "idle") return "Idle"
  if (bees.state === "starting") return "Running"
  if (bees.state === "scanning")
    return bees.firstPass || !(bees.backlog >= 0 && bees.backlog <= beesKeepingUp) ? "Running" : "On"
  return "On"
}

// "media" and "truenas" from "//truenas/media".
function shareName(share) {
  var parts = String((share && share.source) || "").replace(/^\/+/, "").split("/")
  return { server: parts[0] || "", name: parts.slice(1).join("/") || String((share && share.target) || "") }
}

function shareState(share) {
  var state = share && share.state
  if (state === "private") return "only " + ((share && share.keeper) || "its keeper") + " can open it"
  return state === "connected" ? "connected" : state === "unreachable" ? "not reachable" : "connects when opened"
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
  var options = [{ value: "everyone", label: "Everyone on this computer" }, { value: "me", label: "Only me" }]
  var value = access
  if (access === "me" && !volume.accessMine) {
    value = "other"
    options.push({ value: "other", label: owner ? "Only " + owner : "Only its owner" })
  } else if (access === "read") {
    options.push({ value: "read", label: owner ? "Only " + owner + " can change files" : "Everyone can open, not change" })
  }
  return { value: value, options: options, canChange: administrator === true,
    note: administrator === true ? "" : "An administrator can change this." }
}

// A share is its keeper's, as a mapped drive is: theirs alone by default.
// For everyone, the others use it with the keeper's sign-in on the server.
function shareAccess(share) {
  var access = String((share && share.access) || "")
  if (access !== "everyone" && access !== "me" && access !== "read") return null
  var keeper = String(share.keeper || "")
  var names = shareName(share)
  var options = [{ value: "me", label: share.mine || !keeper ? "Only me" : "Only " + keeper },
    { value: "everyone", label: "Everyone on this computer" }]
  if (access === "read") options.push({ value: "read", label: "Everyone can open" })
  var whose = share.mine ? "your" : keeper ? keeper + "'s" : "its keeper's"
  return { value: access, options: options, canChange: share.manage === true,
    note: access === "everyone" ? "Everyone uses " + whose + " account on " + names.server + "."
      : share.manage === true ? "" : (keeper || "The person who kept it") + " or an administrator can change this." }
}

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
  if (!volume || volume.role === "swap") return out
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
  if (!volume) return ""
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
        line: space ? bytes(space.share * space.size) + " used of " + bytes(space.size)
          : state === "unlock" ? "Locked · " + bytes(volume.size)
          : state === "mount" ? "Not mounted · " + bytes(volume.size) : bytes(volume.size)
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
      line: space ? bytes(space.share * space.size) + " used of " + bytes(space.size)
        : share.state === "unreachable" ? "Not reachable" : share.state === "connected" ? "On " + names.server : "Connects when opened"
    })
  })
  return out
}

// What activating a tile does, as its button says it.
function placeAction(place) {
  if (!place) return ""
  if (place.state === "unlock") return "Unlock " + place.name + "…"
  if (place.state === "mount") return "Mount " + place.name
  if (place.state === "unreachable") return place.name + " can't be reached"
  return "Open " + place.name + " in Files"
}

// Internal disks first, as the system sees them; removable ones apart.
function split(disks) {
  var internal = [], removable = []
  ;(disks || []).forEach(function(disk) { (disk.removable ? removable : internal).push(disk) })
  return { internal: internal, removable: removable }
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
var cleanupTitles = { cache: "Package cache", temp: "Temporary files", trash: "Trash", orphans: "Unneeded packages" }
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
var cleanupInfo = {
  cache: "Downloaded copies of older package versions and of packages no longer installed. The newest version of each installed package is kept.",
  temp: "Files apps keep to start and load faster; they make them again when needed. What open apps are using stays.",
  orphans: "Packages that came with something else and that nothing needs any more. They are listed by name before anything is removed."
}

// The size, or a word for nothing to remove.
function cleanupSize(id, item) {
  if (!item) return ""
  if ((Number(item.count) || 0) === 0) return id === "trash" ? "Empty" : "None"
  return bytes(Number(item.bytes) || 0)
}

function cleanupRows(items, picked) {
  return cleanupOrder.map(function(id) {
    var item = items ? items[id] : null
    var bytesNow = item ? Number(item.bytes) || 0 : 0
    var empty = !item || (Number(item.count) || 0) === 0
    var choice = picked && picked[id] !== undefined ? picked[id] === true : cleanupOnByDefault[id] === true
    return {
      id: id, title: cleanupTitles[id], info: cleanupInfo[id] || "",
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
  return cleanupChecked(rows).length === 0 ? "Clean up" : "Clean up " + bytes(cleanupTotal(rows))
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
    if (row.id === "trash") parts.push("everything in the Trash is deleted for good")
    if (row.id === "orphans") parts.push(plural(row.packages.length, "package") + " "
      + (row.packages.length === 1 ? "is" : "are") + " removed (" + row.packages.map(function(p) { return p.name }).join(", ") + ")")
  })
  if (parts.length === 0) return ""
  var text = parts.join(", and ")
  return "Clean up " + bytes(cleanupTotal(rows)) + "? " + text.charAt(0).toUpperCase() + text.slice(1) + "."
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
  var said = cancelled ? "" : done > 0 ? "Freed " + bytes(freed) + "." : ""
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
  return "Before " + text
}

// The line under the description box: what the boot menu will call it.
function restorePointHint(typed) {
  var name = restorePointName(typed)
  if (name === "") return "Say what you are about to change. The date and time are added automatically."
  return "Listed as “" + name + "”, with the date and time."
}

// "Today 04:12", "Yesterday 04:12", "12 Nov 04:12", and "12 Nov 2025" for
// another year: a restore point's date in the list.
function restorePointDate(seconds, nowMs) {
  var then = new Date(Number(seconds) * 1000)
  var now = new Date(nowMs)
  if (!isFinite(then.getTime()) || Number(seconds) <= 0) return ""
  var day = function(d) { return new Date(d.getFullYear(), d.getMonth(), d.getDate()).getTime() }
  var days = Math.round((day(now) - day(then)) / 86400000)
  if (days === 0) return "Today " + clock(then)
  if (days === 1) return "Yesterday " + clock(then)
  var date = then.getDate() + " " + months[then.getMonth()]
  return then.getFullYear() === now.getFullYear() ? date + " " + clock(then) : date + " " + then.getFullYear()
}

var restorePointKinds = { update: "Update", apps: "Apps", manual: "Manual", "package": "Package change" }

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
  var list = function(verb) {
    if (names.length === 0) return ""
    var items = cut ? names.slice(0, 2).concat(["more"])
      : names.length > 3 ? names.slice(0, 2).concat([(names.length - 2) + " more"]) : names
    var last = items[items.length - 1]
    return verb + " " + (items.length === 1 ? last : items.slice(0, -1).join(", ") + " and " + last)
  }
  if (op === "S" && upgrade) {
    var also = list("installed")
    return "Updated all packages" + (also !== "" ? " and " + also : "")
  }
  var said = list(op === "R" ? "Removed" : "Installed")
  return said !== "" ? said : raw
}

// The list's rows, newest first: { number, date, description, kind }. All of
// them when `all`, else the newest `restorePointsShown`.
var restorePointsShown = 5
function restorePointRows(points, nowMs, all) {
  if (!Array.isArray(points)) return []
  var rows = points.filter(function(p) { return p && typeof p === "object" }).map(function(p) {
    return { number: Number(p.number), date: restorePointDate(p.date, nowMs),
      description: p.kind === "package" ? packageChangeWords(p.description) : String(p.description || ""),
      kind: restorePointKinds[p.kind] || "" }
  })
  return all ? rows : rows.slice(0, restorePointsShown)
}

// How `restore-point check` judged the description: "" when it may be used,
// else the sentence to show under the box.
function restorePointRefusal(exitCode, stderr) {
  if (exitCode === 0) return ""
  var said = lastLine(stderr)
  if (exitCode === 65 && said !== "") return said
  return said !== "" ? said : "The description could not be checked."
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
  if (exitCode === 65) return { state: "refused", text: said !== "" ? said : "That description can't be used." }
  if (exitCode !== 0) return { state: "failed", text: said !== "" ? said : "No restore point was made." }
  var made
  try { made = JSON.parse(stdout) } catch (e) { made = null }
  var name = made && made.description ? " “" + made.description + "”" : ""
  return { state: "created", text: "The restore point" + name + " was created." }
}

if (typeof module !== "undefined") {
  module.exports = {
    bytes: bytes, diskSize: diskSize, live: live, liveLine: liveLine, fsName: fsName,
    mountsText: mountsText, mainMount: mainMount, volumeName: volumeName, volumeDetail: volumeDetail,
    diskTitle: diskTitle, diskKind: diskKind, healthFor: healthFor, health: health,
    beesLine: beesLine, shareName: shareName, shareState: shareState,
    diskAccess: diskAccess, shareAccess: shareAccess, accessLabel: accessLabel,
    volumeActions: volumeActions, split: split, deviceText: deviceText,
    opensAsPlace: opensAsPlace, places: places, placeAction: placeAction, plural: plural,
    cleanupItems: cleanupItems, cleanupRows: cleanupRows, cleanupTotal: cleanupTotal, cleanupLabel: cleanupLabel,
    cleanupArgs: cleanupArgs, cleanupQuestion: cleanupQuestion, cleanupOutcome: cleanupOutcome,
    restorePoints: restorePoints, restorePointName: restorePointName, restorePointHint: restorePointHint,
    restorePointDate: restorePointDate, restorePointRows: restorePointRows, restorePointsShown: restorePointsShown,
    restorePointRefusal: restorePointRefusal, restorePointOutcome: restorePointOutcome,
    packageChangeWords: packageChangeWords
  }
}
