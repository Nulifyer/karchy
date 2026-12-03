import QtQuick
import qs.Commons
import qs.Commons as Commons

// The mark beside a selected item, as Windows 11 draws it in its lists and
// Settings' navigation: a short accent bar at the item's leading edge. It is
// the selection's second cue besides the selected fill, and it stays when the
// pointer or the keyboard cursor is on the item (whose hover fill then hides
// the selected one). Drop it into the item and bind `shown`.
Rectangle {
  property bool shown: false

  visible: shown
  width: Math.max(2, Style.space(3))
  height: Math.max(Style.space(10), Math.min(Style.space(16), parent ? parent.height - Style.space(12) : 0))
  radius: width / 2
  // Clear of the focus ring, which is drawn inside the item's edge.
  readonly property real inset: Style.focusBorderWidth + Style.space(2)
  x: LayoutMirroring.enabled && parent ? parent.width - width - inset : inset
  anchors.verticalCenter: parent ? parent.verticalCenter : undefined
  z: 50
  color: Commons.Color.accentMark
}
