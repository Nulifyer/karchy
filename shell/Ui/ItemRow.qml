import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons

// One item of a list on a window page, where the item is a thing and not a
// setting: a share that is kept mounted, a printer that was found. Its name,
// a line about it under the name, and what can be done with it at the row's
// end.
//
//   ItemRow {
//     name: "media"
//     status: "on nas · connected"         // beside the name: how it stands
//     detail: "1.2 TB used of 4 TB · /mnt/media"
//     Button { text: "Open" }
//   }
//
// `leading` is what stands before the name (an icon, an account's picture).
// `warning` draws the line that says how the item stands in the warning
// colour: `status`, or `detail` where there is no status. The name is cut
// short where the row is narrow; the detail wraps.
//
// A row that opens is an `ExpanderRow`, which holds one of these. A name
// beside a control in a card is a `LabelRow`, a switch a `SettingRow`.
RowLayout {
  id: root

  property string name: ""
  property string status: ""
  property string detail: ""
  property bool warning: false
  property alias leading: leadingSlot.data

  Layout.fillWidth: true
  spacing: Style.spacing.lg

  RowLayout {
    id: leadingSlot
    visible: visibleChildren.length > 0
    Layout.alignment: Qt.AlignVCenter
    spacing: 0
  }

  ColumnLayout {
    Layout.fillWidth: true
    Layout.alignment: Qt.AlignVCenter
    spacing: Style.spacing.xxs

    RowLayout {
      Layout.fillWidth: true
      spacing: Style.spacing.lg
      Text {
        // The whole line where it stands alone; beside a status, no wider
        // than a name is, so the status keeps its place.
        Layout.fillWidth: root.status === ""
        Layout.maximumWidth: root.status === "" ? Number.POSITIVE_INFINITY : Style.space(260)
        textFormat: Text.PlainText
        text: root.name
        color: Commons.Color.foreground
        font.family: Style.font.family
        font.pixelSize: Style.font.body
        font.bold: true
        elide: Text.ElideRight
      }
      Text {
        visible: root.status !== ""
        Layout.fillWidth: true
        textFormat: Text.PlainText
        text: root.status
        color: root.warning ? Commons.Color.status.warning : Commons.Color.textSecondary
        font.family: Style.font.family
        font.pixelSize: Style.font.bodySmall
        elide: Text.ElideRight
      }
    }
    Text {
      visible: root.detail !== ""
      Layout.fillWidth: true
      textFormat: Text.PlainText
      text: root.detail
      color: root.warning && root.status === "" ? Commons.Color.status.warning : Commons.Color.textSecondary
      font.family: Style.font.family
      font.pixelSize: Style.font.bodySmall
      font.features: { "tnum": 1 }
      wrapMode: Text.Wrap
    }
  }
  // What the row is given stands after this, at its end.
}
