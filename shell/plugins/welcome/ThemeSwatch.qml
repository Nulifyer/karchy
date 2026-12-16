import QtQuick
import QtQuick.Layouts
import Quickshell
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// A theme to choose: its preview picture, its name under it, and a mark on
// the picture's corner while it is the theme in use.
Item {
  id: swatch

  property string slug: ""
  property bool chosen: false
  // karchy's own previews show one desktop in every theme. Their upper left
  // part (the terminal, with the theme's colours in a row) is shown alone:
  // the whole desktop is too small here to tell themes apart. A theme the
  // person added isn't among karchy's, and shows all of its own picture.
  property bool own: false
  onSlugChanged: own = false
  readonly property string label: String(slug).replace(/(^|-)([a-z])/g, function(m, dash, letter) { return dash + letter.toUpperCase() })
    .replace(/-/g, " ")
  signal picked()
  // The arrow keys, as places in the grid of three columns.
  signal moved(int by)

  Layout.fillWidth: true
  Layout.preferredWidth: 1
  implicitHeight: swatchBody.implicitHeight
  activeFocusOnTab: true
  Keys.onSpacePressed: swatch.picked()
  Keys.onReturnPressed: swatch.picked()
  Keys.onEnterPressed: swatch.picked()
  Keys.onRightPressed: swatch.moved(Commons.I18n.rightToLeft ? -1 : 1)
  Keys.onLeftPressed: swatch.moved(Commons.I18n.rightToLeft ? 1 : -1)
  Keys.onDownPressed: swatch.moved(3)
  Keys.onUpPressed: swatch.moved(-3)
  Accessible.role: Accessible.RadioButton
  Accessible.name: label
  Accessible.checkable: true
  Accessible.checked: chosen
  Accessible.onPressAction: swatch.picked()

  ColumnLayout {
    id: swatchBody
    width: parent.width
    spacing: Style.spacing.sm

    BorderSurface {
      id: frame
      Layout.fillWidth: true
      implicitHeight: Math.round(width * 9 / 16)
      radius: Style.radius.control
      color: Util.alpha(Commons.Color.foreground, Style.opacity.quiet)
      borderSpec: Border.flat(swatch.chosen ? Commons.Color.focus
        : swatchMouse.containsMouse ? Style.hoverBorderColor : Style.normalBorderColor,
        swatch.chosen ? Style.focusBorderWidth : Style.border.control)
      Image {
        anchors.fill: parent
        anchors.margins: frame.borderTop
        source: swatch.slug === "" ? "" : Util.fileUrl((swatch.own ? Quickshell.env("HOME") + "/.config/karchy" : Quickshell.env("KARCHY_PATH"))
          + "/themes/" + swatch.slug + "/preview.png")
        // The previews are 2304 by 1296.
        sourceClipRect: swatch.own ? undefined : Qt.rect(196, 44, 948, 533)
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
        onStatusChanged: if (status === Image.Error && !swatch.own) swatch.own = true
        smooth: true
        mipmap: true
      }
      FocusRing { shown: swatch.activeFocus; control: swatch }
      Rectangle {
        visible: swatch.chosen
        anchors.top: parent.top
        anchors.right: parent.right
        anchors.margins: Style.spacing.sm
        width: Style.size(16)
        height: width
        radius: Style.radius.control
        color: Commons.Color.accentFill
        Text {
          anchors.centerIn: parent
          textFormat: Text.PlainText
          text: Icons.glyph("ui.check")
          color: Commons.Color.accentText
          font.family: Icons.family
          font.pixelSize: Style.font.iconSmall
        }
      }
    }
    Text {
      Layout.fillWidth: true
      horizontalAlignment: Text.AlignLeft
      textFormat: Text.PlainText
      text: swatch.label
      color: swatch.chosen ? Commons.Color.foreground : Commons.Color.textSecondary
      font.family: Style.font.family
      font.pixelSize: Style.font.bodySmall
      elide: Text.ElideRight
    }
  }
  MouseArea {
    id: swatchMouse
    anchors.fill: parent
    hoverEnabled: true
    onClicked: {
      swatch.forceActiveFocus(Qt.MouseFocusReason)
      swatch.picked()
    }
  }
}
