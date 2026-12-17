// The battery's last 24 hours (the power panel's and Settings › Power's
// history): the battery service's hourly tallies, made on events and never on
// a tick. What the views draw from them is in tests/power-model.js.
// Usage: bun tests/battery-usage.js "$PWD"
const assert = require("assert")
const B = require(process.argv[2] + "/shell/plugins/services/battery/BatteryModel.js")

const H = 3600
const T = 500 * H // an hour's start
const at = (seconds, extra) => Object.assign({ at: T + seconds, plugged: false, screenOn: true, asleep: false, level: 80 }, extra || {})
// A sequence of records, each from what the one before left.
function tally(records, hours) {
  let held = null
  let usage = hours || {}
  for (const now of records) {
    usage = B.recordUsage(usage, held, now)
    held = now
  }
  return usage
}

// ---- the tallies ----
assert.deepStrictEqual(tally([at(60)]), { [T]: { screen: 0, plugged: 0, used: 0, level: 80 } }, "the first record only reads the level")
assert.deepStrictEqual(tally([at(60), at(660, { level: 79 })])[T], { screen: 600, plugged: 0, used: 1, level: 79 }, "ten minutes on battery with the screen on")
assert.deepStrictEqual(tally([at(0, { plugged: true, level: 50 }), at(900, { plugged: true, level: 60 })])[T],
  { screen: 900, plugged: 900, used: 0, level: 60 }, "charging uses nothing")
// The stretch is tallied as things were held, not as they are now.
assert.deepStrictEqual(tally([at(0, { plugged: true }), at(600)])[T].plugged, 600, "the charger pulled: plugged until then")
assert.deepStrictEqual(tally([at(0), at(600, { plugged: true })])[T].plugged, 0, "the charger put in: not plugged before")
assert.deepStrictEqual(tally([at(0), at(300, { screenOn: false }), at(900, { screenOn: false })])[T].screen, 300, "the screen off stops its count")
// A dip charged back within the hour still counts as used.
assert.strictEqual(tally([at(0, { level: 80 }), at(600, { level: 70 }), at(1200, { level: 80, plugged: true })])[T].used, 10)

// No tick: one stretch of three hours with nothing changing is shared out
// over its hours, each with the level that held through it.
const quiet = tally([at(1800, { level: 100, plugged: true }), at(1800 + 3 * H, { level: 100, plugged: true })])
assert.deepStrictEqual([T, T + H, T + 2 * H, T + 3 * H].map(h => quiet[h].screen), [1800, 3600, 3600, 1800])
assert.deepStrictEqual([T, T + H, T + 2 * H, T + 3 * H].map(h => quiet[h].plugged), [1800, 3600, 3600, 1800])
assert.deepStrictEqual([T, T + H, T + 2 * H, T + 3 * H].map(h => quiet[h].level), [100, 100, 100, 100], "every hour awake has a level")

// A sleep: the screen was off for it, its hours have no level of their own,
// and what it used lands in the hour of the wake.
const slept = tally([at(0), at(1800, { asleep: true }), at(1800 + 4 * H, { level: 76 })])
assert.strictEqual(slept[T].screen, 1800, "screen on until the sleep")
assert.strictEqual(slept[T + H].screen, 0)
assert.strictEqual(slept[T + H].level, undefined, "an hour asleep has no reading")
assert.strictEqual(slept[T + 4 * H].used, 4)
assert.strictEqual(slept[T + 4 * H].level, 76)
// On external power through a sleep only if it was at both ends.
const sleptPlugged = (before, after) => tally([at(0, { plugged: before, asleep: true }), at(2 * H, { plugged: after })])[T + H].plugged
assert.strictEqual(sleptPlugged(true, true), 3600)
assert.strictEqual(sleptPlugged(true, false), 0)
assert.strictEqual(sleptPlugged(false, true), 0)
// A signal that comes before the wake is still part of the sleep.
assert.strictEqual(tally([at(0, { asleep: true }), at(H, { asleep: true }), at(H + 5)])[T].screen, 0)

// Only the last 24 hours are kept, and a stretch reaching further back is
// counted from there; a drop since a record older than that is not this day's.
const old = tally([at(0, { level: 90 }), at(30 * H, { level: 60 })])
assert.strictEqual(Object.keys(old).length, 24)
assert.strictEqual(Math.min(...Object.keys(old).map(Number)), T + 7 * H)
assert.strictEqual(old[T + 30 * H].used, 0)
assert.strictEqual(Object.keys(tally([at(26 * H)], { [T]: { screen: 60, plugged: 0, used: 1, level: 50 } })).length, 1, "old hours are dropped")
// A clock set back attributes nothing.
assert.deepStrictEqual(tally([at(600), at(60)])[T], { screen: 0, plugged: 0, used: 0, level: 80 })

// What is on disk, read back; anything else is an empty history.
assert.deepStrictEqual(B.parseUsage(JSON.stringify(quiet)), quiet)
for (const junk of ["", "[]", "null", "{", "3"]) assert.deepStrictEqual(B.parseUsage(junk), {}, junk)

// ---- when the tallies are saved ----
assert.strictEqual(B.shouldSaveUsage(0, -1, at(0), false), true, "the first record")
assert.strictEqual(B.shouldSaveUsage(T, 80, at(120, { level: 79.6 }), false), false, "a wobble isn't written")
assert.strictEqual(B.shouldSaveUsage(T, 80, at(120, { level: 79 }), false), true, "a whole percent")
assert.strictEqual(B.shouldSaveUsage(T, 80, at(300), false), true, "five minutes")
assert.strictEqual(B.shouldSaveUsage(T + 3500, 80, at(3610), false), true, "the hour turned")
assert.strictEqual(B.shouldSaveUsage(T, 80, at(1), true), true, "the charger, the screen, sleep, shutdown")

// ---- logind's signals, as gdbus monitor prints them ----
assert.strictEqual(B.sleepSignal("/org/freedesktop/login1: org.freedesktop.login1.Manager.PrepareForSleep (true,)"), "sleep")
assert.strictEqual(B.sleepSignal("/org/freedesktop/login1: org.freedesktop.login1.Manager.PrepareForSleep (false,)"), "wake")
assert.strictEqual(B.sleepSignal("/org/freedesktop/login1: org.freedesktop.login1.Manager.PrepareForShutdown (true,)"), "shutdown")
assert.strictEqual(B.sleepSignal("/org/freedesktop/login1: org.freedesktop.login1.Manager.PrepareForShutdown (false,)"), "")
assert.strictEqual(B.sleepSignal("/org/freedesktop/login1: org.freedesktop.login1.Manager.SessionNew ('3', objectpath '/x')"), "")

console.log("battery usage ok")
