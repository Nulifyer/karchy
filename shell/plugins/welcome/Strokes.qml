import QtQuick
import qs.Commons
import qs.Commons as Commons

// Lines of text in a picture, drawn as bars: one per width in `lines`
// (each a part of `span`).
Column {
  id: strokes
  property var lines: [0.7, 0.5, 0.6]
  property real span: 60
  property real k: 1
  spacing: Math.max(2, Math.round(Style.spacing.md * k))
  Repeater {
    model: strokes.lines
    Rectangle {
      required property var modelData
      width: Math.round(strokes.span * modelData)
      height: Math.max(2, Math.round(Style.size(4) * strokes.k))
      radius: height / 2
      color: Util.alpha(Commons.Color.foreground, Style.opacity.ring)
    }
  }
}
