// The scale presets offered everywhere a monitor scale is picked: the display
// panel and Settings › Displays. karchy-hyprland-monitor-scaling's SCALES and
// MIN_LOGICAL_WIDTH (keyboard up/down) are the same list and limit.
var SCALE_PRESETS = ["1", "1.25", "1.5", "1.6", "2", "3", "4"]
// A scale is offered only while it leaves the screen at least this many
// logical pixels across its long side: less doesn't fit a window beside the
// bar's contents (1280×800 stops at 1.25x). The first preset always stays.
var MIN_LOGICAL_WIDTH = 1000

function clampBrightness(value) {
  var n = Number(value)
  if (!isFinite(n)) return 1
  return Math.max(1, Math.min(100, Math.round(n)))
}

function normalizeScale(scale) {
  var n = parseFloat(String(scale || ""))
  if (!isFinite(n)) return ""
  return String(Math.round(n * 100) / 100)
}

function gcd(a, b) {
  while (b) {
    var remainder = a % b
    a = b
    b = remainder
  }
  return a
}

function cleanScale(scale, width, height) {
  var requested = Number(scale)
  var modeWidth = Number(width)
  var modeHeight = Number(height)
  if (!isFinite(requested) || !isFinite(modeWidth) || !isFinite(modeHeight)
      || requested <= 0 || modeWidth <= 0 || modeHeight <= 0) return ""

  var divisor = gcd(Math.round(modeWidth * 120), Math.round(modeHeight * 120))
  var scaleUnits = Math.round(requested * 120)
  if (scaleUnits > divisor) scaleUnits = divisor
  while (divisor % scaleUnits !== 0) scaleUnits++
  return normalizeScale(scaleUnits / 120)
}

function matchingScaleIndex(scales, currentScale, width, height) {
  var current = Number(currentScale)
  if (!Array.isArray(scales) || !isFinite(current)) return -1

  var bestIndex = -1
  var bestDistance = Infinity
  var normalizedCurrent = normalizeScale(current)
  for (var i = 0; i < scales.length; i++) {
    if (cleanScale(scales[i], width, height) !== normalizedCurrent) continue

    var distance = Math.abs(Number(scales[i]) - current)
    if (distance < bestDistance) {
      bestIndex = i
      bestDistance = distance
    }
  }
  return bestIndex
}

// The presets that differ on this screen, each as the label closest to the
// scale Hyprland really uses. `current`, the scale in effect, stays offered
// even past MIN_LOGICAL_WIDTH, so the control can show it.
function availableScales(scales, width, height, current) {
  if (!Array.isArray(scales) || Number(width) <= 0 || Number(height) <= 0) return scales || []

  var longSide = Math.max(Number(width), Number(height))
  var inEffect = normalizeScale(current)
  var byEffectiveScale = {}
  for (var i = 0; i < scales.length; i++) {
    var requested = Number(scales[i])
    var effective = Number(cleanScale(requested, width, height))

    if (!isFinite(requested) || !isFinite(effective)) continue
    if (i > 0 && longSide / effective < MIN_LOGICAL_WIDTH && normalizeScale(effective) !== inEffect) continue

    var key = normalizeScale(effective)
    var existing = byEffectiveScale[key]
    if (!existing || Math.abs(requested - effective) < existing.distance) {
      byEffectiveScale[key] = {
        value: String(scales[i]),
        index: i,
        distance: Math.abs(requested - effective)
      }
    }
  }

  return Object.keys(byEffectiveScale)
    .map(function(key) { return byEffectiveScale[key] })
    .sort(function(a, b) { return a.index - b.index })
    .map(function(candidate) { return candidate.value })
}

function parseDisplays(raw) {
  var displays = []
  try {
    displays = raw ? JSON.parse(String(raw)) : []
  } catch (e) {
    displays = []
  }
  if (!Array.isArray(displays)) displays = []

  var count = 0
  for (var i = 0; i < displays.length; i++) {
    if (displays[i] && displays[i].enabled) count++
  }

  return {
    displays: displays,
    enabledDisplayCount: count
  }
}

// karchy-settings-nightlight's status, or null when the text isn't one (the
// command is missing, or failed).
function parseNightLight(raw) {
  var status = null
  try {
    status = JSON.parse(String(raw || "").trim())
  } catch (e) {
    return null
  }
  if (!status || typeof status !== "object") return null
  return {
    installed: status.installed === true,
    on: status.on === true,
    until: String(status.until || "")
  }
}

// The line under the night light's name. The switch already shows on or off,
// so this says what a schedule will do next ("On until 07:00"); with no
// schedule there is nothing to add.
function nightLightLabel(on, until, tr) {
  var t = typeof tr === "function" ? tr : function(key, english) { return english }
  if (!until) return ""
  return on
    ? t("monitor.nightLightOnUntil", "On until %1").replace("%1", until)
    : t("monitor.nightLightOffUntil", "Off until %1").replace("%1", until)
}

// The text size command runs once at a time. A size chosen while it runs
// waits, the newest only, and this says what its end leaves to do: `pending`
// is the waiting size in px (-1 for none), `preview` the stop the slider
// shows meanwhile (-1 for none) and `live` the stop the shell's text is at.
// Gives the size to run next (-1 for none) and the stop to keep showing.
function textSizeAfterRun(pending, preview, live) {
  if (pending >= 0) return { run: pending, preview: preview }
  return { run: -1, preview: preview === live ? -1 : preview }
}

if (typeof module !== "undefined") {
  module.exports = {
    clampBrightness: clampBrightness,
    normalizeScale: normalizeScale,
    cleanScale: cleanScale,
    matchingScaleIndex: matchingScaleIndex,
    availableScales: availableScales,
    parseDisplays: parseDisplays,
    parseNightLight: parseNightLight,
    nightLightLabel: nightLightLabel,
    textSizeAfterRun: textSizeAfterRun
  }
}
