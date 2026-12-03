import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons

// A slider on a window page (Settings › Sound's volumes, Displays' night
// light warmth): PanelSlider in the window's colors, as one Tab stop with a
// focus ring. Left and Right move it a step, Page Up and Page Down five,
// Home and End to its ends.
//
//   PageSlider {
//     accessibleName: "Output volume, 40%"
//     value: 0.4
//     onMoved: function(v) { … }       // while dragging
//     onReleased: function(v) { … }    // the drag's end, and each key step
//   }
//
// `liveValue` is the value under the pointer while `dragging`.
// `valueText` is the value in words ("40%", "12 px"), right-aligned in a
// column of one width on every page, so the tracks of all sliders end at one
// edge.
// `tickCount` marks that many evenly spaced stops on the track, for a slider
// over a short list of values (Settings › Fonts' text sizes).
Item {
  id: root

  property real value: 0
  property real minimum: 0
  property real maximum: 1
  property real step: 0.05
  property bool integer: false
  property string accessibleName: ""
  property string valueText: ""
  property alias tickCount: slider.tickCount
  // Drawn as disabled while it still moves: a muted volume.
  property alias dimmed: slider.dimmed
  readonly property bool dragging: slider.dragging
  readonly property real liveValue: slider.liveValue

  signal moved(real value)
  signal released(real value)
  // The secondary action on the track, as in the panels: sound mutes with it.
  signal rightClicked()

  function stepBy(direction) { root.setTo(value + direction * step) }

  function setTo(wanted) {
    var next = Math.max(minimum, Math.min(maximum, wanted))
    if (integer) next = Math.round(next)
    if (next !== value) root.released(next)
  }

  Layout.fillWidth: true
  implicitWidth: Style.space(200) + (_valueWidth > 0 ? _valueWidth + Style.spacing.huge : 0)
  implicitHeight: slider.implicitHeight + Style.spacing.md
  activeFocusOnTab: true
  Accessible.role: Accessible.Slider
  Accessible.name: root.accessibleName
  Keys.onLeftPressed: root.stepBy(LayoutMirroring.enabled ? 1 : -1)
  Keys.onRightPressed: root.stepBy(LayoutMirroring.enabled ? -1 : 1)
  Keys.onPressed: function(event) {
    if (event.key === Qt.Key_PageUp) root.stepBy(5)
    else if (event.key === Qt.Key_PageDown) root.stepBy(-5)
    else if (event.key === Qt.Key_Home) root.setTo(minimum)
    else if (event.key === Qt.Key_End) root.setTo(maximum)
    else return
    event.accepted = true
  }

  // The track starts at this item's left edge, where the dropdowns and
  // buttons above and below it start, and ends before the value; with none,
  // at the right edge. The knob's half at
  // each end, and the focus ring, lie outside the track.
  readonly property real overhang: slider.knobSize / 2
  readonly property real _valueWidth: valueText !== "" ? Style.space(56) : 0
  readonly property real _trackEnd: width - (_valueWidth > 0 ? _valueWidth + Style.spacing.huge : 0)

  Item {
    id: trackArea
    x: 0
    width: Math.max(0, root._trackEnd)
    height: root.height

    FocusRing {
      anchors.leftMargin: -(root.overhang + Style.spacing.sm)
      anchors.rightMargin: -(root.overhang + Style.spacing.sm)
      shown: root.activeFocus
      control: root
      radius: Style.radius.control
    }
  }

  Text {
    id: valueLabel
    visible: root.valueText !== ""
    x: root._trackEnd + Style.spacing.huge
    width: root._valueWidth
    anchors.verticalCenter: parent.verticalCenter
    textFormat: Text.PlainText
    text: root.valueText
    color: root.enabled ? Commons.Color.textSecondary : Commons.Color.textDisabled
    font.family: Style.font.family
    font.pixelSize: Style.font.body
    font.features: { "tnum": 1 }
    horizontalAlignment: Text.AlignRight
    elide: Text.ElideRight
  }

  PanelSlider {
    id: slider
    // Settings pages keep the wheel on the slider under the pointer.
    wheelYieldsToScroll: false
    anchors.top: parent.top
    anchors.bottom: parent.bottom
    x: -root.overhang
    width: trackArea.width + 2 * root.overhang
    // This item is the slider a screen reader sees.
    Accessible.ignored: true
    // A window, not a panel: the slider takes the window's colors.
    surface: Commons.Color.background
    trackColor: Style.selectedFillFor(Commons.Color.foreground, Commons.Color.accent)
    fillColor: Commons.Color.foreground
    knobColor: Commons.Color.foreground
    tickColor: Commons.Color.background
    minimum: root.minimum
    maximum: root.maximum
    step: root.step
    integer: root.integer
    value: root.value
    onPressed: root.forceActiveFocus(Qt.MouseFocusReason)
    onMoved: function(v) { root.moved(v) }
    onReleased: function(v) { root.released(v) }
    onRightClicked: root.rightClicked()
  }
}
