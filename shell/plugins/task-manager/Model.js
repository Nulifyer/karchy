.pragma library
.import "../../Commons/Words.js" as Words

// Task manager's words and rules (D-351): how a figure is written, how
// strongly a cell is tinted, the verdict line, and the steps of ending an
// app. The figures themselves come from Karchy.TaskManager's Sampler
// (native/task-manager); nothing here reads the computer. Pure, so
// tests/task-manager-model.js runs it under Node with a given clock.

// ------------------------------------------------------------ figures

// A share of the whole computer, in a table cell: one decimal, as Windows
// writes it ("3.1%"). Below 0.05 it is "0%": a row that uses nothing reads
// as nothing, not "0.0%". -1 is a figure the computer doesn't report.
function percentCell(value) {
  var n = Number(value)
  if (!isFinite(n) || n < 0) return ""
  if (n < 0.05) return Words.fill(Words.t("taskManager.percent", "%1%"), [Words.number(0)])
  return Words.fill(Words.t("taskManager.percent", "%1%"), [Words.number(n, 1)])
}

// A total over a column, or a headline: whole percent ("9%").
function percentWhole(value) {
  var n = Number(value)
  if (!isFinite(n) || n < 0) return ""
  return Words.fill(Words.t("taskManager.percent", "%1%"), [Words.number(Math.round(n), 0)])
}

// Memory is binary, as memory is sold (Format.memory): "1.9 GB", "310 MB".
function memoryText(bytes) {
  var n = Number(bytes)
  if (!isFinite(n) || n < 0) return ""
  return Words.memory(n)
}

// Disk is decimal per second, as disks are sold: "0.4 MB/s". Under 50 kB/s
// it reads "0 MB/s", as Windows does, so idle rows are quiet.
function diskRate(bytesPerSecond) {
  var n = Number(bytesPerSecond)
  if (!isFinite(n) || n < 0) return ""
  var mb = n / 1000000
  return Words.fill(Words.t("taskManager.mbPerSecond", "%1 MB/s"), [Words.number(mb < 0.05 ? 0 : mb, mb < 0.05 ? 0 : 1)])
}

// Network is in bits per second, as connections are sold: "3.0 Mb/s".
function netRate(bytesPerSecond) {
  var n = Number(bytesPerSecond)
  if (!isFinite(n) || n < 0) return ""
  var mbit = n * 8 / 1000000
  if (mbit < 0.05) return Words.fill(Words.t("taskManager.mbitPerSecond", "%1 Mb/s"), [Words.number(0)])
  if (mbit >= 1000) return Words.fill(Words.t("taskManager.gbitPerSecond", "%1 Gb/s"), [Words.number(mbit / 1000, 1)])
  return Words.fill(Words.t("taskManager.mbitPerSecond", "%1 Mb/s"), [Words.number(mbit, 1)])
}

// Sums of two directions, -1 staying -1 (not known) only when both are.
function sum(a, b) {
  var x = Number(a), y = Number(b)
  if (!(x >= 0) && !(y >= 0)) return -1
  return Math.max(0, x || 0) + Math.max(0, y || 0)
}

// A row's figure for a column, as a cell writes it.
function cell(column, row) {
  if (!row) return ""
  if (column === "cpu") return percentCell(row.cpu)
  if (column === "memory") return memoryText(row.memory)
  if (column === "disk") return diskRate(sum(row.diskRead, row.diskWrite))
  if (column === "network") return netRate(sum(row.netDown, row.netUp))
  if (column === "gpu") return percentCell(row.gpu)
  return ""
}

// What a column heading shows above its name: the whole computer's figure.
function total(column, totals) {
  var t = totals || {}
  if (column === "cpu") return percentWhole(t.cpu)
  if (column === "memory") return percentWhole(t.memoryPercent)
  if (column === "disk") return percentWhole(t.diskActive)
  if (column === "network") return netRate(sum(t.netDown, t.netUp))
  if (column === "gpu") return t.gpu >= 0 ? percentWhole(t.gpu) : ""
  return ""
}

// The split a cell's tooltip gives: "Read 1.2 MB/s, write 0.3 MB/s".
function split(column, row) {
  if (!row) return ""
  if (column === "disk" && row.diskRead >= 0)
    return Words.fill(Words.t("taskManager.diskSplit", "Read %1, write %2"), [diskRate(row.diskRead), diskRate(row.diskWrite)])
  if (column === "network" && row.netDown >= 0)
    return Words.fill(Words.t("taskManager.netSplit", "Download %1, upload %2"), [netRate(row.netDown), netRate(row.netUp)])
  return ""
}

// ------------------------------------------------------------ tint

// How strongly a cell is tinted: 0 (none) to 4, by its share of the whole
// computer, as Windows' heat map. Disk and network have no fixed whole, so
// they step by rate: a megabyte a second is a step, a hundred is the top.
function tintStep(column, row, totals) {
  if (!row) return 0
  var f = 0
  if (column === "cpu") f = row.cpu / 100
  else if (column === "gpu") f = row.gpu / 100
  else if (column === "memory") f = totals && totals.memoryTotal > 0 ? row.memory / totals.memoryTotal : 0
  else if (column === "disk") f = rateFraction(sum(row.diskRead, row.diskWrite) / 1000000, [0.05, 1, 10, 100])
  else if (column === "network") f = rateFraction(sum(row.netDown, row.netUp) * 8 / 1000000, [0.05, 1, 10, 100])
  if (!(f > 0)) return 0
  // Memory: a process holding half of the computer's is the top step.
  if (column === "memory") f = f * 2
  // Under 1% of the computer reads as nothing, so idle rows stay plain.
  return f < 0.01 ? 0 : f < 0.15 ? 1 : f < 0.4 ? 2 : f < 0.7 ? 3 : 4
}

// A rate placed on four steps as the fractions the shares use.
function rateFraction(value, steps) {
  if (!(value >= steps[0])) return 0
  if (value < steps[1]) return 0.1
  if (value < steps[2]) return 0.3
  if (value < steps[3]) return 0.6
  return 1
}

// ------------------------------------------------------------ verdict

// The verdict line (D-351): only when memory or the disk holds programs up,
// which the table alone can't show. Never for the processor: a build keeps it
// busy and the busiest row is already on top. Shown from memory full ≥ 10%
// or disk full ≥ 30% (the share of the last 10 seconds every program waited),
// and kept until under half of that, so it doesn't flicker at the edge.
// Memory first: swapping is what loads the disk. Returns "memory", "disk" or "".
function verdictResource(previous, pressure) {
  var p = pressure || {}
  var mem = Number(p.memoryFull) || 0
  var io = Number(p.ioFull) || 0
  var memOn = previous === "memory" ? mem >= 5 : mem >= 10
  var ioOn = previous === "disk" ? io >= 15 : io >= 30
  if (memOn) return "memory"
  if (ioOn) return "disk"
  return ""
}

// The verdict's sentence. `top` is the row using the most of the resource
// ({ name, memory, diskRead, diskWrite, parentName }); `waiting` the share
// of time programs waited. States what was measured, and ranks without
// "because": pressure proves the resource, the row only by rank.
function verdictText(resource, waiting, top) {
  var w = percentWhole(waiting)
  var who = top ? (top.parentName ? Words.fill(Words.t("taskManager.verdictIn", "%1, in %2"), [top.name, top.parentName]) : top.name) : ""
  if (resource === "memory") {
    var first = Words.fill(Words.t("taskManager.verdictMemory", "Memory is full. Apps wait for it %1 of the time."), [w])
    return top ? first + " " + Words.fill(Words.t("taskManager.verdictMemoryTop", "%1 uses the most: %2."), [who, memoryText(top.memory)]) : first
  }
  if (resource === "disk") {
    var line = Words.fill(Words.t("taskManager.verdictDisk", "The disk is busy. Apps wait for it %1 of the time."), [w])
    return top ? line + " " + Words.fill(Words.t("taskManager.verdictDiskTop", "%1 uses the most: %2."), [who, diskRate(sum(top.diskRead, top.diskWrite))]) : line
  }
  return ""
}

// The column the verdict sorts by when its button is pressed.
function verdictColumn(resource) {
  return resource === "disk" ? "disk" : "memory"
}

// ------------------------------------------------------------ ending

// How long an app gets to close before End task becomes Force stop, and
// Force stop to end the processes before the row says it can't be stopped.
var graceMs = 5000

// The state of an ending started at `since` (ms), `forced` once Force stop
// was pressed, and whether the row is still there and stuck in the kernel.
// "closing" → "notClosing" after the grace; after Force stop "stopping" →
// "cantStop" when its processes still wait on a disk or a device.
function endingState(ending, now, stuck) {
  if (!ending) return ""
  var age = now - ending.since
  if (ending.forced) return age >= graceMs && stuck ? "cantStop" : "stopping"
  return age >= graceMs ? "notClosing" : "closing"
}

// The word after a row's name: only for a state that isn't the normal one.
function stateWord(state, kind) {
  if (state === "closing") return kind === "vm" ? Words.t("taskManager.shuttingDown", "Shutting down…") : kind === "container" ? Words.t("taskManager.stoppingContainer", "Stopping…") : Words.t("taskManager.closing", "Closing…")
  if (state === "notClosing") return Words.t("taskManager.notClosing", "Not closing")
  if (state === "stopping") return Words.t("taskManager.stoppingContainer", "Stopping…")
  if (state === "cantStop") return Words.t("taskManager.cantStop", "Can't be stopped: it is waiting on a disk or a device")
  if (state === "suspended") return Words.t("taskManager.suspended", "Suspended")
  return ""
}

// ------------------------------------------------------------ groups

function groupName(kind) {
  if (kind === "app") return Words.t("taskManager.groupApps", "Apps")
  if (kind === "vm") return Words.t("taskManager.groupVms", "Virtual machines")
  if (kind === "container") return Words.t("taskManager.groupContainers", "Containers")
  if (kind === "background") return Words.t("taskManager.groupBackground", "Background processes")
  if (kind === "system") return Words.t("taskManager.groupSystem", "System")
  return ""
}

function columnName(column) {
  if (column === "name") return Words.t("taskManager.colName", "Name")
  if (column === "cpu") return Words.t("taskManager.colCpu", "CPU")
  if (column === "memory") return Words.t("taskManager.colMemory", "Memory")
  if (column === "disk") return Words.t("taskManager.colDisk", "Disk")
  if (column === "network") return Words.t("taskManager.colNetwork", "Network")
  if (column === "gpu") return Words.t("taskManager.colGpu", "GPU")
  return ""
}

// The columns this computer can fill, in order.
function columns(available) {
  var a = available || {}
  var out = ["cpu", "memory", "disk"]
  if (a.networkPerApp) out.push("network")
  if (a.gpuPerApp) out.push("gpu")
  return out
}

// ------------------------------------------------------------ uptime, facts

// "2:14:09", and with days "3 days 4:05:06".
function uptime(seconds) {
  var s = Math.max(0, Math.floor(Number(seconds) || 0))
  var days = Math.floor(s / 86400)
  s -= days * 86400
  var clock = Math.floor(s / 3600) + ":" + pad(Math.floor(s / 60) % 60) + ":" + pad(s % 60)
  if (days === 0) return clock
  return Words.fill(Words.tn("taskManager.days", days, "%1 day %2", "%1 days %2"), [Words.count(days), clock])
}

function pad(n) {
  return n < 10 ? "0" + n : String(n)
}

function hertz(value) {
  var n = Number(value)
  if (!(n > 0)) return ""
  return Words.fill(Words.t("taskManager.ghz", "%1 GHz"), [Words.number(n / 1e9, 2)])
}

function celsius(value) {
  var n = Number(value)
  if (!isFinite(n)) return ""
  return Words.fill(Words.t("taskManager.celsius", "%1 °C"), [Words.number(Math.round(n), 0)])
}

function bits(value) {
  var n = Number(value)
  if (!(n > 0)) return ""
  if (n >= 1e9) return Words.fill(Words.t("taskManager.gbitPerSecond", "%1 Gb/s"), [Words.number(n / 1e9, 1)])
  return Words.fill(Words.t("taskManager.mbitPerSecond", "%1 Mb/s"), [Words.number(Math.round(n / 1e6), 0)])
}

// A device fact's label and value, or null for one this page leaves out.
// Facts arrive as { key, value, unit } (native/task-manager, DeviceModel).
function fact(f) {
  if (!f || f.value === undefined || f.value === null || f.value === "") return null
  var k = String(f.key), v = f.value
  var label = factLabel(k)
  if (label === "") return null
  var text
  switch (k) {
  case "utilization": case "activeTime": case "waiting": case "signal":
    text = percentWhole(v); break
  case "speed": text = hertz(v); break
  case "temperature": text = celsius(v); break
  case "processes": case "threads": case "cores": case "logicalProcessors":
    text = Words.count(v); break
  case "uptime": text = uptime(v); break
  case "inUse": case "available": case "cached": case "compressed": case "total":
  case "swapUsed": case "swapTotal": case "videoMemoryUsed": case "videoMemoryTotal": case "sharedMemory":
    text = memoryText(v); break
  case "memorySpeed": text = Words.fill(Words.t("taskManager.mts", "%1 MT/s"), [Words.count(v)]); break
  case "read": case "write": text = diskRate(v); break
  case "download": case "upload": text = netRate(v); break
  case "capacity": text = Words.bytes(v); break
  case "linkSpeed": text = bits(v); break
  default:
    if (k.indexOf("fan:") === 0) text = Words.fill(Words.t("taskManager.rpm", "%1 rpm"), [Words.count(v)])
    else if (k.indexOf("temp:") === 0) text = celsius(v)
    else text = String(v)
  }
  if (text === "") return null
  return { label: label, value: text }
}

function factLabel(key) {
  var labels = {
    utilization: Words.t("taskManager.factUtilization", "Utilization"),
    speed: Words.t("taskManager.factSpeed", "Speed"),
    temperature: Words.t("taskManager.factTemperature", "Temperature"),
    waiting: Words.t("taskManager.factWaiting", "Waiting"),
    processes: Words.t("taskManager.factProcesses", "Processes"),
    threads: Words.t("taskManager.factThreads", "Threads"),
    uptime: Words.t("taskManager.factUptime", "Up time"),
    cores: Words.t("taskManager.factCores", "Cores"),
    logicalProcessors: Words.t("taskManager.factLogical", "Logical processors"),
    inUse: Words.t("taskManager.factInUse", "In use"),
    available: Words.t("taskManager.factAvailable", "Available"),
    cached: Words.t("taskManager.factCached", "Cached"),
    swapUsed: Words.t("taskManager.factSwapUsed", "Swap used"),
    swapTotal: Words.t("taskManager.factSwapTotal", "Swap"),
    compressed: Words.t("taskManager.factCompressed", "Compressed"),
    total: Words.t("taskManager.factTotal", "Total"),
    memorySpeed: Words.t("taskManager.factMemorySpeed", "Speed"),
    activeTime: Words.t("taskManager.factActiveTime", "Active time"),
    read: Words.t("taskManager.factRead", "Read"),
    write: Words.t("taskManager.factWrite", "Write"),
    capacity: Words.t("taskManager.factCapacity", "Capacity"),
    type: Words.t("taskManager.factType", "Type"),
    adapter: Words.t("taskManager.factAdapter", "Adapter"),
    ipv4: Words.t("taskManager.factIpv4", "IPv4 address"),
    ipv6: Words.t("taskManager.factIpv6", "IPv6 address"),
    linkSpeed: Words.t("taskManager.factLinkSpeed", "Link speed"),
    signal: Words.t("taskManager.factSignal", "Signal"),
    network: Words.t("taskManager.factNetwork", "Network"),
    download: Words.t("taskManager.factDownload", "Download"),
    upload: Words.t("taskManager.factUpload", "Upload"),
    videoMemoryUsed: Words.t("taskManager.factVideoMemory", "Video memory"),
    videoMemoryTotal: Words.t("taskManager.factVideoMemoryTotal", "Video memory total"),
    sharedMemory: Words.t("taskManager.factSharedMemory", "Shared memory"),
    driver: Words.t("taskManager.factDriver", "Driver")
  }
  if (labels[key] !== undefined) return labels[key]
  if (key.indexOf("fan:") === 0) return key.slice(4)
  if (key.indexOf("temp:") === 0) return key.slice(5)
  return ""
}

// A device's line under its name in the list: its headline and a detail.
function deviceLine(d) {
  if (!d) return ""
  var facts = {}
  ;(d.facts || []).forEach(function(f) { if (f) facts[f.key] = f.value })
  if (d.kind === "cpu") return [percentWhole(d.value), hertz(facts.speed)].filter(nonEmpty).join("  ")
  if (d.kind === "memory") return facts.inUse !== undefined && facts.total !== undefined
    ? Words.fill(Words.t("taskManager.memoryOf", "%1 of %2 (%3)"), [memoryText(facts.inUse), memoryText(facts.total), percentWhole(d.value)]) : percentWhole(d.value)
  if (d.kind === "disk") return [percentWhole(d.value), facts.type || ""].filter(nonEmpty).join("  ")
  if (d.kind === "net") return Words.fill(Words.t("taskManager.netLine", "%1 down · %2 up"), [netRate(facts.download), netRate(facts.upload)])
  if (d.kind === "gpu") return [percentWhole(d.value), facts.temperature !== undefined ? celsius(facts.temperature) : ""].filter(nonEmpty).join("  ")
  if (d.kind === "fans") return Words.fill(Words.t("taskManager.rpm", "%1 rpm"), [Words.count(d.value)])
  return ""
}

// The series a device's thumbnail draws, and the main line of its graph.
function headline(d) {
  if (!d) return ""
  if (d.series) return d.series
  if (d.kind === "cpu" || d.kind === "memory") return d.kind
  if (d.kind === "disk") return d.id + ".active"
  if (d.kind === "net") return d.id + ".down"
  if (d.kind === "gpu") return d.id
  return ""
}

// The one or two lines of a device's own graph: read and write, download and
// upload, or its headline.
function graphSeries(d) {
  if (!d || headline(d) === "") return ["", ""]
  if (d.kind === "disk") return [d.id + ".read", d.id + ".write"]
  if (d.kind === "net") return [headline(d), d.id + ".up"]
  return [headline(d), ""]
}

function factValue(d, key) {
  var out
  ;(d && d.facts || []).forEach(function(f) { if (f && f.key === key) out = f.value })
  return out
}

// A graph's fixed top, or 0 to follow the traffic.
function ceilingFor(d) {
  if (!d) return 0
  if (d.kind === "cpu" || d.kind === "gpu") return 100
  if (d.kind === "memory") return Number(factValue(d, "total")) || 0
  return 0
}

// ------------------------------------------------------------ summary view

// The one figure a device has in the summary window.
function summaryFigure(d) {
  if (!d) return ""
  if (d.kind === "net") {
    var down = netRate(factValue(d, "download"))
    return down === "" ? "" : Words.fill(Words.t("taskManager.netDown", "%1 down"), [down])
  }
  if (d.kind === "fans") return deviceLine(d)
  return percentWhole(d.value)
}

// Where the summary window goes until it is moved: the corner
// picture-in-picture's pop-outs use, as far from the edges.
var SUMMARY_PLACE = { right: true, bottom: true, dx: 40, dy: 40 }

function positive(n) { return typeof n === "number" && isFinite(n) && n > 0 }

// The kept place and sizes, from the text of summary.json. A size is kept
// only once it was changed by hand: null is the window's own. A file without
// the version can hold the size of a tile, and isn't used.
function summaryFrom(text) {
  var o = parse(text)
  if (o.version !== 2) o = {}
  function size(s) { return s && positive(s.width) && positive(s.height) ? { width: s.width, height: s.height } : null }
  var p = o.place
  var whole = p && typeof p.right === "boolean" && typeof p.bottom === "boolean" && isFinite(p.dx) && isFinite(p.dy)
    && typeof p.dx === "number" && typeof p.dy === "number"
  return { place: whole ? { right: p.right, bottom: p.bottom, dx: p.dx, dy: p.dy } : SUMMARY_PLACE, list: size(o.list), graph: size(o.graph) }
}

// A monitor of `hyprctl -j monitors` in the layout's pixels: all of it, and
// the part the bar leaves free (`reserved`: left, top, right, bottom).
function monitorArea(m) {
  var w = Math.round(m.width / m.scale), h = Math.round(m.height / m.scale)
  if ((m.transform || 0) % 2 === 1) { var t = w; w = h; h = t }
  var r = m.reserved || [0, 0, 0, 0]
  return { x: m.x, y: m.y, width: w, height: h,
    free: { x: m.x + r[0], y: m.y + r[1], width: w - r[0] - r[2], height: h - r[1] - r[3] } }
}

// A window's place as its distance from the nearest corner of its monitor,
// so that it keeps its corner on a monitor of another size.
function placeOf(rect, area) {
  var right = rect.x + rect.width / 2 > area.x + area.width / 2
  var bottom = rect.y + rect.height / 2 > area.y + area.height / 2
  return { right: right, bottom: bottom,
    dx: right ? area.x + area.width - rect.x - rect.width : rect.x - area.x,
    dy: bottom ? area.y + area.height - rect.y - rect.height : rect.y - area.y }
}

// That place on a monitor, inside the part the bar leaves free.
function rectAt(place, size, area) {
  var x = place.right ? area.x + area.width - place.dx - size.width : area.x + place.dx
  var y = place.bottom ? area.y + area.height - place.dy - size.height : area.y + place.dy
  var f = area.free
  return { x: Math.round(Math.max(f.x, Math.min(x, f.x + f.width - size.width))),
    y: Math.round(Math.max(f.y, Math.min(y, f.y + f.height - size.height))), width: size.width, height: size.height }
}

function nonEmpty(s) {
  return s !== "" && s !== undefined && s !== null
}

// ------------------------------------------------------------ services

function serviceStatus(status) {
  if (status === "running") return Words.t("taskManager.svcRunning", "Running")
  if (status === "failed") return Words.t("taskManager.svcFailed", "Failed")
  if (status === "starting") return Words.t("taskManager.svcStarting", "Starting…")
  if (status === "stopping") return Words.t("taskManager.svcStopping", "Stopping…")
  return Words.t("taskManager.svcStopped", "Stopped")
}

function serviceStarts(starts) {
  if (starts === "startup") return Words.t("taskManager.startsStartup", "At startup")
  if (starts === "signin") return Words.t("taskManager.startsSignin", "At sign-in")
  if (starts === "needed") return Words.t("taskManager.startsNeeded", "When needed")
  return Words.t("taskManager.startsOff", "Off")
}

// The right-click menu on a service: groups of { id, enabled }, which the
// page gives their words (Util.menuEntries). `verb` is "start" or "stop",
// `pending` what is under way on it.
function serviceMenu(s, verb, pending) {
  if (!s) return []
  var free = !pending || pending === "automatic"
  return [
    [{ id: "details", enabled: true }],
    [{ id: verb, enabled: free }, { id: "restart", enabled: free }],
    s.mainPid > 0 ? [{ id: "processes", enabled: true }] : []
  ]
}

// ------------------------------------------------------------ payload

// What `open` was given: { page, select } as JSON, or {} for anything else.
// Processes' view as it was kept: what the file doesn't say, or says wrongly,
// is as it comes.
function viewFrom(json) {
  var v = parse(json)
  return { tree: v.tree !== false, groupByType: v.groupByType !== false, containers: v.containers !== false }
}

function parse(json) {
  try {
    var p = JSON.parse(json || "{}")
    return p && typeof p === "object" ? p : {}
  } catch (e) {
    return {}
  }
}

if (typeof module !== "undefined")
  module.exports = { viewFrom: viewFrom, percentCell: percentCell, percentWhole: percentWhole, memoryText: memoryText, diskRate: diskRate,
    netRate: netRate, sum: sum, cell: cell, total: total, split: split, tintStep: tintStep, verdictResource: verdictResource,
    verdictText: verdictText, verdictColumn: verdictColumn, graceMs: graceMs, endingState: endingState, stateWord: stateWord,
    groupName: groupName, columnName: columnName, columns: columns, uptime: uptime, fact: fact, deviceLine: deviceLine,
    headline: headline, graphSeries: graphSeries, factValue: factValue, ceilingFor: ceilingFor, summaryFigure: summaryFigure,
    summaryFrom: summaryFrom, monitorArea: monitorArea, placeOf: placeOf, rectAt: rectAt,
    serviceStatus: serviceStatus, serviceStarts: serviceStarts, serviceMenu: serviceMenu, parse: parse }
