import QtQuick
import qs.Commons
import qs.Commons as Commons

// A small desktop drawn from the theme: the bar along its top with the K
// and the workspaces, and whatever stands on it. Its parts grow with its
// width (`u`), so one picture serves a tile and a whole step. A drawing of
// the screen keeps its left-to-right arrangement in every language.
Rectangle {
  id: desk

  // Which workspace the bar marks, from 0; -1 for none.
  property int workspace: 0
  property bool markLit: false
  default property alias content: area.data
  readonly property real k: Math.max(0.6, width / Style.size(270))
  function u(n) { return Math.max(1, Math.round(Style.size(n) * k)) }
  readonly property real gap: u(6)
  readonly property color softInk: Util.alpha(Commons.Color.foreground, Style.opacity.ring)

  LayoutMirroring.enabled: false
  LayoutMirroring.childrenInherit: true
  radius: Style.radius.control
  color: Util.alpha(Commons.Color.foreground, Style.opacity.quiet)
  border.width: Style.border.control
  border.color: Style.normalBorderColor
  clip: true

  Rectangle {
    id: deskBar
    x: desk.border.width
    y: desk.border.width
    width: desk.width - desk.border.width * 2
    height: desk.u(15)
    color: Commons.Color.background

    Row {
      x: desk.u(5)
      anchors.verticalCenter: parent.verticalCenter
      spacing: desk.u(4)
      Rectangle {
        width: desk.u(14)
        height: desk.u(11)
        radius: Style.radius.control
        anchors.verticalCenter: parent.verticalCenter
        color: desk.markLit ? Commons.Color.accentFill : "transparent"
        Text {
          anchors.centerIn: parent
          textFormat: Text.PlainText
          text: Icons.glyph("brand.karchy")
          color: desk.markLit ? Commons.Color.accentText : Commons.Color.foreground
          font.family: Icons.family
          font.pixelSize: Math.max(1, Math.round(Style.font.iconSmall * desk.k))
        }
      }
      Repeater {
        model: 5
        Rectangle {
          required property int index
          anchors.verticalCenter: parent.verticalCenter
          width: desk.u(7)
          height: width
          radius: Style.radius.control
          color: index === desk.workspace ? Commons.Color.focus : desk.softInk
        }
      }
    }
    Rectangle {
      anchors.centerIn: parent
      width: desk.u(34)
      height: desk.u(4)
      radius: height / 2
      color: desk.softInk
    }
  }
  Item {
    id: area
    x: desk.gap + desk.border.width
    y: deskBar.y + deskBar.height + desk.gap
    width: desk.width - x * 2
    height: desk.height - y - desk.gap - desk.border.width
  }
}
