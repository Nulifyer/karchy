import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// A question the window asks over itself, drawn as Ui/ConfirmDialog is (the
// scrim, the popup card) for questions with fields or more than two answers:
// a name already taken, a share's password, a network location to add.
// Tab walks the fields and buttons (the window disables what is behind, so
// Tab never reaches it); Escape answers `escaped`.
FocusScope {
  id: root

  property bool opened: false
  property string title: ""
  property string message: ""
  default property alias content: body.data
  property alias buttons: buttonRow.data

  signal escaped()

  visible: opened
  // What has the keyboard when it opens: the first field or button, unless
  // the dialog names one (Properties: Close, so Enter closes it).
  property Item initialFocus: null
  onOpenedChanged: if (opened) Qt.callLater(function() { (root.initialFocus || card.nextItemInFocusChain(true)).forceActiveFocus(Qt.TabFocusReason) })
  Keys.onEscapePressed: function(event) { root.escaped(); event.accepted = true }

  Rectangle {
    anchors.fill: parent
    color: Util.alpha(Commons.Color.background, 0.7)
    MouseArea { anchors.fill: parent; onClicked: {} }
  }

  BorderSurface {
    id: card
    anchors.centerIn: parent
    width: Math.min(parent.width - Style.space(32), Style.space(460))
    height: column.implicitHeight + Style.spacing.huge * 2
    color: Commons.Color.popups.background
    borderSpec: Border.flat(Commons.Color.popups.border, Style.border.surface)
    radius: Style.radius.surface
    MouseArea { anchors.fill: parent; onClicked: {} }

    ColumnLayout {
      id: column
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.top: parent.top
      anchors.margins: Style.spacing.huge
      spacing: Style.spacing.lg

      Text {
        Layout.fillWidth: true
        textFormat: Text.PlainText
        text: root.title
        color: Commons.Color.popups.text
        font.family: Style.font.family
        font.pixelSize: Style.font.title
        font.bold: true
        wrapMode: Text.Wrap
      }
      Text {
        visible: root.message !== ""
        Layout.fillWidth: true
        textFormat: Text.PlainText
        text: root.message
        color: Commons.Color.popups.text
        font.family: Style.font.family
        font.pixelSize: Style.font.body
        wrapMode: Text.Wrap
      }
      ColumnLayout {
        id: body
        Layout.fillWidth: true
        spacing: Style.spacing.md
      }
      Flow {
        id: buttonRow
        Layout.fillWidth: true
        Layout.topMargin: Style.spacing.md
        layoutDirection: Qt.RightToLeft
        spacing: Style.spacing.controlGap
      }
    }
  }
}
