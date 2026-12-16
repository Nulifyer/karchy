import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons

// The label beside a control. One width for every page, so controls line up
// as you move between sections, and a control's height, so a row that shows
// only text keeps the pitch of the rows around it.
//
// Where the form puts its labels above their controls (its grid has one
// column on a narrow page, or the label spans the grid), the label is its
// text's height with room over it: nearer its own control than the one
// above, so each label reads with what it names.
Text {
  readonly property bool above: parent !== null && parent.columns !== undefined
    && (parent.columns === 1 || (Layout.columnSpan > 1 && Layout.columnSpan >= parent.columns))

  Layout.preferredWidth: Style.spacing.formLabelWidth
  Layout.minimumHeight: above ? 0 : Style.spacing.controlHeight
  Layout.topMargin: above ? Style.spacing.lg : 0
  Layout.alignment: Qt.AlignVCenter
  verticalAlignment: Text.AlignVCenter
  color: Commons.Color.foreground
  font.family: Style.font.family
  font.pixelSize: Style.font.body
  elide: Text.ElideRight
}
