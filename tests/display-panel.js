// The bar's display panel (shell/plugins/panels/monitor): text sizes chosen
// faster than the command applies them.
// Usage: node tests/display-panel.js "$PWD"
const assert = require("assert")
const root = process.argv[2]
const M = require("./lib/qml-js.js").load(root + "/shell/plugins/panels/monitor/Model.js")
const eq = (a, b, what) => assert.deepStrictEqual(a, b, what)

// The panel as Panel.qml drives the model: one command at a time, a size
// chosen meanwhile waiting, the slider showing the chosen stop.
const stops = [9, 10, 11, 12, 14, 16, 20]
const panel = { running: false, pending: -1, preview: -1, live: 3, ran: [] }
function choose(index) {
  panel.preview = index
  if (panel.running) { panel.pending = stops[index]; return }
  panel.pending = -1
  panel.running = true
  panel.ran.push(stops[index])
}
function ended(applied) {
  panel.running = false
  if (applied) panel.live = stops.indexOf(panel.ran[panel.ran.length - 1])
  const next = M.textSizeAfterRun(panel.pending, panel.preview, panel.live)
  panel.pending = -1
  panel.preview = next.preview
  if (next.run >= 0) choose(stops.indexOf(next.run))
}

// Three steps while the first is applied: the last one chosen is the one
// that runs next, and the slider stays on it.
choose(4)
choose(5)
choose(6)
eq(panel.ran, [14], "one command at a time")
eq(panel.preview, 6, "the slider shows the last stop chosen")
ended(true)
eq(panel.ran, [14, 20], "the size chosen meanwhile runs next, the newest only")
eq(panel.preview, 6, "and the slider stays on it while it is applied")
ended(true)
eq(panel.ran, [14, 20], "nothing is left to run")
eq(panel.preview, -1, "the slider follows the text's own size again")

// The shell's text hasn't caught up when the command ends: the slider keeps
// the chosen stop until it has.
eq(M.textSizeAfterRun(-1, 5, 4), { run: -1, preview: 5 }, "the chosen stop stays until the text is that size")
eq(M.textSizeAfterRun(-1, -1, 4), { run: -1, preview: -1 }, "nothing chosen, nothing kept")

console.log("display-panel: ok")
