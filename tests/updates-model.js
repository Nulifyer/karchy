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
// Its words come through Words.js, which answers English here.
const Words = require("./lib/qml-js.js").load(root + "/shell/Commons/Words.js")
const M = new Function("Words", src + "\nreturn { parseRun: parseRun, runMessage: runMessage, parseHistory: parseHistory,"
  + " historyDate: historyDate, historyRelease: historyRelease, historySummary: historySummary,"
  + " historyPackages: historyPackages, goBackState: goBackState, goBackLine: goBackLine, goBackMessage: goBackMessage, menuDate: menuDate, held: held, stepId: stepId, quiet: quiet, count: count, samePlan: samePlan, channelOptions: channelOptions, versionColumns: versionColumns, parse: parse, ofKind: ofKind, secondary: secondary, groupTitle: groupTitle, hasReleaseRow: hasReleaseRow, installLabel: installLabel, repeated: repeated, retiredTitle: retiredTitle, release: release, karchyRows: karchyRows, collapsed: collapsed, packagesText: packagesText }")(Words)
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
assert.strictEqual(M.runMessage({ state: "done", message: "Installed, but 1 migration failed; it runs again at the next update.", finished: ago(1) }, now).kind, "warning")
// The step and the message by their ids, whatever language the run's words
// are in (karchy-update's stepId and messageId); the English words count
// only in a file from before the ids.
note = M.runMessage({ state: "running", step: "System packages", stepId: "packages" }, now)
assert.strictEqual(note.text, "Installing updates: system packages… Keep the computer on.")
assert.match(M.runMessage({ state: "running", step: "Warten", stepId: "password" }, now).text, /password/)
assert.strictEqual(M.stepId({ step: "Checking for updates" }), "check")
assert.strictEqual(M.stepId({ step: "Checking for updates", stepId: "check" }), "check")
assert.strictEqual(M.runMessage({ state: "done", message: "Installiert, aber 1 Migration schlug fehl.", messageId: "migrationsFailed", finished: ago(1) }, now).kind, "warning")
assert.strictEqual(M.runMessage({ state: "done", message: "Installiert, aber nicht jedes AUR-Paket.", messageId: "aurNotUpdated", finished: ago(1) }, now).kind, "warning")
assert.strictEqual(M.runMessage({ state: "done", message: "Installed, but this is a hold's line", messageId: "", finished: ago(1) }, now), null)

// Update history (karchy-update-history, D-199).
assert.deepStrictEqual(M.parseHistory("not json"), [])
assert.deepStrictEqual(M.parseHistory('{"updates":[{"time":"x"},null]}'), [])
const update = {
  time: new Date(2026, 10, 25, 23, 33).getTime() / 1000, karchy: { before: "0.1.0rc18", after: "0.1.0rc19" },
  packages: [{ name: "karchy", action: "upgraded", old: "0.1.0rc18-1", new: "0.1.0rc19-1" },
             { name: "newdep", action: "installed", old: "", new: "1.0-1" },
             { name: "thunar-volman", action: "removed", old: "4.20.0-2", new: "" },
             { name: "mpv", action: "reinstalled", old: "1-1", new: "1-1" }],
  snapshot: { number: 47, kind: "restore point", exists: true, date: Math.floor(new Date(2026, 10, 25, 23, 32, 50).getTime() / 1000),
    description: "Before update: karchy 0.1.0rc19", gone: null }
}
assert.strictEqual(M.parseHistory(JSON.stringify({ updates: [update] })).length, 1)
// When: today and yesterday by name, else the date with its year.
const at = (d, h) => new Date(2026, 10, d, h, 0).getTime()
assert.strictEqual(M.historyDate(update.time, at(25, 23.9)), "Today, 23:33")
assert.strictEqual(M.historyDate(update.time, at(26, 1)), "Yesterday, 23:33")
assert.strictEqual(M.historyDate(update.time, at(29, 12)), "25 Nov 2026, 23:33")
// With the regional format's short date (I18n.shortDate), that date.
assert.strictEqual(M.historyDate(update.time, at(29, 12), d => "Nov " + d.getDate() + ", " + d.getFullYear()), "Nov 25, 2026, 23:33")
// The release only when it changed; two dev builds of one commit didn't.
assert.strictEqual(M.historySummary(update), "karchy\u00a00.1.0rc18\u00a0to\u00a00.1.0rc19\u00a0· 4\u00a0packages")
assert.strictEqual(M.historySummary(update, true), "4\u00a0packages")
assert.strictEqual(M.historyRelease({ karchy: { before: "0.1.0rc19", after: "0.1.0rc19" } }), null)
assert.strictEqual(M.historyRelease({ karchy: { before: "", after: "0.1.0rc19" } }), null)
assert.strictEqual(M.historyRelease({ karchy: { before: "0.1.0rc19.r2.g4.l1795668702", after: "0.1.0rc19.r2.g4.l1795669590" } }), null)
assert.strictEqual(M.historySummary({ karchy: { before: "1", after: "1" }, packages: [{}] }), "1\u00a0package")
// The rows: a pair of versions, "new" for an install (old is empty), and
// words for what has no pair.
assert.deepStrictEqual(M.historyPackages(update).map(r => [r.old, r.next, r.detail]),
  [["0.1.0rc18-1", "0.1.0rc19-1", ""], ["", "1.0-1", ""], ["", "", "Removed"], ["", "", "Reinstalled 1-1"]])
// Go back: offered only while the snapshot is there; unknown says nothing.
assert.strictEqual(M.goBackState(update), "offer")
assert.strictEqual(M.goBackState({ snapshot: { number: 3, exists: false } }), "gone")
assert.strictEqual(M.goBackState({ snapshot: { number: 3, exists: null } }), "")
assert.strictEqual(M.goBackState({ snapshot: null }), "")
// An update the system went back from says so, and offers no way back.
assert.strictEqual(M.goBackState(Object.assign({}, update, { undone: true })), "undone")
assert.strictEqual(M.historySummary(Object.assign({}, update, { undone: true }), true), "Undone\u00a0· 4\u00a0packages")
// The question names the snapshot and the way: the boot menu, then the
// desktop's own "Restore this snapshot".
const question = M.goBackMessage(update, at(29, 12))
assert.match(question, /^Go back to before the update of 25 Nov 2026, 23:33\?/)
// By date and description, as the boot menu lists it (format 8, D-223).
assert.match(question, /open Snapshots and choose "Before update: karchy 0\.1\.0rc19" from 2026-11-25 23:32\./)
assert.match(M.goBackMessage({ time: update.time, snapshot: { number: 3, exists: true, date: update.snapshot.date } }, at(29, 12)),
  /choose the entry from 2026-11-25 23:32\./)
// The line beside it: what holds the system, and why it is gone.
assert.strictEqual(M.goBackLine(update, at(29, 12)), "Restore point from 25 Nov 2026, 23:32")
assert.strictEqual(M.goBackLine({ snapshot: { number: 3, kind: "pre", exists: true } }, at(29, 12)), "Snapshot from before this update")
assert.strictEqual(M.goBackLine(update, at(25, 23.9)), "Restore point from today, 23:32")
const gone = (kind, why) => M.goBackLine({ snapshot: { number: 3, kind: kind, exists: false, gone: why } }, at(29, 12))
assert.strictEqual(gone("restore point", "limit"), "Restore point removed (karchy keeps the 10 newest)")
assert.strictEqual(gone("restore point", "space"), "Restore point removed to free space")
assert.strictEqual(gone("restore point", "deleted"), "Restore point deleted")
assert.strictEqual(gone("pre", "limit"), "Snapshot removed (karchy keeps the 10 newest)")
assert.strictEqual(gone("pre", "space"), "Snapshot removed to free space")
assert.strictEqual(gone("pre", "earlier"), "Snapshot removed")
assert.strictEqual(M.goBackLine(Object.assign({}, update, { undone: true }), at(29, 12)), "Undone. Install updates to get it again.")
// No snapshot, or one this session may not ask about: no line, and no error.
assert.strictEqual(M.goBackLine({ time: update.time }, at(29, 12)), "")
assert.strictEqual(M.goBackLine({ snapshot: null }, at(29, 12)), "")
assert.strictEqual(M.goBackLine({ snapshot: { number: 3, kind: "pre", exists: null } }, at(29, 12)), "")
assert.match(question, /"Restore this snapshot"/)
// Packages held back for the window titlebars (D-227): named, said in one
// line, and not counted as changes; a plan from before D-217 has none.
const heldPlan = { changes: [{ name: "firefox" }], held: { packages: ["hyprland", "hyprpm"],
  message: "Hyprland stays at 0.57.2 until karchy's window titlebars support Hyprland 0.58.0; the rest is updated." } }
assert.deepStrictEqual(M.held(heldPlan).packages, ["hyprland", "hyprpm"])
assert.ok(M.held(heldPlan).message.startsWith("Hyprland stays at 0.57.2"))
assert.strictEqual(M.count(heldPlan), 1)
// Install re-checks a list older than a minute; the same update in another
// order is the same, a new version or another removal is not.
const planOf = (changes, remove) => ({ changes: changes.map(([name, v]) => ({ name: name, new: v })), retired: { remove: remove || [] } })
assert.ok(M.samePlan(planOf([["mesa", "1"], ["curl", "2"]]), planOf([["curl", "2"], ["mesa", "1"]])))
assert.ok(!M.samePlan(planOf([["mesa", "1"]]), planOf([["mesa", "2"]])))
assert.ok(!M.samePlan(planOf([["mesa", "1"]]), planOf([["mesa", "1"], ["curl", "2"]])))
assert.ok(!M.samePlan(planOf([["mesa", "1"]]), planOf([["mesa", "1"]], ["libqmi"])))
assert.deepStrictEqual(M.held({ changes: [] }), { packages: [], message: "", long: false })
assert.deepStrictEqual(M.held(null), { packages: [], message: "", long: false })
assert.strictEqual(M.held(heldPlan).long, false)
// A hold of 3 days or more is a warning, and a quiet channel says so (D-232).
assert.strictEqual(M.held({ changes: [], held: { packages: ["hyprland"], message: "m", long: true } }).long, true)
assert.strictEqual(M.quiet({ changes: [], quiet: { channel: "nightly", days: 15, message: "karchy's nightly channel has published nothing" } }),
  "karchy's nightly channel has published nothing")
assert.strictEqual(M.quiet({ changes: [], quiet: null }), "")
assert.strictEqual(M.quiet(null), "")
// The channel choices: a channel in use that isn't among them stays shown.
assert.deepStrictEqual(M.channelOptions(["stable", "nightly"], "rc"), ["stable", "nightly", "rc"])
assert.deepStrictEqual(M.channelOptions(["stable", "nightly"], "nightly"), ["stable", "nightly"])
assert.deepStrictEqual(M.channelOptions([], "rc"), ["stable", "nightly", "rc"])
// Offline, both of karchy's channels, not only the current one.
assert.deepStrictEqual(M.channelOptions([], "nightly"), ["stable", "nightly"])
assert.deepStrictEqual(M.channelOptions([], ""), [])
// A list's version columns: its widest old and new version as shown (one
// character a unit here), "new" for a new package, a dev build's stamp left
// out, rows with a detail skipped; a restart anywhere gives the list its
// Restart column.
const measure = text => text.length
assert.deepStrictEqual(M.versionColumns([
  { old: "0.1.0rc13.r12.g29ad7a5-1", new: "0.1.0rc14-1", restart: false },
  { old: "7.3.4-1", new: "7.3.5-1", restart: true },
  { old: "", new: "1.0.0.l1795668702-1" }], measure), { old: 24, next: 11, restart: true })
assert.deepStrictEqual(M.versionColumns([{ name: "a", old: "", next: "", detail: "Removed" },
  { old: "1-1", next: "2-1", detail: "" }], measure), { old: 3, next: 3, restart: false })
assert.deepStrictEqual(M.versionColumns([], measure), { old: 0, next: 0, restart: false })
console.log("updates model ok")

// The update's groups (D-81): karchy-update decides them and their order
// (classify_changes), and the window keeps both. Every change is in one of
// karchy, app and system; AUR is where a package comes from, not a group.
const grouped = M.parse(JSON.stringify({ changes: [
  { name: "karchy", kind: "karchy", label: "karchy", source: "", old: "0.2.0-1", new: "0.3.0-1" },
  { name: "karchy-settings", kind: "karchy", label: "karchy-settings", source: "" },
  { name: "claude-code", kind: "app", app: "Claude Code", label: "Claude Code", source: "" },
  { name: "firefox", kind: "app", app: "Firefox", label: "Firefox", source: "" },
  { name: "t3code-bin", kind: "app", app: "T3 Code", label: "T3 Code", source: "aur" },
  { name: "linux-cachyos", kind: "system", label: "Linux kernel", restart: true, source: "" },
  { name: "zsh", kind: "system", label: "zsh", source: "" }
], retired: { remove: ["wofi"], keep: ["alacritty"] } }))
const names = kind => M.ofKind(grouped, kind).map(c => c.label)
assert.deepStrictEqual(names("karchy"), ["karchy", "karchy-settings"])
assert.deepStrictEqual(names("app"), ["Claude Code", "Firefox", "T3 Code"])
assert.deepStrictEqual(names("system"), ["Linux kernel", "zsh"])
// The groups' counts and the removal add up to the button's.
assert.strictEqual(M.ofKind(grouped, "karchy").length + M.ofKind(grouped, "app").length + M.ofKind(grouped, "system").length + 1, M.count(grouped))
assert.strictEqual(M.installLabel(grouped), "Install 8 updates")
assert.strictEqual(M.groupTitle("Apps", 3), "Apps (3)")
// The package behind a name that isn't its own.
assert.deepStrictEqual(grouped.changes.map(M.secondary), ["", "", "claude-code", "", "t3code-bin", "linux-cachyos", ""])
assert.strictEqual(grouped.changes[4].source, "aur")
// karchy's own row says the release, so the heading doesn't.
assert.strictEqual(M.hasReleaseRow(M.ofKind(grouped, "karchy")), true)
assert.strictEqual(M.hasReleaseRow(M.ofKind(grouped, "app")), false)
// A list kept from before AUR was a row's source.
const before = M.parse(JSON.stringify({ changes: [
  { name: "localsend-bin", kind: "aur", app: "", label: "localsend-bin" },
  { name: "firefox", kind: "app", app: "Firefox", label: "firefox" }] }))
assert.deepStrictEqual(before.changes.map(c => [c.kind, c.label, c.source]), [["system", "localsend-bin", "aur"], ["app", "Firefox", ""]])
// Rows of one group with one name keep their package's name in a narrow row.
assert.deepStrictEqual(M.repeated([{ label: "NVIDIA driver" }, { label: "Linux kernel" }, { label: "NVIDIA driver" }]), { "NVIDIA driver": true })
assert.deepStrictEqual(M.repeated(M.ofKind(grouped, "app")), {})
// What the update removes is counted, as the Install button counts it.
assert.strictEqual(M.retiredTitle("No longer part of karchy", grouped), "No longer part of karchy (1)")
assert.strictEqual(M.retiredTitle("No longer part of karchy", { retired: { remove: [], keep: ["alacritty"] } }), "No longer part of karchy")
// karchy's rows show the release's version, as the header and the
// notification write it; the plan keeps the package's, which Install compares.
assert.deepStrictEqual(["0.3.0.r3.gc2ab4027-1", "20261203.223152-1", "0.1.1-1.1", "0.1.1", ""].map(M.release), ["0.3.0.r3.gc2ab4027", "20261203.223152", "0.1.1", "0.1.1", ""])
assert.deepStrictEqual(M.karchyRows(grouped).map(c => [c.name, c.old, c.new]), [["karchy", "0.2.0", "0.3.0"], ["karchy-settings", "", ""]])
assert.strictEqual(grouped.changes[0].new, "0.3.0-1")
// System before "Show all": karchy-update's short list, a row of several
// packages with its count. A plan without one shows the restart rows.
const short = M.parse(JSON.stringify({ changes: grouped.changes, collapsed: [
  { label: "Linux kernel", name: "linux-cachyos", old: "7.3.8-1", new: "7.3.9-1", count: 1, source: "" },
  { label: "Device firmware", name: "", old: "1-1", new: "2-1", count: 15, source: "" }] }))
assert.deepStrictEqual(M.collapsed(short).map(c => [c.label, c.count, c.restart]), [["Linux kernel", 1, true], ["Device firmware", 15, true]])
assert.strictEqual(M.packagesText(15), "15 packages")
assert.deepStrictEqual(M.collapsed(grouped).map(c => c.name), ["linux-cachyos"])
assert.deepStrictEqual(M.collapsed({ changes: [{ kind: "system", label: "zsh" }] }), [])
