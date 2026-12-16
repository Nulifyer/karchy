// The form in Qt Quick. Its dialog is drawn in the window, and Qt tells of
// it at the window's corner.
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

ApplicationWindow {
  id: root
  visible: true
  width: 700
  height: 450
  title: "Form"
  function hit(what) { console.log("HIT " + what) }

  ColumnLayout {
    anchors { left: parent.left; right: parent.right; margins: 12 }
    spacing: 14
    Button { text: "Press main"; Layout.fillWidth: true; onClicked: root.hit("main") }
    Button { text: "Open dialog"; Layout.fillWidth: true; onClicked: dialog.open() }
    Button {
      text: "Choices"; Layout.fillWidth: true; onClicked: menu.open()
      Menu {
        id: menu
        y: parent.height
        MenuItem { text: "First item" }
        MenuItem { text: "Second item"; onTriggered: root.hit("menu") }
        MenuItem { text: "Third item" }
      }
    }
    TextField { placeholderText: "Name field"; Accessible.name: "Name field"; Layout.fillWidth: true; onTextChanged: root.hit("text " + text) }
    Button { text: "×"; Accessible.name: "Tiny icon"; Layout.leftMargin: 24; implicitWidth: 22; implicitHeight: 22; onClicked: root.hit("icon") }
    CheckBox { text: "Remember it"; onToggled: root.hit("check") }
    Button { text: "Never this"; enabled: false; Layout.fillWidth: true }
  }
  Dialog {
    id: dialog
    title: "Form dialog"
    modal: true
    closePolicy: Popup.NoAutoClose
    anchors.centerIn: parent
    width: 360
    Button { text: "Confirm here"; onClicked: { root.hit("dialog"); dialog.close() } }
  }
}
