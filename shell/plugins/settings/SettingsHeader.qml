import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Ui

// A section heading inside a page, in the bar panels' style ("OUTPUT",
// "TEXT SIZE"): small caps, after a separator. `info` puts an (i) right
// after the heading for what people read once about the section; `trailing`
// holds the section's own action at the end of the line (Join hidden
// network…), as Section's does.
ColumnLayout {
  property alias text: header.text
  property string info: ""
  property alias trailing: trailingRow.data
  function focusInfo() { tip.forceActiveFocus() }
  Layout.fillWidth: true
  Layout.topMargin: Style.spacing.lg
  spacing: Style.spacing.lg

  PanelSeparator { Layout.fillWidth: true }
  RowLayout {
    Layout.fillWidth: true
    spacing: Style.spacing.md

    PanelSectionHeader {
      id: header
      Layout.alignment: Qt.AlignVCenter
      font.capitalization: Font.AllUppercase
    }
    InfoTip {
      id: tip
      visible: parent.parent.info !== ""
      Layout.alignment: Qt.AlignVCenter
      subject: header.text
      text: parent.parent.info
    }
    Item { Layout.fillWidth: true; implicitHeight: 1 }
    RowLayout {
      id: trailingRow
      spacing: Style.spacing.controlGap
      Layout.alignment: Qt.AlignVCenter
    }
  }
}
