// The Containers window's figures and volumes (D-63, D-261):
// shell/plugins/containers/Model.js against what `karchy-containers stats`
// and `karchy-containers volumes` print.
//
//   bun tests/containers-model.js "$PWD"      (or node)
const assert = require("assert")
const fs = require("fs")
const root = process.argv[2] || "."
// A QML library (.pragma): load its functions without that line.
const src = fs.readFileSync(root + "/shell/plugins/containers/Model.js", "utf8").replace(/^\.(pragma|import).*$/gm, "")
// Its words come through Words.js, which answers English here.
const Words = require("./lib/qml-js.js").load(root + "/shell/Commons/Words.js")
const M = new Function("Words", src + "\nreturn { bytesText: bytesText, parseStats: parseStats, cpuText: cpuText,"
  + " volumeName: volumeName, volumeLine: volumeLine, busyLabel: busyLabel }")(Words)

// Sizes in powers of 1000, as the images' are; one decimal below 10.
assert.strictEqual(M.bytesText(0), "0 B")
assert.strictEqual(M.bytesText(999), "999 B")
assert.strictEqual(M.bytesText(1393), "1.4 kB")
assert.strictEqual(M.bytesText(6185000), "6.2 MB")
assert.strictEqual(M.bytesText(48200000), "48 MB")
assert.strictEqual(M.bytesText(1572864), "1.6 MB")
assert.strictEqual(M.bytesText(4088000000), "4.1 GB")
assert.strictEqual(M.bytesText(null), "")
assert.strictEqual(M.bytesText(undefined), "")

// A reading: the id and the two figures; anything else is not one.
assert.deepStrictEqual(M.parseStats('{"id":"21717fd4f92a","name":"web","cpu":0.22,"memory":6185000,"limit":4088000000}'),
  { id: "21717fd4f92a", cpu: 0.22, memory: 6185000 })
assert.strictEqual(M.parseStats("not json"), null)
assert.strictEqual(M.parseStats('{"cpu":1}'), null)
assert.strictEqual(M.parseStats(""), null)

// CPU with one decimal; past 100% when a container uses more than one core.
assert.strictEqual(M.cpuText(0), "0.0%")
assert.strictEqual(M.cpuText(0.04), "0.0%")
assert.strictEqual(M.cpuText(12.345), "12.3%")
assert.strictEqual(M.cpuText(101.5), "101.5%")

// Volumes: an anonymous one by its first 12 digits, as an ID; under the
// name its size and who uses it.
assert.strictEqual(M.volumeName("webdata"), "webdata")
assert.strictEqual(M.volumeName("0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"), "0123456789ab")
assert.strictEqual(M.volumeLine({ name: "spare", size: 0, containers: [] }), "0 B · Unused")
assert.strictEqual(M.volumeLine({ name: "webdata", size: 1393, containers: ["web"] }), "1.4 kB · Used by web")
assert.strictEqual(M.volumeLine({ name: "x", size: null, containers: ["a", "b"] }), "Used by a, b")
assert.strictEqual(M.volumeLine({ name: "x", size: 5e9, containers: ["a", "b", "c"] }), "5.0 GB · Used by a and 2 more")

// The busy words of the new actions.
assert.strictEqual(M.busyLabel(["shell", "web"]), "Opening shell…")
assert.strictEqual(M.busyLabel(["remove-volume", "spare"]), "Removing…")

console.log("containers-model: ok")
