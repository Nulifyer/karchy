// A window that opens a dialog of its own over a button, and one beside it.
import QtQuick
import QtQuick.Controls

Item {
  ApplicationWindow {
    id: first
    visible: true
    width: 700
    height: 450
    title: "First"
    Button { width: 200; height: 40; anchors.centerIn: parent; text: "Refresh"; onClicked: console.log("HIT refresh") }
    Button { text: "Ask"; onClicked: dialog.visible = true }
    ApplicationWindow {
      id: dialog
      transientParent: first
      flags: Qt.Dialog
      width: 360
      height: 160
      title: "First's dialog"
      Button { width: 200; height: 40; anchors.centerIn: parent; text: "Format disk"; onClicked: console.log("HIT FORMAT") }
    }
  }
  ApplicationWindow {
    visible: true
    width: 600
    height: 450
    title: "Second"
    Button { x: 20; y: 300; text: "Open second"; onClicked: console.log("HIT second") }
  }
}
