import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
ApplicationWindow { id: w; visible: true; width: 700; height: 450; title: "Probe"
  ColumnLayout { anchors.left: parent.left; anchors.right: parent.right
    ScrollView { Layout.fillWidth: true; Layout.preferredHeight: 200; clip: true
      Column { Repeater { model: 40; Button { text: "Row " + (index+1); onClicked: console.log("HIT row" + (index+1)) } } } }
    Repeater { model: 7; Button { Layout.fillWidth: true; text: "Erase disk " + (index+1); onClicked: console.log("HIT ERASE" + (index+1)) } } } }
