.pragma library
.import "../../Commons/Words.js" as Words

// The VMs plugin's one model, shared by the bar panel and the window so both
// say the same thing: a VM's name, icon (osIcon), status line (statusLine) and
// status color (statusRole), and what its run switch does. Input is the output of
// `karchy-vm list --json`: one object per VM with its settings, its state
// (running | starting | stopping | stopped) and, while it runs, the QEMU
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

// A VM's state in a word or two, as a page's header and the window's list
// give it.
function stateText(vm) {
  if (!vm) return ""
  return shutdownIgnored(vm) ? Words.t("vms.didntShutDown", "Didn't shut down") : stateLabel(vm.state)
}

// One line under a VM's name: live use while it runs (`usage`, its entry of
// `karchy-vm stats`, while that streams), its size otherwise.
function statusLine(vm, usage, pending) {
  if (!vm) return ""
  if (pending) return pending
  if (shutdownIgnored(vm)) return stateText(vm)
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

// Which status color a VM's state takes: "success" running, "warning" on its
// way up or down or when it didn't shut down, "" (secondary text) stopped.
function statusRole(vm) {
  if (!vm || vm.state === "stopped") return ""
  return vm.state === "running" && !shutdownIgnored(vm) ? "success" : "warning"
}

// The VMs that didn't shut down, by name: the bar icon's mark.
function ignoredNames(vms) {
  return (vms || []).filter(shutdownIgnored).map(function(vm) { return vm.name })
}

// The run switch: on while the VM runs or is starting. Turning it off asks the
// guest to shut down (never forces it); turning it on starts the VM.
function switchOn(vm) {
  return !!vm && (vm.state === "running" || vm.state === "starting")
}

function switchAction(vm) {
  return switchOn(vm) ? "stop" : "start"
}

// What the panel shows while an action it asked for is under way.
function pendingLabel(action) {
  if (action === "start") return Words.t("vms.startingDots", "Starting…")
  if (action === "stop") return Words.t("vms.shuttingDownDots", "Shutting down…")
  if (action === "kill") return Words.t("vms.forcingOff", "Forcing off…")
  return ""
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
  var base = baseName(path).replace(/\.(iso|img)$/i, "")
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

// A larger size for a disk of `bytes`, in GB, for the Grow field's example:
// twice its size.
function growSuggestion(bytes) {
  return String(Math.max(1, Math.round((Number(bytes) || 0) / 1073741824)) * 2)
}

// What a size such as "64G" or "1T" takes, in bytes.
function sizeBytes(size) {
  var m = /^(\d+)([KMGT]?)$/.exec(String(size || ""))
  if (!m) return 0
  return Number(m[1]) * ({ "": 1048576, K: 1024, M: 1048576, G: 1073741824, T: 1099511627776 })[m[2]]
}

// The New VM form's problems, field by field ("" where it is fine), against
// this computer (`host`: { free, memory } in bytes, 0 where unknown).
// `tried`: Create was pressed, so a missing name counts too.
function createErrors(form, host, vms, tried) {
  var e = { name: "", disk: "", ram: "" }
  var name = String(form.name || "")
  if (name === "") e.name = tried ? Words.t("vms.nameIt", "Name the VM.") : ""
  else if (find(vms, name)) e.name = Words.t("vms.nameTaken", "There is already a VM called %1.").replace("%1", name)
  else if (!validName(name)) e.name = Words.t("vms.nameChars", "Use letters, digits, '.', '_' and '-'.")
  var disk = diskSize(form.diskText)
  if (disk === "") e.disk = String(form.diskText || "").trim() === "" && !tried ? "" : Words.t("vms.diskType", "Type a size in GB, such as 64.")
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

