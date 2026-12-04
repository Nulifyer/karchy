import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons

// A row that names a thing at its start and has the thing's value or control
// at its end, as Windows' settings rows do: inside a card or a section that
// has no label column of its own.
//
//   LabelRow {
//     label: "Who can use it"
//     Dropdown { showLabel: false; … }
//   }
//
// `info` puts an (i) after the name. A switch in a form is a `SettingRow`,
// and a name beside a control in a form's label column a `SettingsLabel`.
RowLayout {
  id: root

  property string label: ""
  property string info: ""

  Layout.fillWidth: true
  spacing: Style.spacing.lg

  Text {
    // Its own width, on more lines where the row is narrow.
    Layout.fillWidth: true
    Layout.maximumWidth: Math.ceil(implicitWidth)
    Layout.alignment: Qt.AlignVCenter
    textFormat: Text.PlainText
    text: root.label
    color: root.enabled ? Commons.Color.foreground : Commons.Color.textDisabled
    font.family: Style.font.family
    font.pixelSize: Style.font.body
    wrapMode: Text.Wrap
  }
  InfoTip {
    visible: root.info !== ""
    Layout.alignment: Qt.AlignVCenter
    subject: root.label
    text: root.info
  }
  // What the row is given stands after this, at its end.
  Item { Layout.fillWidth: true; implicitHeight: 1 }
}
