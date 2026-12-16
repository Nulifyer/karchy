import QtQuick
import qs.Commons
import qs.Commons as Commons

// A window on a Desk; `bar` gives it a title bar and its three buttons.
Rectangle {
  id: win
  property bool current: false
  property bool bar: false
  property real k: 1
  function u(n) { return Math.max(1, Math.round(Style.size(n) * k)) }
  readonly property real contentTop: border.width + (bar ? titleBar.height : 0)

  color: Commons.Color.background
  radius: Style.radius.control
  border.width: current ? Style.focusBorderWidth : Style.border.control
  border.color: current ? Commons.Color.focus : Style.normalBorderColor

  Rectangle {
    id: titleBar
    visible: win.bar
    x: win.border.width
    y: win.border.width
    width: win.width - win.border.width * 2
    height: win.u(10)
    color: Util.alpha(Commons.Color.foreground, Style.opacity.line)
    Row {
      anchors.right: parent.right
      anchors.rightMargin: win.u(4)
      anchors.verticalCenter: parent.verticalCenter
      spacing: win.u(3)
      Repeater {
        model: 3
        Rectangle {
          width: win.u(4)
          height: width
          color: Util.alpha(Commons.Color.foreground, Style.opacity.edge)
        }
      }
    }
  }
}
