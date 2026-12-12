// The workspace overview's decisions, apart from the QML that draws them
// (D-315): which windows a workspace shows and in what order, what a search
// finds, where each picture goes, what a key does and what a drop does.
// Nothing here changes a window: Overview.qml sends what these say to
// Hyprland, and draws what Hyprland then reports.
//
// A search matches as the app search does (shell/services/AppSearch.js), so
// typing finds a window the way it finds an app.
//
// A window here is a plain record the view reads from Quickshell's window
// list: { address, title, app, appName, workspaceId, workspaceName,
// minimizedFrom, focus, at: [x, y], size: [w, h] }. `focus` is Hyprland's
// focusHistoryID (0 is the window used last); `minimizedFrom` is the
// workspace a minimized window came from (its karchy-minimized-from-<id>
// tag), else 0.
.pragma library
.import "../../services/AppSearch.js" as AppSearch

// Workspaces 1-10 of each monitor, in a block of ten (default/hypr/monitor-workspaces.lua).
var SLOTS = 10
var MINIMIZED = "special:minimized"
var MINIMIZED_FROM = /^karchy-minimized-from-(-?[0-9]+)$/

function blockOf(id) { return Math.floor((id - 1) / SLOTS) }
function slotOf(id) { return (id - 1) % SLOTS + 1 }

// The workspace a minimized window was minimized from, from its tags; 0 for
// none. Hyprland's answer reaches QML as a Qt list, which is no Array.
function minimizedFrom(tags) {
  var list = tags && typeof tags !== "string" && typeof tags.length === "number" ? tags : []
  for (var i = 0; i < list.length; i++) {
    var match = MINIMIZED_FROM.exec(String(list[i]))
    if (match) return parseInt(match[1], 10)
  }
  return 0
}

function isMinimized(w) { return w.workspaceName === MINIMIZED }

// A window that is on a regular workspace, or minimized: the drop-down
// terminal's special workspace and others like it are not shown.
function isShown(w) {
  return isMinimized(w) || (w.workspaceId > 0 && String(w.workspaceName || "").indexOf("special:") !== 0)
}

// The workspace a window belongs to: where it is, or where it was minimized from.
function homeOf(w) { return isMinimized(w) ? w.minimizedFrom : w.workspaceId }

function byUse(a, b) {
  var fa = typeof a.focus === "number" && a.focus >= 0 ? a.focus : Infinity
  var fb = typeof b.focus === "number" && b.focus >= 0 ? b.focus : Infinity
  if (fa !== fb) return fa < fb ? -1 : 1
  return String(a.address) < String(b.address) ? -1 : (String(a.address) > String(b.address) ? 1 : 0)
}

// A workspace's windows as Alt+Tab orders them (D-165): the open ones, last
// used first, then the ones minimized from it.
function workspaceWindows(windows, id) {
  var open = [], minimized = []
  for (var i = 0; i < windows.length; i++) {
    var w = windows[i]
    if (!isShown(w) || homeOf(w) !== id) continue
    if (isMinimized(w)) minimized.push(w)
    else open.push(w)
  }
  open.sort(byUse)
  minimized.sort(byUse)
  return open.concat(minimized)
}

// The workspaces a monitor's strip shows: its own 1-10, then any workspace of
// another block that is on it (one of an unplugged monitor's), as the bar does.
// `workspaces` are { id, monitor }.
function stripIds(block, workspaces, monitorName) {
  var ids = []
  for (var slot = 1; slot <= SLOTS; slot++) ids.push(block * SLOTS + slot)
  var guests = []
  var list = Array.isArray(workspaces) ? workspaces : []
  for (var i = 0; i < list.length; i++) {
    var id = list[i].id
    if (id > 0 && blockOf(id) !== block && list[i].monitor === monitorName && guests.indexOf(id) < 0) guests.push(id)
  }
  guests.sort(function(a, b) { return a - b })
  return ids.concat(guests)
}

// A window as the app search reads an app: its title is the name, its app's
// name and id say what it is.
function searchEntry(w) {
  return { name: String(w.title || ""), genericName: String(w.appName || ""), id: String(w.app || "") }
}

// A window matches as an app does in the app search: every word of the
// search in its title, its app's name or its app id, in any order, or in
// the initials of their words ("vsc" finds Visual Studio Code).
function matches(w, query) {
  if (String(query || "").trim() === "") return true
  return AppSearch.fuzzyScore(searchEntry(w), query) >= 0
}

// What a search finds, on every workspace and minimized: the best match
// first, as the app search ranks them, then the one used last.
function search(windows, query) {
  var q = String(query || "").trim()
  var found = []
  for (var i = 0; i < windows.length; i++) {
    if (!isShown(windows[i])) continue
    var score = q === "" ? 0 : AppSearch.fuzzyScore(searchEntry(windows[i]), q)
    if (score >= 0) found.push({ w: windows[i], score: score })
  }
  found.sort(function(a, b) { return a.score !== b.score ? b.score - a.score : byUse(a.w, b.w) })
  return found.map(function(entry) { return entry.w })
}

// A window's width over its height, kept within reason so one odd window
// can't make every other picture tiny.
function aspectOf(w) {
  var size = w && w.size
  var ratio = size && size[0] > 0 && size[1] > 0 ? size[0] / size[1] : 16 / 9
  return Math.min(3, Math.max(0.5, ratio))
}

// The pictures in rows, as Windows' Task View lays them out: in order, every
// picture the same height, each row centred, as large as the area allows
// and no taller than `maxHeight`. `header` is the room above each picture
// for its icon and title. Returns { rows: [[index...]], rects: [{ x, y, w, h }] }
// with `h` the picture's height (the header sits above `y`).
function layout(aspects, width, height, gap, header, maxHeight) {
  var n = aspects.length
  if (n === 0 || width <= 0 || height <= 0) return { rows: [], rects: [] }

  var best = null
  for (var r = 1; r <= n; r++) {
    var rows = splitRows(aspects, r)
    var h = maxHeight > 0 ? maxHeight : Infinity
    h = Math.min(h, (height - gap * (rows.length - 1)) / rows.length - header)
    for (var i = 0; i < rows.length; i++) {
      var sum = 0
      for (var j = 0; j < rows[i].length; j++) sum += aspects[rows[i][j]]
      h = Math.min(h, (width - gap * (rows[i].length - 1)) / sum)
    }
    // A larger picture wins; among equals, fewer rows.
    if (!best || h > best.h + 0.5) best = { rows: rows, h: h }
  }

  var pictureHeight = Math.max(1, Math.floor(best.h))
  var rowHeight = header + pictureHeight
  var total = best.rows.length * rowHeight + gap * (best.rows.length - 1)
  var top = Math.max(0, Math.floor((height - total) / 2))
  var rects = []
  for (var row = 0; row < best.rows.length; row++) {
    var line = best.rows[row]
    var widths = line.map(function(index) { return Math.floor(aspects[index] * pictureHeight) })
    var lineWidth = widths.reduce(function(a, b) { return a + b }, 0) + gap * (line.length - 1)
    var x = Math.max(0, Math.floor((width - lineWidth) / 2))
    for (var k = 0; k < line.length; k++) {
      rects[line[k]] = { x: x, y: top + row * (rowHeight + gap) + header, w: widths[k], h: pictureHeight }
      x += widths[k] + gap
    }
  }
  return { rows: best.rows, rects: rects }
}

// The windows in `rows` rows, in order, each row's share of width as even as
// the order allows.
function splitRows(aspects, rowCount) {
  var total = aspects.reduce(function(a, b) { return a + b }, 0)
  var target = total / rowCount
  var rows = [], current = [], sum = 0
  for (var i = 0; i < aspects.length; i++) {
    var left = aspects.length - i
    var rowsLeft = rowCount - rows.length
    // Close the row when this window overshoots the target by more than it
    // would fall short, or when each row left needs one of the windows left.
    if (current.length > 0 && rowsLeft > 1 && (sum + aspects[i] / 2 > target || left < rowsLeft)) {
      rows.push(current)
      current = []
      sum = 0
    }
    current.push(i)
    sum += aspects[i]
  }
  if (current.length > 0) rows.push(current)
  return rows
}

// The choice after an arrow key. The choice is { zone: "windows" | "strip",
// index }. Left and Right go along; Up and Down go to the nearest picture in
// the row above or below, and from the last row down to the strip, on the
// current workspace. Tab goes on through the windows and the strip.
function step(choice, key, rows, rects, stripCount, currentStrip) {
  var count = rects.length
  var zone = choice && choice.zone === "strip" ? "strip" : "windows"
  var index = choice ? choice.index : 0

  if (zone === "strip") {
    if (key === "left") return { zone: "strip", index: Math.max(0, index - 1) }
    if (key === "right") return { zone: "strip", index: Math.min(stripCount - 1, index + 1) }
    if (key === "up") {
      if (count === 0) return { zone: "strip", index: index }
      var lastRow = rows[rows.length - 1]
      return { zone: "windows", index: lastRow[Math.floor((lastRow.length - 1) / 2)] }
    }
    if (key === "tab") return index + 1 < stripCount ? { zone: "strip", index: index + 1 } : (count > 0 ? { zone: "windows", index: 0 } : { zone: "strip", index: 0 })
    if (key === "backtab") return index > 0 ? { zone: "strip", index: index - 1 } : (count > 0 ? { zone: "windows", index: count - 1 } : { zone: "strip", index: stripCount - 1 })
    return { zone: "strip", index: index }
  }

  if (count === 0) {
    if (key === "down" || key === "tab" || key === "backtab") return { zone: "strip", index: currentStrip }
    return { zone: "windows", index: 0 }
  }
  index = Math.max(0, Math.min(count - 1, index))
  if (key === "left") return { zone: "windows", index: Math.max(0, index - 1) }
  if (key === "right") return { zone: "windows", index: Math.min(count - 1, index + 1) }
  if (key === "tab") return index + 1 < count ? { zone: "windows", index: index + 1 } : { zone: "strip", index: 0 }
  if (key === "backtab") return index > 0 ? { zone: "windows", index: index - 1 } : { zone: "strip", index: stripCount - 1 }

  var rowOf = -1
  for (var r = 0; r < rows.length; r++) if (rows[r].indexOf(index) >= 0) rowOf = r
  if (key === "down" && rowOf === rows.length - 1) return { zone: "strip", index: currentStrip }
  if (key === "up" && rowOf === 0) return { zone: "windows", index: index }
  if (key !== "up" && key !== "down") return { zone: "windows", index: index }
  var target = rows[rowOf + (key === "down" ? 1 : -1)]
  var centre = rects[index].x + rects[index].w / 2
  var best = target[0], distance = Infinity
  for (var t = 0; t < target.length; t++) {
    var rect = rects[target[t]]
    var d = Math.abs(rect.x + rect.w / 2 - centre)
    if (d < distance) { distance = d; best = target[t] }
  }
  return { zone: "windows", index: best }
}

// The workspace shown after a step through the strip (Page Up, Page Down, a
// mouse wheel): the one before or after `shown`, stopping at the ends.
function browse(stripIds, shown, delta) {
  var list = Array.isArray(stripIds) ? stripIds : []
  if (list.length === 0) return shown
  var index = list.indexOf(shown)
  if (index < 0) return list[0]
  return list[Math.max(0, Math.min(list.length - 1, index + delta))]
}

// The number row's key for each slot, as Hyprland's Super+digit binds name
// them (`code:10` is 1, `code:19` is 0): the same key whatever the layout
// types on it. An xkb keycode, or 0.
function slotOfKeycode(code) {
  return code >= 10 && code <= 19 ? code - 9 : 0
}

// What a key does. `key` is the key's name ("escape", "return", "delete",
// "left", "tab", "backtab", "pageup", "pagedown", "digit:<slot>" and
// "shift-digit:<slot>" for the number row, or one character typed); `query`
// is the search typed so far. A digit with no search goes to that workspace
// (0 is the tenth), as Super and the digits do; once a search is typed it is
// part of the search. Shift and a digit move the chosen window there, as
// Super+Shift and the digits do, and the overview stays open; in a search
// they type what they type ("c#", "100%").
function keyAction(key, query) {
  var typed = String(query || "")
  if (key === "escape") return typed !== "" ? { type: "clear" } : { type: "dismiss" }
  if (key === "return") return { type: "go" }
  if (key === "delete") return { type: "close" }
  if (key === "pageup") return { type: "browse", delta: -1 }
  if (key === "pagedown") return { type: "browse", delta: 1 }
  if (["left", "right", "up", "down", "tab", "backtab"].indexOf(key) >= 0) return { type: "move", key: key }
  var digit = /^(shift-)?digit:([0-9]+)$/.exec(String(key))
  if (digit) {
    var slot = parseInt(digit[2], 10)
    if (typed === "") return { type: digit[1] ? "move-window" : "workspace", slot: slot }
  }
  return { type: "type" }
}

// Whether a custom Hyprland event is Alt+Tab's walk being shown
// (default/hypr/window-switch.lua): the overview closes for it.
function isWindowSwitch(data) {
  return /^karchy-window-switch show( |$)/.test(String(data || ""))
}

// What dropping a window on a workspace's tile does: move it there, staying
// in the overview; a minimized window is brought back there. Nothing when it
// is already there.
function dropAction(w, workspaceId) {
  if (!w || !(workspaceId > 0)) return null
  if (!isMinimized(w) && w.workspaceId === workspaceId) return null
  return { move: workspaceId, address: w.address, restore: isMinimized(w) }
}

// What choosing a window does: focus it, or bring a minimized one back on
// the workspace it was minimized from (the one in front when it is unknown).
function goAction(w, currentWorkspace) {
  if (!w) return null
  if (isMinimized(w)) return { restore: w.address, workspace: w.minimizedFrom > 0 ? w.minimizedFrom : currentWorkspace }
  return { focus: w.address, workspace: w.workspaceId }
}

// A window's place on its monitor, scaled into a miniature of `scale`:
// { x, y, w, h }, kept inside the miniature.
function miniRect(w, monitor, scale, width, height) {
  var at = w.at || [0, 0], size = w.size || [0, 0]
  var x = Math.round((at[0] - monitor.x) * scale)
  var y = Math.round((at[1] - monitor.y) * scale)
  var mw = Math.max(1, Math.round(size[0] * scale))
  var mh = Math.max(1, Math.round(size[1] * scale))
  x = Math.max(0, Math.min(width - 1, x))
  y = Math.max(0, Math.min(height - 1, y))
  return { x: x, y: y, w: Math.min(mw, width - x), h: Math.min(mh, height - y) }
}

// A miniature's windows, the one used last drawn last, on top.
function stackOrder(windows) {
  return windows.slice().sort(byUse).reverse()
}
