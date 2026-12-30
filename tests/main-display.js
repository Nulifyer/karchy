// Which display is the main one for the shell (D-251): notifications and the
// volume OSD go there, and every "which screen?" asked before Hyprland has
// said which display has focus.
// Usage: node tests/main-display.js "$PWD"
const assert = require("assert")
const root = process.argv[2]
const M = require("./lib/qml-js.js").load(root + "/shell/Commons/MainDisplayModel.js")
const O = require("./lib/qml-js.js").load(root + "/shell/plugins/osd/OsdModel.js")
const eq = (a, b, what) => assert.deepStrictEqual(a, b, what)

// The desk: DP-1 (34") connected first, so Hyprland's id 0; the 38" on DP-3
// chosen as main, so it holds block 0.
const state = "0\tDP-3\tLG Electronics 38GL950G #ASPjok0DoVjd\n1\tDP-1\tLG Electronics LG HDR WQHD 0x000691FD\n"
const rows = M.parseBlocks(state)
eq(rows, [{ block: 0, connector: "DP-3" }, { block: 1, connector: "DP-1" }], "state file rows")
const desk = [{ name: "DP-1", id: 0 }, { name: "DP-3", id: 1 }]
eq(M.mainName(rows, desk), "DP-3", "the chosen display, not Hyprland's first")

// The main display unplugged: its row keeps block 0 with no connector, and
// the monitor Hyprland found first stands in.
const unplugged = M.parseBlocks("0\t\tLG Electronics 38GL950G #A\n1\tDP-1\tLG WQHD\n2\tHDMI-A-1\tDell\n")
eq(M.mainName(unplugged, [{ name: "HDMI-A-1", id: 2 }, { name: "DP-1", id: 0 }]), "DP-1", "lowest id stands in")
// On a laptop its own panel stands in, whatever Hyprland's ids.
eq(M.mainName(unplugged, [{ name: "DP-1", id: 0 }, { name: "eDP-1", id: 1 }]), "eDP-1", "laptop panel stands in")
// Back again: main again.
eq(M.mainName(M.parseBlocks("0\tDP-3\tX\n1\tDP-1\tY\n"), desk), "DP-3", "main again when it returns")
// No state file yet; no displays at all.
eq(M.mainName([], desk), "DP-1", "no state file: Hyprland's first")
eq(M.mainName(rows, []), "", "no display")
eq(M.parseBlocks("garbage\n\n"), [], "unreadable lines are skipped")

// The bar's display panel lists them as Settings numbers them.
const listed = [{ name: "DP-1" }, { name: "HDMI-A-1" }, { name: "DP-3" }]
eq(M.ordered(listed, rows, "DP-3").map(d => d.name), ["DP-3", "DP-1", "HDMI-A-1"], "main first, then blocks, then connector")
eq(listed.map(d => d.name), ["DP-1", "HDMI-A-1", "DP-3"], "ordered leaves its input alone")

// The OSD: on the main display, except a brightness change and an app launching.
for (const key of ["volume-high", "volume-muted", "microphone", "keyboard", "media-play", "net.airplane", ""])
  assert.strictEqual(O.followsFocus(key), false, key + " goes to the main display")
for (const key of ["brightness", "display", "app.launch"])
  assert.strictEqual(O.followsFocus(key), true, key + " follows focus")

// How long it stays: a level 1.2 s, words as long as they take to read.
const shown = (message, value, duration) => O.stateForShow("x", message, value, "100", "", duration).duration
assert.strictEqual(shown("", "40", ""), 1200)
assert.strictEqual(shown("Paused", "", ""), 1200)
assert.ok(shown("Can't disable the only active display", "", "") > 2500)
assert.strictEqual(shown("x".repeat(400), "", ""), 5000)
assert.strictEqual(shown("Launching Steam", "", "0"), 0)

console.log("main-display: ok")
