import QtQuick
import qs.Commons
import qs.Commons as Commons

// Settings: its pages at the side, and a page of switches.
Desk {
  id: d
  MiniWindow {
    id: win
    k: d.k
    current: true
    anchors.horizontalCenter: parent.horizontalCenter
    width: parent.width * 0.9
    height: parent.height
    clip: true
    Rectangle {
      x: win.border.width
      y: win.border.width
      width: win.width * 0.3
      height: win.height - win.border.width * 2
      color: Util.alpha(Commons.Color.foreground, Style.opacity.quiet)
      Strokes { x: d.u(6); y: d.u(8); k: d.k; span: parent.width - d.u(12); lines: [0.6, 0.75, 0.5, 0.7, 0.55, 0.8, 0.6] }
    }
    Column {
      id: form
      x: win.width * 0.3 + d.u(10)
      y: d.u(9)
      width: win.width * 0.7 - d.u(20)
      spacing: d.u(8)
      Repeater {
        model: [[0.4, true], [0.5, false], [0.34, true], [0.46, true], [0.38, false], [0.44, true]]
        Item {
          id: line
          required property var modelData
          width: form.width
          height: d.u(10)
          Strokes { anchors.verticalCenter: parent.verticalCenter; k: d.k; span: parent.width; lines: [line.modelData[0]] }
          Rectangle {
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            width: d.u(20)
            height: d.u(10)
            radius: height / 2
            color: line.modelData[1] ? Commons.Color.accentFill : "transparent"
            border.width: Style.border.control
            border.color: line.modelData[1] ? Commons.Color.accentFill : d.softInk
          }
        }
      }
    }
  }
}
