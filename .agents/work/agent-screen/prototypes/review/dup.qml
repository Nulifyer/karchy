import QtQuick
import QtQuick.Controls
ApplicationWindow { visible: true; width: 700; height: 450; title: "Probe"
  Column { Repeater { model: ["work.txt","old.txt","temp.txt"]; Row { Label { width: 200; text: modelData } Button { text: "Delete"; onClicked: console.log("HIT delete " + modelData) } } } } }
