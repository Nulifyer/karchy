// The Updates window's reading of a run of karchy-update (D-194):
// shell/plugins/updates/Model.js against what bin/karchy-update writes to
// $XDG_RUNTIME_DIR/karchy/update.json.
//
//   bun tests/updates-model.js "$PWD"      (or node)
const assert = require("assert")
const fs = require("fs")
const root = process.argv[2] || "."
// A QML library (.pragma): load its functions without that line.
const src = fs.readFileSync(root + "/shell/plugins/updates/Model.js", "utf8").replace(/^\.(pragma|import).*$/gm, "")
const M = new Function(src + "\nreturn { parseRun: parseRun, runMessage: runMessage }")()
// The Updates window's reading of a run (karchy-update's update.json, D-194).
const now = Date.parse("2026-11-25T12:00:00Z")
const ago = minutes => new Date(now - minutes * 60000).toISOString()
assert.deepStrictEqual(M.parseRun(""), { state: "none" })
assert.deepStrictEqual(M.parseRun("not json"), { state: "none" })
assert.strictEqual(M.parseRun('{"state":"running","step":"Desktop"}').step, "Desktop")
// Running: what it does, in words, and the way to its terminal.
let note = M.runMessage({ state: "running", step: "System packages" }, now)
assert.deepStrictEqual([note.kind, note.action], ["info", "show"])
assert.match(note.text, /system packages/)
assert.match(M.runMessage({ state: "running", step: "Waiting for your password" }, now).text, /password/)
assert.match(M.runMessage({ state: "running", step: "Waiting for another install to finish" }, now).text, /another install/)
// Done: a restart to finish is said until the restart, however long ago.
note = M.runMessage({ state: "done", restart: true, finished: ago(600) }, now)
assert.deepStrictEqual([note.kind, note.action], ["warning", "restart"])
// Done without a restart: for half an hour, with the release when it changed.
note = M.runMessage({ state: "done", message: "", before: "0.1.0rc19", after: "0.1.0rc20", finished: ago(2) }, now)
assert.strictEqual(note.text, "Updates installed 2 min ago: karchy 0.1.0rc20 (was 0.1.0rc19).")
assert.strictEqual(M.runMessage({ state: "done", message: "", finished: ago(45) }, now), null)
// Two dev builds of one commit differ only in their stamp, which then stays.
note = M.runMessage({ state: "done", message: "", before: "0.1.0rc19.r2.g4.l1795668702", after: "0.1.0rc19.r2.g4.l1795669590", finished: ago(1) }, now)
assert.match(note.text, /l1795669590 \(was .*l1795668702\)/)
// Nothing installed (already up to date) and a cancel say nothing.
assert.strictEqual(M.runMessage({ state: "done", message: "Everything was already up to date.", finished: ago(1) }, now), null)
assert.strictEqual(M.runMessage({ state: "cancelled", finished: ago(1) }, now), null)
// Failed and stopped say why; failed migrations are a warning, not a success.
assert.strictEqual(M.runMessage({ state: "failed", message: "The network went away. Nothing was changed.", finished: ago(1) }, now).kind, "error")
assert.match(M.runMessage({ state: "failed", message: "", finished: ago(1) }, now).text, /terminal says why/)
assert.strictEqual(M.runMessage({ state: "stopped", message: "", finished: ago(1) }, now).kind, "warning")
assert.strictEqual(M.runMessage({ state: "done", message: "Installed, but 1 migration(s) failed; they run again at the next update.", finished: ago(1) }, now).kind, "warning")
console.log("updates model ok")
