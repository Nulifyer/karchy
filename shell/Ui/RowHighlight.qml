import QtQuick
import qs.Commons
import qs.Commons as Commons

// How a row (or a tile of a grid) of a window's list shows its states, each
// with a cue of its own, so any of them can be true at once:
//
//   hovered    the hover fill; on a selected row the hover outline, since the
//              row already has the stronger fill
//   selected   the selected fill, and the SelectionMark at the leading edge
//   cursor     the FocusRing, while the keyboard moves it
//
//   RowHighlight {
//     selected: row.selected
//     hovered: rowMouse.containsMouse
//     cursor: list.activeFocus && row.ListView.isCurrentItem
//     control: list
//   }
//
// It stands under the row's text and over anything that colours part of the
// row (Task manager's heat map), which would otherwise cut through the fill
// and the ring. Leave the mark its room: `Style.spacing.rowPaddingX` before
// the row's content. `mark: false` is for a list where many are selected at
// once. The list reports its keys and its pointer to InputMode, as FocusRing's
// `walked` asks.
Rectangle {
  id: root

  property bool selected: false
  property bool hovered: false
  property bool cursor: false
  property Item control: parent
  property bool mark: true
  property color selectedFill: Style.selectedFill
  readonly property alias ringed: ring.visible

  anchors.fill: parent
  radius: Style.radius.control
  color: selected ? selectedFill : hovered ? Style.hoverFill : "transparent"
  border.width: selected && hovered ? Math.max(1, Style.hoverBorderWidth) : 0
  border.color: Style.hoverBorderColor

  SelectionMark { shown: root.selected && root.mark }
  FocusRing { id: ring; shown: root.cursor; control: root.control; walked: true }
}
