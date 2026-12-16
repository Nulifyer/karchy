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
const M = new Function("Words", src + "\nreturn { parseStats: parseStats, statusLine: statusLine, stateText: stateText, statusRole: statusRole, ignoredNames: ignoredNames, diskGb: diskGb, isoGuess: isoGuess, parseImage: parseImage, createErrors: createErrors, copying: copying, snapshotName: snapshotName, newestFirst: newestFirst, cloneName: cloneName, activity: activity, activityText: activityText, clock: clock, switchBusy: switchBusy, quiet: quiet, failure: failure, failureLabel: failureLabel, retryArgs: retryArgs, failedNames: failedNames, attention: attention, settled: settled, problemNames: problemNames, panelRows: panelRows, vmMenu: vmMenu }")(Words)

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
assert.strictEqual(M.statusLine(running, undefined, null), "Running · 1 GB of 4 GB")
assert.strictEqual(M.statusLine(running, { cpu: undefined, memory: 2147483648 }, null), "Running · 2 GB of 4 GB")
assert.strictEqual(M.statusLine(running, { cpu: 7, memory: 2147483648 }, null), "Running · 7% CPU · 2 GB of 4 GB")
assert.strictEqual(M.statusLine(running, { cpu: 7, memory: 0 }, { action: "stop", since: 0 }), "Shutting down…")
assert.strictEqual(M.statusLine(stopped, undefined, null), "Stopped · 4 CPUs · 8 GB")

// A guest that ignored the shutdown: said in the warning colour, in the row,
// the page's header and the window's list, while it runs; the bar's mark.
const ignored = Object.assign({}, running, { shutdown_ignored: true })
assert.strictEqual(M.statusLine(ignored, { cpu: 7, memory: 1 }, null), "Didn't shut down")
assert.strictEqual(M.statusLine(ignored, undefined, { action: "kill", since: 0 }), "Forcing off…")
assert.strictEqual(M.stateText(ignored), "Didn't shut down")
assert.strictEqual(M.statusRole(ignored), "warning")
assert.strictEqual(M.statusRole(running), "success")
assert.strictEqual(M.stateText(Object.assign({}, ignored, { state: "stopped" })), "Stopped")
assert.deepStrictEqual(M.ignoredNames([running, ignored, stopped]), ["arch"])
assert.deepStrictEqual(M.ignoredNames([running, stopped]), [])

// What is under way: the window's or panel's own request from its click,
// else karchy-vm's record (whoever asked), else the unit starting or
// stopping.
const t0 = 1797150000
assert.deepStrictEqual(M.activity(stopped, { action: "start", since: t0 }), { action: "start", since: t0 })
assert.deepStrictEqual(M.activity(Object.assign({}, stopped, { busy: { action: "clone", since: t0 } }), null), { action: "clone", since: t0 })
assert.deepStrictEqual(M.activity(Object.assign({}, running, { state: "stopping" }), null), { action: "stop", since: 0 })
assert.deepStrictEqual(M.activity(Object.assign({}, running, { state: "starting" }), null), { action: "start", since: 0 })
assert.strictEqual(M.activity(running, null), null)
assert.strictEqual(M.activity(null, null), null)
// In words, with how long once it is worth saying; none without a clock.
assert.strictEqual(M.activityText({ action: "stop", since: t0 }, (t0 + 2) * 1000), "Shutting down…")
assert.strictEqual(M.activityText({ action: "stop", since: t0 }, (t0 + 23) * 1000), "Shutting down… 0:23")
assert.strictEqual(M.activityText({ action: "clone", since: t0 }, (t0 + 754) * 1000), "Cloning… 12:34")
assert.strictEqual(M.activityText({ action: "clone", since: t0 }, 0), "Cloning…")
assert.strictEqual(M.activityText({ action: "stop", since: 0 }, (t0 + 23) * 1000), "Shutting down…")
const words = { start: "Starting…", restart: "Restarting…", kill: "Forcing off…", create: "Creating…", delete: "Deleting…",
  "snapshot-create": "Taking snapshot…", "snapshot-restore": "Restoring…", "snapshot-delete": "Deleting snapshot…",
  "set:disk_size": "Growing disk…", "set:ram": "Saving…" }
for (const a in words) assert.strictEqual(M.activityText({ action: a, since: 0 }, 0), words[a], a)
assert.strictEqual(M.clock(65), "1:05")
// The header and row: what runs, in the warning colour; a setting being
// saved is said by its section, so the VM keeps its state there.
const cloning = { action: "clone", since: t0 }
assert.strictEqual(M.stateText(stopped, cloning, (t0 + 5) * 1000), "Cloning… 0:05")
assert.strictEqual(M.statusRole(stopped, cloning), "warning")
assert.strictEqual(M.stateText(stopped, { action: "set:ram", since: t0 }, 0), "Stopped")
assert.strictEqual(M.statusRole(stopped, { action: "set:ram", since: t0 }), "")
assert.strictEqual(M.stateText(stopped, { action: "set:disk_size", since: t0 }, 0), "Growing disk…")
assert.ok(M.quiet({ action: "share" }) && M.quiet({ action: "set:tpm" }) && !M.quiet({ action: "set:disk_size" }) && !M.quiet(null))
// The switch spins for its own changes; anything else spins on the line.
assert.ok(M.switchBusy({ action: "start" }) && M.switchBusy({ action: "stop" }))
assert.ok(!M.switchBusy({ action: "restart" }) && !M.switchBusy({ action: "clone" }) && !M.switchBusy(null))

// A failure, kept by karchy-vm: in the error colour until the next action;
// the bar's dot is the error colour then, the warning colour for a guest
// that didn't shut down.
const failed = Object.assign({}, stopped, { failed: { action: "start", at: t0, message: "'win11' did not start\nQEMU: no" } })
assert.strictEqual(M.stateText(failed, null, 0), "Couldn't start")
assert.strictEqual(M.statusLine(failed, undefined, null, 0), "Couldn't start")
assert.strictEqual(M.statusRole(failed, null), "error")
assert.strictEqual(M.stateText(failed, { action: "start", since: t0 }, 0), "Starting…")
assert.strictEqual(M.failure(failed, { action: "start", since: t0 }), null)
assert.deepStrictEqual(M.retryArgs(failed), ["start", "win11"])
assert.strictEqual(M.retryArgs(Object.assign({}, stopped, { failed: { action: "clone", at: t0, message: "x" } })), null)
assert.strictEqual(M.failureLabel("snapshot-restore"), "Couldn't restore")
assert.strictEqual(M.failureLabel("set:cpus"), "Couldn't save setting")
assert.deepStrictEqual(M.failedNames([running, failed]), ["win11"])
assert.strictEqual(M.attention([running, failed, ignored]), "error")
assert.strictEqual(M.attention([running, ignored]), "warning")
assert.strictEqual(M.attention([running, stopped]), "")

// The panel's header counts each VM with a problem once; its rows list
// them first in their section (running, then stopped).
const alpine = { name: "alpine", state: "stopped", cpus: 1, ram: "1G", mem_used: 0 }
assert.deepStrictEqual(M.problemNames([running, failed, ignored, stopped]), ["win11", "arch"])
assert.deepStrictEqual(M.problemNames([running, stopped]), [])
assert.deepStrictEqual(M.panelRows([alpine, running, failed]).map(function(vm) { return vm.name }), ["arch", "win11", "alpine"])
assert.deepStrictEqual(M.panelRows([alpine, running, stopped]).map(function(vm) { return vm.name }), ["arch", "alpine", "win11"])

// Done means shown: a list read begun after the command ended is in.
assert.strictEqual(M.settled({ ended: false, endGen: 0 }, 5), false)
assert.strictEqual(M.settled({ ended: true, endGen: 4 }, 4), false)
assert.strictEqual(M.settled({ ended: true, endGen: 4 }, 5), true)
assert.strictEqual(M.settled(null, 5), false)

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

// The same from a disk image's name, whatever its format.
const disks = {
  "/d/debian-13-genericcloud-amd64.qcow2": { name: "debian", os: "linux" },
  "/d/Win10-VirtualBox.vmdk": { name: "win10", os: "windows" },
  "/d/Windows 7.vdi": { name: "win7", os: "windows" },
  "/d/server.vhdx": { name: "server", os: "linux" },
  "/d/old.vhd": { name: "old", os: "linux" },
  "/d/disk.raw": { name: "disk", os: "linux" },
  "/d/fedora.qcow": { name: "fedora", os: "linux" }
}
for (const path in disks) assert.deepStrictEqual(M.isoGuess(path, []), disks[path], path)

// What karchy-vm says a disk image holds; anything else is no image.
assert.deepStrictEqual(M.parseImage('{"path":"/d/a.qcow2","format":"qcow2","size":3221225472,"used":420000000,"firmware":"uefi","os":""}\n'),
  { path: "/d/a.qcow2", format: "qcow2", size: 3221225472, used: 420000000, firmware: "uefi", os: "" })
assert.strictEqual(M.parseImage(""), null)
assert.strictEqual(M.parseImage("karchy-vm: no such disk image"), null)
assert.strictEqual(M.parseImage('{"format":"qcow2"}'), null)

// The New VM form's problems. A disk image keeps its size until one is
// typed, which is that or more; its copy needs the room its data takes.
const host = { free: 100 * 1073741824, memory: 16 * 1073741824 }
const image = { path: "/d/a.qcow2", size: 3.5 * 1073741824, used: 1073741824 }
const fine = { name: "", disk: "", ram: "", image: "" }
assert.deepStrictEqual(M.createErrors({ name: "a", diskText: "64", ram: "4G" }, host, [], true), fine)
assert.strictEqual(M.createErrors({ name: "a", diskText: "", ram: "4G" }, host, [], true).disk, "Type a size in GB, such as 64.")
assert.strictEqual(M.createErrors({ name: "a", diskText: "200", ram: "4G" }, host, [], true).disk, "More than the 100 GB free on this computer.")
assert.deepStrictEqual(M.createErrors({ name: "a", diskText: "3.5", diskEdited: false, ram: "4G", image: image }, host, [], true), fine)
assert.strictEqual(M.createErrors({ name: "a", diskText: "3", diskEdited: true, ram: "4G", image: image }, host, [], true).disk, "The image's disk is 3.5 GB; type that or more.")
assert.deepStrictEqual(M.createErrors({ name: "a", diskText: "4", diskEdited: true, ram: "4G", image: image }, host, [], true), fine)
assert.strictEqual(M.createErrors({ name: "a", diskText: "200", diskEdited: true, ram: "4G", image: image }, host, [], true).disk, "More than the 100 GB free on this computer.")
assert.strictEqual(M.createErrors({ name: "a", diskText: "x", diskEdited: true, ram: "4G", image: image }, host, [], true).disk, "Type a size in GB, such as 64.")
assert.strictEqual(M.createErrors({ name: "a", diskText: "3.5", ram: "4G", image: { path: "/d/b.vmdk", size: 500 * 1073741824, used: 120 * 1073741824 } }, host, [], true).image,
  "Its copy takes 120 GB; this computer has 100 GB free.")
assert.strictEqual(M.activityText(M.copying({ action: "create", since: 100 }), 110000), "Copying the disk… 0:10")
assert.strictEqual(M.copying(null), null)

// A snapshot's suggested name, from the local time; newest first.
const at = new Date(2026, 11, 13, 8, 5)
assert.strictEqual(M.snapshotName(at, []), "2026-12-13_08.05")
assert.strictEqual(M.snapshotName(at, [{ name: "2026-12-13_08.05" }, { name: "2026-12-13_08.05-2" }]), "2026-12-13_08.05-3")
assert.ok(/^[A-Za-z0-9][A-Za-z0-9._-]{0,39}$/.test(M.snapshotName(at, [])), "a name karchy-vm takes")
assert.deepStrictEqual(M.newestFirst([{ name: "a", date: 1 }, { name: "c", date: 3 }, { name: "b", date: 2 }]).map(s => s.name), ["c", "b", "a"])
assert.deepStrictEqual(M.newestFirst(undefined), [])

// The Disk size field: the disk in GB, a decimal where it isn't whole.
assert.strictEqual(M.diskGb(68719476736), "64")
assert.strictEqual(M.diskGb(27380416512), "25.5")
assert.strictEqual(M.diskGb(0), "0")

// Clone's name: a free "-copy", short enough for karchy-vm.
assert.strictEqual(M.cloneName("arch", [{ name: "arch" }]), "arch-copy")
assert.strictEqual(M.cloneName("arch", [{ name: "arch" }, { name: "arch-copy" }, { name: "arch-copy-2" }]), "arch-copy-3")
assert.ok(/^[A-Za-z0-9][A-Za-z0-9._-]{0,39}$/.test(M.cloneName("a".repeat(40), [{ name: "a".repeat(40) + "-copy" }])), "a name karchy-vm takes")

// The right-click menu: "name" where it can be chosen, "(name)" where it
// can't, "|" between groups.
const menu = (vm, act) => M.vmMenu(vm, act).map(g => g.map(e => e.enabled ? e.id : "(" + e.id + ")").join(" ")).join(" | ")
assert.strictEqual(menu(running, null), "screen restart stop | taskManager files | forceOff (delete)")
assert.strictEqual(menu(stopped, null), "start | clone snapshot | files | delete")
assert.strictEqual(menu(ignored, null), menu(running, null))
// A shutdown under way can still be forced; any other action holds it all.
assert.strictEqual(menu(running, { action: "stop" }), "screen (restart) (stop) | taskManager files | forceOff (delete)")
assert.strictEqual(menu(running, { action: "set:cpus" }), "screen (restart) (stop) | taskManager files | (forceOff) (delete)")
assert.strictEqual(menu(Object.assign({}, running, { state: "starting" }), { action: "start" }), "(screen) (restart) (stop) | (taskManager) files | (forceOff) (delete)")
// A start or a restart of a VM the list still has as off.
assert.strictEqual(menu(stopped, { action: "start" }), "(screen) (restart) (stop) | (taskManager) files | (forceOff) (delete)")
assert.strictEqual(menu(stopped, { action: "clone" }), "(start) | (clone) (snapshot) | files | (delete)")
assert.deepStrictEqual(M.vmMenu(null, null), [])

console.log("vms-model: ok")
