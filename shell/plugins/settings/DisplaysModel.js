.pragma library

// Settings › Displays (D-236): the arrangement's geometry and which monitor is
// which. Monitors are rectangles in Hyprland's layout, in logical pixels (a
// mode divided by its scale, turned with its rotation), the units of a
// monitor's position. tests/displays-model.js runs it.

// The size a monitor takes in the layout.
function logicalSize(monitor) {
  var scale = Number(monitor.scale) > 0 ? Number(monitor.scale) : 1
  var w = Math.round(Number(monitor.width) / scale)
  var h = Math.round(Number(monitor.height) / scale)
  return Number(monitor.transform) % 2 === 1 ? { w: h, h: w } : { w: w, h: h }
}

// The monitors the arrangement shows: those that are on with a picture of
// their own. A mirror shows another's picture and has no place of its own.
function rects(monitors) {
  var out = []
  for (var i = 0; i < monitors.length; i++) {
    var m = monitors[i]
    if (!m.enabled || String(m.mirrorOf || "none") !== "none") continue
    var size = logicalSize(m)
    out.push({ name: m.name, x: Number(m.x), y: Number(m.y), w: size.w, h: size.h })
  }
  return out
}

function overlaps(a, b) {
  return a.x < b.x + b.w && b.x < a.x + a.w && a.y < b.y + b.h && b.y < a.y + a.h
}

function bounds(list) {
  if (list.length === 0) return { x: 0, y: 0, w: 1, h: 1 }
  var minX = Infinity, minY = Infinity, maxX = -Infinity, maxY = -Infinity
  for (var i = 0; i < list.length; i++) {
    minX = Math.min(minX, list[i].x); minY = Math.min(minY, list[i].y)
    maxX = Math.max(maxX, list[i].x + list[i].w); maxY = Math.max(maxY, list[i].y + list[i].h)
  }
  return { x: minX, y: minY, w: Math.max(1, maxX - minX), h: Math.max(1, maxY - minY) }
}

// Where along another monitor's edge a monitor of `size` goes when dropped at
// `value`: sharing at least an eighth of the shorter edge, and pulled to
// either end or the middle when within `pull` of one, as Windows lines up
// monitors that are nearly aligned.
function along(value, start, length, size, pull) {
  var share = Math.max(1, Math.round(Math.min(size, length) / 8))
  var v = Math.min(Math.max(value, start - size + share), start + length - share)
  var marks = [start, start + length - size, start + (length - size) / 2]
  var best = v, distance = pull
  for (var i = 0; i < marks.length; i++) {
    var d = Math.abs(v - marks[i])
    if (d <= distance) { best = marks[i]; distance = d }
  }
  return Math.round(best)
}

// Where a monitor dropped at (x, y) lands: against an edge of another, on no
// other, as near to where it was dropped as that allows. With no other
// monitor it is wherever it was.
function snap(list, name, x, y, pull) {
  var moving = null, others = []
  for (var i = 0; i < list.length; i++) {
    if (list[i].name === name) moving = list[i]
    else others.push(list[i])
  }
  if (!moving) return null
  if (others.length === 0) return { x: moving.x, y: moving.y }

  var best = null, bestDistance = Infinity
  function consider(cx, cy) {
    var r = { x: cx, y: cy, w: moving.w, h: moving.h }
    for (var k = 0; k < others.length; k++) if (overlaps(r, others[k])) return
    var d = Math.hypot(cx - x, cy - y)
    if (d < bestDistance) { bestDistance = d; best = { x: cx, y: cy } }
  }
  for (var j = 0; j < others.length; j++) {
    var o = others[j]
    consider(o.x - moving.w, along(y, o.y, o.h, moving.h, pull))
    consider(o.x + o.w, along(y, o.y, o.h, moving.h, pull))
    consider(along(x, o.x, o.w, moving.w, pull), o.y - moving.h)
    consider(along(x, o.x, o.w, moving.w, pull), o.y + o.h)
  }
  return best || { x: moving.x, y: moving.y }
}

// The layout with one monitor moved to (x, y), its top-left corner at 0,0 so
// no position is negative (X11 apps don't expect one).
function moved(list, name, x, y) {
  var out = []
  for (var i = 0; i < list.length; i++) {
    var r = list[i]
    out.push({ name: r.name, x: r.name === name ? x : r.x, y: r.name === name ? y : r.y, w: r.w, h: r.h })
  }
  var b = bounds(out)
  for (var j = 0; j < out.length; j++) { out[j].x -= b.x; out[j].y -= b.y }
  return out
}

// What `karchy-settings-displays arrange` is given for a layout:
// ["DP-1=200x0", "DP-3=0x1440"].
function arrangeArgs(list) {
  return list.map(function(r) { return r.name + "=" + Math.round(r.x) + "x" + Math.round(r.y) })
}

// Whether a layout differs from where the monitors are now.
function changed(list, monitors) {
  for (var i = 0; i < list.length; i++) {
    for (var j = 0; j < monitors.length; j++) {
      if (monitors[j].name === list[i].name && (Number(monitors[j].x) !== list[i].x || Number(monitors[j].y) !== list[i].y)) return true
    }
  }
  return false
}

// The main display: the one chosen, while it is on; otherwise the one that
// holds workspaces 1-10 (default/hypr/monitor-workspaces.lua: a laptop's own
// panel, else the monitor Hyprland found first).
function mainName(monitors) {
  var on = monitors.filter(function(m) { return m.enabled && String(m.mirrorOf || "none") === "none" })
  for (var i = 0; i < on.length; i++) if (on[i].main) return on[i].name
  var best = null
  for (var j = 0; j < on.length; j++) {
    var block = on[j].block === null || on[j].block === undefined ? Infinity : Number(on[j].block)
    if (!best || block < best.block) best = { name: on[j].name, block: block }
  }
  return best ? best.name : ""
}

// Each monitor's number, as Windows numbers displays: the main display is 1,
// the others follow their workspaces (11-20 is 2), then their connector.
// {"DP-3": 1, "DP-1": 2}.
function numbers(monitors) {
  var main = mainName(monitors)
  var sorted = monitors.slice().sort(function(a, b) {
    if ((a.name === main) !== (b.name === main)) return a.name === main ? -1 : 1
    var ba = a.block === null || a.block === undefined ? Infinity : Number(a.block)
    var bb = b.block === null || b.block === undefined ? Infinity : Number(b.block)
    if (ba !== bb) return ba < bb ? -1 : 1
    return a.name < b.name ? -1 : a.name > b.name ? 1 : 0
  })
  var out = {}
  for (var i = 0; i < sorted.length; i++) out[sorted[i].name] = i + 1
  return out
}

// A monitor's name for people: its model as it reports it ("38GL950G"), with
// the make when the model alone says little.
function displayName(monitor) {
  var make = String(monitor.make || "").trim()
  var model = String(monitor.model || "").trim()
  if (model === "") return make !== "" ? make : String(monitor.name || "")
  if (make === "" || model.toLowerCase().indexOf(make.split(" ")[0].toLowerCase()) === 0) return model
  return make.split(" ")[0] + " " + model
}

if (typeof module !== "undefined") {
  module.exports = {
    logicalSize: logicalSize, rects: rects, overlaps: overlaps, bounds: bounds, snap: snap,
    moved: moved, arrangeArgs: arrangeArgs, changed: changed, mainName: mainName,
    numbers: numbers, displayName: displayName
  }
}
