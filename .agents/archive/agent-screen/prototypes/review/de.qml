import QtQuick
import QtQuick.Controls
ApplicationWindow { visible: true; width: 700; height: 450; title: "Probe"
  Column { spacing: 8; Repeater { model: ["Übernehmen","Größe ändern","Schließen","Настройки","設定"]; Button { text: modelData; onClicked: console.log("HIT " + modelData) } } } }
