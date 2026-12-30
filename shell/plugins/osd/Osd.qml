import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "OsdModel.js" as OsdModel

// The toast (D-386): what a key or a click just did, at the bottom of the
// screen for a moment, over everything and never in the way of a click. A
// level (volume, brightness) or one line of words. Nothing keeps it: what the
// person would want to find later is a notification instead.
Item {
  id: root

  property bool opened: false
  property string icon: Icons.glyph("audio.volume.high")
  property string message: ""
  property string iconKey: ""
  property int value: 0
  property int maxValue: 100
  property bool hasProgress: true
  // Muted: the bar dims and "Muted" stands for the number.
  property bool muted: false
  property int duration: 1200

  readonly property bool mediaOsd: iconKey.indexOf("media") === 0 || iconKey.indexOf("player") === 0

  // The card is built out of measured columns instead of fixed widths, so it
  // keeps exactly `pad` between border and content on every side whatever
  // glyph or message it carries. Messages grow with their text up to
  // `maxMessageWidth` and elide beyond it.
  readonly property int pad: Style.spacing.lg2
  readonly property int gap: Style.spacing.lg2
  // A glyph next to a message reads airier than it measures: the icon outline
  // and the letterforms both fall away from their ink extremes, so the space
  // between them opens up well past the nominal gap. Text takes two thirds of
  // it; the progress bar's hard edge keeps the full gap.
  readonly property int messageGap: Math.round(root.gap * 2 / 3)
  readonly property int barWidth: Style.size(142)
  readonly property int maxMessageWidth: root.mediaOsd ? Style.size(325) : Style.size(480)

  // Nerd Font glyphs draw well outside their monospace cell, so the icon
  // column is measured by ink rather than by advance width. Progress OSDs pin
  // it to the widest glyph the model can return, so the bar doesn't shift when
  // volume crosses an icon threshold.
  readonly property int iconInkWidth: Math.ceil(iconMetrics.tightBoundingRect.width)
  readonly property int iconWidth: root.hasProgress
    ? Math.max(root.iconInkWidth, Math.ceil(widestIconMetrics.tightBoundingRect.width))
    : root.iconInkWidth
  // Same idea for the readout: it is as wide as the longest percentage so the
  // digits don't jitter between 9% and 100%.
  readonly property int valueWidth: Math.ceil(Math.max(valueMetrics.advanceWidth, mutedMetrics.advanceWidth, messageMetrics.advanceWidth))
  readonly property int messageWidth: Math.min(Math.ceil(messageMetrics.advanceWidth), root.maxMessageWidth)
  readonly property int contentWidth: root.hasProgress
    ? root.iconWidth + root.gap + root.barWidth + root.gap + root.valueWidth
    : (root.message === "" ? root.iconWidth : root.iconWidth + root.messageGap + root.messageWidth)

  // For OsdCard, which draws the card here and on the lock screen.
  readonly property font iconFont: iconMetrics.font
  readonly property font messageFont: messageMetrics.font
  readonly property real iconInkX: iconMetrics.tightBoundingRect.x

  function iconFor(name, percent) {
    return Icons.resolve(OsdModel.iconFor(name, percent))
  }

  // audioSink: for a volume, the name of the output it belongs to, which
  // says whether that is headphones.
  function show(iconName, rawMessage, rawValue, rawMax, rawProgressText, rawDuration, audioSink) {
    // A keyboard brightness key: the display panel's slider follows it.
    if (iconName === "keyboard") Commons.KeyboardBrightness.changedElsewhere()
    var headphones = !!audioSink && Commons.AudioControl.isHeadphonesSink(String(audioSink))
    var next = OsdModel.stateForShow(iconName, rawMessage, rawValue, rawMax, rawProgressText, rawDuration, Commons.I18n.formatNumber, headphones)
    // Update before opening so a fresh OSD starts at its new value; only
    // subsequent updates while it remains open animate the progress bar.
    iconKey = next.iconKey
    maxValue = next.maxValue
    hasProgress = next.hasProgress
    value = next.value
    muted = next.muted
    message = next.muted ? Commons.I18n.t("audio.level.muted") : next.message
    icon = Icons.resolve(next.icon)
    duration = next.duration
    opened = true
    if (duration > 0) hideTimer.restart()
    else hideTimer.stop()
  }

  function open(payloadJson) {
    try {
      var p = JSON.parse(payloadJson || "{}")
      show(p.icon || "", p.message || "", p.value === undefined ? "" : String(p.value), p.max === undefined ? "100" : String(p.max), p.progressText || "", p.duration === undefined ? "" : String(p.duration), p.audioSink || "")
    } catch (e) {}
  }

  function close() { opened = false }

  Timer {
    id: hideTimer
    interval: root.duration
    onTriggered: root.opened = false
  }

  TextMetrics {
    id: messageMetrics
    font.family: Style.font.family
    font.bold: true
    font.pixelSize: Style.font.title
    text: root.message
  }

  TextMetrics {
    id: valueMetrics
    font: messageMetrics.font
    text: Commons.I18n.formatNumber(100) + "%"
  }

  TextMetrics {
    id: mutedMetrics
    font: messageMetrics.font
    text: Commons.I18n.t("audio.level.muted")
  }

  TextMetrics {
    id: iconMetrics
    font.family: Icons.family
    // The icon font fills its em, so display reads as large as the text
    // font's displayLarge glyphs did.
    font.pixelSize: Style.font.display
    text: root.icon
  }

  TextMetrics {
    id: widestIconMetrics
    font: iconMetrics.font
    text: Icons.glyph(OsdModel.widestIcon)
  }

  ShellIpc {
    target: "osd"
    function show(payloadJson: string): string {
      root.open(payloadJson)
      return "ok"
    }
    function close(): string { root.close(); return "ok" }
    function state(): string { return root.opened ? "open" : "closed" }
    function ping(): string { return "ok" }
  }

  OverlayWindow {
    id: panel
    shown: root.opened
    onMainDisplay: !OsdModel.followsFocus(root.iconKey)
    shownKeyboardFocus: WlrKeyboardFocus.None
    WlrLayershell.namespace: "karchy-osd"
    // Visual-only surface: keep the layer-shell input region empty so the OSD
    // never blocks clicks to the desktop below it.
    mask: Region {}

    OsdCard {
      osd: root
      anchors.horizontalCenter: parent.horizontalCenter
      anchors.bottom: parent.bottom
      anchors.bottomMargin: Style.spacing.osdBottomMargin
    }
  }
}
