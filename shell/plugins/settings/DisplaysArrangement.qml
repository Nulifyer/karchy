import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "DisplaysModel.js" as Model

// Settings › Displays' arrangement (D-236): each monitor that is on, at its
// place and size in the layout, numbered as Windows numbers displays. A click
// selects one for the settings under it; a drag moves it, and where it is let
// go it lands against an edge of another, pulled to the ends and the middle
// when close, as Windows lays displays out. With the keyboard, the arrows move
// the selected monitor the same way.
FocusScope {
  id: root

  property var monitors: []
  property string selected: ""
  // {"DP-3": 1, …}
  property var numbers: ({})
  property string mainName: ""
  // A change of the page is being applied: no new drag until it is.
  property bool busy: false

  signal chosen(string name)
  // Every monitor's position, as `karchy-settings-displays arrange` takes them.
  signal arranged(var args)

  readonly property var rects: Model.rects(root.monitors)
  // A drop that is being applied, shown where it landed until Hyprland
  // reports the monitors there.
  property var pending: null
  readonly property var shown: root.pending || root.rects

  // The monitor being dragged and where it is now, in layout pixels.
  property string dragName: ""
  property real dragX: 0
  property real dragY: 0
  readonly property var landing: root.dragName !== ""
    ? Model.snap(root.shown, root.dragName, root.dragX, root.dragY, root.pull) : null

  // The scale of the drawing, kept while a drag lasts so nothing moves under
  // the pointer.
  property var frozen: null
  readonly property var area: root.frozen || Model.bounds(root.shown)
  readonly property real margin: Style.size(24)
  readonly property real ratio: Math.max(0.001, Math.min((width - 2 * margin) / area.w, (height - 2 * margin) / area.h))
  readonly property real originX: (width - area.w * ratio) / 2
  readonly property real originY: (height - area.h * ratio) / 2
  // How close, in layout pixels, a monitor is pulled to an edge's end or middle.
  readonly property real pull: Style.size(16) / ratio

  onMonitorsChanged: root.pending = null

  function place(name, x, y) {
    var spot = Model.snap(root.shown, name, x, y, root.pull)
    if (!spot) return
    var layout = Model.moved(root.shown, name, spot.x, spot.y)
    if (!Model.changed(layout, root.monitors)) return
    root.pending = layout
    root.arranged(Model.arrangeArgs(layout))
  }

  function rectOf(name) {
    for (var i = 0; i < root.shown.length; i++) if (root.shown[i].name === name) return root.shown[i]
    return null
  }

  // Arrow keys: a step of 24 drawn pixels toward the key, then the same
  // landing as a drop; applied once the keys rest.
  property var keyTarget: null
  function nudge(dx, dy) {
    var r = root.keyTarget || root.rectOf(root.selected)
    if (!r || root.shown.length < 2 || root.busy) return
    var step = Style.size(24) / root.ratio
    var spot = Model.snap(root.shown, r.name, r.x + dx * step, r.y + dy * step, root.pull)
    if (!spot) return
    root.keyTarget = { name: r.name, x: spot.x, y: spot.y, w: r.w, h: r.h }
    keyRest.restart()
  }

  Timer {
    id: keyRest
    interval: 600
    onTriggered: {
      var t = root.keyTarget
      root.keyTarget = null
      if (t) root.place(t.name, t.x, t.y)
    }
  }

  activeFocusOnTab: root.shown.length > 0
  Accessible.role: Accessible.Grouping
  Accessible.name: Commons.I18n.t("displays.arrangementName").arg(root.numbers[root.selected] || "")

  // The ring shows while the keyboard is here and was used last, not after a
  // click on a monitor.
  property bool pointerFocus: false
  onActiveFocusChanged: if (!activeFocus) pointerFocus = false
  Keys.onPressed: function(event) {
    root.pointerFocus = false
    event.accepted = false
  }
  Keys.onLeftPressed: root.nudge(-1, 0)
  Keys.onRightPressed: root.nudge(1, 0)
  Keys.onUpPressed: root.nudge(0, -1)
  Keys.onDownPressed: root.nudge(0, 1)

  Rectangle {
    anchors.fill: parent
    color: "transparent"
    border.color: Style.normalBorderColor
    border.width: Style.normalBorderWidth
    radius: Style.cornerRadius

    FocusRing { shown: root.activeFocus && !root.pointerFocus; control: root }
  }

  // Where the dragged monitor will land.
  Rectangle {
    visible: !!root.landing
    readonly property var r: root.rectOf(root.dragName)
    x: root.landing && r ? root.originX + (root.landing.x - root.area.x) * root.ratio : 0
    y: root.landing && r ? root.originY + (root.landing.y - root.area.y) * root.ratio : 0
    width: r ? r.w * root.ratio - 2 : 0
    height: r ? r.h * root.ratio - 2 : 0
    radius: Style.cornerRadius
    color: "transparent"
    border.color: Commons.Color.accent
    border.width: Style.spacing.hairline
    opacity: 0.7
  }

  Repeater {
    model: root.shown
    delegate: Rectangle {
      id: tile
      required property var modelData
      readonly property bool dragged: root.dragName === modelData.name
      readonly property var keyed: root.keyTarget && root.keyTarget.name === modelData.name ? root.keyTarget : null
      readonly property bool isSelected: root.selected === modelData.name
      readonly property real layoutX: dragged ? root.dragX : keyed ? keyed.x : modelData.x
      readonly property real layoutY: dragged ? root.dragY : keyed ? keyed.y : modelData.y

      x: root.originX + (layoutX - root.area.x) * root.ratio
      y: root.originY + (layoutY - root.area.y) * root.ratio
      z: dragged ? 2 : isSelected ? 1 : 0
      width: modelData.w * root.ratio - 2
      height: modelData.h * root.ratio - 2
      radius: Style.cornerRadius
      color: isSelected ? Style.selectedAccentFill : hover.hovered ? Style.hoverFill : Style.normalFill
      border.color: isSelected ? Commons.Color.accent : Style.normalBorderColor
      border.width: isSelected ? Style.spacing.hairline * 2 : Style.spacing.hairline
      opacity: dragged ? 0.85 : 1

      Behavior on x { enabled: !tile.dragged; NumberAnimation { duration: Style.duration(Style.motion.fast); easing.type: Easing.OutCubic } }
      Behavior on y { enabled: !tile.dragged; NumberAnimation { duration: Style.duration(Style.motion.fast); easing.type: Easing.OutCubic } }

      ColumnLayout {
        anchors.centerIn: parent
        width: parent.width - Style.spacing.lg
        spacing: 0

        Text {
          Layout.fillWidth: true
          horizontalAlignment: Text.AlignHCenter
          textFormat: Text.PlainText
          text: String(root.numbers[tile.modelData.name] || "")
          color: Commons.Color.foreground
          font.family: Style.font.family
          font.pixelSize: Math.min(Style.font.displayLarge, Math.max(Style.font.body, tile.height * 0.35))
          font.bold: true
        }
        Text {
          Layout.fillWidth: true
          visible: tile.height > Style.size(56)
          horizontalAlignment: Text.AlignHCenter
          textFormat: Text.PlainText
          text: root.mainName === tile.modelData.name && root.shown.length > 1 ? Commons.I18n.t("displays.tileMain").arg(tile.modelData.name) : tile.modelData.name
          color: Commons.Color.textSecondary
          font.family: Style.font.family
          font.pixelSize: Style.font.caption
          elide: Text.ElideRight
        }
      }

      HoverHandler { id: hover; cursorShape: root.shown.length > 1 ? Qt.OpenHandCursor : Qt.PointingHandCursor }

      MouseArea {
        anchors.fill: parent
        cursorShape: tile.dragged ? Qt.ClosedHandCursor : undefined
        property point start
        property bool moving: false
        onPressed: function(mouse) {
          root.pointerFocus = true
          root.forceActiveFocus(Qt.MouseFocusReason)
          root.chosen(tile.modelData.name)
          start = Qt.point(mouse.x, mouse.y)
          moving = false
        }
        onPositionChanged: function(mouse) {
          if (root.busy || root.shown.length < 2) return
          var dx = mouse.x - start.x, dy = mouse.y - start.y
          if (!moving && Math.hypot(dx, dy) < Style.size(4)) return
          if (!moving) {
            moving = true
            root.frozen = root.area
            root.dragName = tile.modelData.name
          }
          var at = mapToItem(root, mouse.x, mouse.y)
          root.dragX = (at.x - start.x - root.originX) / root.ratio + root.area.x
          root.dragY = (at.y - start.y - root.originY) / root.ratio + root.area.y
        }
        onReleased: {
          if (!moving) return
          moving = false
          var name = root.dragName, x = root.dragX, y = root.dragY
          root.dragName = ""
          root.frozen = null
          root.place(name, x, y)
        }
        onCanceled: {
          moving = false
          root.dragName = ""
          root.frozen = null
        }
      }
    }
  }
}
