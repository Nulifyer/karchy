// The power panel's status line (D-247): what the battery is doing, worded as
// Windows' battery flyout. Usage: bun tests/power-model.js "$PWD"
const assert = require("assert")
const M = require(process.argv[2] + "/shell/plugins/panels/power/Model.js")

const S = { Charging: 1, Discharging: 2, FullyCharged: 4, PendingCharge: 5 }
const dev = (state, percentage, extra) => Object.assign({ isPresent: true, state, percentage, changeRate: 20, timeToFull: 3600 }, extra || {})
const line = (d, onBattery, time, fresh) => M.statusLine(d, onBattery, S, fresh === undefined ? true : fresh, time)

assert.strictEqual(line(dev(S.Discharging, 0.6), true, "1h 20m"), "1h 20m left")
assert.strictEqual(line(dev(S.Discharging, 0.6), true, ""), "On battery")
assert.strictEqual(line(dev(S.Charging, 0.6), false, "45m"), "Charging, 45m until full")
assert.strictEqual(line(dev(S.Charging, 0.6), false, ""), "Charging")
// The charge rate still from before the charger went in: no time yet to trust.
assert.strictEqual(line(dev(S.Charging, 0.6), false, "45m", false), "Charging")
assert.strictEqual(line(dev(S.FullyCharged, 1), false, ""), "Fully charged")
assert.strictEqual(line(dev(S.Charging, 1), false, "1m"), "Fully charged")
// A charge limit holding it below full.
assert.strictEqual(line(dev(S.PendingCharge, 0.8), false, ""), "Plugged in, not charging")
assert.strictEqual(line(dev(S.FullyCharged, 0.8), false, ""), "Plugged in, not charging")
assert.strictEqual(line({ isPresent: false }, true, "1h"), "")
// Each line through the translation, with the time put in.
const tr = (key, english) => key === "power.timeLeftStatus" ? "noch %1" : english
assert.strictEqual(M.statusLine(dev(S.Discharging, 0.5), true, S, true, "2h", tr), "noch 2h")
console.log("power model ok")
