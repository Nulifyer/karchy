import QtQuick
import qs.Commons
import qs.Commons as Commons

// Quick install: its categories, and apps with a button each.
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
      width: win.width * 0.26
      height: win.height - win.border.width * 2
      color: Util.alpha(Commons.Color.foreground, Style.opacity.quiet)
      Strokes { x: d.u(6); y: d.u(8); k: d.k; span: parent.width - d.u(12); lines: [0.8, 0.55, 0.7, 0.5, 0.75, 0.6] }
    }
    Column {
      id: apps
      x: win.width * 0.26 + d.u(8)
      y: d.u(8)
      width: win.width * 0.74 - d.u(16)
      spacing: d.u(5)
      Repeater {
        model: [0.5, 0.36, 0.44, 0.3, 0.4, 0.34]
        Rectangle {
          required property var modelData
          required property int index
          width: apps.width
          height: d.u(18)
          radius: Style.radius.control
          color: "transparent"
          border.width: Style.border.control
          border.color: Style.normalBorderColor
          Rectangle {
            x: d.u(5)
            anchors.verticalCenter: parent.verticalCenter
            width: d.u(9)
            height: width
            radius: Style.radius.control
            color: d.softInk
          }
          Strokes { x: d.u(20); anchors.verticalCenter: parent.verticalCenter; k: d.k; span: parent.width; lines: [modelData] }
          Rectangle {
            anchors.right: parent.right
            anchors.rightMargin: d.u(5)
            anchors.verticalCenter: parent.verticalCenter
            width: d.u(22)
            height: d.u(9)
            radius: Style.radius.control
            color: index === 0 ? Commons.Color.accentFill : "transparent"
            border.width: Style.border.control
            border.color: index === 0 ? Commons.Color.accentFill : Style.normalBorderColor
          }
        }
      }
    }
  }
}
