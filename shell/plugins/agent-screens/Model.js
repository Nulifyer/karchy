.pragma library

// What the Agent screens panel shows, worked out from `karchy-agent-screen
// list --all --json` and each screen's own state.json. Kept out of the QML so
// tests/agent-screens-model.js can run it.

// The list, oldest screen first, or null for text that isn't one.
function parse(text) {
  var list
  try { list = JSON.parse(text) } catch (e) { return null }
  if (!Array.isArray(list)) return null
  return list.filter(function(s) { return s && s.name }).sort(function(a, b) {
    return (a.started || 0) - (b.started || 0)
  })
}

// A screen's state.json, or null while the keeper is writing it.
function parseState(text) {
  var state
  try { state = JSON.parse(text) } catch (e) { return null }
  return state && Array.isArray(state.windows) ? state : null
}

// Why a screen closed ({ reason, idle }), or null for text that doesn't say.
function parseNote(text) {
  var note
  try { note = JSON.parse(text) } catch (e) { return null }
  return note && note.reason ? { reason: String(note.reason), idle: Number(note.idle) || 30 } : null
}

// The apps open on a screen, each once, the one used last first: their ids,
// or the window's title where an app gives none. LibreOffice's welcome and
// dialogs call themselves "soffice" beside the app they belong to.
function apps(state) {
  var found = []
  var windows = state ? state.windows : []
  for (var i = 0; i < windows.length; i++) {
    var app = String(windows[i].app || windows[i].title || "")
    if (app !== "" && found.indexOf(app) < 0) found.push(app)
  }
  var office = found.indexOf("soffice")
  if (office >= 0) {
    if (found.some(function(app) { return app.indexOf("libreoffice-") === 0 })) found.splice(office, 1)
    else found[office] = "libreoffice-startcenter"
  }
  return found
}

// What to call an app the system has no entry for: "org.example.Viewer" is
// "Viewer", and a program's own name stays as it is.
function plainName(app) {
  var parts = String(app).split(".")
  return parts.length >= 3 && parts.every(function(p) { return /^[\w-]+$/.test(p) }) ? parts[parts.length - 1] : String(app)
}

// Whole minutes until a screen closes by itself, never less than one while it
// is open.
function minutesLeft(closes, now) {
  return Math.max(1, Math.ceil((closes - now / 1000) / 60))
}

// When to look again: the moment the first of the figures changes.
function nextChange(closings, now) {
  var next = 60000
  for (var i = 0; i < closings.length; i++) {
    var left = closings[i] * 1000 - now
    if (left > 0) next = Math.min(next, left % 60000 + 50)
  }
  return Math.max(250, next)
}

// The five minutes a screen is said to be about to close in.
function closesSoon(minutes) {
  return minutes <= 5
}

// Its folder as people write it.
function shortPath(path, home) {
  path = String(path || "")
  return home && (path === home || path.indexOf(home + "/") === 0) ? "~" + path.slice(home.length) : path
}
