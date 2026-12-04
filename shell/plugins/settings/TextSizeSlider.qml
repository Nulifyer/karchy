import Quickshell
import Quickshell.Io
import QtQuick
import qs.Commons
import qs.Ui

// The desktop's text size, on Settings › Fonts and Settings › Accessibility
// (D-218, D-341): a slider over the sizes, as the display panel on the bar
// has it and as Windows sets text size. The size shows while it is dragged; it
// is set when the slider is let go and at each key step, since the whole
// desktop lays its text out again (`karchy display text size`).
PageSlider {
  id: root

  readonly property var stops: [9, 10, 11, 12, 14, 16, 20]
  // A size is being set: the page keeps itself loaded meanwhile (D-192).
  readonly property bool running: setProc.running

  // The stop nearest a size: one set from a terminal may lie between two.
  function nearestStop(px) {
    var best = 0
    for (var i = 1; i < stops.length; i++)
      if (Math.abs(stops[i] - px) < Math.abs(stops[best] - px)) best = i
    return best
  }

  // The size just chosen, until the desktop has taken it: the slider stays
  // where it was put. -1 while none is on its way.
  property int pending: -1
  readonly property int index: pending >= 0 ? pending : nearestStop(Style.font.baseSize)
  readonly property int px: dragging ? stops[Math.round(liveValue)] : pending >= 0 ? stops[pending] : Style.font.baseSize

  // One change at a time: a step made while one is being set goes next.
  function choose(wanted) {
    if (wanted === root.index) return
    root.pending = wanted
    if (!setProc.running) root.send()
  }

  function send() {
    setProc.sent = root.pending
    setProc.command = ["karchy-display-text-size", String(root.stops[root.pending])]
    setProc.running = true
  }

  Process {
    id: setProc
    property int sent: -1
    onExited: function(exitCode) {
      if (root.pending >= 0 && root.pending !== sent && exitCode === 0) root.send()
      // Refused, or the size was already this one: the slider shows what is so.
      else if (exitCode !== 0 || root.nearestStop(Style.font.baseSize) === root.pending) root.pending = -1
    }
  }

  Connections {
    target: Style
    function onFontBaseSizeChanged() {
      if (root.nearestStop(Style.font.baseSize) === root.pending) root.pending = -1
    }
  }

  accessibleName: I18n.tn("accessibility.textSizeName", root.px).arg(I18n.formatNumber(root.px))
  minimum: 0
  maximum: root.stops.length - 1
  step: 1
  integer: true
  tickCount: root.stops.length
  value: root.index
  onReleased: function(v) { root.choose(Math.round(v)) }
  valueText: root.px + " px"
}
