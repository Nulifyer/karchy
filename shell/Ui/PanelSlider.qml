import QtQuick
import qs.Commons
import qs.Commons as Commons

Item {
  id: root

  property QtObject bar: null
  property real value: 0
  property real minimum: 0
  property real maximum: 1
  property real step: 0.05
  property bool integer: false
  // Sliders live in panels, on the popups surface. The unfilled track is the
  // selected fill inside a control's outline (3:1 on the surface), so it
  // shows where the slider runs and the fill still stands out on it.
  property color surface: Commons.Color.popups.background
  property color trackColor: Style.selectedFillFor(Commons.Color.popups.text, Commons.Color.accent)
  property color trackBorder: Style.outlineFor(fillColor, Style.normalBorderAlpha, surface)
  property color fillColor: Commons.Color.popups.text
  property color knobColor: Commons.Color.popups.text
  // Disabled, the fill and the knob take the disabled text color. A dimmed
  // slider (a muted volume) looks the same and still moves.
  property bool dimmed: false
  readonly property bool _dim: !enabled || dimmed
  readonly property color _fill: _dim ? Commons.Color.disabledText(fillColor, surface) : fillColor
  readonly property color _knob: _dim ? Commons.Color.disabledText(knobColor, surface) : knobColor
  property bool dragging: false
  property real trackHeight: Math.max(4, Math.round(Style.spacing.controlHeight * 0.11))
  property real knobSize: Math.max(14, Math.round(Style.spacing.controlHeight * 0.38))
  property real liveValue: value
  // A wheel over the slider moves it where nothing around it scrolls; in a
  // page or panel that scrolls, only while the slider has the keyboard or
  // once the page has rested (WheelGate, D-322). focusItem is what holds the
  // keyboard for it: a PageSlider.
  property Item focusItem: root

  // macOS-style notches. When > 1, that many evenly-spaced tick marks are cut
  // into the track (drawn in the panel background color, so only the part
  // crossing the track shows). Purely visual — snapping is the caller's job via
  // `integer`/`step` or an index-based value. Default 0 leaves the track plain.
  property int tickCount: 0
  property color tickColor: bar ? bar.background : Commons.Color.background

  onValueChanged: if (!dragging) liveValue = value

  // What a screen reader calls the slider, with its value ("Volume, 40%").
  // PageSlider names itself; a panel's slider is named by its panel.
  property string accessibleName: ""
  Accessible.role: Accessible.Slider
  Accessible.name: root.accessibleName

  signal moved(real value)
  signal released(real value)
  // A press on the track, before the value moves: PageSlider takes the
  // keyboard with it, so the arrow keys go on from where the click put it.
  signal pressed()

  // Right-click is a secondary action on the whole track — audio uses it to
  // mute the channel the slider belongs to. Dragging stays left-button only.
  signal rightClicked()

  implicitWidth: Style.space(200)
  implicitHeight: Math.max(Style.space(22), knobSize + Style.spacing.md)

  readonly property real range: Math.max(0.0001, maximum - minimum)
  readonly property real progress: Math.max(0, Math.min(1, (liveValue - minimum) / range))
  readonly property bool _hot: mouseArea.containsMouse || root.dragging
  // In a mirrored (right-to-left) layout the anchored fill already starts at
  // the right; the knob, ticks, and pointer are placed by x, so they flip here.
  readonly property bool mirrored: LayoutMirroring.enabled
  function trackX(fraction) {
    return track.x + track.width * (root.mirrored ? 1 - fraction : fraction)
  }

  Rectangle {
    id: track
    anchors.verticalCenter: parent.verticalCenter
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.leftMargin: root.knobSize / 2
    anchors.rightMargin: root.knobSize / 2
    height: root.trackHeight
    radius: height / 2
    color: root.trackColor
    border.color: root.trackBorder
    border.width: Math.max(1, Style.space(1))
  }

  Rectangle {
    id: fill
    anchors.verticalCenter: track.verticalCenter
    anchors.left: track.left
    height: track.height
    radius: track.radius
    color: root._fill
    width: track.width * root.progress

    Behavior on width {
      enabled: !root.dragging
      NumberAnimation { duration: Style.duration(140); easing.type: Easing.OutCubic }
    }
  }

  Repeater {
    model: root.tickCount > 1 ? root.tickCount : 0
    Rectangle {
      required property int index
      width: Math.max(1, Style.space(2))
      height: root.trackHeight + Style.space(4)
      radius: 1
      color: root.tickColor
      anchors.verticalCenter: track.verticalCenter
      x: root.trackX(index / (root.tickCount - 1)) - width / 2
    }
  }

  BorderSurface {
    id: knob
    width: root.knobSize
    height: root.knobSize
    radius: root.knobSize / 2
    color: root._knob
    borderSpec: Border.flat(root.surface, Style.border.surface)
    anchors.verticalCenter: track.verticalCenter
    x: root.trackX(root.progress) - width / 2
    scale: root._hot ? 1.15 : 1.0

    Behavior on x {
      enabled: !root.dragging
      NumberAnimation { duration: Style.duration(140); easing.type: Easing.OutCubic }
    }

    Behavior on scale {
      NumberAnimation { duration: Style.duration(110); easing.type: Easing.OutCubic }
    }
  }

  MouseArea {
    id: mouseArea
    anchors.fill: parent
    anchors.topMargin: -Style.targetOutset(root.height)
    anchors.bottomMargin: -Style.targetOutset(root.height)
    hoverEnabled: true
    cursorShape: root.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
    acceptedButtons: Qt.LeftButton | Qt.RightButton

    function valueFromX(x) {
      if (track.width <= 0) return root.minimum
      var fraction = Math.max(0, Math.min(1, (x - track.x) / track.width))
      if (root.mirrored) fraction = 1 - fraction
      var raw = root.minimum + fraction * root.range
      if (root.integer) raw = Math.round(raw)
      return Math.max(root.minimum, Math.min(root.maximum, raw))
    }

    onPressed: function(mouse) {
      if (mouse.button !== Qt.LeftButton) return
      root.pressed()
      root.dragging = true
      var next = valueFromX(mouse.x)
      root.liveValue = next
      root.moved(next)
    }
    onClicked: function(mouse) {
      if (mouse.button === Qt.RightButton) root.rightClicked()
    }
    onPositionChanged: function(mouse) {
      if (!root.dragging) return
      var next = valueFromX(mouse.x)
      root.liveValue = next
      root.moved(next)
    }
    onReleased: function(mouse) {
      if (mouse.button !== Qt.LeftButton) return
      root.dragging = false
      root.released(root.liveValue)
      root.liveValue = root.value
    }
    onWheel: function(wheel) {
      // A slider passing under the pointer mid-scroll leaves the rest of the
      // scroll to the page.
      if (!WheelGate.controlTakesIn(root, !!root.focusItem && root.focusItem.activeFocus)) {
        wheel.accepted = false
        return
      }
      // A sideways wheel or swipe (y === 0) isn't a step down: it is left
      // for whatever around the slider scrolls that way.
      if (wheel.angleDelta.y === 0) {
        wheel.accepted = false
        return
      }
      var delta = wheel.angleDelta.y > 0 ? root.step : -root.step
      var next = Math.max(root.minimum, Math.min(root.maximum, root.liveValue + delta))
      if (root.integer) next = Math.round(next)
      root.liveValue = next
      root.moved(next)
      root.released(next)
    }
  }
}
