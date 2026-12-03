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
  id: root
  property alias text: header.text
  property string info: ""
  property alias trailing: trailingRow.data
  function focusInfo() { tip.forceActiveFocus() }
  // The action goes under the heading when both don't fit on one line (a
  // narrow window with large text), instead of pushing the page wider.
  // Judged by the room the page gives (its width), not the header's own
  // width, which a row too wide for the page would have stretched.
  readonly property bool stacked: trailingRow.implicitWidth > 0
    && (parent ? parent.width : width) < titleRow.implicitWidth + Style.spacing.md + trailingRow.implicitWidth
  Layout.fillWidth: true
  Layout.topMargin: Style.spacing.lg
  spacing: Style.spacing.lg

  PanelSeparator { Layout.fillWidth: true }
  GridLayout {
    Layout.fillWidth: true
    columns: root.stacked ? 1 : 2
    columnSpacing: Style.spacing.md
    rowSpacing: Style.spacing.md

    RowLayout {
      id: titleRow
      Layout.fillWidth: true
      spacing: Style.spacing.md

      PanelSectionHeader {
        id: header
        Layout.alignment: Qt.AlignVCenter
        font.capitalization: Font.AllUppercase
      }
      InfoTip {
        id: tip
        visible: root.info !== ""
        Layout.alignment: Qt.AlignVCenter
        subject: header.text
        text: root.info
      }
      Item { Layout.fillWidth: true; implicitHeight: 1 }
    }
    RowLayout {
      id: trailingRow
      spacing: Style.spacing.controlGap
      Layout.alignment: root.stacked ? Qt.AlignLeft | Qt.AlignVCenter : Qt.AlignRight | Qt.AlignVCenter
    }
  }
}
