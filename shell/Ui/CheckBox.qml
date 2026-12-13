import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons

// A checkbox with its label: one of several things picked together and
// acted on by one button (the rows of a cleanup, a list to remove). A
// setting that takes effect at once is a ToggleSwitch, not this.
//
//   CheckBox {
//     text: "Trash"
//     checked: root.picked.trash === true
//     onToggled: root.pick("trash", !checked)
//   }
//
// Stateless about its value, as the kit's switches are: `toggled()` asks,
// the caller sets `checked`. The label is part of the control: a click on
// it, Space or Enter toggles. `bold` draws the label as a row's title.
Item {
  id: root

  property string text: ""
  property bool checked: false
  property bool bold: false
  property string accessibleName: text
  // A host that keeps the keyboard itself (a dialog) shows its cursor here.
  property bool hasCursor: false

  signal toggled()

  function press() { if (root.enabled) root.toggled() }

  implicitWidth: row.implicitWidth
  implicitHeight: Math.max(row.implicitHeight, Style.space(24))
  activeFocusOnTab: true
  opacity: enabled ? 1 : 0.5

  Accessible.role: Accessible.CheckBox
  Accessible.name: root.accessibleName
  Accessible.checkable: true
  Accessible.checked: root.checked
  Accessible.onToggleAction: root.press()
  Accessible.onPressAction: root.press()

  Keys.onReturnPressed: root.press()
  Keys.onEnterPressed: root.press()
  Keys.onSpacePressed: root.press()

  RowLayout {
    id: row
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.verticalCenter: parent.verticalCenter
    spacing: Style.spacing.lg

    BorderSurface {
      id: box
      implicitWidth: Style.space(18)
      implicitHeight: Style.space(18)
      Layout.alignment: Qt.AlignVCenter
      radius: Style.radius.control
      // Checked, the box is filled with the accent (3:1 on the page); the
      // focus ring then stands just outside it, with a line of the page
      // between, so it never merges with the fill.
      color: root.checked ? Commons.Color.accentMark
        : hover.hovered && root.enabled ? Style.controlFill(false, true, Commons.Color.foreground, Commons.Color.accent)
        : "transparent"
      borderSpec: Border.flat(root.checked ? Commons.Color.accentMark : Style.normalBorderColor, Style.border.control)

      Text {
        anchors.centerIn: parent
        visible: root.checked
        textFormat: Text.PlainText
        text: Icons.glyph("ui.check")
        color: Commons.Color.accentMarkText
        font.family: Icons.family
        font.pixelSize: Style.font.iconSmall
      }
      FocusRing {
        shown: root.activeFocus || root.hasCursor
        control: root
        anchors.margins: -(Style.focusBorderWidth + Math.max(1, Style.space(1)))
        radius: Style.radius.control + Style.focusBorderWidth
      }
    }

    Text {
      visible: root.text !== ""
      Layout.fillWidth: true
      textFormat: Text.PlainText
      text: root.text
      color: Commons.Color.foreground
      font.family: Style.font.family
      font.pixelSize: Style.font.body
      font.bold: root.bold
      elide: Text.ElideRight
    }
  }

  HoverHandler { id: hover; cursorShape: root.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor }
  TapHandler { onTapped: { root.forceActiveFocus(Qt.MouseFocusReason); root.press() } }
}
