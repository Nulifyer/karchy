import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons

// The line under a form field: its rule or format (`hint`) in the quiet
// text colour, replaced by what is wrong with the value (`error`) once the
// person tries to save. The line keeps its height while the field shows,
// even when there is nothing to say, so an error that comes or goes never
// moves the buttons under the pointer.
Text {
  id: root

  property string hint: ""
  property string error: ""

  Layout.fillWidth: true
  Layout.minimumHeight: line.implicitHeight
  textFormat: Text.PlainText
  wrapMode: Text.Wrap
  text: root.error !== "" ? root.error : root.hint
  color: root.error !== "" ? Commons.Color.status.error : Commons.Color.textSecondary
  font.family: Style.font.family
  font.pixelSize: Style.font.bodySmall
  Accessible.role: root.error !== "" ? Accessible.AlertMessage : Accessible.StaticText

  Text {
    id: line
    visible: false
    text: " "
    font: root.font
  }
}
