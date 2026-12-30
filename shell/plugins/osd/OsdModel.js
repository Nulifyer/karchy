function clamp(value, min, max) {
  return Math.max(min, Math.min(max, value))
}

// Icons are names from default/karchy/icons.json; Osd.qml draws them with
// Icons.resolve, which also passes through a glyph a caller sent as is.
//
// The widest icon `iconFor` can return. The progress OSD sizes its icon
// column to it so the bar keeps its place as the icon changes.
var widestIcon = "audio.volume.high"

// `headphones`: the output whose volume this is plays through headphones
// (the payload's audioSink), so an audible level shows them, as the bar does.
function iconFor(name, percent, headphones) {
  var n = String(name || "").toLowerCase()
  if (n === "volume-muted" || n === "volume-mute" || n === "muted" || n === "mute") return "audio.volume.muted"
  if (headphones && (n === "volume-low" || n === "volume-medium" || n === "volume-high" || n === "volume")) return "audio.headphones"
  if (n === "volume-low") return "audio.volume.low"
  if (n === "volume-medium") return "audio.volume.medium"
  if (n === "volume-high" || n === "volume") return "audio.volume.high"
  if (n === "microphone-muted" || n === "microphone-off" || n === "mic-muted" || n === "mic-off") return "audio.mic.muted"
  if (n === "microphone" || n === "mic") return "audio.mic"
  if (n === "camera-off") return "audio.camera.off"
  if (n === "camera" || n === "webcam") return "audio.camera"
  if (n === "keyboard") return "input.keyboard"
  if (n === "brightness" || n === "display") return "display"
  if (n === "touchpad") return "input.trackpad"
  if (n === "touch" || n === "touchscreen") return "input.touch"
  if (n === "reboot" || n === "restart") return "system.reboot"
  if (n === "shutdown" || n === "power" || n === "poweroff") return "system.power"
  if (n === "logout" || n === "sign-out" || n === "leave") return "system.logout"
  if (n === "media" || n === "player") return "media.music"
  if (n === "media-source" || n === "player-source") return "media.music"
  if (n === "media-play" || n === "player-play") return "media.play"
  if (n === "media-pause" || n === "player-pause") return "media.pause"
  if (n === "media-next" || n === "player-next") return "media.next"
  if (n === "media-previous" || n === "player-previous") return "media.previous"
  if (n.length > 0) return name
  if (percent <= 0) return "audio.volume.muted"
  if (percent <= 33) return "audio.volume.low"
  if (percent <= 66) return "audio.volume.medium"
  return "audio.volume.high"
}

// Where the OSD shows (D-251): on the main display, as Windows shows volume,
// except what belongs to the display or window in use: a brightness change
// (the brightness keys step the focused display) and an app launching.
function followsFocus(iconKey) {
  var n = String(iconKey || "").toLowerCase()
  return n === "brightness" || n === "display" || n === "app.launch"
}

// A level shown for something muted: the keys send the speaker's or the
// microphone's muted icon with the level it will come back at.
function isMuted(iconName) {
  var icon = iconFor(iconName, 0)
  return String(iconName || "") !== "" && (icon === "audio.volume.muted" || icon === "audio.mic.muted")
}

// How long a toast stays, in ms: a level the usual 1.2 s, words as long as
// they take to read, up to 5 s.
function defaultDuration(message, hasProgress) {
  if (hasProgress) return 1200
  return clamp(800 + String(message || "").length * 60, 1200, 5000)
}

// fmt(value) writes the percentage in the display language; QML passes
// I18n.formatNumber, and without it the digits stay as they are.
function stateForShow(iconName, rawMessage, rawValue, rawMax, rawProgressText, rawDuration, fmt, headphones) {
  var number = typeof fmt === "function" ? fmt : function(v) { return String(v) }
  var maxValue = Math.max(1, parseInt(rawMax || "100", 10))
  var parsedValue = parseInt(rawValue || "0", 10)
  var hasProgress = rawValue !== "" && !isNaN(parsedValue) && rawMessage === ""
  var value = hasProgress ? clamp(parsedValue, 0, maxValue) : 0
  var percent = hasProgress ? Math.round(value * 100 / maxValue) : -1
  var usual = defaultDuration(rawMessage, hasProgress)
  var parsedDuration = parseInt(rawDuration || String(usual), 10)

  return {
    iconKey: String(iconName || "").toLowerCase(),
    maxValue: maxValue,
    hasProgress: hasProgress,
    value: value,
    muted: hasProgress && isMuted(iconName),
    message: String(rawMessage || (hasProgress ? (rawProgressText || number(percent) + "%") : "")),
    icon: iconFor(iconName, percent, headphones),
    duration: isNaN(parsedDuration) ? usual : Math.max(0, parsedDuration)
  }
}

if (typeof module !== "undefined") {
  module.exports = {
    widestIcon: widestIcon,
    iconFor: iconFor,
    isMuted: isMuted,
    defaultDuration: defaultDuration,
    stateForShow: stateForShow,
    followsFocus: followsFocus
  }
}
