.pragma library
.import "../../Commons/Words.js" as Words

// The VMs plugin's one model, shared by the bar panel and the window so both
// say the same thing: a VM's name, icon (osIcon), status line (statusLine) and
// status color (statusRole), and what its run switch does. Input is the output of
// `karchy-vm list --json`: one object per VM with its settings, its state
// (running | starting | stopping | stopped), what is being done to it
// (busy) and what last failed (failed), and, while it runs, the QEMU
// process's resident memory. Live CPU and memory come from `karchy-vm
// stats` (parseStats) while something shows them.

function parse(text) {
  try {
    var list = JSON.parse(String(text || "").trim() || "[]")
    return Array.isArray(list) ? list : []
  } catch (e) {
    return null
  }
}

function isRunning(vm) {
  return !!vm && vm.state !== "stopped"
}

// Running VMs first, then by name.
function sorted(vms) {
  return (vms || []).slice().sort(function(a, b) {
    var ra = isRunning(a) ? 0 : 1
    var rb = isRunning(b) ? 0 : 1
    if (ra !== rb) return ra - rb
    return String(a.name).localeCompare(String(b.name))
  })
}

function runningNames(vms) {
  return (vms || []).filter(isRunning).map(function(vm) { return vm.name })
}

function find(vms, name) {
  for (var i = 0; i < (vms || []).length; i++)
    if (vms[i].name === name) return vms[i]
  return null
}

// A VM's memory and its disk, as Commons/Format.js writes memory: vm.conf
// sets both in binary units ("4G", "64G"), so the size someone chose reads
// as they chose it, "64 GB".
function formatBytes(bytes) {
  return Words.memory(Number(bytes) || 0)
}

// vm.conf sizes: "4G", "512M" or plain MiB.
function ramBytes(ram) {
  var m = /^(\d+)([MG]?)$/.exec(String(ram || ""))
  if (!m) return 0
  var n = Number(m[1])
  return m[2] === "G" ? n * 1073741824 : n * 1048576
}

function ramLabel(ram) {
  var m = /^(\d+)([MG]?)$/.exec(String(ram || ""))
  if (!m) return String(ram || "")
  return Words.memory(ramBytes(ram))
}

// One line of `karchy-vm stats`: name -> { cpu (a % of the VM's own CPUs,
// undefined until there are two readings to compare), memory, disk }, or
// null when the line isn't one.
function parseStats(line) {
  var data
  try { data = JSON.parse(String(line || "")) } catch (e) { return null }
  if (!data || typeof data !== "object" || Array.isArray(data)) return null
  var out = {}
  for (var name in data) {
    var s = data[name] || {}
    out[name] = {
      cpu: typeof s.cpu === "number" ? s.cpu : undefined,
      memory: Number(s.memory) || 0,
      disk: Number(s.disk) || 0
    }
  }
  return out
}

function stateLabel(state) {
  if (state === "running") return Words.t("vms.running", "Running")
  if (state === "starting") return Words.t("vms.starting", "Starting")
  if (state === "stopping") return Words.t("vms.shuttingDown", "Shutting down")
  return Words.t("vms.stopped", "Stopped")
}

// The guest ignored the last shutdown request (`karchy-vm stop` gave up
// waiting): said until it stops, is asked again or its screen is shown.
function shutdownIgnored(vm) {
  return !!vm && vm.state !== "stopped" && vm.shutdown_ignored === true
}

// What is under way on a VM, { action, since } (since in epoch seconds, 0
// when unknown), or null: the panel's or window's own request (`local`,
// from the click until the list shows its result), else karchy-vm's record
// of a command that runs (vm.busy, whoever started it), else the unit
// itself starting or stopping. Actions are karchy-vm's: start, stop,
// restart, kill, clone, set:<key>, share, snapshot-create,
// snapshot-restore, snapshot-delete, delete, and the window's create.
function activity(vm, local) {
  if (local && local.action) return local
  if (!vm) return null
  if (vm.busy && vm.busy.action) return { action: String(vm.busy.action), since: Number(vm.busy.since) || 0 }
  if (vm.state === "starting") return { action: "start", since: 0 }
  if (vm.state === "stopping") return { action: "stop", since: 0 }
  return null
}

// An action under way in words, as a verb with "…".
function activityLabel(action) {
  var a = String(action || "")
  if (a === "start") return Words.t("vms.startingDots", "Starting…")
  if (a === "stop") return Words.t("vms.shuttingDownDots", "Shutting down…")
  if (a === "restart") return Words.t("vms.restartingDots", "Restarting…")
  if (a === "kill") return Words.t("vms.forcingOff", "Forcing off…")
  if (a === "clone") return Words.t("vms.cloningDots", "Cloning…")
  if (a === "create") return Words.t("vms.creatingDots", "Creating…")
  if (a === "copy") return Words.t("vms.copyingDiskDots", "Copying the disk…")
  if (a === "delete") return Words.t("vms.deletingDots", "Deleting…")
  if (a === "snapshot-create") return Words.t("vms.takingSnapshotDots", "Taking snapshot…")
  if (a === "snapshot-restore") return Words.t("vms.restoringDots", "Restoring…")
  if (a === "snapshot-delete") return Words.t("vms.deletingSnapshotDots", "Deleting snapshot…")
  if (a === "set:disk_size") return Words.t("vms.growingDiskDots", "Growing disk…")
  return Words.t("vms.savingDots", "Saving…")
}

// A create that copies a disk image, as the New VM page says it.
function copying(act) {
  return act ? { action: "copy", since: act.since } : null
}

// Seconds as a clock, "0:07", "1:30", "12:05".
function clock(seconds) {
  var s = Math.max(0, Math.floor(Number(seconds) || 0))
  return Math.floor(s / 60) + ":" + pad2(s % 60)
}

// The words for an activity at `now` (ms): how long it has taken once that
// is worth saying (3 s), so a guest that takes its time to shut down, or a
// large disk being copied, is seen to be still at it. No `now` (0), no
// time: a narrow list leaves it to the page.
function activityText(act, now) {
  if (!act) return ""
  var label = activityLabel(act.action)
  var seconds = act.since > 0 && now > 0 ? Math.floor(Number(now) / 1000) - act.since : 0
  return seconds >= 3 ? label + " " + clock(seconds) : label
}

// The run switch's own changes, which it shows on its knob; any other
// action shows its spinner on the status line.
function switchBusy(act) {
  return !!act && (act.action === "start" || act.action === "stop")
}

// A setting or a shared folder being saved: its own control and section
// say so, and the VM's state stays what the row and header say (the VM is
// still busy for what would conflict). Growing a disk takes long enough to
// be said.
function quiet(act) {
  if (!act) return false
  var a = String(act.action)
  return a === "share" || (a.indexOf("set:") === 0 && a !== "set:disk_size")
}

// The activity as the row and the header say it: none for a quiet one.
function shown(act) {
  return act && !quiet(act) ? act : null
}

// The last action on a VM that failed, { action, at, message }, while no
// new one runs; karchy-vm keeps it until the next action or __dismiss.
function failure(vm, act) {
  if (!vm || act || !vm.failed || !vm.failed.action) return null
  return vm.failed
}

// A failed action in words.
function failureLabel(action) {
  var a = String(action || "")
  if (a === "start") return Words.t("vms.couldntStart", "Couldn't start")
  if (a === "stop") return Words.t("vms.couldntShutDown", "Couldn't shut down")
  if (a === "restart") return Words.t("vms.couldntRestart", "Couldn't restart")
  if (a === "kill") return Words.t("vms.couldntForceOff", "Couldn't force off")
  if (a === "clone") return Words.t("vms.couldntClone", "Couldn't clone")
  if (a === "delete") return Words.t("vms.couldntDelete", "Couldn't delete")
  if (a === "snapshot-create") return Words.t("vms.couldntTakeSnapshot", "Couldn't take snapshot")
  if (a === "snapshot-restore") return Words.t("vms.couldntRestore", "Couldn't restore")
  if (a === "snapshot-delete") return Words.t("vms.couldntDeleteSnapshot", "Couldn't delete snapshot")
  if (a === "set:disk_size") return Words.t("vms.couldntGrow", "Couldn't grow disk")
  if (a === "share") return Words.t("vms.couldntShare", "Couldn't change shared folder")
  return Words.t("vms.couldntSave", "Couldn't save setting")
}

// What "Try again" does for a failure the window didn't ask for itself
// (the panel's switch, a terminal): the actions that take no more input.
function retryArgs(vm) {
  var f = failure(vm, null)
  if (!f) return null
  if (f.action === "start" || f.action === "stop" || f.action === "restart" || f.action === "kill") return [f.action, vm.name]
  return null
}

// A VM's state in a word or two, as a page's header and the window's list
// give it: what is under way, else what failed, else a shutdown it
// ignored, else its state.
function stateText(vm, act, now) {
  if (!vm) return ""
  if (shown(act)) return activityText(act, now)
  var f = failure(vm, act)
  if (f) return failureLabel(f.action)
  return shutdownIgnored(vm) ? Words.t("vms.didntShutDown", "Didn't shut down") : stateLabel(vm.state)
}

// One line under a VM's name: what is under way or failed (stateText),
// else live use while it runs (`usage`, its entry of `karchy-vm stats`,
// while that streams), its size otherwise.
function statusLine(vm, usage, act, now) {
  if (!vm) return ""
  if (shown(act) || failure(vm, act) || shutdownIgnored(vm)) return stateText(vm, act, now)
  if (vm.state === "running") {
    var parts = [Words.t("vms.running", "Running")]
    var memory = usage && usage.memory > 0 ? usage.memory : vm.mem_used
    if (usage && usage.cpu !== undefined) parts.push(Words.t("vms.cpuPercent", "%1% CPU").replace("%1", usage.cpu))
    if (memory > 0) parts.push(Words.fill(Words.t("vms.memOf", "%1 of %2"), [formatBytes(memory), ramLabel(vm.ram)]))
    return parts.join(" · ")
  }
  if (vm.state !== "stopped") return stateLabel(vm.state)
  return Words.fill(Words.tn("vms.stoppedLine", vm.cpus, "Stopped · %1 CPU · %2", "Stopped · %1 CPUs · %2"), [vm.cpus, ramLabel(vm.ram)])
}

// Which status color a VM takes, the same in the panel's rows, the
// window's list, its page's header and the bar's dot:
//   "error"    the last action failed ("Couldn't start"), until the next
//   "warning"  something is under way ("Starting…", with a spinner on the
//              switch or before the words), or the guest didn't shut down
//   "success"  running
//   ""         stopped (secondary text)
// The words always say which; the color is never the only sign.
function statusRole(vm, act) {
  if (!vm) return ""
  if (shown(act)) return "warning"
  if (failure(vm, act)) return "error"
  if (shutdownIgnored(vm)) return "warning"
  if (vm.state === "running") return "success"
  return vm.state === "stopped" ? "" : "warning"
}

// The VMs that didn't shut down, by name: the bar icon's mark.
function ignoredNames(vms) {
  return (vms || []).filter(shutdownIgnored).map(function(vm) { return vm.name })
}

// The VMs whose last action failed, by name: the bar icon's mark too.
function failedNames(vms) {
  return (vms || []).filter(function(vm) { return !!failure(vm, activity(vm, null)) }).map(function(vm) { return vm.name })
}

// The VMs that need a look, by name: an action failed or the guest didn't
// shut down. The panel's header counts them and lists them first.
function problemNames(vms) {
  var failed = failedNames(vms)
  return failed.concat(ignoredNames(vms).filter(function(name) { return failed.indexOf(name) === -1 }))
}

// The panel's order: running, then stopped (its two sections); in each, the
// VMs with a problem first, so one past the panel's last row still shows.
function panelRows(vms) {
  var problems = problemNames(vms)
  return sorted(vms).sort(function(a, b) {
    var ra = isRunning(a) ? 0 : 1
    var rb = isRunning(b) ? 0 : 1
    if (ra !== rb) return ra - rb
    var pa = problems.indexOf(a.name) >= 0 ? 0 : 1
    var pb = problems.indexOf(b.name) >= 0 ? 0 : 1
    if (pa !== pb) return pa - pb
    return String(a.name).localeCompare(String(b.name))
  })
}

// The bar's dot: "error" when an action failed, "warning" when a guest
// didn't shut down, "" for none.
function attention(vms) {
  if (failedNames(vms).length > 0) return "error"
  return ignoredNames(vms).length > 0 ? "warning" : ""
}

// A request is done once a list read that began after its command ended
// is in: what it did shows then, not when the command returns.
function settled(op, readDone) {
  return !!op && op.ended === true && readDone > op.endGen
}

// The run switch: on while the VM runs or is starting. Turning it off asks the
// guest to shut down (never forces it); turning it on starts the VM.
function switchOn(vm) {
  return !!vm && (vm.state === "running" || vm.state === "starting")
}

function switchAction(vm) {
  return switchOn(vm) ? "stop" : "start"
}

// The right-click menu on a VM: groups of { id, enabled }, which the window
// gives their words (Util.menuEntries). What the VM's page offers: left out
// where its state gives it no meaning, unavailable while `act` (activity)
// is in the way.
function vmMenu(vm, act) {
  if (!vm) return []
  var free = !act, doing = act ? act.action : ""
  // A restart's VM is off for a moment.
  if (!isRunning(vm) && doing !== "start" && doing !== "restart") return [
    [{ id: "start", enabled: free }],
    [{ id: "clone", enabled: free }, { id: "snapshot", enabled: free }],
    [{ id: "files", enabled: true }],
    [{ id: "delete", enabled: free }]
  ]
  var up = vm.state === "running"
  return [
    [{ id: "screen", enabled: up && doing !== "start" }, { id: "restart", enabled: free }, { id: "stop", enabled: free }],
    [{ id: "taskManager", enabled: up }, { id: "files", enabled: true }],
    // Force off is the way out of a shutdown the guest takes its time over.
    [{ id: "forceOff", enabled: free || doing === "stop" }, { id: "delete", enabled: false }]
  ]
}

// Case-insensitive name filter for the window's sidebar.
function filtered(vms, text) {
  var q = String(text || "").trim().toLowerCase()
  if (q === "") return vms || []
  return (vms || []).filter(function(vm) { return String(vm.name).toLowerCase().indexOf(q) !== -1 })
}

function osLabel(os) {
  return os === "windows" ? "Windows" : "Linux"
}

// The icon name (default/karchy/icons.json) for a guest OS.
function osIcon(os) {
  return os === "windows" ? "brand.windows" : "brand.linux"
}

function baseName(path) {
  var s = String(path || "")
  var i = s.lastIndexOf("/")
  return i >= 0 ? s.slice(i + 1) : s
}

// A new VM's name and system from its installer ISO's file name: Windows
// ISOs ("Win11_24H2_English_x64.iso") give "win11" and Windows; others
// their first word ("ubuntu-24.04.1-desktop-amd64.iso": "ubuntu"), with
// "-2", "-3"… where a VM has that name. { name: "", os: "" } without one.
function isoGuess(path, vms) {
  var base = baseName(path).replace(/\.(iso|img|raw|qcow2?|vmdk|vdi|vhdx?)$/i, "")
  if (base === "") return { name: "", os: "" }
  var win = /^win(?:dows)?[ _.-]?(\d+)/i.exec(base)
  var windows = !!win || /(^|[^a-z])windows([^a-z]|$)/i.test(base)
  var name = win ? "win" + win[1]
    : windows ? "windows"
    : (base.toLowerCase().split(/[^a-z0-9]+/).filter(function(w) { return w !== "" })[0] || "vm")
  name = name.slice(0, 36)
  var unique = name
  for (var n = 2; find(vms, unique); n++) unique = name + "-" + n
  return { name: unique, os: windows ? "windows" : "linux" }
}

function pad2(n) {
  return (n < 10 ? "0" : "") + n
}

// A snapshot's name from when it is taken, "2026-12-13_08.25" (karchy-vm's
// names have no spaces or colons), with "-2", "-3"… where one has it.
function snapshotName(date, snapshots) {
  var d = date instanceof Date ? date : new Date(date)
  var base = d.getFullYear() + "-" + pad2(d.getMonth() + 1) + "-" + pad2(d.getDate())
    + "_" + pad2(d.getHours()) + "." + pad2(d.getMinutes())
  var taken = function(name) { return (snapshots || []).some(function(s) { return s.name === name }) }
  var name = base
  for (var n = 2; taken(name); n++) name = base + "-" + n
  return name
}

// A copy's name: "<name>-copy", then "-copy-2"… where a VM has it.
function cloneName(name, vms) {
  var base = String(name || "").slice(0, 32) + "-copy"
  var copy = base
  for (var n = 2; find(vms, copy); n++) copy = base + "-" + n
  return copy
}

// Snapshots as the window lists them: the newest first.
function newestFirst(snapshots) {
  return (snapshots || []).slice().sort(function(a, b) { return (Number(b.date) || 0) - (Number(a.date) || 0) })
}

// Names karchy-vm accepts for VMs and snapshots.
function validName(name) {
  return /^[A-Za-z0-9][A-Za-z0-9._-]{0,39}$/.test(String(name || ""))
}

function validSize(size) {
  return /^[1-9][0-9]*[KMGT]?$/.test(String(size || ""))
}

// The New VM form's disk size, typed in GB ("64", "64G", "64 GB", "1 TB"),
// as karchy-vm takes it ("64G"), or "" when it isn't a size.
function diskSize(text) {
  var m = /^\s*([1-9][0-9]*)\s*(G|GB|GiB|T|TB|TiB)?\s*$/i.exec(String(text || ""))
  if (!m) return ""
  var unit = (m[2] || "G").charAt(0).toUpperCase()
  return m[1] + unit
}

// A disk of `bytes` in GB, as the Disk size field shows it: "64". One made
// by hand at another size shows a decimal ("25.5"); the field takes whole
// numbers, so Grow waits for one.
function diskGb(bytes) {
  return String(Math.round((Number(bytes) || 0) / 1073741824 * 10) / 10)
}

// What a size such as "64G" or "1T" takes, in bytes.
function sizeBytes(size) {
  var m = /^(\d+)([KMGT]?)$/.exec(String(size || ""))
  if (!m) return 0
  return Number(m[1]) * ({ "": 1048576, K: 1024, M: 1048576, G: 1073741824, T: 1099511627776 })[m[2]]
}

// What `karchy-vm __image` says a disk image holds ({ path, format, size,
// used, firmware, os }), or null when it said nothing of the kind.
function parseImage(text) {
  try {
    var o = JSON.parse(String(text || ""))
    if (!o || typeof o.path !== "string" || o.path === "") return null
    return { path: o.path, format: String(o.format || ""), size: Number(o.size) || 0, used: Number(o.used) || 0,
      firmware: String(o.firmware || ""), os: String(o.os || "") }
  } catch (err) {
    return null
  }
}

// The New VM form's problems, field by field ("" where it is fine), against
// this computer (`host`: { free, memory } in bytes, 0 where unknown).
// `tried`: Create was pressed, so a missing name counts too. A disk image
// (`form.image`, from parseImage) keeps its own size until one is typed
// (`form.diskEdited`), which can only be larger; its copy needs the room
// its data takes.
function createErrors(form, host, vms, tried) {
  var e = { name: "", disk: "", ram: "", image: "" }
  var image = form.image || null
  var name = String(form.name || "")
  if (name === "") e.name = tried ? Words.t("vms.nameIt", "Name the VM.") : ""
  else if (find(vms, name)) e.name = Words.t("vms.nameTaken", "There is already a VM called %1.").replace("%1", name)
  else if (!validName(name)) e.name = Words.t("vms.nameChars", "Use letters, digits, '.', '_' and '-'.")
  var disk = diskSize(form.diskText)
  if (image && host.free > 0 && image.used > host.free)
    e.image = Words.t("vms.imageTooBig", "Its copy takes %1; this computer has %2 free.").replace("%1", formatBytes(image.used)).replace("%2", formatBytes(host.free))
  if (image && !form.diskEdited) e.disk = ""
  else if (disk === "") e.disk = String(form.diskText || "").trim() === "" && !tried ? "" : Words.t("vms.diskType", "Type a size in GB, such as 64.")
  else if (image && sizeBytes(disk) < image.size) e.disk = Words.t("vms.diskUnderImage", "The image's disk is %1; type that or more.").replace("%1", formatBytes(image.size))
  else if (host.free > 0 && sizeBytes(disk) > host.free) e.disk = Words.t("vms.diskTooBig", "More than the %1 free on this computer.").replace("%1", formatBytes(host.free))
  if (host.memory > 0 && ramBytes(form.ram) >= host.memory) e.ram = Words.t("vms.ramTooBig", "This computer has %1; leave some for it.").replace("%1", formatBytes(host.memory))
  return e
}

// Memory sizes a new VM can take on this computer (less than it has),
// keeping `value` in the list so the field shows what is chosen.
function ramChoices(value, hostMemory) {
  var sizes = ["1G", "2G", "4G", "6G", "8G", "12G", "16G", "24G", "32G"]
  var fit = sizes.filter(function(s) { return !(hostMemory > 0) || ramBytes(s) < hostMemory })
  if (value && fit.indexOf(value) === -1) fit.push(value)
  return fit.sort(function(a, b) { return ramBytes(a) - ramBytes(b) })
}

// A new VM's disk in GB: 64, or what the free space holds with 8 GB left
// for the computer.
function defaultDisk(free) {
  var gib = Math.floor((Number(free) || 0) / 1073741824)
  if (!(gib > 0) || gib >= 72) return "64"
  return String(Math.max(1, gib - 8))
}

// A new VM's memory: the system's usual size, or the largest that leaves the
// computer half of its own.
function defaultRam(os, hostMemory) {
  var want = os === "windows" ? "8G" : "4G"
  if (!(hostMemory > 0) || ramBytes(want) <= hostMemory / 2) return want
  var gib = Math.max(1, Math.floor(hostMemory / 2 / 1073741824))
  return gib + "G"
}

function validRam(ram) {
  return /^[1-9][0-9]*[MG]?$/.test(String(ram || ""))
}

