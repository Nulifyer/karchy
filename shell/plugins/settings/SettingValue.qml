import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// A setting shown as its value, with the buttons that change it at the end of
// the row, where the dropdowns above and below end (as Windows' settings rows
// put their buttons). It goes in a page's control column, beside its
// SettingsLabel, so every such row on every page has one shape:
//
//   SettingsLabel { text: "Last synced" }
//   SettingValue {
//     value: "7 minutes ago"
//     Button { focusable: true; bordered: true; text: "Sync now" }
//   }
//
// `info` puts an (i) right after the value for what people read once.
// `elide` is how a value too long for the row is cut (a file name: in the
// middle); on a narrow page it takes a second line first.
RowLayout {
  id: row

  property string value: ""
  property string info: ""
  property string subject: ""
  property int elide: Text.ElideRight
  property color valueColor: Commons.Color.textSecondary
  default property alias actions: actionRow.data
  // Every button here is at least this wide, so the buttons of the rows
  // above and below line up at both edges ("Change…", "Reset…", "Set up…").
  property real actionWidth: Style.spacing.rowButtonWidth

  Layout.fillWidth: true
  Layout.minimumHeight: Style.spacing.controlHeight
  spacing: Style.spacing.xxl

  RowLayout {
    Layout.fillWidth: true
    spacing: Style.spacing.sm

    Text {
      Layout.fillWidth: true
      Layout.maximumWidth: Math.ceil(implicitWidth)
      textFormat: Text.PlainText
      text: row.value
      color: row.valueColor
      font.family: Style.font.family
      font.pixelSize: Style.font.body
      wrapMode: row.width < Style.spacing.formWide ? Text.Wrap : Text.NoWrap
      maximumLineCount: row.width < Style.spacing.formWide ? 2 : 1
      elide: row.elide
    }
    InfoTip {
      visible: row.info !== ""
      subject: row.subject
      text: row.info
    }
    Item { Layout.fillWidth: true; implicitHeight: 1 }
  }

  RowLayout {
    id: actionRow
    spacing: Style.spacing.controlGap
    onChildrenChanged: {
      for (var i = 0; i < children.length; i++) children[i].Layout.minimumWidth = row.actionWidth
    }
  }
}
