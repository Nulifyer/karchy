// Whether a notification reaches the screen, and where the deck sits. Pure
// functions over a snapshot row (Store.snapshot).
.pragma library
.import "Security.js" as Security

var CRITICAL = 2

// Karchy's own and bare notify-send's critical alerts get through Do not
// disturb, and karchy's own sent with --priority (a due reminder, a question
// that answers itself). Critical alone is not enough: chat apps send critical
// to force visibility, under their own app name.
function bypassesQuiet(row) {
  var app = String((row && row.app) || "")
  if (app === "karchy-action" && row.priority === true) return true
  return (app === "karchy-action" || app === "notify-send") && Number(row.urgency) === CRITICAL
}

// The buttons a card offers, in the order it draws them and the number keys
// count them: copying each code it found, then a Karchy sender's --action
// buttons, then the sender's own actions. A code's label is left to the card,
// which translates it.
function deeds(row, senderActions) {
  var out = []
  var codes = String((row && (row.codes || row.code)) || "").split(" ")
  for (var c = 0; c < codes.length; c++)
    if (codes[c]) out.push({ kind: "code", value: codes[c], label: "" })
  var exec = Security.parseExecActions(row && row.execActions) || []
  for (var e = 0; e < exec.length; e++)
    out.push({ kind: "exec", value: e, label: exec[e].label })
  var actions = senderActions || []
  for (var i = 0; i < actions.length; i++)
    out.push({ kind: "action", value: String(actions[i].id), label: String(actions[i].text || "") })
  return out
}

// Nobody looks back at these (the `transient` hint, or an unnamed sender), so
// quiet drops them rather than holding them.
function isEphemeral(row) {
  if (row && row.transient === true) return true
  return String((row && row.app) || "") === "notify-send"
}

// Whether one that got no popup is kept (history, and the panel where it
// waits). Nobody looks back at an ephemeral one, with one exception: what the
// screensaver held back (`away`) and was sent to stay until dismissed
// (`stays`: a script's own alert) is why the person was told at all, and
// they were not there to see it.
function recorded(row, away, stays) {
  if (!isEphemeral(row)) return true
  return away === true && stays === true && row.transient !== true
}

var LOW = 0

// Karchy's own and bare notify-send: no app to name or to set a rule for.
function isSystem(row) {
  var app = String((row && row.app) || "")
  return app === "" || app === "notify-send" || app === "karchy-action"
}

// Why a notification gets no popup, or "" when it gets one. `mode` is the
// sender's setting: "priority", "silent", "off", or anything else for Allow.
//   blocked   its app is turned off: it is dropped
//   silenced  Do not disturb is on
//   muted     its app is set to Silent
//   low       it came with a low urgency (an app's own "no need to look")
// A verification code always shows: it was asked for a moment ago and expires
// in minutes. Critical gets past an app's Silent setting and its own low
// urgency, but not past Do not disturb: chat apps send critical to force
// visibility (bypassesQuiet has the ones that do pass). An app the person set
// to Priority (Windows' priority notifications) gets past Do not disturb and is
// otherwise Allow.
function verdict(row, doNotDisturb, mode) {
  if (mode === "off") return "blocked"
  if (String((row && row.code) || "")) return ""
  if (bypassesQuiet(row)) return ""
  if (doNotDisturb && mode !== "priority") return "silenced"
  if (Number(row && row.urgency) === CRITICAL) return ""
  if (mode === "silent") return "muted"
  // A script's low one still shows: no app of its name lists it as silent.
  if (Number(row && row.urgency) === LOW && !isSystem(row)) return "low"
  return ""
}

// Whether a notification that closed for `reason` waits in the notifications
// panel: nobody answered it (its popup timed out, or it got none), and it is
// worth looking back at.
var UNANSWERED = ["expired", "silenced", "muted", "low"]
function waits(row, reason) {
  if (UNANSWERED.indexOf(String(reason)) < 0) return false
  if (!row || row.transient === true) return false
  if (isSystem(row) && Number(row.urgency) === LOW) return false
  return true
}

// The panel's Silent section: no popup by the app's choice or the user's.
function silent(reason) {
  return reason === "muted" || reason === "low"
}

// A summary that opens with its own glyph (one code point, then two spaces,
// as in "<bell>  Silenced") already carries its mark, so the card drops the
// icon slot.

function summaryStartsWithGlyph(summary) {
  var text = String(summary || "").replace(/^\s+/, "")
  if (!text) return false
  var offset = 1
  var first = text.charCodeAt(0)
  if (first >= 0xd800 && first <= 0xdbff && text.length > 1) offset = 2
  var spaces = 0
  while (offset < text.length && text.charAt(offset) === " ") {
    spaces++
    offset++
  }
  return spaces >= 2
}

// The bar's thickness on one screen (a notch can thicken it on one only), 0
// when hidden, the default when there is no bar.
function barThickness(bar, screenName, defaultBarSize) {
  if (!bar) return Number(defaultBarSize) || 0
  if (bar.barHidden) return 0
  var size = Number(typeof bar.barSizeFor === "function" ? bar.barSizeFor(screenName) : bar.barSize)
  if (!isFinite(size) || size <= 0) size = Number(defaultBarSize) || 0
  return Math.max(0, size)
}

// Windows' "Turn on do not disturb automatically" (D-295): why Do not
// disturb is on by itself now, or "". `rules` is { game, fullscreen }, each
// on unless false; `state` says what Hyprland shows:
//   activeGame        the window with the keyboard is a game (the `game` tag)
//   activeFullscreen  the window with the keyboard is in full screen
//   mainFullscreen    a window is in full screen on the display the cards
//                     show on, where they would cover it
// A game in full screen is a game, so the reason names the game first.
function autoQuiet(rules, state) {
  var r = rules || {}, s = state || {}
  if (r.game !== false && s.activeGame === true) return "game"
  if (r.fullscreen !== false && (s.activeFullscreen === true || s.mainFullscreen === true)) return "fullscreen"
  return ""
}

// Whether the automatic Do not disturb holds for `reason`, when the person
// turned it off by hand while `liftedFor` held it (D-295): off stays off
// for that reason only, so a full-screen app after a game, or a game after
// a full-screen app, turns it on again.
function autoQuietHolds(reason, liftedFor) {
  var r = String(reason || "")
  return r !== "" && r !== String(liftedFor || "")
}

// Whether a window, as Hyprland lists it, carries the `game` tag
// (default/hypr/games.lua). A tag set by a dispatcher is listed with a "*".
function isGame(ipc) {
  var tags = ipc && ipc.tags
  if (!tags || typeof tags.length !== "number") return false
  for (var i = 0; i < tags.length; i++)
    if (String(tags[i]).replace(/\*$/, "") === "game") return true
  return false
}

// Where the cards pop up (D-296): a corner of the main display.
var CORNERS = ["top-right", "top-left", "bottom-right", "bottom-left"]
function corner(value) {
  return CORNERS.indexOf(String(value)) >= 0 ? String(value) : "top-right"
}

// The deck hangs from one corner, so it clears the bar only on the two edges
// that corner touches. Every edge's margin is given; the surface uses its
// corner's two.
function deckMargins(barPosition, thickness, gap) {
  var position = String(barPosition || "top")
  var edge = Number(gap)
  if (!isFinite(edge)) edge = 0
  var bar = Number(thickness)
  if (!isFinite(bar)) bar = 0
  return {
    top: (position === "top" ? bar : 0) + edge,
    bottom: (position === "bottom" ? bar : 0) + edge,
    left: (position === "left" ? bar : 0) + edge,
    right: (position === "right" ? bar : 0) + edge
  }
}
