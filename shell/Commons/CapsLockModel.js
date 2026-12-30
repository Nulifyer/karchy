// Whether Caps Lock and Num Lock are on (Commons/CapsLock.qml).
// Plain JavaScript, tested by tests/caps-lock.js.

// From `hyprctl devices -j`: { capsLock, numLock } of the keyboard Hyprland calls main
// (the one typed on last), else whether any keyboard has them on. null when
// the answer names no keyboard, so the state is left as it was.
function fromDevices(text) {
  var data
  try { data = JSON.parse(text) } catch (e) { return null }
  var keyboards = data && Array.isArray(data.keyboards) ? data.keyboards : []
  if (keyboards.length === 0) return null
  var any = { capsLock: false, numLock: false }
  for (var i = 0; i < keyboards.length; i++) {
    var keyboard = keyboards[i] || {}
    if (keyboard.main === true) return { capsLock: keyboard.capsLock === true, numLock: keyboard.numLock === true }
    if (keyboard.capsLock === true) any.capsLock = true
    if (keyboard.numLock === true) any.numLock = true
  }
  return any
}

// What changed between two answers: the toasts to show, in order.
function changes(before, now) {
  var out = []
  if (before && now && before.capsLock !== now.capsLock) out.push({ key: "caps", on: now.capsLock })
  if (before && now && before.numLock !== now.numLock) out.push({ key: "num", on: now.numLock })
  return out
}

// From a typed character: a letter that comes out upper case with no Shift
// held means Caps Lock is on, a lower-case one that it is off. null for
// anything else (Shift held, a shortcut, a digit or a sign, more than one
// character), which says nothing about it.
function fromTyped(text, shift, shortcut) {
  if (shift || shortcut || typeof text !== "string" || text.length !== 1) return null
  var upper = text.toUpperCase()
  var lower = text.toLowerCase()
  // A letter with one of each case (ß has no single upper case).
  if (upper === lower || upper.length !== 1 || lower.length !== 1) return null
  return text === upper
}

if (typeof module !== "undefined") {
  module.exports = { fromDevices: fromDevices, changes: changes, fromTyped: fromTyped }
}
