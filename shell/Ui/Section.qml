import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons

// A part of a window page: a rule, a small-caps heading, then its content,
// with no box around it. Every page of Settings and of the Updates, VMs and
// Containers windows is built from these (D-114, D-306), and it is the only
// heading a window page has; `Card` is for one item among like items (a
// disk, a key, a connection), not for a part of a page. The heading's text
// is a `PanelSectionHeader`, which a bar panel uses by itself and a window
// only as the caption of a list or of a table's column.
//
//   Section {
//     title: "Night light"
//     titleTo: "0.2.0"                     // "karchy 0.1.0 → 0.2.0": what it becomes
//     subtitle: "On until 07:00"          // status, or what the choice costs
//     info: "…"                            // read once, behind an (i)
//     trailing: ToggleSwitch { … }         // at the end of the heading line
//     GridLayout { … }
//   }
//
// Its children stack in a column, one step (`spacing.lg`) under the heading
// in every section (D-330). With no title it is a rule and its content: a
// group that needs no name (a page's closing actions).
//
// Where the page is too narrow for the title and the trailing controls on
// one line, the controls go on a line of their own under the title, as a
// PageHeader's do, and onto a second line where one doesn't hold them
// (WrapRow).
ColumnLayout {
  id: root

  property string title: ""
  // What the titled thing becomes, after an arrow: a release and the next.
  // The arrow is an icon, so it looks the same in every text font.
  property string titleTo: ""
  property string subtitle: ""
  property string info: ""
  default property alias content: body.data
  property alias trailing: trailingRow.data
  // The gap between the section's own children: the gap between a form's
  // rows, so rows keep one pitch whether a grid or the section stacks them.
  property int contentSpacing: Style.spacing.md

  // The keyboard on the (i), for a section a page opens at.
  function focusInfo() { infoTip.forceActiveFocus() }

  Layout.fillWidth: true
  Layout.topMargin: Style.spacing.lg
  spacing: Style.spacing.lg

  PanelSeparator { Layout.fillWidth: true }

  // The whole title, with its arrow and what it becomes, and the (i).
  readonly property real titleWidth: header.implicitWidth
    + (root.titleTo !== "" ? headerArrow.implicitWidth + headerTo.implicitWidth + 2 * Style.spacing.md : 0)
    + (root.info !== "" ? infoTip.implicitWidth + Style.spacing.md : 0)
  readonly property bool stacked: trailingRow.rowWidth > 0 && width > 0
    && titleWidth + trailingRow.rowWidth + Style.space(40) > width

  GridLayout {
    visible: root.title !== "" || trailingRow.rowWidth > 0
    Layout.fillWidth: true
    columns: root.stacked ? 1 : 2
    columnSpacing: Style.spacing.md
    rowSpacing: Style.spacing.md

    RowLayout {
      Layout.fillWidth: true
      spacing: Style.spacing.md

      PanelSectionHeader {
        id: header
        Layout.alignment: Qt.AlignVCenter
        // Its own width where there is room, cut short where there isn't: it
        // gives way to what follows it and to the trailing controls.
        Layout.fillWidth: true
        Layout.maximumWidth: Math.ceil(implicitWidth)
        text: root.title
        font.capitalization: Font.AllUppercase
        elide: Text.ElideRight
        Accessible.role: Accessible.Heading
        Accessible.name: root.titleTo !== "" ? root.title + " to " + root.titleTo : root.title
      }
      Text {
        id: headerArrow
        visible: root.titleTo !== ""
        Layout.alignment: Qt.AlignVCenter
        topPadding: header.topPadding
        textFormat: Text.PlainText
        text: Icons.glyph("ui.arrow.right")
        color: header.color
        font.family: Icons.family
        font.pixelSize: Style.font.iconSmall
      }
      PanelSectionHeader {
        id: headerTo
        visible: root.titleTo !== ""
        Layout.alignment: Qt.AlignVCenter
        text: root.titleTo
        Accessible.ignored: true
      }
      InfoTip {
        id: infoTip
        visible: root.info !== ""
        Layout.alignment: Qt.AlignVCenter
        subject: root.title
        text: root.info
      }
      Item { Layout.fillWidth: true; implicitHeight: 1 }
    }
    WrapRow {
      id: trailingRow
      available: root.stacked ? root.width : 0
      Layout.alignment: Qt.AlignVCenter
      // On a line of their own, the controls get the section's width and no
      // more: one that can give way (a field) does, and the rest wrap,
      // instead of the row reaching past the page's edge. They ask for no
      // width of their own there, or the section would be as wide as the
      // row and the row would never have to wrap.
      Layout.fillWidth: root.stacked
      Layout.minimumWidth: 0
    }
  }

  Text {
    visible: root.subtitle !== ""
    Layout.fillWidth: true
    Layout.maximumWidth: Style.spacing.textMaxWidth
    textFormat: Text.PlainText
    text: root.subtitle
    color: Commons.Color.textSecondary
    font.family: Style.font.family
    font.pixelSize: Style.font.body
    wrapMode: Text.Wrap
  }

  ColumnLayout {
    id: body
    Layout.fillWidth: true
    spacing: root.contentSpacing
  }
}
