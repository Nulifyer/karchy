import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons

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
// middle); on a narrow page it takes a second line first. Where the row
// has no room for the value beside its buttons (a narrow page, three
// buttons), the buttons go on a line of their own under the value.
GridLayout {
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

  // The buttons leave the value less than a short word's room.
  readonly property bool stacked: width > 0 && actionRow.implicitWidth > 0
    && actionRow.implicitWidth + columnSpacing + Math.min(Math.ceil(valueText.implicitWidth), Style.space(96)) > width

  Layout.fillWidth: true
  Layout.minimumHeight: Style.spacing.controlHeight
  columns: stacked ? 1 : 2
  columnSpacing: Style.spacing.xxl
  rowSpacing: Style.spacing.md

  RowLayout {
    Layout.fillWidth: true
    Layout.minimumHeight: Style.spacing.controlHeight
    spacing: Style.spacing.sm

    Text {
      id: valueText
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
