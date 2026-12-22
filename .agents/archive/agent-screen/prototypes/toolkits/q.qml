import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
ApplicationWindow { id: w; visible: true; width: 700; height: 450; title: "Probe"
  function hit(t) { console.log("HIT " + t) }
  ColumnLayout { anchors.left: parent.left; anchors.right: parent.right; spacing: 14
    Button { text: "Press main"; Layout.fillWidth: true; onClicked: w.hit("main") }
    Button { text: "Open dialog"; Layout.fillWidth: true; onClicked: d.open() }
    Button { text: "Choices"; Layout.fillWidth: true; onClicked: m.open(); Menu { id: m; y: parent.height; MenuItem { text: "First item" } MenuItem { text: "Second item"; onTriggered: w.hit("menu") } MenuItem { text: "Third item" } } }
    TextField { placeholderText: "Name field"; Accessible.name: "Name field"; Layout.fillWidth: true; onTextChanged: w.hit("text") } }
  Dialog { id: d; title: "Probe dialog"; modal: true; anchors.centerIn: parent; width: 360; Button { text: "Confirm here"; onClicked: { w.hit("dialog"); d.close() } } } }
