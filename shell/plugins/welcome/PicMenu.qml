import QtQuick
import qs.Commons
import qs.Commons as Commons

// The menu open over the desktop: its search line and its rows.
Desk {
  id: d
  markLit: true
  workspace: -1
  MiniWindow {
    k: d.k
    width: parent.width
    height: parent.height
    opacity: Style.opacity.dim
  }
  MiniWindow {
    k: d.k
    current: true
    anchors.centerIn: parent
    width: parent.width * 0.58
    height: rows.height + d.u(16)
    Column {
      id: rows
      x: d.u(8)
      y: d.u(8)
      width: parent.width - d.u(16)
      spacing: d.u(5)
      Rectangle {
        width: parent.width
        height: d.u(14)
        radius: Style.radius.control
        color: "transparent"
        border.width: Style.border.control
        border.color: Style.normalBorderColor
        Strokes { x: d.u(6); anchors.verticalCenter: parent.verticalCenter; k: d.k; span: parent.width; lines: [0.4] }
      }
      Repeater {
        model: [0.6, 0.42, 0.52, 0.36]
        Rectangle {
          required property var modelData
          required property int index
          width: rows.width
          height: d.u(14)
          radius: Style.radius.control
          color: index === 0 ? Style.selectedFill : "transparent"
          Rectangle {
            x: d.u(6)
            anchors.verticalCenter: parent.verticalCenter
            width: d.u(6)
            height: width
            color: d.softInk
          }
          Strokes { x: d.u(18); anchors.verticalCenter: parent.verticalCenter; k: d.k; span: parent.width; lines: [modelData] }
        }
      }
    }
  }
}
