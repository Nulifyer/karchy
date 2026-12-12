import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "OverviewModel.js" as Model
import "../window-switcher/SwitcherModel.js" as Names

// One window in the overview: its app's icon and title above a still of it,
// as Task View shows a window. A click goes to it, × or a middle click closes
// it, and it can be dragged onto a workspace in the strip. A minimized one is
// dimmed and carries the minimized mark, as in Alt+Tab's switcher.
Item {
  id: tile

  property var overview: null
  property var window: null
  property string title: ""
  // Where the window is, while a search shows windows from every workspace.
  property string where: ""
  property bool chosen: false
  property int headerHeight: Style.size(28)
  // The size a dragged still shrinks to fit: about a workspace in the strip.
  property size dragSize: Qt.size(Style.size(200), Style.size(120))
  // Opening: the still starts where the window is on the monitor (in the
  // parent's coordinates, its width and height the window's) and moves into
  // its place while the title fades in, as GNOME's overview opens. A
  // minimized window, with no place on screen, only fades in.
  property bool enter: false
  property rect enterFrom: Qt.rect(0, 0, 0, 0)
  // The overview is on screen: the move starts then, not while the overlay
  // waits for its size, unseen.
  property bool revealed: true
  // 0 where the window is, 1 in its place.
  property real entered: 1
  readonly property bool enterMoves: enterFrom.width > 0 && enterFrom.height > 0

  // Where the pointer is while the still is dragged, and where it was let
  // go, in the window's coordinates: the screen finds the workspace there.
  signal dragMoved(point at)
  signal dragEnded(point at)
  // The drag ended without a drop: the grab was taken away.
  signal dragCanceled()

  z: mouse.drag.active ? 1 : 0
  opacity: enterMoves ? 1 : entered

  // The still's top-left corner stays put under the scale, then moves.
  transform: [
    Scale {
      origin.x: 0
      origin.y: tile.headerHeight
      xScale: tile.enterMoves ? 1 + (tile.enterFrom.width / Math.max(1, tile.width) - 1) * (1 - tile.entered) : 1
      yScale: tile.enterMoves ? 1 + (tile.enterFrom.height / Math.max(1, tile.height - tile.headerHeight) - 1) * (1 - tile.entered) : 1
    },
    Translate {
      x: tile.enterMoves ? (tile.enterFrom.x - tile.x) * (1 - tile.entered) : 0
      y: tile.enterMoves ? (tile.enterFrom.y - tile.y - tile.headerHeight) * (1 - tile.entered) : 0
    }
  ]

  NumberAnimation {
    id: enterAnimation
    target: tile
    property: "entered"
    from: 0
    to: 1
    duration: Style.duration(Style.motion.slow)
    easing.type: Easing.OutCubic
  }

  property bool enterWaiting: false
  function startEnter() {
    if (!enterWaiting || !revealed) return
    enterWaiting = false
    enterAnimation.start()
  }
  Component.onCompleted: {
    if (!tile.enter || Style.duration(Style.motion.slow) <= 0) return
    entered = 0
    enterWaiting = true
    startEnter()
  }
  onRevealedChanged: startEnter()

  readonly property bool minimized: window ? Model.isMinimized(window) : false
  readonly property bool hot: mouse.containsMouse || (chosen && InputMode.keyboard)
  readonly property int iconSize: Style.size(20)
  readonly property string iconSource: overview ? overview.iconSource(window) : ""
  readonly property string ownIcon: window && window.own ? Names.ownIcon(window.title) : ""

  // Under the header and the still, so × takes its own clicks.
  MouseArea {
    id: mouse
    anchors.fill: parent
    hoverEnabled: true
    acceptedButtons: Qt.LeftButton | Qt.MiddleButton
    drag.target: still
    // Where the button went down: the point of the still that stays under
    // the pointer while it is dragged.
    property point pressAt: Qt.point(width / 2, height / 2)
    onPressed: function(event) { pressAt = Qt.point(event.x, event.y) }
    drag.threshold: Style.spacing.lg
    cursorShape: drag.active ? Qt.ClosedHandCursor : Qt.PointingHandCursor
    onClicked: function(event) {
      if (event.button === Qt.MiddleButton) tile.overview.closeWindow(tile.window)
      else tile.overview.goToWindow(tile.window)
    }
    onPositionChanged: function(event) {
      if (drag.active) tile.dragMoved(mapToItem(null, event.x, event.y))
    }
    onReleased: function(event) {
      if (!drag.active) return
      tile.dragEnded(mapToItem(null, event.x, event.y))
      still.x = 0
      still.y = tile.headerHeight
    }
    // The pointer taken away mid-drag (another surface grabbed it): the still
    // goes back and the workspace under it is no longer marked.
    onCanceled: {
      tile.dragCanceled()
      still.x = 0
      still.y = tile.headerHeight
    }
  }

  // ---------------------------------------------------------- the header

  Item {
    id: header
    width: parent.width
    height: tile.headerHeight
    opacity: tile.entered

    Item {
      id: icon
      width: tile.iconSize
      height: tile.iconSize
      anchors.verticalCenter: parent.verticalCenter
      opacity: tile.minimized ? Style.opacity.mark : 1

      Image {
        id: picture
        anchors.fill: parent
        source: tile.iconSource
        sourceSize.width: tile.iconSize * 2
        sourceSize.height: tile.iconSize * 2
        fillMode: Image.PreserveAspectFit
        asynchronous: true
        visible: status === Image.Ready
      }

      Rectangle {
        anchors.fill: parent
        visible: !picture.visible
        radius: Style.radius.control
        color: Style.normalFill

        Text {
          anchors.centerIn: parent
          textFormat: Text.PlainText
          text: tile.ownIcon !== "" ? Icons.glyph(tile.ownIcon) : Names.initial(tile.window && !tile.window.own ? tile.window.app : "", tile.title)
          color: Commons.Color.foreground
          font.family: tile.ownIcon !== "" ? Icons.family : Style.font.family
          font.pixelSize: Style.font.body
          font.weight: Font.DemiBold
        }
      }
    }

    Rectangle {
      visible: tile.minimized
      width: Style.size(14)
      height: width
      radius: width / 2
      anchors.right: icon.right
      anchors.bottom: icon.bottom
      anchors.rightMargin: -Style.spacing.xs
      anchors.bottomMargin: -Style.spacing.xs
      color: Commons.Color.background
      border.width: Style.spacing.hairline
      border.color: Commons.Color.textSecondary

      Text {
        anchors.centerIn: parent
        textFormat: Text.PlainText
        text: Icons.glyph("window.minimized")
        color: Commons.Color.foreground
        font.family: Icons.family
        font.pixelSize: Style.font.iconSmall
      }
    }

    Row {
      anchors.left: icon.right
      anchors.leftMargin: Style.spacing.md
      anchors.right: closeButton.left
      anchors.rightMargin: Style.spacing.sm
      anchors.verticalCenter: parent.verticalCenter
      spacing: Style.spacing.md

      Text {
        id: titleText
        width: Math.min(implicitWidth, parent.width - (whereText.visible ? whereText.implicitWidth + parent.spacing : 0))
        textFormat: Text.PlainText
        text: tile.title
        color: tile.minimized ? Commons.Color.textSecondary : Commons.Color.foreground
        font.family: Style.font.family
        font.pixelSize: Style.font.body
                elide: Text.ElideRight
      }

      Text {
        id: whereText
        visible: tile.where !== ""
        textFormat: Text.PlainText
        text: tile.where
        color: Commons.Color.textSecondary
        font.family: Style.font.family
        font.pixelSize: Style.font.bodySmall
        anchors.baseline: titleText.baseline
      }
    }

    // × shows on the window under the pointer and the one the keyboard is on.
    Rectangle {
      id: closeButton
      width: Style.size(22)
      height: width
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      radius: Style.radius.control
      visible: tile.hot
      color: closeArea.containsMouse ? Style.hoverFillFor(Commons.Color.foreground, Commons.Color.accent, Commons.Color.urgent) : "transparent"

      Text {
        anchors.centerIn: parent
        text: Icons.glyph("ui.close")
        color: Commons.Color.foreground
        font.family: Icons.family
        font.pixelSize: Style.font.icon
      }

      MouseArea {
        id: closeArea
        anchors.fill: parent
        anchors.margins: -Style.targetOutset(parent.width)
        hoverEnabled: true
        onClicked: tile.overview.closeWindow(tile.window)
      }

      PanelToolTip {
        visible: closeArea.containsMouse
        text: Commons.I18n.t("overview.close")
      }
    }
  }

  // ---------------------------------------------------------- the still

  Item {
    id: still
    x: 0
    y: tile.headerHeight
    width: tile.width
    height: tile.height - tile.headerHeight
    z: mouse.drag.active ? 10 : 0

    // Dragged, the still shrinks around the pointer to the size of a
    // workspace in the strip, so the strip stays in view.
    transform: Scale {
      origin.x: mouse.pressAt.x
      origin.y: mouse.pressAt.y - tile.headerHeight
      xScale: mouse.drag.active ? Math.min(1, tile.dragSize.width / Math.max(1, still.width), tile.dragSize.height / Math.max(1, still.height)) : 1
      yScale: xScale
    }

    Rectangle {
      id: frame
      anchors.fill: parent
      radius: Style.radius.control
      color: Commons.Color.background
      border.width: Style.border.control
      border.color: mouse.containsMouse ? Style.hoverBorderColor : Style.normalBorderColor
    }

    // No still (one moved while the overview is open can't be taken again
    // until it reopens): the app's icon on the window's frame.
    Image {
      anchors.centerIn: parent
      visible: !capture.hasContent
      width: Math.min(parent.width, parent.height) / 3
      height: width
      source: tile.iconSource
      sourceSize.width: width
      sourceSize.height: height
      fillMode: Image.PreserveAspectFit
      asynchronous: true
      opacity: tile.minimized ? Style.opacity.mark : 1
    }

    ScreencopyView {
      id: capture
      readonly property real sourceAspect: sourceSize.width > 0 && sourceSize.height > 0 ? sourceSize.width / sourceSize.height : still.width / Math.max(1, still.height)
      anchors.centerIn: parent
      width: Math.min(still.width - 2 * frame.border.width, (still.height - 2 * frame.border.width) * sourceAspect)
      height: width / sourceAspect
      captureSource: tile.window && tile.window.toplevel ? tile.window.toplevel.wayland : null
      live: false
      opacity: tile.minimized ? Style.opacity.mark : 1
    }

    // Over the picture, which would otherwise cover the ring where it fills
    // the frame.
    FocusRing { shown: tile.chosen }
  }
}
