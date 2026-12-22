// When the Settings window sizes and centers itself again: after a monitor's
// scale, resolution or rotation changed or a monitor left, never because
// Hyprland reloaded its config for something else, which would undo a snap.
// Settings.qml's own functions and handlers run here against stand-ins for
// Hyprland and the timer (tests/lib/qml-handlers.js).
// Usage: bun tests/settings-refit.js "$PWD"
const assert = require("assert")
const root = process.argv[2] || "."
const { read, timer } = require("./lib/qml-handlers.js")
const qml = read(root + "/shell/plugins/settings/Settings.qml")

const monitor = (name, width, height, scale, transform) =>
  ({ name, lastIpcObject: { width, height, scale, transform } })

// The window open on these monitors, its first look at them done.
function opened(...monitors) {
  const state = {
    opened: false, screenSizes: {}, monitorLeft: false, refits: 0,
    refresh() {}, refitTimer: timer(),
    Hyprland: { monitors: { values: monitors }, refreshMonitors() {} },
    ownSize: { refit() { state.refits++ } }
  }
  qml.define(state, ["readScreenSizes", "screensChanged", "onRawEvent"])
  const due = qml.handler(state, "refitTimer", "onTriggered")
  state.settle = () => { if (state.refitTimer.running) { state.refitTimer.running = false; due() } }
  state.open = () => { state.opened = true; openedChanged(); state.settle() }
  const openedChanged = qml.handler(state, "root", "onOpenedChanged")
  state.event = (name, ...now) => {
    if (now.length) state.Hyprland.monitors.values = now
    state.onRawEvent({ name })
    state.settle()
    const refits = state.refits
    state.refits = 0
    return refits
  }
  state.open()
  assert.strictEqual(state.refits, 0, "opening leaves the window as Hyprland placed it")
  return state
}

const laptop = monitor("eDP-1", 2880, 1920, 2, 0)
const desk = monitor("DP-1", 3840, 1600, 1, 0)

let window = opened(laptop)
assert.strictEqual(window.event("configreloaded"), 0, "a reload with the same screen leaves the window")
assert.strictEqual(window.event("configreloaded", monitor("eDP-1", 2880, 1920, 1.5, 0)), 1, "a new scale")
assert.strictEqual(window.event("configreloaded"), 0, "...once")
assert.strictEqual(window.event("configreloaded", monitor("eDP-1", 1920, 1200, 1.5, 0)), 1, "a new resolution")
assert.strictEqual(window.event("configreloaded", monitor("eDP-1", 1920, 1200, 1.5, 1)), 1, "a rotation")

window = opened(laptop)
assert.strictEqual(window.event("monitoradded", laptop, desk), 0, "a monitor plugged in leaves the window")
assert.strictEqual(window.event("configreloaded", laptop, monitor("DP-1", 3840, 1600, 1.25, 0)), 1, "its scale counts from then on")
assert.strictEqual(window.event("monitorremoved", laptop), 1, "a monitor that left may have held the window")
assert.strictEqual(window.event("configreloaded"), 0, "...once")

// Changed while closed: the next open starts from what is there.
window = opened(laptop)
window.opened = false
assert.strictEqual(window.event("configreloaded", monitor("eDP-1", 2880, 1920, 1, 0)), 0, "closed, nothing is sized")
window.open()
assert.strictEqual(window.refits, 0, "opened again, the change is not new")
assert.strictEqual(window.event("configreloaded"), 0, "...nor at the next reload")

console.log("settings-refit: ok")
