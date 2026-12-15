import QtQuick
import qs.Commons
import qs.Commons as Commons

// Where dragged files would land: an accent edge and fill over the folder
// under the pointer, so it shows on a selected row as on any other. `whole`
// is the folder that is open: its edge alone, or every file in it would look
// selected.
Rectangle {
  property bool whole: false
  radius: Style.radius.control
  color: whole ? "transparent" : Style.selectedAccentFill
  border.width: Style.border.surface
  border.color: Commons.Color.accent
}
