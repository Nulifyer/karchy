// The Virtual machines panel and window's words and choices:
// shell/plugins/vms/Model.js against what `karchy-vm list --json` and
// `karchy-vm stats` print.
//
//   bun tests/vms-model.js "$PWD"      (or node)
const assert = require("assert")
const fs = require("fs")
const root = process.argv[2] || "."
// A QML library (.pragma): load its functions without that line.
const src = fs.readFileSync(root + "/shell/plugins/vms/Model.js", "utf8").replace(/^\.(pragma|import).*$/gm, "")
// Its words come through Words.js, which answers English here.
const Words = require("./lib/qml-js.js").load(root + "/shell/Commons/Words.js")
const M = new Function("Words", src + "\nreturn { parseStats: parseStats, statusLine: statusLine, stateText: stateText, statusRole: statusRole, ignoredNames: ignoredNames, growSuggestion: growSuggestion, isoGuess: isoGuess, snapshotName: snapshotName, newestFirst: newestFirst, cloneName: cloneName }")(Words)

const running = { name: "arch", state: "running", cpus: 2, ram: "4G", mem_used: 1073741824 }
const stopped = { name: "win11", state: "stopped", cpus: 4, ram: "8G", mem_used: 0 }

// A line of stats: each running VM's figures; the first has no CPU yet.
assert.deepStrictEqual(M.parseStats('{"arch":{"cpu":null,"memory":2147483648,"disk":9800000000}}'),
  { arch: { cpu: undefined, memory: 2147483648, disk: 9800000000 } })
assert.deepStrictEqual(M.parseStats('{"arch":{"cpu":12,"memory":1,"disk":2}}').arch.cpu, 12)
assert.deepStrictEqual(M.parseStats("{}"), {})
assert.strictEqual(M.parseStats("not json"), null)
assert.strictEqual(M.parseStats("[1]"), null)
assert.strictEqual(M.parseStats(""), null)

// The row's line: the stream's figures when it has them, the list's memory
// until then; a stopped VM's size.
assert.strictEqual(M.statusLine(running, undefined, ""), "Running · 1 GB of 4 GB")
assert.strictEqual(M.statusLine(running, { cpu: undefined, memory: 2147483648 }, ""), "Running · 2 GB of 4 GB")
assert.strictEqual(M.statusLine(running, { cpu: 7, memory: 2147483648 }, ""), "Running · 7% CPU · 2 GB of 4 GB")
assert.strictEqual(M.statusLine(running, { cpu: 7, memory: 0 }, "Shutting down…"), "Shutting down…")
assert.strictEqual(M.statusLine(stopped, undefined, ""), "Stopped · 4 CPUs · 8 GB")

// A guest that ignored the shutdown: said in the warning colour, in the row,
// the page's header and the window's list, while it runs; the bar's mark.
const ignored = Object.assign({}, running, { shutdown_ignored: true })
assert.strictEqual(M.statusLine(ignored, { cpu: 7, memory: 1 }, ""), "Didn't shut down")
assert.strictEqual(M.statusLine(ignored, undefined, "Forcing off…"), "Forcing off…")
assert.strictEqual(M.stateText(ignored), "Didn't shut down")
assert.strictEqual(M.statusRole(ignored), "warning")
assert.strictEqual(M.statusRole(running), "success")
assert.strictEqual(M.stateText(Object.assign({}, ignored, { state: "stopped" })), "Stopped")
assert.deepStrictEqual(M.ignoredNames([running, ignored, stopped]), ["arch"])
assert.deepStrictEqual(M.ignoredNames([running, stopped]), [])

// A new VM's name and system from its ISO, a number added where taken.
const isos = {
  "/home/u/Downloads/Win11_24H2_EnglishInternational_x64.iso": { name: "win11", os: "windows" },
  "/d/Win10_22H2_English_x64v1.iso": { name: "win10", os: "windows" },
  "/d/windows_server_2022.iso": { name: "windows", os: "windows" },
  "/d/archlinux-2026.11.01-x86_64.iso": { name: "archlinux", os: "linux" },
  "/d/ubuntu-24.04.1-desktop-amd64.iso": { name: "ubuntu", os: "linux" },
  "/d/Fedora-Workstation-Live-x86_64-41-1.4.iso": { name: "fedora", os: "linux" },
  "/d/EndeavourOS_Mercury-2025.02.08.iso": { name: "endeavouros", os: "linux" },
  "/d/karchy-0.1.0-x86_64.ISO": { name: "karchy", os: "linux" },
  "/d/(1).img": { name: "1", os: "linux" },
  "": { name: "", os: "" }
}
for (const path in isos) assert.deepStrictEqual(M.isoGuess(path, []), isos[path], path)
assert.deepStrictEqual(M.isoGuess("/d/Win11_x64.iso", [{ name: "win11" }, { name: "win11-2" }]), { name: "win11-3", os: "windows" })

// A snapshot's suggested name, from the local time; newest first.
const at = new Date(2026, 11, 13, 8, 5)
assert.strictEqual(M.snapshotName(at, []), "2026-12-13_08.05")
assert.strictEqual(M.snapshotName(at, [{ name: "2026-12-13_08.05" }, { name: "2026-12-13_08.05-2" }]), "2026-12-13_08.05-3")
assert.ok(/^[A-Za-z0-9][A-Za-z0-9._-]{0,39}$/.test(M.snapshotName(at, [])), "a name karchy-vm takes")
assert.deepStrictEqual(M.newestFirst([{ name: "a", date: 1 }, { name: "c", date: 3 }, { name: "b", date: 2 }]).map(s => s.name), ["c", "b", "a"])
assert.deepStrictEqual(M.newestFirst(undefined), [])

// Grow's example: twice the disk, in GB.
assert.strictEqual(M.growSuggestion(68719476736), "128")
assert.strictEqual(M.growSuggestion(0), "2")

// Clone's name: a free "-copy", short enough for karchy-vm.
assert.strictEqual(M.cloneName("arch", [{ name: "arch" }]), "arch-copy")
assert.strictEqual(M.cloneName("arch", [{ name: "arch" }, { name: "arch-copy" }, { name: "arch-copy-2" }]), "arch-copy-3")
assert.ok(/^[A-Za-z0-9][A-Za-z0-9._-]{0,39}$/.test(M.cloneName("a".repeat(40), [{ name: "a".repeat(40) + "-copy" }])), "a name karchy-vm takes")

console.log("vms-model: ok")
