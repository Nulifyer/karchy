// The workspace overview's decisions (D-315): shell/plugins/overview/OverviewModel.js.
// Which windows a workspace shows and in what order, what a search finds,
// where the pictures go, what a key and a drop do.
//
//   bun tests/overview-model.js "$PWD"      (or node)
const assert = require("assert")
const fs = require("fs")
const root = process.argv[2] || "."
const src = fs.readFileSync(root + "/shell/plugins/overview/OverviewModel.js", "utf8").replace(/^\.(pragma|import).*$/gm, "")
// The app search it matches with, as QML's `.import` hands it over.
const AppSearch = require(require("path").resolve(root, "shell/services/AppSearch.js"))
const names = ["SLOTS", "blockOf", "slotOf", "minimizedFrom", "isShown", "workspaceWindows", "stripIds", "matches", "search",
  "aspectOf", "layout", "splitRows", "step", "keyAction", "dropAction", "goAction", "miniRect", "stackOrder", "isWindowSwitch",
  "browse", "slotOfKeycode"]
const M = new Function("AppSearch", src + "\nreturn {" + names.map(n => n + ":" + n).join(",") + "}")(AppSearch)
const eq = (got, want, what) => assert.deepStrictEqual(got, want, what)

const win = (address, workspaceId, focus, extra) => Object.assign({
  address, title: address, app: "foot", appName: "Foot", workspaceId, workspaceName: String(workspaceId),
  minimizedFrom: 0, focus, at: [0, 0], size: [800, 600],
}, extra || {})
const minimized = (address, from, focus) => win(address, -98, focus, { workspaceName: "special:minimized", minimizedFrom: from })

// Blocks of ten per monitor, as the bar and Super+digit count them.
eq([M.blockOf(1), M.blockOf(10), M.blockOf(11), M.blockOf(21)], [0, 0, 1, 2])
eq([M.slotOf(1), M.slotOf(10), M.slotOf(13)], [1, 10, 3])
eq(M.minimizedFrom(["terminal*", "karchy-minimized-from-13"]), 13)
eq(M.minimizedFrom(["karchy-minimized-from-x"]), 0)
eq(M.minimizedFrom(undefined), 0)
eq(M.minimizedFrom({ length: 1, 0: "karchy-minimized-from-4" }), 4, "a Qt list, as QML hands it over")
eq(M.minimizedFrom("karchy-minimized-from-4"), 0)

// A workspace's windows: open ones last used first, then those minimized from it.
const windows = [
  win("a", 1, 3), win("b", 1, 0), win("c", 2, 1), minimized("m1", 1, 5), minimized("m2", 1, 2),
  minimized("m3", 2, 4), win("q", -99, 6, { workspaceName: "special:qconsole" }), win("d", 1, -1),
]
eq(M.workspaceWindows(windows, 1).map(w => w.address), ["b", "a", "d", "m2", "m1"], "Alt+Tab's order; a window never focused last")
eq(M.workspaceWindows(windows, 2).map(w => w.address), ["c", "m3"])
eq(M.workspaceWindows(windows, 3), [], "an empty workspace")
assert.ok(!M.isShown(windows[6]), "the drop-down terminal's special workspace is not shown")

// The strip: the monitor's own ten, then a visiting workspace of another block.
eq(M.stripIds(1, [{ id: 12, monitor: "DP-1" }, { id: 4, monitor: "DP-1" }, { id: 25, monitor: "HDMI-A-1" }, { id: 3, monitor: "DP-1" }], "DP-1"),
  [11, 12, 13, 14, 15, 16, 17, 18, 19, 20, 3, 4])
eq(M.stripIds(0, [], "x").length, 10)

// A search matches as the app search does: every word, in any order, in the
// title, the app's name or its id, or the initials of their words; on every
// workspace and minimized, never the drop-down terminal. The best match comes
// first, then the one used last.
const named = [
  win("t1", 1, 2, { title: "Build log - foot", app: "foot", appName: "Foot" }),
  win("t2", 3, 0, { title: "Inbox - Mail", app: "org.gnome.Geary", appName: "Geary" }),
  minimized("t3", 4, 1),
  win("t4", -99, 3, { title: "log", workspaceName: "special:qconsole" }),
]
named[2].title = "server log"
eq(M.search(named, "LOG").map(w => w.address), ["t1", "t3"], "case, minimized ones, the match nearer the start first")
eq(M.search(named, "foot build").map(w => w.address), ["t1"], "words in any order")
eq(M.search(named, "geary").map(w => w.address), ["t2"], "the app's name")
eq(M.search(named, "org.gnome").map(w => w.address), ["t2"], "the app id")
eq(M.search(named, "zzz"), [])
eq(M.search(named, "  ").length, 3, "nothing typed: every window shown")
const code = [
  win("v1", 1, 1, { title: ".agents - Visual Studio Code", app: "com.microsoft.VSCode", appName: "Visual Studio Code" }),
  win("v2", 2, 0, { title: "notes", app: "org.vim.gvim", appName: "GVim" }),
]
eq(M.search(code, "vsc").map(w => w.address), ["v1"], "initials, as the app search finds Visual Studio Code")
eq(M.search(code, "studio agents").map(w => w.address), ["v1"], "words from the title and the app's name together")
const tied = [win("x1", 1, 2, { title: "Terminal" }), win("x2", 1, 0, { title: "Terminal" })]
eq(M.search(tied, "term").map(w => w.address), ["x2", "x1"], "equal matches: the one used last first")
const ranked = [win("r1", 1, 0, { title: "notes about the terminal" }), win("r2", 1, 5, { title: "Terminal" })]
eq(M.search(ranked, "terminal").map(w => w.address), ["r2", "r1"], "a title that starts with the search before one that has it later")

// The layout: in order, one height, inside the area, centred, gaps kept.
function checkLayout(aspects, width, height, gap, header, maxHeight) {
  const out = M.layout(aspects, width, height, gap, header, maxHeight)
  eq(out.rows.flat(), aspects.map((_, i) => i), "every window once, in order")
  const h = out.rects[0].h
  for (const r of out.rects) {
    assert.strictEqual(r.h, h, "one height")
    assert.ok(r.x >= 0 && r.x + r.w <= width, "inside the width: " + JSON.stringify(r))
    assert.ok(r.y - header >= 0 && r.y + r.h <= height, "inside the height: " + JSON.stringify(r))
  }
  for (const row of out.rows) {
    for (let i = 1; i < row.length; i++) {
      const a = out.rects[row[i - 1]], b = out.rects[row[i]]
      assert.ok(b.x - (a.x + a.w) >= gap, "the gap between pictures")
      assert.strictEqual(a.y, b.y, "a row is level")
    }
  }
  if (maxHeight > 0) assert.ok(h <= maxHeight)
  return out
}
let one = checkLayout([16 / 9], 1500, 700, 16, 30, 500)
eq(one.rects[0].h, 500, "a lone window stops at the largest size")
assert.ok(Math.abs(one.rects[0].x - (1500 - one.rects[0].w) / 2) <= 1, "centred")
eq(checkLayout([1.3, 1.3, 1.3], 1500, 700, 16, 30, 500).rows.length, 1, "three fit in one row")
const many = checkLayout(new Array(12).fill(16 / 9), 1500, 700, 16, 30, 500)
assert.ok(many.rows.length >= 3 && many.rows.length <= 4, "twelve: three or four rows")
checkLayout([3, 0.5, 1, 2, 1.5, 1.33, 0.8], 1200, 640, 12, 30, 0)
checkLayout(new Array(30).fill(1.6), 1240, 600, 12, 30, 400)
eq(M.layout([], 100, 100, 4, 10, 0), { rows: [], rects: [] })
eq(M.aspectOf({ size: [5000, 100] }), 3, "a very wide window counts as 3:1")
eq(M.aspectOf({}), 16 / 9)
eq(M.splitRows([1, 1, 1, 1], 2), [[0, 1], [2, 3]])
eq(M.splitRows([1, 1, 1], 3), [[0], [1], [2]])

// Keys: arrows choose, Enter goes, Delete closes, digits go to a workspace
// until a search is typed, Escape clears the search, then closes.
eq(M.keyAction("escape", "log"), { type: "clear" })
eq(M.keyAction("escape", ""), { type: "dismiss" })
eq(M.keyAction("return", ""), { type: "go" })
eq(M.keyAction("delete", "x"), { type: "close" })
eq(M.keyAction("digit:3", ""), { type: "workspace", slot: 3 })
eq(M.keyAction("digit:10", ""), { type: "workspace", slot: 10 }, "0 is the tenth, as Super+0")
eq(M.keyAction("digit:3", "w"), { type: "type" }, "a digit in a search is typed")
eq(M.keyAction("shift-digit:4", ""), { type: "move-window", slot: 4 }, "Shift and a digit move the chosen window, as Super+Shift")
eq(M.keyAction("shift-digit:3", "c"), { type: "type" }, "in a search Shift and a digit type their symbol, as c#")
eq(M.keyAction("pageup", ""), { type: "browse", delta: -1 })
eq(M.keyAction("pagedown", "w"), { type: "browse", delta: 1 })
eq([M.slotOfKeycode(10), M.slotOfKeycode(18), M.slotOfKeycode(19), M.slotOfKeycode(20), M.slotOfKeycode(0)], [1, 9, 10, 0, 0],
  "the number row by keycode, as Hyprland's code:10..19")

// Page Up, Page Down and the wheel step through the strip and stop at its ends.
const ids = [11, 12, 13, 14, 15, 16, 17, 18, 19, 20, 3]
eq(M.browse(ids, 11, 1), 12)
eq(M.browse(ids, 11, -1), 11, "no wrap before the first")
eq(M.browse(ids, 3, 1), 3, "nor after the last")
eq(M.browse(ids, 20, 1), 3, "a visiting workspace is in the steps")
eq(M.browse(ids, 99, 1), 11, "a workspace no longer in the strip: the first")
eq(M.browse([], 5, 1), 5)
eq(M.keyAction("a", ""), { type: "type" })
eq(M.keyAction("tab", ""), { type: "move", key: "tab" })

// Arrows over two rows (0 1 2 / 3 4) and a strip of ten, the current workspace third.
const grid = M.layout([1.6, 1.6, 1.6, 1.6, 1.6], 1000, 600, 10, 20, 0)
eq(grid.rows, [[0, 1, 2], [3, 4]])
const at = (zone, index) => ({ zone, index })
eq(M.step(at("windows", 0), "right", grid.rows, grid.rects, 10, 2), at("windows", 1))
eq(M.step(at("windows", 4), "right", grid.rows, grid.rects, 10, 2), at("windows", 4), "no wrap at the end")
eq(M.step(at("windows", 2), "down", grid.rows, grid.rects, 10, 2), at("windows", 4), "the nearest below")
eq(M.step(at("windows", 3), "up", grid.rows, grid.rects, 10, 2), at("windows", 0))
eq(M.step(at("windows", 1), "up", grid.rows, grid.rects, 10, 2), at("windows", 1), "top row stays")
eq(M.step(at("windows", 3), "down", grid.rows, grid.rects, 10, 2), at("strip", 2), "down from the last row: the current workspace")
eq(M.step(at("strip", 2), "right", grid.rows, grid.rects, 10, 2), at("strip", 3))
eq(M.step(at("strip", 0), "left", grid.rows, grid.rects, 10, 2), at("strip", 0))
eq(M.step(at("strip", 9), "right", grid.rows, grid.rects, 10, 2), at("strip", 9))
eq(M.step(at("strip", 5), "up", grid.rows, grid.rects, 10, 2).zone, "windows")
eq(M.step(at("windows", 4), "tab", grid.rows, grid.rects, 10, 2), at("strip", 0), "Tab goes on into the strip")
eq(M.step(at("strip", 9), "tab", grid.rows, grid.rects, 10, 2), at("windows", 0), "and round")
eq(M.step(at("windows", 0), "backtab", grid.rows, grid.rects, 10, 2), at("strip", 9))
eq(M.step(at("windows", 0), "down", [], [], 10, 4), at("strip", 4), "no windows: the strip")
eq(M.step(at("strip", 4), "up", [], [], 10, 4), at("strip", 4))

// A drop moves the window and stays; on its own workspace it does nothing; a
// minimized window is brought back there.
eq(M.dropAction(win("a", 1, 0), 3), { move: 3, address: "a", restore: false })
eq(M.dropAction(win("a", 1, 0), 1), null)
eq(M.dropAction(minimized("m", 1, 0), 1), { move: 1, address: "m", restore: true }, "a minimized window dropped on its own workspace comes back")
eq(M.dropAction(win("a", 1, 0), 0), null)

// Choosing a window: focus it, or bring a minimized one back where it was.
eq(M.goAction(win("a", 4, 0), 1), { focus: "a", workspace: 4 })
eq(M.goAction(minimized("m", 3, 0), 1), { restore: "m", workspace: 3 })
eq(M.goAction(minimized("m", 0, 0), 7), { restore: "m", workspace: 7 }, "minimized from nowhere known: the workspace in front")

// A miniature: the window's place on its monitor, scaled, kept inside.
eq(M.miniRect({ at: [1700, 50], size: [800, 400] }, { x: 1600, y: 0 }, 0.1, 160, 90), { x: 10, y: 5, w: 80, h: 40 })
eq(M.miniRect({ at: [3000, 50], size: [800, 400] }, { x: 1600, y: 0 }, 0.1, 160, 90), { x: 140, y: 5, w: 20, h: 40 }, "cut at the edge")
eq(M.stackOrder([win("a", 1, 2), win("b", 1, 0), win("c", 1, 1)]).map(w => w.address), ["a", "c", "b"], "last used on top")

// Alt+Tab's walk shown while the overview is open closes it, as Task View
// gives way to the switcher; the walk's end and other events don't.
eq(M.isWindowSwitch("karchy-window-switch show 1 abc def"), true)
eq(M.isWindowSwitch("karchy-window-switch hide"), false)
eq(M.isWindowSwitch("something-else show"), false)
eq(M.isWindowSwitch(undefined), false)
const read = name => fs.readFileSync(root + "/shell/plugins/overview/" + name, "utf8")
const overview = read("Overview.qml")
assert.ok(/name === "custom" && Model\.isWindowSwitch\(String\(event\.data\)\)\)\s*\{\s*root\.close\(\)/.test(overview), "the overview closes for Alt+Tab")
// The keyboard always has a monitor: the focused one, else the active
// window's, else the first.
assert.ok(/root\.keyboardMonitor = root\.keyboardMonitorName\(\)/.test(overview) &&
  /Hyprland\.activeToplevel[\s\S]*?Hyprland\.monitors\.values/.test(overview), "a monitor takes the keyboard without a focused one")
// A drag the pointer is taken from mid-way drops nothing and leaves no
// workspace marked.
assert.ok(/onCanceled:\s*\{\s*tile\.dragCanceled\(\)/.test(read("WindowTile.qml")), "a cancelled drag is told")
assert.ok(/onDragCanceled:\s*\{\s*panel\.dragged = null/.test(read("OverviewScreen.qml")), "and its mark is cleared")

console.log("overview-model: ok")
