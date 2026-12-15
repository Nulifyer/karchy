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
// used first, then the ones minimized from it. Where each picture goes is
// `spread`'s to say; this order is the choice's: the first is the window used
// last.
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
//
// `places`, when given, is where each window is, { x, y } of its middle, or
// null for one with no place (minimized). The rows then go by place, as
// GNOME's overview has them: the windows higher on screen in the rows above,
// and each row from left to right.
function layout(aspects, width, height, gap, header, maxHeight, places) {
  var n = aspects.length
  if (n === 0 || width <= 0 || height <= 0) return { rows: [], rects: [] }

  var order = aspects.map(function(_, index) { return index })
  function along(axis, then) {
    return function(a, b) {
      if (!places[a] || !places[b]) return places[a] ? -1 : (places[b] ? 1 : a - b)
      return places[a][axis] - places[b][axis] || places[a][then] - places[b][then] || a - b
    }
  }
  if (places) order.sort(along("y", "x"))
  var ordered = order.map(function(index) { return aspects[index] })

  var best = null
  for (var r = 1; r <= n; r++) {
    var rows = splitRows(ordered, r).map(function(row) {
      var line = row.map(function(index) { return order[index] })
      return places ? line.sort(along("x", "y")) : line
    })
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

// Whether two windows are side by side: a sliver of overlap doesn't count.
function apart(a, b) {
  var w = Math.min(a.at[0] + a.size[0], b.at[0] + b.size[0]) - Math.max(a.at[0], b.at[0])
  var h = Math.min(a.at[1] + a.size[1], b.at[1] + b.size[1]) - Math.max(a.at[1], b.at[1])
  if (w <= 0 || h <= 0) return true
  return w * h <= 0.05 * Math.min(a.size[0] * a.size[1], b.size[0] * b.size[1])
}

// Windows that are side by side, as tiles are, drawn as they are on screen:
// the whole arrangement scaled to the area, each picture in its window's
// place with its header above it. null when they overlap (there is no such
// picture of them), or when a picture would be too small to tell.
function arrangement(windows, width, height, gap, header) {
  var left = Infinity, top = Infinity, right = -Infinity, bottom = -Infinity
  for (var i = 0; i < windows.length; i++) {
    var w = windows[i]
    if (!w.at || !w.size || !(w.size[0] > 0 && w.size[1] > 0)) return null
    for (var j = 0; j < i; j++) if (!apart(w, windows[j])) return null
    left = Math.min(left, w.at[0])
    top = Math.min(top, w.at[1])
    right = Math.max(right, w.at[0] + w.size[0])
    bottom = Math.max(bottom, w.at[1] + w.size[1])
  }
  // Half a gap inside each window's place, so the area's own edges gain it.
  var scale = Math.min((width + gap) / (right - left), (height + gap) / (bottom - top))
  var dx = (width - (right - left) * scale) / 2, dy = (height - (bottom - top) * scale) / 2
  var rects = []
  for (var k = 0; k < windows.length; k++) {
    var at = windows[k].at, size = windows[k].size
    var cellX = dx + (at[0] - left) * scale + gap / 2, cellY = dy + (at[1] - top) * scale + gap / 2
    var cellW = size[0] * scale - gap, h = Math.floor(size[1] * scale - gap - header)
    var pictureW = Math.floor(Math.min(cellW, h * size[0] / size[1]))
    if (h < header || pictureW < 2 * header) return null
    rects.push({ x: Math.round(cellX + (cellW - pictureW) / 2), y: Math.round(cellY + header), w: pictureW, h: h })
  }
  return { rows: readingRows(rects, header), rects: rects }
}

// Pictures as they are read: those whose tops are level in a row, from left
// to right, and the rows from the top down.
function readingRows(rects, tolerance) {
  var order = rects.map(function(_, index) { return index })
  order.sort(function(a, b) { return rects[a].y - rects[b].y || rects[a].x - rects[b].x })
  var rows = []
  for (var i = 0; i < order.length; i++) {
    var row = rows[rows.length - 1]
    if (row && rects[order[i]].y - rects[row[0]].y <= tolerance) row.push(order[i])
    else rows.push([order[i]])
  }
  rows.forEach(function(row) { row.sort(function(a, b) { return rects[a].x - rects[b].x }) })
  return rows
}

function pictureArea(rects) {
  return rects.reduce(function(sum, rect) { return sum + rect.w * rect.h }, 0)
}

// Where a workspace's windows go: where they are on screen, so the one on
// the left is on the left. Tiles are drawn as they are tiled, with the
// minimized windows, which have no place, in a row of their own under them.
// Windows that overlap, and tiles whose pictures would come out much smaller
// than in rows (a long scrolling workspace), go in rows by place.
// `windows` is in any order, and the answer is layout's: rects by index.
function spread(windows, width, height, gap, header, maxHeight) {
  var open = [], minimized = []
  for (var i = 0; i < windows.length; i++) (isMinimized(windows[i]) ? minimized : open).push(i)
  var rows = layout(windows.map(aspectOf), width, height, gap, header, maxHeight, windows.map(function(w) {
    return isMinimized(w) || !w.at || !w.size ? null : { x: w.at[0] + w.size[0] / 2, y: w.at[1] + w.size[1] / 2 }
  }))
  if (open.length < 2) return rows

  var under = minimized.length > 0 ? Math.round(height * 0.25) : 0
  var tiles = arrangement(open.map(function(index) { return windows[index] }), width, height - (under > 0 ? under + gap : 0), gap, header)
  if (!tiles) return rows
  var out = { rows: tiles.rows.map(function(row) { return row.map(function(index) { return open[index] }) }), rects: [] }
  open.forEach(function(index, at) { out.rects[index] = tiles.rects[at] })
  if (pictureArea(tiles.rects) < 0.3 * pictureArea(open.map(function(index) { return rows.rects[index] }))) return rows
  if (minimized.length > 0) {
    var row = layout(minimized.map(function(index) { return aspectOf(windows[index]) }), width, under, gap, header, 0)
    row.rows.forEach(function(line) { out.rows.push(line.map(function(index) { return minimized[index] })) })
    minimized.forEach(function(index, at) {
      var rect = row.rects[at]
      out.rects[index] = { x: rect.x, y: rect.y + height - under, w: rect.w, h: rect.h }
    })
  }
  return out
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

// The picture next to `index` in a direction, or -1: beside it, one that is
// level with some of it; above or below, the nearest, and of those the one
// whose middle is closest across.
function neighbour(rects, index, key) {
  var from = rects[index], best = -1, bestGap = Infinity, bestOff = Infinity
  var sideways = key === "left" || key === "right"
  for (var i = 0; i < rects.length; i++) {
    if (i === index) continue
    var to = rects[i]
    var gap = key === "left" ? from.x - (to.x + to.w) : key === "right" ? to.x - (from.x + from.w)
      : key === "up" ? from.y - (to.y + to.h) : to.y - (from.y + from.h)
    if (gap < 0) continue
    if (sideways && (to.y >= from.y + from.h || from.y >= to.y + to.h)) continue
    var off = sideways ? Math.abs(to.y + to.h / 2 - from.y - from.h / 2) : Math.abs(to.x + to.w / 2 - from.x - from.w / 2)
    // Pixels lost to rounding don't make one nearer.
    if (gap < bestGap - 2 || (gap <= bestGap + 2 && off < bestOff)) {
      best = i
      bestGap = gap
      bestOff = off
    }
  }
  return best
}

// The choice after an arrow key. The choice is { zone: "windows" | "strip",
// index }. An arrow goes to the picture on that side; Left and Right go on
// to the row before or after at a row's end, and Down from the last row goes
// to the strip, on the current workspace. Tab goes through the windows as
// they are read, then the strip.
function step(choice, key, rows, rects, stripCount, currentStrip) {
  var count = rects.length
  var order = rows.reduce(function(all, row) { return all.concat(row) }, [])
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
    if (key === "tab") return index + 1 < stripCount ? { zone: "strip", index: index + 1 } : (count > 0 ? { zone: "windows", index: order[0] } : { zone: "strip", index: 0 })
    if (key === "backtab") return index > 0 ? { zone: "strip", index: index - 1 } : (count > 0 ? { zone: "windows", index: order[count - 1] } : { zone: "strip", index: stripCount - 1 })
    return { zone: "strip", index: index }
  }

  if (count === 0) {
    if (key === "down" || key === "tab" || key === "backtab") return { zone: "strip", index: currentStrip }
    return { zone: "windows", index: 0 }
  }
  index = Math.max(0, Math.min(count - 1, index))
  var at = order.indexOf(index)
  if (key === "tab") return at + 1 < count ? { zone: "windows", index: order[at + 1] } : { zone: "strip", index: 0 }
  if (key === "backtab") return at > 0 ? { zone: "windows", index: order[at - 1] } : { zone: "strip", index: stripCount - 1 }
  if (["left", "right", "up", "down"].indexOf(key) < 0) return { zone: "windows", index: index }

  var next = neighbour(rects, index, key)
  if (next >= 0) return { zone: "windows", index: next }
  if (key === "down") return { zone: "strip", index: currentStrip }
  if (key === "left") return { zone: "windows", index: order[Math.max(0, at - 1)] }
  if (key === "right") return { zone: "windows", index: order[Math.min(count - 1, at + 1)] }
  return { zone: "windows", index: index }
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
