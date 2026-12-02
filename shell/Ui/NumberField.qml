import QtQuick
import QtQuick.Controls as QQC
import qs.Commons
import qs.Commons as Commons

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

    leftPadding: Border.left(_borderSpec) + Style.spacing.controlPaddingX
    rightPadding: Border.right(_borderSpec) + Style.spacing.controlPaddingX
    topPadding: Border.top(_borderSpec)
    bottomPadding: Border.bottom(_borderSpec)

    onValueModified: root.modified(value)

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

    contentItem: TextInput {
      text: spin.displayText
      font: spin.font
      color: root.foreground
      selectionColor: Style.selectionFillFor(root.foreground, root.accent)
      selectedTextColor: root.foreground
      horizontalAlignment: root.horizontalAlignment
      verticalAlignment: Qt.AlignVCenter
      readOnly: !spin.editable
      validator: spin.validator
      inputMethodHints: Qt.ImhFormattedNumbersOnly
    }
  }
}
