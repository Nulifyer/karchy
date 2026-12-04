// The desktop background's choices (D-299), as Windows' Personalize ›
// Background: one picture for every display, a picture of its own for a
// display, or a slideshow. Pure functions; Background.qml draws what they say.
.pragma library

var EVERY = [60, 600, 1800, 3600, 21600, 86400]
var DEFAULT_EVERY = 1800
var STILL = /\.(jpe?g|png|webp|bmp|gif)$/i

// ~/.config/karchy/background.json, as karchy-settings-background writes it.
function parse(text) {
  var out = { mode: "picture", displays: {}, album: "", every: DEFAULT_EVERY, shuffle: false }
  var raw = String(text || "")
  if (!raw.trim() || raw.length > 262144) return out
  var read
  try { read = JSON.parse(raw) } catch (e) { return out }
  if (!read || typeof read !== "object" || Array.isArray(read)) return out
  if (read.mode === "slideshow") out.mode = "slideshow"
  var displays = read.displays
  if (displays && typeof displays === "object" && !Array.isArray(displays)) {
    for (var key in displays) {
      var path = displays[key]
      if (typeof path === "string" && path.charAt(0) === "/" && STILL.test(path)) out.displays[key] = path
    }
  }
  if (typeof read.album === "string" && read.album.charAt(0) === "/") out.album = read.album
  if (EVERY.indexOf(read.every) >= 0) out.every = read.every
  out.shuffle = read.shuffle === true
  return out
}

// Each monitor's key, as every part of karchy keys a monitor (D-299, D-236):
// Hyprland's description (make, model and serial), with the port after it
// where another monitor describes itself alike, as two of one model without
// serials do ("Red Hat Inc. QEMU Monitor (Virtual-1)"), or the port alone
// without a description. `monitors` is every monitor Hyprland knows, on or
// off ([{ name, description }]); returns { <name>: <key> }. As
// karchy-settings-background's monitor_keys and karchy-settings-displays.
function monitorKeys(monitors) {
  var list = Array.isArray(monitors) ? monitors : []
  var count = {}
  for (var i = 0; i < list.length; i++) {
    var d = String((list[i] && list[i].description) || "")
    count[d] = (count[d] || 0) + 1
  }
  var keys = {}
  for (var j = 0; j < list.length; j++) {
    var m = list[j] || {}
    var name = String(m.name || "")
    if (!name) continue
    var description = String(m.description || "")
    keys[name] = !description ? name : count[description] > 1 ? description + " (" + name + ")" : description
  }
  return keys
}

// The pictures a slideshow can show: stills only (a video is a background
// for every display), each once, in order.
function album(lines) {
  var seen = {}, out = []
  var list = String(lines || "").split("\n")
  for (var i = 0; i < list.length; i++) {
    var path = list[i].trim()
    if (!path || path.charAt(0) !== "/" || !STILL.test(path) || seen[path]) continue
    seen[path] = true
    out.push(path)
  }
  out.sort()
  return out
}

// The album without the pictures that failed to load (`broken`), so a
// slideshow goes on to the next one instead of waiting on it.
function usable(pictures, broken) {
  var list = pictures || []
  if (!broken) return list
  return list.filter(function(path) { return !broken[path] })
}

// The picture of the display ranked `rank` (the main display 0) while the
// slideshow is at `index`: each display a different one while there are
// enough, the next ones in the album.
function slide(pictures, index, rank) {
  var n = pictures ? pictures.length : 0
  if (n === 0) return ""
  var i = (Number(index) || 0) + (Number(rank) || 0)
  return pictures[((i % n) + n) % n]
}

// The slideshow's next index: the next picture, or with shuffle a random
// other one (`random` is 0 to 1).
function nextIndex(index, count, shuffle, random) {
  var n = Number(count) || 0
  if (n <= 1) return 0
  var i = Number(index) || 0
  if (!shuffle) return (i + 1) % n
  var step = 1 + Math.floor(Math.max(0, Math.min(0.999999, Number(random) || 0)) * (n - 1))
  return (i + step) % n
}

// What a display shows instead of every display's background, or "" for
// that one: in a slideshow its slide; otherwise its own picture, unless that
// picture failed to load (`broken`).
function ownPath(settings, key, slidePath, broken) {
  var s = settings || {}
  if (s.mode === "slideshow") return String(slidePath || "")
  var path = s.displays && key ? s.displays[key] : ""
  if (!path) return ""
  if (broken && broken[path]) return ""
  return path
}

// Where the slideshow is, kept across sessions in
// ~/.local/state/karchy/background-slideshow.json: the album it is of (""
// for the theme's backgrounds), the picture it is at and when that picture
// came (milliseconds since the epoch). Anything else reads as none.
function parsePlace(text) {
  var read
  try { read = JSON.parse(String(text || "")) } catch (e) { return null }
  if (!read || typeof read !== "object" || Array.isArray(read)) return null
  var index = read.index, at = read.changedAt
  if (typeof read.album !== "string" || typeof index !== "number" || index < 0 || Math.floor(index) !== index) return null
  if (typeof at !== "number" || !isFinite(at) || at <= 0) return null
  return { album: read.album, index: index, changedAt: at }
}

function placeText(album, index, changedAt) {
  return JSON.stringify({ album: String(album || ""), index: Math.max(0, Math.floor(Number(index) || 0)),
                          changedAt: Math.round(Number(changedAt) || 0) }) + "\n"
}

// The saved place for the slideshow of `album`, or null for another album's.
// A time ahead of the clock (the clock was set back) counts from `now`.
function placeFor(place, album, now) {
  if (!place || place.album !== String(album || "")) return null
  return { index: place.index, changedAt: Math.min(place.changedAt, now) }
}

// How long until the next picture, in milliseconds, by the wall clock, as
// Windows counts the interval: a sleep or a shell that wasn't running
// counts. 0 when it is due.
function untilNext(changedAt, every, now) {
  var span = (EVERY.indexOf(every) >= 0 ? every : DEFAULT_EVERY) * 1000
  var at = Math.min(Number(changedAt) || 0, now)
  return Math.max(0, at + span - now)
}

// The displays' order for the slideshow: the main display first, then by
// connector name.
function ranks(names, mainName) {
  var list = (names || []).slice().sort()
  var at = list.indexOf(mainName)
  if (at > 0) { list.splice(at, 1); list.unshift(mainName) }
  var out = {}
  for (var i = 0; i < list.length; i++) out[list[i]] = i
  return out
}

if (typeof module !== "undefined") {
  module.exports = { parse: parse, monitorKeys: monitorKeys, album: album, usable: usable, slide: slide, nextIndex: nextIndex, ownPath: ownPath, ranks: ranks,
    parsePlace: parsePlace, placeText: placeText, placeFor: placeFor, untilNext: untilNext, EVERY: EVERY }
}
