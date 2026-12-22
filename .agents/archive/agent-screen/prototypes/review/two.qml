import QtQuick
import QtQuick.Controls
Item {
  ApplicationWindow { visible: true; width: 600; height: 450; title: "Left"; Button { width: 200; height: 40; x: 20; y: 300; text: "Keep left"; onClicked: console.log("HIT keep-left") } Button { width: 200; height: 40; x: 340; y: 100; text: "Wipe left"; onClicked: console.log("HIT WIPE-LEFT") } }
  ApplicationWindow { visible: true; width: 600; height: 450; title: "Right"; Button { width: 200; height: 40; x: 20; y: 100; text: "Open right"; onClicked: console.log("HIT open-right") } } }
