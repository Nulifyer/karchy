import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Model.js" as Model

// Where you are, as Explorer's address bar: each part a button back to that
// folder, the deepest kept in view. A click beside the parts, Ctrl+L or
// Alt+D turns it into the address to type: a path, ~/…, smb://server/share
// or \\server\share. Enter goes there; Escape puts the parts back.
FocusScope {
  id: root

  property var crumbs: []
  property string address: ""
  property string error: ""
  readonly property bool editing: field.visible

  signal navigate(string location)
  signal submitted(string text)

  function edit() {
    field.text = root.address
    field.visible = true
    field.forceActiveFocus(Qt.ShortcutFocusReason)
    field.selectAll()
  }
  function stopEditing() {
    field.visible = false
    root.error = ""
  }

  implicitHeight: Style.spacing.controlHeight

  BorderSurface {
    id: frame
    anchors.fill: parent
    visible: !field.visible
    radius: Style.radius.control
    color: Style.normalFill
    borderSpec: Border.flat(barHover.hovered ? Style.hoverBorderColor : Style.normalBorderColor, Style.border.control)

    HoverHandler { id: barHover }
    // Beside the parts: type an address. MouseAreas, so a click on a part
    // goes to the part alone.
    MouseArea { anchors.fill: parent; cursorShape: Qt.IBeamCursor; onClicked: root.edit() }

    Flickable {
      id: crumbFlick
      anchors.fill: parent
      anchors.leftMargin: Style.spacing.xs
      anchors.rightMargin: Style.spacing.xs
      clip: true
      interactive: false
      contentWidth: crumbRow.implicitWidth
      // The deepest part stays in view when the path is longer than the bar.
      contentX: Math.max(0, contentWidth - width)

      Row {
        id: crumbRow
        height: crumbFlick.height
        Repeater {
          model: root.crumbs
          delegate: Row {
            id: crumb
            required property var modelData
            required property int index
            readonly property bool last: index === root.crumbs.length - 1
            height: crumbRow.height
            Text {
              visible: crumb.index > 0
              anchors.verticalCenter: parent.verticalCenter
              textFormat: Text.PlainText
              text: Icons.glyph("ui.chevron.right")
              color: Commons.Color.textSecondary
              font.family: Icons.family
              font.pixelSize: Style.font.iconSmall
            }
            Item {
              height: parent.height
              width: label.implicitWidth + Style.spacing.lg * 2
              Rectangle {
                anchors.fill: parent
                anchors.topMargin: Style.spacing.xs
                anchors.bottomMargin: Style.spacing.xs
                radius: Style.radius.control
                color: crumbHover.hovered ? Style.hoverFill : "transparent"
              }
              Text {
                id: label
                anchors.centerIn: parent
                textFormat: Text.PlainText
                text: crumb.modelData.label
                color: Commons.Color.foreground
                font.family: Style.font.family
                font.pixelSize: Style.font.body
                font.bold: crumb.last
              }
              HoverHandler { id: crumbHover }
              MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.navigate(crumb.modelData.location) }
              Accessible.role: Accessible.Button
              Accessible.name: crumb.modelData.label
            }
          }
        }
      }
    }
  }

  TextField {
    id: field
    anchors.fill: parent
    visible: false
    placeholderText: "Type a folder, or a share such as \\\\nas\\media"
    onAccepted: root.submitted(text)
    Keys.onEscapePressed: function(event) { root.stopEditing(); event.accepted = true }
    onActiveFocusChanged: if (!activeFocus) root.stopEditing()
    onTextEdited: root.error = ""
  }

  // Said under the address while it is wrong; the address stays as typed.
  Rectangle {
    visible: field.visible && root.error !== ""
    anchors.top: field.bottom
    anchors.topMargin: Style.spacing.xxs
    x: 0
    z: 10
    width: Math.min(errorLabel.implicitWidth + Style.spacing.lg * 2, root.width)
    height: errorLabel.implicitHeight + Style.spacing.md * 2
    radius: Style.radius.control
    color: Commons.Color.popups.background
    border.color: Commons.Color.status.error
    border.width: Style.border.control
    Text {
      id: errorLabel
      anchors.centerIn: parent
      width: Math.min(implicitWidth, root.width - Style.spacing.lg * 2)
      wrapMode: Text.Wrap
      textFormat: Text.PlainText
      text: root.error
      color: Commons.Color.status.error
      font.family: Style.font.family
      font.pixelSize: Style.font.bodySmall
    }
  }
}
