function clampIndex(index, length) {
  if (length <= 0) return 0
  return Math.max(0, Math.min(length - 1, index))
}

function selectProfileIndex(index, delta, profiles) {
  var values = Array.isArray(profiles) ? profiles : []
  if (values.length === 0) return 0
  return clampIndex(index + delta, values.length)
}

function parseKeyValue(raw) {
  var next = {}
  var lines = String(raw || "").split("\n")
  for (var i = 0; i < lines.length; i++) {
    var idx = lines[i].indexOf("\t")
    if (idx <= 0) continue
    next[lines[i].substring(0, idx)] = lines[i].substring(idx + 1).trim()
  }
  return next
}

function parseProfiles(raw, previousIndex) {
  var lines = String(raw || "").split("\n")
  var list = []
  var active = ""
  for (var i = 0; i < lines.length; i++) {
    var line = lines[i].trim()
    if (!line) continue
    var parts = line.split("\t")
    list.push(parts[0])
    if (parts[1] === "1") active = parts[0]
  }
  return {
    profiles: list,
    activeProfile: active,
    profileIndex: clampIndex(previousIndex || 0, list.length)
  }
}

// Icon names from default/karchy/icons.json; the QML draws them with Icons.glyph.
function profileIcon(name) {
  if (name === "power-saver") return "power.profile.saver"
  if (name === "balanced") return "power.profile.balanced"
  if (name === "performance") return "power.profile.performance"
  return "power.plugged"
}

function batteryFraction(device) {
  return device && device.isPresent ? Math.max(0, Math.min(1, device.percentage)) : 0
}

// rateFresh is false while the charge rate still dates from before external
// power arrived. A battery that reports its rate every half minute reads
// "charging at 0 W" until then, which is not a threshold holding it.
function chargeThresholdActive(device, onBattery, states, rateFresh) {
  var d = device || {}
  var s = states || {}
  if (!(d && d.isPresent && !onBattery)) return false

  var fraction = batteryFraction(d)
  if (d.state === s.Discharging) return false
  if (d.state === s.PendingCharge) return true
  if (d.state === s.FullyCharged && fraction < 0.99) return true
  if (d.state !== s.Charging || fraction >= 0.99) return false
  if (rateFresh === false) return false

  return Number(d.changeRate || 0) <= 0.2 || Number(d.timeToFull || 0) >= 8 * 60 * 60
}

function batteryIcon(device, onBattery, states, rateFresh) {
  var d = device || {}
  if (!d.isPresent) return ""

  // power.battery.10 .. power.battery.100, by tenths.
  var level = (Math.max(0, Math.min(9, Math.floor(d.percentage * 10))) + 1) * 10
  var threshold = chargeThresholdActive(d, onBattery, states, rateFresh)

  if (threshold) return "power.battery." + level
  if (d.state === states.FullyCharged) return "power.battery.charging.100"
  if (!onBattery) return "power.battery.charging." + level
  return "power.battery." + level
}

// The hero's status line, worded as Windows' battery flyout: what the battery
// is doing, and how long until empty or full when that is known. `time` is
// karchy-battery-status' duration, already in the person's language. While
// the charge rate still dates from before the charger went in (rateFresh
// false), the time to full is the old reading, so it is left out.
function statusLine(device, onBattery, states, rateFresh, time, tr) {
  var t = typeof tr === "function" ? tr : function(key, english) { return english }
  var d = device || {}
  if (!d.isPresent) return ""

  var span = String(time || "").trim()
  if (chargeThresholdActive(d, onBattery, states, rateFresh)) return t("power.threshold", "Plugged in, not charging")
  if (onBattery) return span !== "" ? t("power.timeLeftStatus", "%1 left").replace("%1", span) : t("power.onBattery", "On battery")
  if (d.state === states.FullyCharged || batteryFraction(d) >= 1) return t("power.fullyCharged", "Fully charged")
  if (span !== "" && rateFresh !== false) return t("power.chargingUntilFull", "Charging, %1 until full").replace("%1", span)
  return t("power.charging", "Charging")
}

// karchy-battery-status --shell answers in plain digits with the unit
// attached ("13.1W", "75-80%"); the panel writes each number in the
// language's digits and decimal separator, keeping its decimals and unit.
function localizeReading(raw, fmt) {
  var f = typeof fmt === "function" ? fmt : function(v, d) { return d === undefined ? String(v) : Number(v).toFixed(d) }
  return String(raw === undefined || raw === null ? "" : raw).replace(/\d+(?:\.\d+)?/g, function(number) {
    var dot = number.indexOf(".")
    return f(Number(number), dot < 0 ? undefined : number.length - dot - 1)
  })
}

function profileLabel(name, tr) {
  var t = typeof tr === "function" ? tr : function(key, english) { return english }
  var value = String(name || "")
  if (value === "power-saver") return t("power.profilePowerSaver", "Power saver")
  if (value === "balanced") return t("power.profileBalanced", "Balanced")
  if (value === "performance") return t("power.profilePerformance", "Performance")
  return value.charAt(0).toUpperCase() + value.slice(1)
}

// The battery's last 24 hours as the chart draws them, oldest first, from
// the battery service's hourly tallies (BatteryModel.recordUsage). An hour
// nothing read a level in (asleep, or switched off) sits on the line between
// its neighbours, marked unmeasured; `change` is the level against the hour
// before. `screen` and `used` add up the day; `measured` counts the hours
// with a reading of their own.
function usageChart(hours, nowSeconds) {
  var tallies = hours || {}
  var current = nowSeconds - nowSeconds % 3600
  var columns = []
  var measured = 0
  for (var i = 23; i >= 0; i--) {
    var start = current - i * 3600
    var hour = tallies[start] || {}
    var read = typeof hour.level === "number"
    if (read) measured++
    columns.push({
      start: start,
      level: read ? hour.level : -1,
      measured: read,
      screen: Math.max(0, Math.min(3600, hour.screen || 0)),
      plugged: Math.max(0, Math.min(3600, hour.plugged || 0)),
      change: 0
    })
  }

  var before = -1
  for (var c = 0; c < columns.length; c++) {
    if (!columns[c].measured) continue
    for (var gap = before + 1; before >= 0 && gap < c; gap++)
      columns[gap].level = columns[before].level + (columns[c].level - columns[before].level) * (gap - before) / (c - before)
    before = c
  }

  var screen = 0
  var used = 0
  for (var n = 0; n < columns.length; n++) {
    screen += columns[n].screen
    used += (tallies[columns[n].start] || {}).used || 0
    if (n > 0 && columns[n - 1].level >= 0 && columns[n].level >= 0)
      columns[n].change = columns[n].level - columns[n - 1].level
  }
  return { columns: columns, screen: screen, used: used, measured: measured }
}

// "45m", "2h", "1h 15m", in the language's digits.
function duration(seconds, tr, fmt) {
  var t = typeof tr === "function" ? tr : function(key, english) { return english }
  var f = typeof fmt === "function" ? fmt : function(v) { return String(v) }
  var minutes = Math.max(0, Math.round(Number(seconds || 0) / 60))
  if (minutes < 60) return t("power.durationMinutes", "%1m").replace("%1", f(minutes))
  if (minutes % 60 === 0) return t("power.durationHours", "%1h").replace("%1", f(minutes / 60))
  return t("power.durationHoursMinutes", "%1h %2m").replace("%1", f(Math.floor(minutes / 60))).replace("%2", f(minutes % 60))
}

// What the chart says about one hour: its span, what the battery lost or
// gained over it (a decimal under 10%; nothing for an hour no level was read
// in, whose bar is only the line between two readings), and under that the
// time on external power, which the strip under the bars draws.
function hourChange(column, from, to, tr, fmt) {
  var t = typeof tr === "function" ? tr : function(key, english) { return english }
  var f = typeof fmt === "function" ? fmt : function(v, d) { return d === undefined ? String(v) : Number(v).toFixed(d) }
  var hour = column || {}
  var change = Number(hour.change || 0)
  var size = Math.abs(change) < 9.95 ? Math.round(Math.abs(change) * 10) / 10 : Math.round(Math.abs(change))
  var line
  if (hour.measured === false || !(hour.level >= 0) || size === 0) {
    line = t("power.hourSpan", "%1 – %2").replace("%1", from).replace("%2", to)
  } else {
    var percent = f(size, size % 1 === 0 ? 0 : 1) + "%"
    line = (change > 0 ? t("power.hourCharged", "%1 – %2: %3 charged") : t("power.hourUsed", "%1 – %2: %3 used"))
      .replace("%1", from).replace("%2", to).replace("%3", percent)
  }
  if (Number(hour.plugged || 0) >= 60) line += "\n" + t("power.hourPlugged", "Plugged in: %1").replace("%1", duration(hour.plugged, tr, fmt))
  return line
}

// The last sleep on battery, from karchy-battery-status' sleep_* readings
// (karchy-laptop's sleep hook measures them). The draw in watts, or where the
// battery gives no energy in percent an hour; "" when no sleep was measured.
function sleepDrain(batteryInfo, tr, fmt) {
  var t = typeof tr === "function" ? tr : function(key, english) { return english }
  var info = batteryInfo || {}
  if (!info.sleep_duration) return ""
  if (info.sleep_rate) return localizeReading(info.sleep_rate, fmt)
  if (info.sleep_per_hour) return t("power.perHour", "%1 per hour").replace("%1", localizeReading(info.sleep_per_hour, fmt))
  return ""
}

// The same sleep in full, a line each: how long, what it used, and on an
// s2idle sleep the share the hardware spent in its low-power state.
function sleepDetails(batteryInfo, tr, fmt) {
  var t = typeof tr === "function" ? tr : function(key, english) { return english }
  var info = batteryInfo || {}
  if (!info.sleep_duration) return ""
  var lines = [t("power.sleepLast", "Last sleep: %1").replace("%1", info.sleep_duration)]
  if (info.sleep_used && info.sleep_per_hour)
    lines.push(t("power.sleepUsedRate", "Battery used: %1 (%2 per hour)").replace("%1", localizeReading(info.sleep_used, fmt)).replace("%2", localizeReading(info.sleep_per_hour, fmt)))
  else if (info.sleep_used)
    lines.push(t("power.sleepUsed", "Battery used: %1").replace("%1", localizeReading(info.sleep_used, fmt)))
  if (info.sleep_hardware)
    lines.push(t("power.sleepHardware", "Time in the low-power state: %1").replace("%1", localizeReading(info.sleep_hardware, fmt)))
  return lines.join("\n")
}

// A sleep that spent under 80% of its time in the hardware's low-power
// state used more than it had to: something kept the computer half awake.
function sleepShallow(batteryInfo) {
  var info = batteryInfo || {}
  if (!info.sleep_duration || !info.sleep_hardware) return false
  var share = parseFloat(info.sleep_hardware)
  return !isNaN(share) && share < 80
}

if (typeof module !== "undefined") {
  module.exports = {
    clampIndex: clampIndex,
    selectProfileIndex: selectProfileIndex,
    parseKeyValue: parseKeyValue,
    parseProfiles: parseProfiles,
    profileIcon: profileIcon,
    batteryFraction: batteryFraction,
    chargeThresholdActive: chargeThresholdActive,
    batteryIcon: batteryIcon,
    statusLine: statusLine,
    profileLabel: profileLabel,
    localizeReading: localizeReading,
    usageChart: usageChart,
    duration: duration,
    hourChange: hourChange,
    sleepDrain: sleepDrain,
    sleepDetails: sleepDetails,
    sleepShallow: sleepShallow
  }
}
