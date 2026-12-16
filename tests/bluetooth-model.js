// The Bluetooth lists (shell/Commons/BluetoothControlModel.js), for the panel
// and Settings › Bluetooth: one row per address.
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

console.log("bluetooth model ok")
