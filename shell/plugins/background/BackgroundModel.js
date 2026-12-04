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
  module.exports = { parse: parse, album: album, usable: usable, slide: slide, nextIndex: nextIndex, ownPath: ownPath, ranks: ranks, EVERY: EVERY }
}
