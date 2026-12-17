// The Bluetooth lists (shell/Commons/BluetoothControlModel.js), for the panel
// and Settings › Bluetooth: one row per address, and the list model kept in
// step with the rows without drawing them all again.
// Usage: bun tests/bluetooth-model.js "$PWD"
const assert = require("assert")
const M = require("./lib/qml-js.js").load(process.argv[2] + "/shell/Commons/BluetoothControlModel.js")
const eq = (a, b, why) => assert.deepStrictEqual(a, b, why)

// Connected, paired and new devices, each list by name.
const earbuds = { name: "Earbuds", address: "AA:BB:CC:00:00:01", connected: true, paired: true }
const trackpad = { name: "Trackpad", address: "AA:BB:CC:00:00:02", paired: true }
const keyboard = { name: "Keyboard", address: "AA:BB:CC:00:00:03" }
const nameless = { name: "AA-BB-CC-00-00-04", address: "AA:BB:CC:00:00:04" }
let lists = M.deviceLists([keyboard, trackpad, earbuds, nameless])
eq(lists.connected, [earbuds]); eq(lists.known, [trackpad]); eq(lists.discovered, [keyboard])

// A second controller's record of a paired device: the paired one stands for
// it, whichever comes first and whatever the address's case.
const trackpadSeenAgain = { name: "Trackpad", address: "aa:bb:cc:00:00:02" }
for (const order of [[trackpadSeenAgain, trackpad, keyboard], [trackpad, keyboard, trackpadSeenAgain]]) {
  lists = M.deviceLists(order)
  eq(lists.known, [trackpad], "the paired record is the row")
  eq(lists.discovered, [keyboard], "and it is not listed as a new device too")
}
const earbudsSeenAgain = { name: "Earbuds", address: "AA:BB:CC:00:00:01", paired: true }
lists = M.deviceLists([earbudsSeenAgain, earbuds])
eq([lists.connected, lists.known], [[earbuds], []], "the connected record comes before the paired one")
// Devices that give no address are never taken for one another.
eq(M.deviceLists([{ name: "One" }, { name: "Two" }]).discovered.length, 2)
eq(M.rowKey(trackpadSeenAgain), M.rowKey(trackpad))
eq(M.rowKey(null), "")

// Nearby devices that give the same name are one row, which opens to each
// device with its address; a name alone on the list stays a device's row.
const lightB = { name: "Govee H6159", address: "C8:2B:96:0E:74:B1" }
const lightA = { name: "Govee H6159", address: "C8:2B:96:0E:71:3A" }
const speaker = { name: "Kitchen speaker", address: "F0:13:C3:44:8A:5D" }
const nearby = [lightB, lightA, speaker]
let rows = M.discoveryRows(nearby, {}, "")
eq(rows.length, 2, "the two lights are one row")
eq([rows[0].groupKey, rows[0].name, rows[0].groupCount, rows[0].expanded], ["group:Govee H6159", "Govee H6159", 2, false])
eq([rows[1].address, rows[1].groupKey, rows[1].showAddress], [speaker.address, undefined, undefined], "a name of its own is the device")
const lights = M.rowKey(rows[0])
eq(lights, "group:Govee H6159")
rows = M.discoveryRows(nearby, { [lights]: true }, "")
eq(rows.map(r => r.groupKey || r.address), [lights, lightA.address, lightB.address, speaker.address], "opened, each device by address")
eq(rows.filter(r => r.showAddress).length, 2, "and only those show their address")
eq(rows[0].expanded, true)
eq(M.rowKey(rows[1]), lightA.address.toLowerCase(), "a device in a group keeps its own identity")
// The cursor on a device whose namesake the scan then finds: it stays in view.
rows = M.discoveryRows(nearby, {}, M.rowKey(lightB))
eq(rows.map(r => r.groupKey || r.address), [lights, lightA.address, lightB.address, speaker.address])
// The cursor on a group whose devices leave: it stays a group of one.
rows = M.discoveryRows([lightA, speaker], {}, lights)
eq([rows[0].groupKey, rows[0].groupCount, rows.length], [lights, 1, 2])
eq(M.discoveryRows([lightA, speaker], {}, "").map(r => r.address), [lightA.address, speaker.address], "left alone, it is a device again")
eq(M.discoveryRows([], {}, ""), [])
eq(M.discoveryRows({ 0: lightA, 1: lightB, length: 2 }, {}, "").length, 1, "a list model's values are read too")

// A stand-in ListModel that counts what is done to it.
const listModel = keys => {
  const rows = keys.map(k => ({ deviceKey: k }))
  const m = { changes: 0, get count() { return rows.length }, get: i => rows[i],
    remove: i => { rows.splice(i, 1); m.changes++ },
    insert: (i, row) => { rows.splice(i, 0, row); m.changes++ },
    move: (from, to, n) => { rows.splice(to, 0, ...rows.splice(from, n)); m.changes++ },
    keys: () => rows.map(r => r.deviceKey), rows }
  return m
}
const sync = (from, to) => { const m = listModel(from); M.syncKeyModel(m, to); return m }
eq(sync([], ["a", "b"]).keys(), ["a", "b"])
eq(sync(["a", "b", "c"], []).keys(), [])
eq(sync(["a", "b", "c"], ["a", "c"]).keys(), ["a", "c"])
eq(sync(["a", "c"], ["a", "b", "c"]).keys(), ["a", "b", "c"])
eq(sync(["a", "b", "c", "d"], ["d", "x", "b", "a"]).keys(), ["d", "x", "b", "a"])
eq(sync(["a", "", ""], ["", "a"]).keys(), ["", "a"])
// Rows that stay are the same rows, and a list that didn't change isn't touched.
let m = listModel(["a", "b", "c"])
const [a, , c] = m.rows.slice()
M.syncKeyModel(m, ["x", "a", "c"])
assert.ok(m.rows[1] === a && m.rows[2] === c, "the rows that stay are kept")
eq(m.changes, 2, "one row removed, one added")
m = listModel(["a", "b", "c"]); M.syncKeyModel(m, ["a", "b", "c"]); eq(m.changes, 0)
m = listModel(["a", "b", "c"]); M.syncKeyModel(m, ["a", "b", "c", "d"]); eq(m.changes, 1)

console.log("bluetooth model ok")
