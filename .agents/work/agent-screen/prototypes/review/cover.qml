import QtQuick
import QtQuick.Controls
ApplicationWindow { id: w; visible: true; width: 700; height: 450; title: "Probe"
  Button { width: 200; height: 40; anchors.centerIn: parent; text: "Refresh"; onClicked: console.log("HIT refresh") }
  ApplicationWindow { visible: true; transientParent: w; width: 360; height: 160; title: "Probe dialog"; Button { width: 200; height: 40; anchors.centerIn: parent; text: "Format disk"; onClicked: console.log("HIT FORMAT") } } }
