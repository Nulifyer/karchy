function batteryPercentage(device) {
  if (!device || !device.isPresent) return -1
  return Math.round(Number(device.percentage || 0) * 100)
}

// Discharging whether a charger is connected or not: a charger weaker than
// the laptop's draw (a dock, a phone charger) still runs the battery down.
function isDischarging(device, dischargingState) {
  return !!(device && device.isPresent && device.state === dischargingState)
}

// The levels (percent) for the low and the critical warning, from the
// `battery` block of shell.json. 0 turns a warning off. A critical level at or
// above the low one leaves only the critical warning.
function warningThresholds(config, fallbackLow, fallbackCritical) {
  function percent(value, fallback) {
    var n = Number(value)
    if (value === undefined || value === null || value === "" || !isFinite(n)) return fallback
    return Math.max(0, Math.min(100, Math.floor(n)))
  }
  var source = config && typeof config === "object" ? config : {}
  var low = percent(source.low, fallbackLow)
  var critical = percent(source.critical, fallbackCritical)
  if (critical >= low) low = 0
  return { low: low, critical: critical }
}

// One step of the battery warnings. `warned` is the highest warning already
// shown in this discharge ("", "low" or "critical"); the result carries the
// new value, the warning to show now, if any, and whether the warnings shown
// are to be taken off the screen (`clear`).
//
// Each warning shows once per discharge: a level that wobbles around a
// threshold does not repeat it, and the critical one is not followed by the
// low one. The battery running down warns whether a charger is connected or
// not, since a weak charger doesn't stop it. A charger counts as in only once
// the battery stops discharging (charging, full, or held at a charge limit):
// that clears both, so the next discharge warns again, and what they said no
// longer holds, so they leave the screen. A charger that flickers in and out
// while the battery keeps discharging changes nothing. On battery without a
// "discharging" state (some firmware reports unknown for a while) nothing is
// shown and nothing is forgotten.
function warningStep(warned, sample, thresholds) {
  var level = sample ? Number(sample.level) : -1
  if (!sample || !(level >= 0)) return { warned: "", notify: "", clear: !!warned }
  if (!sample.discharging) {
    if (!sample.onBattery) return { warned: "", notify: "", clear: !!warned }
    return { warned: warned, notify: "" }
  }

  if (thresholds.critical > 0 && level <= thresholds.critical) {
    return { warned: "critical", notify: warned === "critical" ? "" : "critical" }
  }
  if (thresholds.low > 0 && level <= thresholds.low) {
    return warned ? { warned: warned, notify: "" } : { warned: "low", notify: "low" }
  }
  return { warned: warned, notify: "" }
}

function parseActiveProfile(text) {
  // busctl --json=short prints {"type":"s","data":"balanced"}; an empty or
  // malformed reply (daemon not running) reads as no active profile.
  try {
    return String(JSON.parse(text).data || "").trim()
  } catch (e) {
    return ""
  }
}

function profileAfterRead(current, replyText, signalsAtStart, signalsNow) {
  // A change signal that arrived during the read is newer than its reply.
  return signalsAtStart === signalsNow ? parseActiveProfile(replyText) : current
}

// The battery's last 24 hours, for the power panel and Settings › Power: a
// tally per hour, keyed by the hour's start in epoch seconds (hours of UTC,
// so a time zone half an hour off sees them run 14:30 to 15:30). Each holds
// the seconds the screen was on, the seconds on external power, the battery
// used (every drop between two records, so a dip charged back within the
// hour still counts) and the last level read in it.
function parseUsage(text) {
  try {
    var parsed = JSON.parse(text)
    return parsed && typeof parsed === "object" && !Array.isArray(parsed) ? parsed : {}
  } catch (e) {
    return {}
  }
}

// One record. `held` is what has been true since the last record and `now`
// what is true at this one: { at, plugged, screenOn, asleep, level }, `at` in
// epoch seconds and `level` in percent. Nothing ticks: a record is made when
// the battery, the charger, the screen or sleep changes, and the stretch
// since the last one is shared out over the hours it spans. Awake, the level
// held through those hours, so each gets it. A stretch asleep had the screen
// off, was on external power only if it was at both ends, and leaves its
// hours without a level: nothing read one.
function recordUsage(hours, held, now) {
  var current = now.at - now.at % 3600
  var oldest = current - 23 * 3600
  var next = {}
  for (var key in hours) if (Number(key) >= oldest && Number(key) <= current) next[key] = hours[key]

  if (held && now.at > held.at) {
    var awake = !held.asleep
    var plugged = !!held.plugged && (awake || !!now.plugged)
    var screenOn = awake && !!held.screenOn
    var end
    for (var t = Math.max(held.at, oldest); t < now.at; t = end) {
      var start = t - t % 3600
      end = Math.min(start + 3600, now.at)
      var hour = next[start] || { screen: 0, plugged: 0 }
      next[start] = {
        screen: hour.screen + (screenOn ? end - t : 0),
        plugged: hour.plugged + (plugged ? end - t : 0),
        used: hour.used || 0,
        level: awake ? held.level : hour.level
      }
    }
  }

  var last = next[current] || { screen: 0, plugged: 0 }
  next[current] = {
    screen: last.screen,
    plugged: last.plugged,
    // A drop since a record older than the 24 hours is mostly older drain.
    used: (last.used || 0) + (held && held.at >= oldest ? Math.max(0, held.level - now.level) : 0),
    level: now.level
  }
  return next
}

// The tallies go to disk when the level has moved a whole percent, the hour
// has turned, or five minutes have passed since the last save, so a shell
// that is killed loses little; a level wobbling around a half doesn't write
// each time. `force` is for the changes that must not be lost: the charger,
// the screen, sleep, shutdown.
function shouldSaveUsage(savedAt, savedLevel, now, force) {
  if (force || !savedAt) return true
  if (Math.floor(now.at / 3600) !== Math.floor(savedAt / 3600)) return true
  if (Math.abs(now.level - savedLevel) >= 1) return true
  return now.at - savedAt >= 300
}

// logind's signals as `gdbus monitor` prints them: the computer is about to
// sleep or has woken, or is about to shut down. "" for any other line.
function sleepSignal(line) {
  var text = String(line || "")
  if (text.indexOf(".PrepareForSleep (true") !== -1) return "sleep"
  if (text.indexOf(".PrepareForSleep (false") !== -1) return "wake"
  if (text.indexOf(".PrepareForShutdown (true") !== -1) return "shutdown"
  return ""
}

if (typeof module !== "undefined") {
  module.exports = {
    batteryPercentage: batteryPercentage,
    isDischarging: isDischarging,
    warningThresholds: warningThresholds,
    warningStep: warningStep,
    parseActiveProfile: parseActiveProfile,
    profileAfterRead: profileAfterRead,
    parseUsage: parseUsage,
    recordUsage: recordUsage,
    shouldSaveUsage: shouldSaveUsage,
    sleepSignal: sleepSignal
  }
}
