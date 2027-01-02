// Task manager's words and rules (D-351): shell/plugins/task-manager/Model.js.
// How a figure is written, how strongly a cell is tinted, when the verdict
// line shows and what it says, and the steps of End task, with a given clock.
//
//   bun tests/task-manager-model.js "$PWD"      (or node)
const assert = require("assert")
const root = process.argv[2] || "."
const M = require("./lib/qml-js.js").load(root + "/shell/plugins/task-manager/Model.js")
const fs = require("fs")
const path = require("path")

// The kept view: defaults for a missing, broken or odd file.
const plain = { tree: true, groupByType: true, containers: true }
for (const text of ["", "{", "[]", "null", "{}", '{"tree": 0}']) assert.deepStrictEqual({ ...M.viewFrom(text) }, plain, text)
assert.deepStrictEqual({ ...M.viewFrom('{"tree": false, "containers": false}') }, { tree: false, groupByType: true, containers: false })

// Figures: a share with one decimal, quiet rows as plain 0; whole percent
// for totals; memory binary; disk decimal MB/s; network in bits.
assert.strictEqual(M.percentCell(3.14), "3.1%")
assert.strictEqual(M.percentCell(0.01), "0%")
assert.strictEqual(M.percentCell(-1), "")
assert.strictEqual(M.percentWhole(41.6), "42%")
assert.strictEqual(M.memoryText(2 * 1024 * 1024 * 1024), "2 GB")
assert.strictEqual(M.diskRate(400000), "0.4 MB/s")
assert.strictEqual(M.diskRate(20000), "0 MB/s")
assert.strictEqual(M.netRate(375000), "3.0 Mb/s")
assert.strictEqual(M.netRate(250000000), "2.0 Gb/s")
assert.strictEqual(M.netRate(1000), "0 Mb/s")
assert.strictEqual(M.netRate(-1), "")
// Two directions: a known one counts; both unknown stays unknown.
assert.strictEqual(M.sum(1, 2), 3)
assert.strictEqual(M.sum(-1, 5), 5)
assert.strictEqual(M.sum(-1, -1), -1)
const row = { cpu: 12.5, memory: 512 * 1024 * 1024, diskRead: 1200000, diskWrite: 300000, netDown: -1, netUp: -1, gpu: -1 }
assert.strictEqual(M.cell("cpu", row), "12.5%")
assert.strictEqual(M.cell("disk", row), "1.5 MB/s")
assert.strictEqual(M.cell("network", row), "")
assert.strictEqual(M.cell("gpu", row), "")
assert.strictEqual(M.split("disk", row), "Read 1.2 MB/s, write 0.3 MB/s")
assert.strictEqual(M.split("network", row), "")
const totals = { cpu: 9.2, memoryPercent: 42.4, memoryTotal: 16 * 1024 * 1024 * 1024, diskActive: 3, netDown: 0, netUp: 0, gpu: -1 }
assert.strictEqual(M.total("cpu", totals), "9%")
assert.strictEqual(M.total("memory", totals), "42%")
assert.strictEqual(M.total("gpu", totals), "")

// Columns: only what this computer fills.
assert.deepStrictEqual(M.columns({}), ["cpu", "memory", "disk"])
assert.deepStrictEqual(M.columns({ networkPerApp: true, gpuPerApp: true }), ["cpu", "memory", "disk", "network", "gpu"])

// Tint: none for an idle row, the top step for a hog.
assert.strictEqual(M.tintStep("cpu", { cpu: 0.1 }, totals), 0)
assert.strictEqual(M.tintStep("cpu", { cpu: 10 }, totals), 1)
assert.strictEqual(M.tintStep("cpu", { cpu: 90 }, totals), 4)
assert.strictEqual(M.tintStep("memory", { memory: 8 * 1024 * 1024 * 1024 }, totals), 4)
assert.strictEqual(M.tintStep("disk", { diskRead: 0, diskWrite: 0 }, totals), 0)
assert.strictEqual(M.tintStep("disk", { diskRead: 200000000, diskWrite: 0 }, totals), 4)
assert.strictEqual(M.tintStep("network", { netDown: -1, netUp: -1 }, totals), 0)

// Verdict: never for the processor; memory from 10% full, held to 5%; the
// disk from 30%, held to 15%; memory first.
assert.strictEqual(M.verdictResource("", { cpuSome: 95, memoryFull: 0, ioFull: 0 }), "")
assert.strictEqual(M.verdictResource("", { memoryFull: 9.9 }), "")
assert.strictEqual(M.verdictResource("", { memoryFull: 10 }), "memory")
assert.strictEqual(M.verdictResource("memory", { memoryFull: 6 }), "memory")
assert.strictEqual(M.verdictResource("memory", { memoryFull: 4.9 }), "")
assert.strictEqual(M.verdictResource("", { ioFull: 29 }), "")
assert.strictEqual(M.verdictResource("", { ioFull: 31 }), "disk")
assert.strictEqual(M.verdictResource("disk", { ioFull: 16 }), "disk")
assert.strictEqual(M.verdictResource("", { memoryFull: 12, ioFull: 60 }), "memory")
assert.strictEqual(M.verdictColumn("disk"), "disk")
assert.strictEqual(M.verdictColumn("memory"), "memory")
assert.strictEqual(M.verdictText("memory", 23.4, { name: "Firefox", memory: 3 * 1024 * 1024 * 1024 }),
  "Memory is full. Apps wait for it 23% of the time. Firefox uses the most: 3 GB.")
assert.strictEqual(M.verdictText("memory", 12, { name: "rustc", parentName: "Terminal", memory: 1024 * 1024 * 1024 }),
  "Memory is full. Apps wait for it 12% of the time. rustc, in Terminal uses the most: 1 GB.")
assert.strictEqual(M.verdictText("disk", 40, null), "The disk is busy. Apps wait for it 40% of the time.")
assert.strictEqual(M.verdictText("", 40, null), "")

// End task: "Closing…" for 5 seconds, then "Not closing" (End task becomes
// Force stop); after Force stop, "Stopping…", and after 5 more seconds a
// unit stuck in the kernel can't be stopped.
const t0 = 1000000
assert.strictEqual(M.endingState(null, t0, false), "")
assert.strictEqual(M.endingState({ since: t0, forced: false }, t0 + 4999, false), "closing")
assert.strictEqual(M.endingState({ since: t0, forced: false }, t0 + 5000, false), "notClosing")
assert.strictEqual(M.endingState({ since: t0, forced: true }, t0 + 1000, true), "stopping")
assert.strictEqual(M.endingState({ since: t0, forced: true }, t0 + 6000, false), "stopping")
assert.strictEqual(M.endingState({ since: t0, forced: true }, t0 + 6000, true), "cantStop")
assert.strictEqual(M.stateWord("closing", "app"), "Closing…")
assert.strictEqual(M.stateWord("closing", "vm"), "Shutting down…")
assert.strictEqual(M.stateWord("closing", "container"), "Stopping…")
assert.strictEqual(M.stateWord("notClosing", "app"), "Not closing")
assert.strictEqual(M.stateWord("suspended", "app"), "Suspended")
assert.strictEqual(M.stateWord("", "app"), "")

// Device facts: written by kind; a fact the hardware doesn't give, or one
// this page doesn't know, is left out.
assert.deepStrictEqual(M.fact({ key: "speed", value: 3400000000 }), { label: "Speed", value: "3.40 GHz" })
assert.deepStrictEqual(M.fact({ key: "uptime", value: 8049 }), { label: "Up time", value: "2:14:09" })
assert.deepStrictEqual(M.fact({ key: "uptime", value: 3 * 86400 + 14706 }), { label: "Up time", value: "3 days 4:05:06" })
assert.deepStrictEqual(M.fact({ key: "linkSpeed", value: 1e9 }), { label: "Link speed", value: "1.0 Gb/s" })
assert.deepStrictEqual(M.fact({ key: "fan:cpu_fan", value: 2100 }), { label: "cpu_fan", value: "2,100 rpm" })
assert.strictEqual(M.fact({ key: "temperature", value: null }), null)
assert.strictEqual(M.fact({ key: "unknownThing", value: 1 }), null)
assert.strictEqual(M.deviceLine({ kind: "cpu", value: 9.4, facts: [{ key: "speed", value: 2.1e9 }] }), "9%  2.10 GHz")
assert.strictEqual(M.deviceLine({ kind: "net", value: 0, facts: [{ key: "download", value: 375000 }, { key: "upload", value: 0 }] }), "3.0 Mb/s down · 0 Mb/s up")

// Summary view: one figure a device; a graph's lines.
const eth = { id: "net:eth0", kind: "net", value: 0, facts: [{ key: "download", value: 375000 }, { key: "upload", value: 0 }] }
assert.strictEqual(M.summaryFigure({ kind: "cpu", value: 9.4, facts: [{ key: "speed", value: 2.1e9 }] }), "9%")
assert.strictEqual(M.summaryFigure({ kind: "memory", value: 23.2, facts: [] }), "23%")
assert.strictEqual(M.summaryFigure(eth), "3.0 Mb/s down")
assert.strictEqual(M.summaryFigure({ id: "net:eth0", kind: "net", value: -1, facts: [] }), "")
assert.strictEqual(M.summaryFigure({ kind: "fans", value: 2100, facts: [] }), "2,100 rpm")
assert.strictEqual(M.summaryFigure(null), "")
assert.deepStrictEqual([...M.graphSeries({ id: "disk:sda", kind: "disk" })], ["disk:sda.read", "disk:sda.write"])
assert.deepStrictEqual([...M.graphSeries(eth)], ["net:eth0.down", "net:eth0.up"])
assert.deepStrictEqual([...M.graphSeries({ id: "cpu", kind: "cpu" })], ["cpu", ""])
assert.deepStrictEqual([...M.graphSeries(null)], ["", ""])

// Its place: kept from the nearest corner, so it is in the same corner of
// another monitor, and never under the bar or off the screen.
const json = v => JSON.parse(JSON.stringify(v))
const wide = M.monitorArea({ x: 0, y: 0, width: 2560, height: 1440, scale: 1, transform: 0, reserved: [0, 40, 0, 0] })
const small = M.monitorArea({ x: 2560, y: 0, width: 1920, height: 1200, scale: 1.5, transform: 0, reserved: [0, 0, 0, 50] })
assert.deepStrictEqual(json(small), { x: 2560, y: 0, width: 1280, height: 800, free: { x: 2560, y: 0, width: 1280, height: 750 } })
assert.strictEqual(M.monitorArea({ x: 0, y: 0, width: 1920, height: 1080, scale: 1, transform: 1 }).width, 1080)
const size = { width: 260, height: 200 }
for (const text of ["", "{", "null", '{"version": 2, "place": {"right": 1}}', '{"version": 2, "place": {"right": true, "bottom": true, "dx": null, "dy": 1}}', '{"version": 2, "list": {"width": -5, "height": 3}}'])
  assert.deepStrictEqual(json(M.summaryFrom(text)), { place: { right: true, bottom: true, dx: 40, dy: 40 }, list: null, graph: null }, text)
assert.deepStrictEqual(json(M.rectAt(M.summaryFrom("").place, size, wide)), { x: 2260, y: 1200, ...size })
assert.deepStrictEqual(json(M.rectAt(M.summaryFrom("").place, size, small)), { x: 3540, y: 550, ...size })
for (const at of [{ x: 30, y: 60 }, { x: 2200, y: 60 }, { x: 30, y: 1100 }, { x: 2200, y: 1100 }])
  assert.deepStrictEqual(json(M.rectAt(M.placeOf({ ...at, ...size }, wide), size, wide)), { ...at, ...size }, "a place comes back as it was")
assert.deepStrictEqual(json(M.rectAt(M.placeOf({ x: 2300, y: 50, ...size }, wide), size, small)), { x: 3580, y: 50, ...size })
assert.deepStrictEqual(json(M.rectAt({ right: false, bottom: false, dx: -80, dy: 0 }, size, wide)), { x: 0, y: 40, ...size })
assert.deepStrictEqual(json(M.summaryFrom('{"version": 2, "graph": {"width": 400, "height": 300}}').graph), { width: 400, height: 300 })

assert.strictEqual(M.summaryFrom('{"list": {"width": 955, "height": 1549}}').list, null, "a file from before the version isn't used")

// Services' words.
assert.strictEqual(M.serviceStatus("failed"), "Failed")
assert.strictEqual(M.serviceStatus("anything"), "Stopped")
assert.strictEqual(M.serviceStarts("signin"), "At sign-in")
assert.strictEqual(M.serviceStarts("off"), "Off")

// What `open` takes.
assert.deepStrictEqual(M.parse('{"page":"services"}'), { page: "services" })

// A service's right-click menu: "(name)" where it can't be chosen, "|"
// between groups.
const svcMenu = (s, verb, pending) => M.serviceMenu(s, verb, pending).map(g => g.map(e => e.enabled ? e.id : "(" + e.id + ")").join(" ")).join(" | ")
assert.strictEqual(svcMenu({ mainPid: 42 }, "stop", undefined), "details | stop restart | processes")
assert.strictEqual(svcMenu({ mainPid: 0 }, "start", undefined), "details | start restart | ")
assert.strictEqual(svcMenu({ mainPid: 42 }, "stop", "stop"), "details | (stop) (restart) | processes")
assert.strictEqual(svcMenu({ mainPid: 42 }, "stop", "automatic"), "details | stop restart | processes")
assert.deepStrictEqual(M.serviceMenu(null, "start", undefined), [])
assert.deepStrictEqual(M.parse("not json"), {})
assert.deepStrictEqual(M.parse(""), {})

// Every word Model.js asks for is in the catalog, as English says it.
const catalog = JSON.parse(fs.readFileSync(path.join(root, "default/i18n/en/shell.json"), "utf8"))
const source = fs.readFileSync(path.join(root, "shell/plugins/task-manager/Model.js"), "utf8")
for (const m of source.matchAll(/Words\.t\("([^"]+)", "([^"]*)"\)/g)) {
  assert.ok(m[1] in catalog, m[1] + " is missing from en/shell.json")
  assert.strictEqual(catalog[m[1]], m[2], m[1] + ": the fallback differs from the catalog")
}

console.log("task-manager-model: ok")
