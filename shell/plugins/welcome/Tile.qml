import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// A bordered tile with a picture of what it gives: the picture, a name, a
// line about it, and under that whatever the tile is given (its keys, a
// button). `selectable` makes it one of a few choices: a radio button, with
// its mark, chosen by a click, Space or Enter.
BorderSurface {
  id: tile

  property string name: ""
  property string detail: ""
  property bool selectable: false
  property bool chosen: false
  // The least the picture takes; it grows with the tile.
  property real pictureHeight: Style.size(104)
  default property alias picture: pictureSlot.data
  property alias extra: extraSlot.data
  signal picked()

  Layout.fillWidth: true
  Layout.fillHeight: true
  Layout.preferredWidth: 1
  implicitHeight: tileBody.implicitHeight + Style.spacing.xxl * 2
  radius: Style.radius.surface
  color: chosen ? Style.selectedFill
    : selectable && (tileMouse.containsMouse || activeFocus) ? Style.hoverFill : "transparent"
  borderSpec: Border.flat(chosen ? Commons.Color.focus : Style.normalBorderColor, Style.border.control)
  activeFocusOnTab: selectable
  Keys.onSpacePressed: if (selectable) tile.picked()
  Keys.onReturnPressed: if (selectable) tile.picked()
  Keys.onEnterPressed: if (selectable) tile.picked()
  Accessible.role: selectable ? Accessible.RadioButton : Accessible.Grouping
  Accessible.name: tile.name
  Accessible.description: tile.detail
  Accessible.checkable: selectable
  Accessible.checked: tile.chosen
  Accessible.onPressAction: if (selectable) tile.picked()

  FocusRing { shown: tile.selectable && tile.activeFocus }
  MouseArea {
    id: tileMouse
    anchors.fill: parent
    enabled: tile.selectable
    hoverEnabled: true
    onClicked: {
      tile.forceActiveFocus(Qt.MouseFocusReason)
      tile.picked()
    }
  }

  ColumnLayout {
    id: tileBody
    x: Style.spacing.xxl
    y: Style.spacing.xxl
    width: parent.width - Style.spacing.xxl * 2
    height: parent.height - Style.spacing.xxl * 2
    spacing: Style.spacing.lg

    Item {
      id: pictureSlot
      Layout.fillWidth: true
      Layout.fillHeight: true
      implicitHeight: tile.pictureHeight
    }
    RowLayout {
      Layout.fillWidth: true
      spacing: Style.spacing.lg
      Rectangle {
        visible: tile.selectable
        implicitWidth: Style.size(14)
        implicitHeight: implicitWidth
        radius: width / 2
        color: "transparent"
        border.width: Style.border.control
        border.color: tile.chosen ? Commons.Color.focus : Style.outlineFor(Commons.Color.foreground, Style.normalBorderAlpha)
        Rectangle {
          visible: tile.chosen
          anchors.centerIn: parent
          width: Style.size(6)
          height: width
          radius: width / 2
          color: Commons.Color.focus
        }
      }
      Text {
        Layout.fillWidth: true
        horizontalAlignment: Text.AlignLeft
        textFormat: Text.PlainText
        text: tile.name
        color: Commons.Color.foreground
        font.family: Style.font.family
        font.pixelSize: Style.font.body
        font.bold: true
        wrapMode: Text.Wrap
      }
    }
    Text {
      visible: tile.detail !== ""
      Layout.fillWidth: true
      horizontalAlignment: Text.AlignLeft
      textFormat: Text.PlainText
      text: tile.detail
      color: Commons.Color.textSecondary
      font.family: Style.font.family
      font.pixelSize: Style.font.bodySmall
      wrapMode: Text.Wrap
    }
    RowLayout {
      id: extraSlot
      visible: children.length > 0
      Layout.fillWidth: true
      spacing: Style.spacing.md
    }
  }
}
