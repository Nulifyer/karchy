import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "OverviewModel.js" as Model

// One workspace in the overview's strip: a miniature of the monitor with the
// workspace's windows where they are, and its number under it, as the bar
// numbers it. The one on screen is marked as the bar marks it. A click goes there; a window
// dropped on it moves there (OverviewScreen finds the tile under the pointer).
Item {
  id: tile

  property var overview: null
  property int workspaceId: 0
  property bool current: false
  property bool chosen: false
  // Its open windows, the one used last on top.
  property var windows: []
  property var monitor: null
  property int tileWidth: Style.size(160)
  property int tileHeight: Style.size(90)
  property int labelHeight: Style.size(24)
  property real logicalWidth: 1
  // A window is being dragged over it.
  property bool dropHover: false

  // Whether a point in the window's coordinates is on the miniature.
  function holds(at) {
    var p = desktop.mapFromItem(null, at.x, at.y)
    return p.x >= 0 && p.y >= 0 && p.x < desktop.width && p.y < desktop.height
  }

  readonly property real miniScale: tileWidth / Math.max(1, logicalWidth)

  width: tileWidth
  height: tileHeight + labelHeight

  Rectangle {
    id: desktop
    width: tile.tileWidth
    height: tile.tileHeight
    radius: Style.radius.control
    clip: true
    color: tile.dropHover ? Style.selectedAccentFill : Style.normalFill
    border.width: tile.dropHover ? Style.border.surface : Style.border.control
    border.color: tile.dropHover ? Commons.Color.accent : (area.containsMouse ? Style.hoverBorderColor : Style.normalBorderColor)

    Repeater {
      model: ScriptModel {
        values: tile.windows
        objectProp: "address"
      }

      Item {
        id: mini
        required property var modelData
        readonly property var place: Model.miniRect(modelData, { x: tile.monitor ? tile.monitor.x : 0, y: tile.monitor ? tile.monitor.y : 0 },
          tile.miniScale, desktop.width, desktop.height)
        x: place.x
        y: place.y
        width: place.w
        height: place.h

        // No still (one moved while the overview is open can't be taken
        // again until it reopens): the window's place, with its app's icon.
        Rectangle {
          anchors.fill: parent
          visible: !shot.hasContent
          color: Style.normalFill
          border.width: Style.spacing.hairline
          border.color: Style.normalBorderColor

          Image {
            anchors.centerIn: parent
            width: Math.min(parent.width, parent.height, Style.size(24))
            height: width
            source: tile.overview ? tile.overview.iconSource(mini.modelData) : ""
            sourceSize.width: width * 2
            sourceSize.height: height * 2
            fillMode: Image.PreserveAspectFit
            asynchronous: true
          }
        }

        ScreencopyView {
          id: shot
          anchors.fill: parent
          captureSource: mini.modelData.toplevel ? mini.modelData.toplevel.wayland : null
          live: false
        }
      }
    }

    // The keyboard is on it: the focus ring, apart from the mark of the one on screen.
    FocusRing { shown: tile.chosen }
  }

  // The workspace on screen is marked as the bar marks it (D-253): its
  // number on the selected fill, with an accent mark under it.
  Rectangle {
    id: numberFill
    anchors.top: desktop.bottom
    anchors.topMargin: Style.spacing.xs
    anchors.horizontalCenter: desktop.horizontalCenter
    width: Math.max(number.implicitWidth + Style.spacing.lg * 2, Style.size(28))
    height: tile.labelHeight - Style.spacing.xs
    radius: Style.radius.control
    color: tile.current ? Style.selectedFill : "transparent"

    Text {
      id: number
      anchors.centerIn: parent
      textFormat: Text.PlainText
      text: String(Model.slotOf(tile.workspaceId))
      color: tile.current ? Commons.Color.foreground : Commons.Color.textSecondary
      font.family: Style.font.family
      font.pixelSize: Style.font.body
      font.weight: tile.current ? Font.DemiBold : Font.Normal
    }

    Rectangle {
      visible: tile.current
      readonly property real thickness: Math.max(2, Style.size(3))
      width: Style.size(12)
      height: thickness
      radius: thickness / 2
      anchors.horizontalCenter: parent.horizontalCenter
      anchors.bottom: parent.bottom
      anchors.bottomMargin: Style.spacing.xxs
      color: Commons.Color.accentMark
    }
  }

  MouseArea {
    id: area
    anchors.fill: parent
    hoverEnabled: true
    cursorShape: Qt.PointingHandCursor
    onClicked: tile.overview.goToWorkspace(tile.workspaceId)
  }

}
