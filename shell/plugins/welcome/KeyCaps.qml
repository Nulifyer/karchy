import QtQuick
import qs.Commons
import qs.Commons as Commons

// Key caps: [Super] [Space], as Settings › Keybindings draws them. An arrow
// key is named by its icon ("ui.arrow.left").
Row {
  id: root
  property var labels: []
  spacing: Style.spacing.xs

  TextMetrics {
    id: oneLetter
    font.family: Style.font.mono
    font.pixelSize: Style.font.bodySmall
    text: "W"
  }
  Repeater {
    model: root.labels
    delegate: Rectangle {
      id: cap
      required property var modelData
      readonly property bool arrow: String(modelData).indexOf("ui.arrow.") === 0
      implicitWidth: Math.max(implicitHeight, capText.implicitWidth + (arrow ? Style.spacing.xs : Style.spacing.md) * 2)
      implicitHeight: Math.ceil(oneLetter.height) + Style.spacing.xxs * 2
      radius: Style.radius.control
      color: Util.alpha(Commons.Color.foreground, Style.opacity.quiet)
      border.width: Math.max(1, Style.spacing.hairline)
      border.color: Util.alpha(Commons.Color.foreground, Style.opacity.ring)
      Text {
        id: capText
        anchors.centerIn: parent
        textFormat: Text.PlainText
        text: cap.arrow ? Icons.glyph(cap.modelData) : String(cap.modelData)
        color: Commons.Color.foreground
        font.family: cap.arrow ? Icons.family : Style.font.mono
        font.pixelSize: cap.arrow ? Style.font.iconSmall : Style.font.bodySmall
      }
    }
  }
}
