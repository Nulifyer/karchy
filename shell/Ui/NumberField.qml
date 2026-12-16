import QtQuick
import QtQuick.Controls as QQC
import qs.Commons
import qs.Commons as Commons
import "ScrollModel.js" as ScrollModel

Column {
  id: root

  property string label: ""
  property int value: 0
  property int from: 0
  property int to: 100
  property int stepSize: 1
  property color foreground: Commons.Color.foreground
  property color accent: Commons.Color.accent
  property string fontFamily: Style.font.family
  property real fontSize: Style.font.body
  property real fieldWidth: Style.spacing.numberFieldWidth
  property bool hasCursor: false
  property int horizontalAlignment: Qt.AlignHCenter
  // A field that names its values ("5 minutes", "Never"): the text for a
  // value, and the value a typed text stands for (NaN for none, which keeps
  // the value). Without them it is a plain number.
  property var format: null
  property var parse: null
  property bool _hovered: false
  property alias field: spin

  signal modified(int value)
  signal hovered(bool on)

  spacing: Style.spacing.md

  Text {
    textFormat: Text.PlainText
    visible: root.label !== ""
    text: root.label
    color: Commons.Color.secondaryText(root.foreground)
    font.family: root.fontFamily
    font.pixelSize: Style.font.bodySmall
  }

  // One step button: its sign in the theme's text color, the hover and
  // pressed fills of the kit; the disabled text color at the end of the range.
  component StepButton: Rectangle {
    property string glyph: ""
    property bool hot: false
    property bool down: false
    property bool live: true
    y: Border.top(spin._borderSpec)
    width: spin._stepWidth
    height: spin.height - Border.top(spin._borderSpec) - Border.bottom(spin._borderSpec)
    radius: Style.radius.control
    color: !live ? "transparent"
      : down ? Style.pressedFillFor(root.foreground, root.accent)
      : hot ? Style.hoverFillFor(root.foreground, root.accent)
      : "transparent"
    Text {
      anchors.centerIn: parent
      textFormat: Text.PlainText
      text: Icons.glyph(parent.glyph)
      color: parent.live ? root.foreground : Commons.Color.disabledText(root.foreground)
      font.family: Icons.family
      font.pixelSize: Style.font.icon
    }
  }

  QQC.SpinBox {
    id: spin
    width: root.fieldWidth
    implicitHeight: Math.max(Style.spacing.controlHeight, root.fontSize + Style.spacing.controlPaddingY * 2)
    from: root.from
    to: root.to
    stepSize: root.stepSize
    value: root.value
    editable: true
    textFromValue: function(value, locale) {
      return root.format ? root.format(value) : Number(value).toLocaleString(locale, "f", 0)
    }
    valueFromText: function(text, locale) {
      if (!root.parse) return Number.fromLocaleString(locale, text)
      var parsed = root.parse(text)
      return isNaN(parsed) ? spin.value : Math.round(parsed)
    }
    // A named value is typed in words and units.
    validator: root.parse ? anyText : wholeNumber
    RegularExpressionValidator { id: anyText; regularExpression: /.*/ }
    IntValidator { id: wholeNumber; locale: spin.locale.name; bottom: Math.min(spin.from, spin.to); top: Math.max(spin.from, spin.to) }
    font.family: root.fontFamily
    font.pixelSize: root.fontSize

    readonly property bool _focused: spin.activeFocus
    readonly property bool _hot: root._hovered || root.hasCursor
    readonly property var _borderSpec: Border.controlSpec(_focused || _hot ? "hover-cursor" : "normal", root.foreground, root.accent)

    // The step buttons, minus then plus, sit side by side at the field's end
    // as in GNOME's spin button (chevrons there read as a dropdown's): each a
    // 24 px target the full height of the field.
    readonly property real _stepWidth: Style.space(24)
    leftPadding: Border.left(_borderSpec) + Style.spacing.controlPaddingX
    rightPadding: Border.right(_borderSpec) + 2 * _stepWidth + Style.spacing.xs
    topPadding: Border.top(_borderSpec)
    bottomPadding: Border.bottom(_borderSpec)

    onValueModified: root.modified(value)

    // A notch steps it as its buttons do, where WheelGate lets a control
    // take the wheel (D-322); otherwise the page around it scrolls. Qt's own
    // wheel handling stays off. A MouseArea, not a WheelHandler: a wheel a
    // handler leaves goes no further than the spin box, and the page would
    // stop.
    // A notch is one step, however many events it comes in (a touchpad's
    // swipe, a high-resolution wheel).
    MouseArea {
      anchors.fill: parent
      z: 1
      acceptedButtons: Qt.NoButton
      property real turned: 0
      onWheel: function(wheel) {
        if (!spin.enabled || wheel.angleDelta.y === 0 || !WheelGate.controlTakesIn(spin, spin.activeFocus)) {
          turned = 0
          wheel.accepted = false
          return
        }
        const turn = ScrollModel.notches(turned, wheel.angleDelta.y)
        turned = turn.rest
        if (turn.steps === 0) return
        const before = spin.value
        for (let i = 0; i < Math.abs(turn.steps); i++) {
          if (turn.steps > 0) spin.increase()
          else spin.decrease()
        }
        if (spin.value !== before) root.modified(spin.value)
      }
    }

    background: BorderSurface {
      color: Style.controlFill(spin._focused, spin._hot, root.foreground, root.accent)
      borderSpec: spin._borderSpec
      radius: Style.radius.control

      FocusRing { shown: spin._focused || root.hasCursor; control: spin; textEntry: true }

      HoverHandler {
        onHoveredChanged: {
          root._hovered = hovered
          root.hovered(hovered)
        }
      }
    }

    up.indicator: StepButton {
      x: spin.width - Border.right(spin._borderSpec) - width
      glyph: "ui.add"
      hot: spin.up.hovered
      down: spin.up.pressed
      live: spin.enabled && spin.value < Math.max(spin.from, spin.to)
    }
    down.indicator: StepButton {
      x: spin.width - Border.right(spin._borderSpec) - 2 * width
      glyph: "ui.minus"
      hot: spin.down.hovered
      down: spin.down.pressed
      live: spin.enabled && spin.value > Math.min(spin.from, spin.to)
    }

    // A value too long for the field ("30 seconds before" in a narrow page
    // at a large text size) ends in "…" as a dropdown's does, and shows in
    // full, scrolling, while it is typed in. It never draws past the frame.
    contentItem: TextInput {
      id: entry
      text: spin.displayText
      font: spin.font
      clip: true
      color: activeFocus ? root.foreground : "transparent"
      selectionColor: Style.selectionFillFor(root.foreground, root.accent)
      selectedTextColor: root.foreground
      horizontalAlignment: root.horizontalAlignment
      verticalAlignment: Qt.AlignVCenter
      readOnly: !spin.editable
      validator: spin.validator
      inputMethodHints: Qt.ImhFormattedNumbersOnly
      Keys.forwardTo: [textMenu]
      TextMenu { id: textMenu }

      Text {
        anchors.fill: parent
        visible: !entry.activeFocus
        textFormat: Text.PlainText
        text: entry.text
        font: entry.font
        color: root.foreground
        elide: Text.ElideRight
        horizontalAlignment: entry.horizontalAlignment
        verticalAlignment: Qt.AlignVCenter
      }
    }
  }
}
