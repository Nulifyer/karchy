// How far a touchpad swipe and a wheel notch move the shell's lists and pages
// (D-215): shell/Ui/ScrollModel.js, and that every view that scrolls takes its
// events through Ui/WheelScroll. Who takes the wheel over a control inside a
// page that scrolls (D-322): the controls ask Ui/WheelGate, which WheelScroll
// tells of every movement.
//
//   bun tests/scroll-model.js "$PWD"      (or node)
const assert = require("assert")
const fs = require("fs")
const path = require("path")
const root = process.argv[2] || "."
const src = fs.readFileSync(root + "/shell/Ui/ScrollModel.js", "utf8").replace(/^\.(pragma|import).*$/gm, "")
const M = new Function(src + "\nreturn { notches, touchpad, wheel, clamp, flingVelocity, flingDuration, flingDistance, controlTakesWheel, NOTCH, MAX_FLING, MIN_FLING, REST_MS, DRAG, CONTROL_PAUSE_MS }")()
const near = (got, want, by, what) => assert.ok(Math.abs(got - want) <= by, `${what}: ${got}, wanted ${want} ± ${by}`)

// A touchpad: Qt's angleDelta is 12 times the compositor's value, and so are
// Chromium's pixels. The 20 mm swipe measured in a VM at scroll_factor 0.4 sent
// 78 px of pixelDelta and 930 of angleDelta; Brave moved 928 px.
assert.strictEqual(M.touchpad(930), 930)
assert.strictEqual(M.touchpad(-21), -21)

// A wheel: three lines a notch, 120 px for a page's 40 px line as in Brave,
// and a part of a notch (a free-spinning wheel) its share.
assert.strictEqual(M.wheel(120, 40), 120)
assert.strictEqual(M.wheel(-240, 26), -156)
assert.strictEqual(M.wheel(30, 40), 30)

// Never past either end, and a view that fits stays where it is.
assert.strictEqual(M.clamp(-5, 0, 300), 0)
assert.strictEqual(M.clamp(420, 0, 300), 300)
assert.strictEqual(M.clamp(120, 0, 300), 120)
assert.strictEqual(M.clamp(50, 0, -80), 0)

// The speed at lift-off: the last events' movement over their time.
const swipe = (step, every, count, start = 1000) => Array.from({ length: count }, (_, i) => ({ t: start + i * every, d: step }))
let events = swipe(16, 8, 6)
near(M.flingVelocity(events, events[5].t + 8), 2000, 1, "16 px every 8 ms")
near(M.flingVelocity(swipe(-16, 8, 6), 1048), -2000, 1, "the other way")
// Faster than Brave's flicks ever went counts as the fastest.
assert.strictEqual(M.flingVelocity(swipe(90, 8, 6), 1048), M.MAX_FLING)
// Fingers that stopped before lifting, a crawl, and a single event are no flick.
assert.strictEqual(M.flingVelocity(events, events[5].t + M.REST_MS + 1), 0)
assert.strictEqual(M.flingVelocity(swipe(1, 8, 6), 1048), 0)
assert.strictEqual(M.flingVelocity([{ t: 1000, d: 40 }], 1004), 0)
assert.strictEqual(M.flingVelocity([], 1000), 0)
// Only the end of the swipe counts: a fast start that slowed to a crawl.
assert.strictEqual(M.flingVelocity(swipe(90, 8, 6).concat(swipe(1, 8, 6, 1300)), 1345), 0)

// The glide: it starts at that speed, slows all the way, and stops.
const v = 2000, T = M.flingDuration(v)
assert.ok(T > 1 && T < 2.5, "a flick glides between one and two and a half seconds: " + T)
near(M.flingDistance(v, 0.001) / 0.001, v, 10, "the first millisecond moves at the lift-off speed")
let last = 0, lastStep = Infinity
for (let t = 0.05; t <= T; t += 0.05) {
  const d = M.flingDistance(v, t)
  assert.ok(d > last && d - last < lastStep, "always forward, always slower, at " + t)
  lastStep = d - last
  last = d
}
assert.strictEqual(M.flingDistance(v, T + 5), M.flingDistance(v, T))
assert.strictEqual(M.flingDistance(-v, 0.5), -M.flingDistance(v, 0.5))
assert.strictEqual(M.flingDuration(0), 0)
assert.strictEqual(M.flingDistance(0, 1), 0)
// The fastest flick goes about as far as Brave's did (1900 px).
near(M.flingDistance(M.MAX_FLING, 10), 1900, 150, "the longest glide")

// A control under the pointer: with the keyboard it takes the wheel at once;
// without, only once the page has rested a while, so a scroll that carries a
// slider under the pointer goes on scrolling the page.
assert.ok(M.CONTROL_PAUSE_MS >= 500 && M.CONTROL_PAUSE_MS <= 1500, "a pause people notice: " + M.CONTROL_PAUSE_MS)
assert.strictEqual(M.controlTakesWheel(true, 0), true, "focused, mid-scroll")
assert.strictEqual(M.controlTakesWheel(false, 0), false, "the notch that scrolled the page")
assert.strictEqual(M.controlTakesWheel(false, 150), false, "the next notch of the same turn")
assert.strictEqual(M.controlTakesWheel(false, M.CONTROL_PAUSE_MS - 1), false, "just before the pause")
assert.strictEqual(M.controlTakesWheel(false, M.CONTROL_PAUSE_MS), true, "after the pause")
assert.strictEqual(M.controlTakesWheel(false, Date.now()), true, "a page never scrolled")
assert.strictEqual(M.controlTakesWheel(undefined, NaN), true, "nothing known: the control's")

// A spin box steps once a notch, a notch sent in pieces (a touchpad, a
// high-resolution wheel) added up; a turn the other way starts again.
assert.deepStrictEqual(M.notches(0, 120), { steps: 1, rest: 0 }, "a notch")
assert.deepStrictEqual(M.notches(0, -240), { steps: -2, rest: 0 }, "two notches down at once")
let rest = 0, steps = 0
for (const piece of [15, 15, 15, 15, 15, 15, 15, 15, 15]) { const t = M.notches(rest, piece); rest = t.rest; steps += t.steps }
assert.strictEqual(steps, 1, "nine pieces of 15: one step, not nine")
assert.strictEqual(rest, 15, "and the piece over is kept")
assert.deepStrictEqual(M.notches(100, -30), { steps: 0, rest: -30 }, "a turn the other way drops what was left")
const numberField = fs.readFileSync(path.join(root, "shell/Ui/NumberField.qml"), "utf8")
assert.ok(/ScrollModel\.notches\(turned, wheel\.angleDelta\.y\)/.test(numberField), "a spin box adds a turn up before it steps")
// Any Flickable around a control that scrolls counts, not only the nearest.
const gate = fs.readFileSync(path.join(root, "shell/Ui/WheelGate.qml"), "utf8")
assert.ok(/if \(p instanceof Flickable && p\.contentHeight > p\.height \+ 1\) return p/.test(gate), "the gate looks past a list that fits to a page that scrolls")

// The controls ask the gate, and the page tells it of every movement.
const read = name => fs.readFileSync(path.join(root, name), "utf8")
const scroll = read("shell/Ui/WheelScroll.qml")
assert.ok(/view\.contentY = to\s*\n\s*WheelGate\.scrolled\(\)/.test(scroll), "WheelScroll marks a touchpad's and a glide's movement")
assert.ok(/onWheel: function\(event\) \{\s*if \(!view \|\| !view\.visible\) \{[^}]*\}[^{}]*?WheelGate\.scrolled\(\)\s*\n\s*const now/.test(scroll),
  "WheelScroll marks every wheel event before it looks for the end of the view, so a scroll past the end leaves a slider alone")
assert.ok(/singleton WheelGate 1\.0 WheelGate\.qml/.test(read("shell/Ui/qmldir")), "WheelGate is the module's singleton")
const slider = read("shell/Ui/PanelSlider.qml")
assert.ok(/onWheel:[\s\S]*?WheelGate\.controlTakesIn\(root, [^)]*focusItem\.activeFocus\)/.test(slider), "a slider asks the gate with its focus")
assert.ok(/focusItem: root/.test(read("shell/Ui/PageSlider.qml")), "a Settings slider's focus is its own")
const number = read("shell/Ui/NumberField.qml")
assert.ok(/MouseArea \{[\s\S]*?acceptedButtons: Qt\.NoButton[\s\S]*?WheelGate\.controlTakesIn\(spin, spin\.activeFocus\)[\s\S]*?wheel\.accepted = false/.test(number), "a spin box asks the gate and leaves the wheel to the page")
assert.ok(!/wheelEnabled:\s*true/.test(number), "a spin box's own wheel stays off")

// Every view that scrolls up and down has a WheelScroll, and nothing reads a
// scroll distance from a wheel event on its own.
const files = []
const walk = dir => fs.readdirSync(dir, { withFileTypes: true }).forEach(e => {
  const p = path.join(dir, e.name)
  if (e.isDirectory()) walk(p)
  else if (e.name.endsWith(".qml")) files.push(p)
})
walk(root + "/shell")
// Views that never scroll by hand: the address bar keeps its end in view.
const fixed = { "shell/plugins/files/AddressBar.qml": 1 }
// The file list's two views share the one in FolderView itself.
const shared = { "shell/plugins/files/FolderView.qml": 1 }
let views = 0
for (const file of files) {
  const name = path.relative(root, file)
  if (name === "shell/Ui/WheelScroll.qml") continue
  const text = fs.readFileSync(file, "utf8")
  assert.ok(!/pixelDelta\.[xy]\s*(\|\||!==|\?)/.test(text) || name.includes("screensaver"), name + " turns a wheel event into a distance itself: use WheelScroll")
  // No control takes the wheel past the gate: Qt's own wheel stays off, and
  // a dropdown, closed, never takes it (Windows' and GNOME's don't).
  assert.ok(!/wheelEnabled:\s*true/.test(text), name + " turns a control's own wheel on: ask WheelGate")
  const own = new Set((text.match(/component\s+(\w+)\s*:/g) || []).map(c => c.replace(/component\s+|\s*:/g, "")))
  const qtControls = (text.match(/^\s*(?:\w+\.)?(Slider|RangeSlider|Dial|Tumbler|ComboBox)\s*\{/gm) || [])
    .map(c => c.trim().replace(/\s*\{$/, "")).filter(c => c.includes(".") || (!own.has(c) && /import QtQuick\.Controls\s*$/m.test(text)))
  assert.deepStrictEqual(qtControls, [], name + " uses a Qt control that takes the wheel: use PageSlider, NumberField or Dropdown")
  if (/(Searchable)?Dropdown\.qml$/.test(name)) assert.ok(!/onWheel|WheelHandler/.test(text.replace(/WheelScroll\s*\{[^}]*\}/g, "")), name + " takes the wheel while closed")
  // Also a view that is a property's value (`contentItem: ListView {`): a
  // dropdown's list, a context menu's.
  const opened = (text.match(/^\s*(?:\w+:\s*)?(Flickable|ListView|GridView|ScrollView)\s*\{/gm) || []).length
  if (!opened) continue
  const want = fixed[name] ? 0 : shared[name] ? 1 : opened
  const have = (text.match(/^\s*WheelScroll\s*\{/gm) || []).length
  assert.strictEqual(have, want, `${name}: ${opened} scroll views, ${have} WheelScroll`)
  views += opened
}
assert.ok(views >= 25, "the scroll views were found: " + views)
console.log("scroll-model: ok")
