// The bar's autohide (D-298), as Windows' "Automatically hide the taskbar":
// when it shows, and the space it keeps. Run: bun tests/bar-autohide.js "$PWD"
const assert = require("assert")
const fs = require("fs")
const root = process.argv[2] || "."
const B = require(root + "/shell/plugins/bar/BarModel.js")
const src = fs.readFileSync(root + "/shell/plugins/notifications/Delivery.js", "utf8").replace(/^\.(pragma|import).*$/gm, "")
const D = new Function("Security", src + "\nreturn { barThickness: barThickness }")({})

const shown = (state) => B.autohideShown(Object.assign({ autohide: true }, state))

// Without autohide the bar always shows, whatever else is true.
assert.strictEqual(B.autohideShown({}), true)
assert.strictEqual(B.autohideShown({ autohide: false, fullscreen: true }), true)
assert.strictEqual(B.autohideShown(undefined), true)

// With it: hidden until the pointer reaches the edge or is on the bar.
assert.strictEqual(shown({}), false)
assert.strictEqual(shown({ pointer: true }), true)
// Held while its panel, a card opened from it, the menu on its display, or a drag is open.
for (const held of ["panelOpen", "cardOpen", "menuOpen", "dragging"]) {
  assert.strictEqual(shown({ [held]: true }), true, held)
  assert.strictEqual(shown({ [held]: true, fullscreen: true }), true, held + " under full screen")
}
// Under a fullscreen window the pointer doesn't bring it.
assert.strictEqual(shown({ pointer: true, fullscreen: true }), false)

// Autohide keeps no space from windows; nor does the hidden bar (bar-off).
assert.strictEqual(B.reservesSpace(false, false), true)
assert.strictEqual(B.reservesSpace(true, false), false)
assert.strictEqual(B.reservesSpace(false, true), false)

// Notifications don't clear an autohiding bar: they sit at the edge and don't
// move each time the pointer brings the bar.
const bar = { barSizeFor: () => 26, barHidden: false }
assert.strictEqual(D.barThickness(bar, "DP-1", 26), 26)
assert.strictEqual(D.barThickness(Object.assign({}, bar, { autohide: true }), "DP-1", 26), 0)

// The setting: karchy's default keeps the bar shown.
const defaults = JSON.parse(fs.readFileSync(root + "/karchy/shell.json", "utf8"))
assert.strictEqual(defaults.bar.autohide, false)

console.log("bar-autohide: ok")
