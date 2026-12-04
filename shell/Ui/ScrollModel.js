.pragma library

// How far a wheel or touchpad event moves a list or page (Ui/WheelScroll,
// D-215), kept free of QML so tests/scroll-model.js can run it.
//
// The measure is the browser, where most scrolling happens and which the
// touchpad's scroll_factor (default/hypr/input.lua) is tuned for. Chromium
// moves 12 px for each unit of a touchpad's wl_pointer.axis value
// (kWheelDelta / kAxisValueScale, wayland_pointer.cc) and keeps moving after
// the fingers lift; Qt's Flickable moved 1 px for the same unit and stopped
// dead, so the same swipe went a twelfth as far in Settings as in Brave. Qt
// reports that same 12-fold number as a touchpad event's angleDelta, which is
// what `touchpad` takes.

// One notch of a mouse wheel in Qt's units.
var NOTCH = 120
// A notch moves three lines, as in Windows.
var LINES_PER_NOTCH = 3

// Momentum after a flick: the speed falls off as (v + DRAG) * e^(-DECAY t) - DRAG
// px/s, fitted to Brave's own (a flick's remaining distance fell to 0.41, 0.34
// and 0.25 of itself over successive 360 ms).
var DECAY = 1.6
var DRAG = 118
// Brave's flicks levelled off near 1900 px however fast the fingers went; this
// start speed gives the same.
var MAX_FLING = 3400
// Slower than this at lift-off is a placed stop, not a flick.
var MIN_FLING = 250
// Fingers that rested this long before lifting meant to stop (Chromium's
// kFlingStartTimeoutMs).
var REST_MS = 200
// The lift-off speed is read from the last few events, over at most this long.
var SAMPLE_COUNT = 4
var SAMPLE_MS = 120

// A slider, spin box or dropdown inside a page that scrolls takes the wheel
// only when it has the keyboard, or when the page hasn't scrolled for this
// long (D-322): a page being scrolled goes on scrolling as controls pass
// under the pointer, as in Windows' Settings and GNOME's, and a wheel turned
// over a control after a pause changes it. A touchpad's glide counts as
// scrolling until it stops. Firefox waits 1.5 s; a turn of the wheel's
// notches comes well under 0.2 s apart.
var CONTROL_PAUSE_MS = 800

function controlTakesWheel(focused, sinceScrollMs) {
  return focused === true || !(sinceScrollMs < CONTROL_PAUSE_MS)
}

// The steps a control takes for a turn of the wheel: one a notch (120 of
// angleDelta), the turn added up over its events, since a touchpad or a
// high-resolution wheel sends a notch in pieces. `rest` is what was left over
// from the events before; a turn the other way starts again from nothing.
// { steps: whole notches, positive up, rest: left over for the next event }
function notches(rest, angleDelta) {
  var total = (rest * angleDelta < 0 ? 0 : rest) + angleDelta
  var steps = Math.trunc(total / NOTCH) || 0
  return { steps: steps, rest: total - steps * NOTCH }
}

// Pixels a touchpad event moves the content: positive scrolls back (up).
function touchpad(angleDelta) {
  return angleDelta
}

// Pixels a wheel event moves the content, for lines of `line` px.
function wheel(angleDelta, line) {
  return angleDelta / NOTCH * LINES_PER_NOTCH * line
}

function clamp(position, min, max) {
  return Math.max(min, Math.min(position, Math.max(min, max)))
}

// The lift-off speed in px/s from the swipe's events, oldest first, each
// { t: ms, d: px }, with `now` the time the fingers lifted. 0 when it was no
// flick.
function flingVelocity(samples, now) {
  if (!samples || samples.length < 2) return 0
  var last = samples[samples.length - 1]
  if (now - last.t > REST_MS) return 0
  var first = samples.length - 1
  while (first > 0 && samples.length - first < SAMPLE_COUNT && last.t - samples[first - 1].t <= SAMPLE_MS) first--
  var elapsed = last.t - samples[first].t
  if (first === samples.length - 1 || elapsed <= 0) return 0
  // The first event's own movement happened before its time: count what came after.
  var moved = 0
  for (var i = first + 1; i < samples.length; i++) moved += samples[i].d
  var velocity = moved / elapsed * 1000
  if (Math.abs(velocity) < MIN_FLING) return 0
  return Math.max(-MAX_FLING, Math.min(velocity, MAX_FLING))
}

// How long a flick of that speed keeps moving, in seconds.
function flingDuration(velocity) {
  var v = Math.abs(velocity)
  return v > 0 ? Math.log((v + DRAG) / DRAG) / DECAY : 0
}

// How far it has moved `seconds` after lift-off, with the velocity's sign.
function flingDistance(velocity, seconds) {
  var v = Math.abs(velocity)
  var t = Math.max(0, Math.min(seconds, flingDuration(v)))
  var d = (v + DRAG) * (1 - Math.exp(-DECAY * t)) / DECAY - DRAG * t
  return velocity < 0 ? -d : d
}
