// The power panel's status line (D-247): what the battery is doing, worded as
// Windows' battery flyout; and the last 24 hours' chart, its figures and the
// last sleep's, from what the battery service counted (tests/battery-usage.js)
// and karchy-battery-status read. Usage: bun tests/power-model.js "$PWD"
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

const H = 3600
const T = 500 * H // an hour's start

// ---- the chart ----
const now = T + 23 * H + 900
const chart = M.usageChart({
  [T + 20 * H]: { screen: 3600, plugged: 0, used: 12, level: 70 },
  [T + 23 * H]: { screen: 900, plugged: 600, used: 0.4, level: 64 },
  [T - H]: { screen: 3600, plugged: 0, used: 50, level: 99 }
}, now)
assert.strictEqual(chart.columns.length, 24)
assert.strictEqual(chart.columns[0].start, T, "oldest first")
assert.strictEqual(chart.columns[23].start, T + 23 * H, "the hour that is running last")
assert.deepStrictEqual([chart.columns[20].level, chart.columns[20].measured], [70, true])
// Hours nothing read sit on the line between their neighbours, marked so.
assert.deepStrictEqual([chart.columns[21].level, chart.columns[21].measured], [68, false])
assert.deepStrictEqual([chart.columns[22].level, chart.columns[22].measured], [66, false])
assert.deepStrictEqual([chart.columns[19].level, chart.columns[19].measured], [-1, false], "nothing before the first reading")
assert.strictEqual(chart.columns[23].change, -2)
assert.strictEqual(chart.columns[23].plugged, 600)
assert.strictEqual(chart.screen, 4500, "screen on over the 24 hours")
assert.strictEqual(chart.used, 12.4, "hours before the 24 are left out")
assert.deepStrictEqual(M.usageChart(null, now).columns.map(c => c.level), Array(24).fill(-1), "no history")
assert.deepStrictEqual([M.usageChart(null, now).screen, M.usageChart(null, now).used, M.usageChart(null, now).measured], [0, 0, 0])
assert.strictEqual(chart.measured, 2)
// A tally over an hour (a clock that moved) never draws past the hour.
assert.strictEqual(M.usageChart({ [T + 23 * H]: { screen: 9999, plugged: 9999, level: 50 } }, now).columns[23].plugged, 3600)

// ---- the figures beside it ----
const plain = (key, english) => english
assert.strictEqual(M.duration(0, plain), "0m")
assert.strictEqual(M.duration(59 * 60 + 40, plain), "1h")
assert.strictEqual(M.duration(4500, plain), "1h 15m")
assert.strictEqual(M.duration(7200, plain), "2h")
assert.strictEqual(M.duration(7200, (key, english) => key === "power.durationHours" ? "%1 Std." : english, v => "<" + v + ">"), "<2> Std.")
assert.strictEqual(M.hourChange(chart.columns[23], "14:00", "15:00", plain), "14:00 – 15:00: 2% used\nPlugged in: 10m")
assert.strictEqual(M.hourChange({ level: 50, change: 12.34 }, "1", "2", plain), "1 – 2: 12% charged")
assert.strictEqual(M.hourChange({ level: 50, change: -0.44 }, "1", "2", plain), "1 – 2: 0.4% used")
assert.strictEqual(M.hourChange({ level: 50, change: 0.02 }, "1", "2", plain), "1 – 2")
assert.strictEqual(M.hourChange({ level: -1, change: 0 }, "1", "2", plain), "1 – 2")
assert.strictEqual(M.hourChange(chart.columns[21], "1", "2", plain), "1 – 2", "an hour nothing was read in claims no change")

// ---- the last sleep ----
const sleep = { sleep_duration: "7h 12m", sleep_used: "3.4%", sleep_per_hour: "0.47%", sleep_rate: "0.31W", sleep_hardware: "96%", sleep_standby: "5d 3h" }
assert.strictEqual(M.sleepDrain(sleep), "0.31W")
assert.strictEqual(M.sleepDrain({ sleep_duration: "2h", sleep_per_hour: "0.5%" }, plain), "0.5% per hour", "no draw in watts: the rate in percent")
assert.strictEqual(M.sleepDrain({}), "", "no sleep measured")
assert.strictEqual(M.sleepDrain(sleep, plain, v => String(v).replace(".", ",")), "0,31W", "in the language's digits")
assert.strictEqual(M.sleepDetails(sleep, plain), "Last sleep: 7h 12m\nBattery used: 3.4% (0.47% per hour)\nTime in the low-power state: 96%")
assert.strictEqual(M.sleepDetails({ sleep_duration: "2h", sleep_used: "1.0%" }, plain), "Last sleep: 2h\nBattery used: 1.0%")
assert.strictEqual(M.sleepDetails({}, plain), "")
assert.strictEqual(M.sleepShallow(sleep), false)
assert.strictEqual(M.sleepShallow({ sleep_duration: "2h", sleep_hardware: "43%" }), true, "under 80% in the low-power state")
assert.strictEqual(M.sleepShallow({ sleep_duration: "2h", sleep_hardware: "0%" }), true)
assert.strictEqual(M.sleepShallow({ sleep_duration: "2h" }), false, "a deep sleep or hibernation has no such state")
console.log("power model ok")
