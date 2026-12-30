// Whether Caps Lock is on, for the warning under password fields (D-249).
// Usage: bun tests/caps-lock.js "$PWD"
const assert = require("assert")
const M = require(process.argv[2] + "/shell/Commons/CapsLockModel.js")
const eq = (a, b) => assert.deepStrictEqual(a, b)

const devices = (keyboards) => JSON.stringify({ mice: [], keyboards })

// The main keyboard (the one typed on last) decides.
eq(M.fromDevices(devices([
  { name: "usb-keyboard", capsLock: true, main: false },
  { name: "laptop-keyboard", capsLock: false, main: true },
])), { capsLock: false, numLock: false })
eq(M.fromDevices(devices([
  { name: "power-button", capsLock: false, main: false },
  { name: "laptop-keyboard", capsLock: true, numLock: true, main: true },
])), { capsLock: true, numLock: true })
// No main keyboard: on when any has it on.
eq(M.fromDevices(devices([{ name: "a", capsLock: false }, { name: "b", capsLock: true }])), { capsLock: true, numLock: false })
eq(M.fromDevices(devices([{ name: "a", capsLock: false }])), { capsLock: false, numLock: false })
// No answer, or no keyboard in it: the state stays as it was.
eq(M.fromDevices(""), null)
eq(M.fromDevices("not json"), null)
eq(M.fromDevices(devices([])), null)
eq(M.fromDevices(JSON.stringify({ mice: [] })), null)

// The toasts: only what changed since the last answer, and nothing for the first.
const off = { capsLock: false, numLock: false }
eq(M.changes(null, { capsLock: true, numLock: true }), [])
eq(M.changes(off, off), [])
eq(M.changes(off, { capsLock: true, numLock: false }), [{ key: "caps", on: true }])
eq(M.changes({ capsLock: true, numLock: true }, off), [{ key: "caps", on: false }, { key: "num", on: false }])

// A letter typed without Shift says it; anything else says nothing.
eq(M.fromTyped("A", false, false), true)
eq(M.fromTyped("a", false, false), false)
eq(M.fromTyped("Ä", false, false), true)
eq(M.fromTyped("ß", false, false), null)
eq(M.fromTyped("A", true, false), null)
eq(M.fromTyped("a", true, false), null)
eq(M.fromTyped("1", false, false), null)
eq(M.fromTyped("!", false, false), null)
eq(M.fromTyped("", false, false), null)
eq(M.fromTyped("ab", false, false), null)
eq(M.fromTyped("A", false, true), null)
eq(M.fromTyped(undefined, false, false), null)

console.log("caps-lock: ALL PASS")
