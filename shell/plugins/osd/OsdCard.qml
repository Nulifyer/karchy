import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// The OSD's card, drawn from the OSD's state (Osd.qml): in the OSD's own
// overlay, and inside the lock screen, which hides every other surface. Its
// place is set where it is used.
BorderSurface {
  id: card

  required property var osd
  width: card.borderLeft + osd.pad + osd.contentWidth + osd.pad + card.borderRight
  height: card.borderTop + osd.pad + Style.font.displayLarge + osd.pad + card.borderBottom
  color: Commons.Color.popups.background
  borderSpec: Border.surfaceSpec("popups", "border", Commons.Color.popups.border, Style.border.surface)
  radius: Style.radius.surface
  opacity: osd.opened ? 1 : 0

  Row {
    anchors.fill: parent
    anchors.topMargin: card.borderTop + osd.pad
    anchors.rightMargin: card.borderRight + osd.pad
    anchors.bottomMargin: card.borderBottom + osd.pad
    anchors.leftMargin: card.borderLeft + osd.pad
    spacing: osd.hasProgress ? osd.gap : osd.messageGap
    Item {
      width: osd.iconWidth
      height: parent.height
      Text {
        textFormat: Text.PlainText
        // Sit the glyph's ink flush in the column, centered when the
        // column is wider than this particular glyph.
        x: Math.round((osd.iconWidth - osd.iconInkWidth) / 2 - osd.iconInkX)
        anchors.verticalCenter: parent.verticalCenter
        text: osd.icon
        font: osd.iconFont
        color: Commons.Color.popups.text
      }
    }
    Rectangle {
      visible: osd.hasProgress
      width: osd.barWidth
      height: Math.max(Style.size(6), Style.spacing.sm)
      anchors.verticalCenter: parent.verticalCenter
      color: Util.alpha(Commons.Color.popups.text, Style.opacity.mark)
      Rectangle {
        // Anchored so a right-to-left layout fills from the right.
        anchors.left: parent.left
        height: parent.height
        width: parent.width * (osd.hasProgress ? osd.value / osd.maxValue : 0)
        color: osd.muted ? Commons.Color.disabledText(Commons.Color.popups.text, Commons.Color.popups.background) : Commons.Color.accent

        Behavior on width {
          enabled: osd.opened
          NumberAnimation { duration: Style.duration(140); easing.type: Easing.OutCubic }
        }
      }
    }
    Text {
      textFormat: Text.PlainText
      visible: osd.message !== ""
      width: osd.hasProgress ? osd.valueWidth : osd.messageWidth
      // The readout hugs the card edge so a short percentage doesn't leave
      // a hole in the padding; the slack lands in the gap after the bar.
      horizontalAlignment: osd.hasProgress ? Text.AlignRight : Text.AlignLeft
      anchors.verticalCenter: parent.verticalCenter
      text: osd.message
      font: osd.messageFont
      color: Commons.Color.popups.text
      elide: Text.ElideRight
      maximumLineCount: 1
    }
  }
}
