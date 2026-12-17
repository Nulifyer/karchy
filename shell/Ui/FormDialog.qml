import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// A question a window asks over itself, drawn as ConfirmDialog is (the
// scrim, the popup card) for questions with fields or more than two answers:
// a name already taken, a share's password, a volume to format.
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

  // The first button given: the main answer.
  property Item mainButton: null
  Component.onCompleted: {
    const given = []
    for (let i = 0; i < buttonRow.children.length; i++) given.push(buttonRow.children[i])
    root.mainButton = given.length ? given[0] : null
    for (let i = given.length - 1; i >= 0; i--) { given[i].parent = null; given[i].parent = buttonRow }
  }

  visible: opened
  // What has the keyboard when it opens: the first field or button, unless
  // the dialog names one (Properties: Close, so Enter closes it).
  property Item initialFocus: null
  // With no field before them, the first button given (the main answer)
  // has it, though Tab walks the buttons left to right.
  onOpenedChanged: if (opened) Qt.callLater(function() {
    let first = root.initialFocus || card.nextItemInFocusChain(true)
    if (!root.initialFocus && first && first.parent === buttonRow && root.mainButton) first = root.mainButton
    first.forceActiveFocus(Qt.TabFocusReason)
  })
  Keys.onEscapePressed: function(event) { root.escaped(); event.accepted = true }

  Rectangle {
    anchors.fill: parent
    color: Util.alpha(Commons.Color.background, Style.opacity.scrim)
    MouseArea { anchors.fill: parent; onClicked: {} }
  }

  BorderSurface {
    id: card
    anchors.centerIn: parent
    width: Math.min(parent.width - Style.size(32), Style.size(460))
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
      // The buttons are given main answer first and shown at the right, the
      // main answer rightmost. They are laid out left to right, in reverse,
      // so Tab moves rightward along them as in any dialog.
      Flow {
        id: buttonRow
        Layout.alignment: Qt.AlignRight
        Layout.maximumWidth: parent.width
        // All in one row where they fit, also after a label got longer: a
        // Flow by itself keeps the width it had.
        Layout.preferredWidth: {
          let sum = 0, shown = 0
          for (let i = 0; i < children.length; i++) if (children[i].visible) { sum += children[i].width; shown++ }
          return Math.ceil(sum + Math.max(0, shown - 1) * spacing)
        }
        Layout.topMargin: Style.spacing.md
        spacing: Style.spacing.controlGap
      }
    }
  }
}
