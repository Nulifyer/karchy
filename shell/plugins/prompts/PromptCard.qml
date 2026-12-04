import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// What a prompt says and asks, laid out as the password dialog's card
// (plugins/polkit/PolkitAgent.qml, D-244): the heading, the detail under it
// in the secondary colour, the app's check boxes, then the buttons at the
// end of the row. The window or surface around it is the caller's.
ColumnLayout {
  id: root

  property string heading: ""
  property string detail: ""
  // [{ id, label, enabled }], and whether each is ticked now (a list of
  // its own, so a tick doesn't rebuild the boxes and lose the keyboard).
  property var checks: []
  property var checked: []
  // [{ id, label, primary, destructive, enabled }]
  property var buttons: []

  property string fontFamily: Style.font.menuFamily
  property color foreground: Commons.Color.polkit.text
  property color background: Commons.Color.polkit.background
  property color accent: Commons.Color.polkit.accent

  signal pressed(int index)
  signal toggled(int index)

  spacing: Style.spacing.xl

  ColumnLayout {
    Layout.fillWidth: true
    spacing: Style.spacing.xxs

    Text {
      textFormat: Text.PlainText
      Layout.fillWidth: true
      visible: text !== ""
      text: root.heading
      color: root.foreground
      font.family: root.fontFamily
      font.pixelSize: Style.font.subtitle
      wrapMode: Text.Wrap
      maximumLineCount: 8
      elide: Text.ElideRight
      Accessible.role: Accessible.Heading
      Accessible.name: text
    }

    Text {
      textFormat: Text.PlainText
      Layout.fillWidth: true
      visible: text !== ""
      text: root.detail
      color: Commons.Color.secondaryText(root.foreground, root.background)
      font.family: root.fontFamily
      font.pixelSize: Style.font.body
      wrapMode: Text.Wrap
      maximumLineCount: 16
      elide: Text.ElideRight
    }
  }

  ColumnLayout {
    Layout.fillWidth: true
    visible: root.checks.length > 0
    spacing: Style.spacing.xs

    Repeater {
      model: root.checks

      CheckBox {
        required property var modelData
        required property int index
        Layout.fillWidth: true
        text: modelData.label
        checked: !!root.checked[index]
        enabled: modelData.enabled
        onToggled: root.toggled(index)
      }
    }
  }

  // The buttons hold the keyboard as GTK's do: Tab goes through the check
  // boxes and the buttons, Enter and Space press the one it is on.
  function focusButton(i) {
    var b = buttonRepeater.itemAt(i)
    if (b) b.forceActiveFocus(Qt.TabFocusReason)
  }

  // The button the keyboard is on, or -1.
  function focusedButton() {
    for (var i = 0; i < buttonRepeater.count; i++) {
      var b = buttonRepeater.itemAt(i)
      if (b && b.activeFocus) return i
    }
    return -1
  }

  Row {
    id: row
    Layout.alignment: Qt.AlignRight
    spacing: Style.spacing.controlGap

    Repeater {
      id: buttonRepeater
      model: root.buttons

      Button {
        required property var modelData
        required property int index
        text: modelData.label
        width: Math.max(implicitWidth, Style.spacing.dialogButtonWidth)
        fontFamily: root.fontFamily
        foreground: root.foreground
        accent: root.accent
        bordered: true
        enabled: modelData.enabled
        focusable: true
        variant: modelData.destructive ? "destructive" : modelData.primary ? "primary" : "neutral"
        onClicked: root.pressed(index)
      }
    }
  }

  // The row's natural width: the window grows to fit a long row of buttons.
  readonly property real buttonsWidth: row.implicitWidth
}
