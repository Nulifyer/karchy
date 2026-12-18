import QtQuick
import qs.Commons
import qs.Commons as Commons

// The right-click menu of text: Cut, Copy, Paste and Select all in a field,
// Copy and Select all in text that can only be selected, as in a Windows
// text box. Ui/TextField and Ui/NumberField have it. Text to select gets it
// so:
//
//   TextEdit {
//     readOnly: true
//     selectByMouse: true
//     Keys.forwardTo: [menu]
//     TextMenu { id: menu }
//   }
//
// The keyboard stays in the field while the menu is open, because many
// fields save, close or drop what was typed once it leaves them. The field
// hands its keys here first (`Keys.forwardTo`): the menu key and Shift+F10
// open the menu at the caret, and an open menu takes them all.
Item {
  id: root

  readonly property Item field: parent
  readonly property ContextMenu menu: loader.item
  readonly property bool opened: menu !== null && menu.opened
  // A password is pasted, and never copied out.
  readonly property bool secret: field.echoMode !== undefined && field.echoMode !== TextInput.Normal

  anchors.fill: parent

  function openAt(x, y) {
    loader.active = true
    root.menu.openAt(root, x, y, root.entries())
  }

  function entries() {
    const field = root.field
    const some = field.selectedText !== ""
    const copy = { label: Commons.I18n.t("common.copy"), icon: "files.copy", keys: "Ctrl+C", enabled: some && !root.secret, run: function() { field.copy() } }
    const all = { label: Commons.I18n.t("common.selectAll"), keys: "Ctrl+A", enabled: field.length > 0, run: function() { field.selectAll() } }
    if (field.readOnly) return [copy, all]
    return [
      { label: Commons.I18n.t("common.cut"), icon: "files.cut", keys: "Ctrl+X", enabled: some && !root.secret, run: function() { field.cut() } },
      copy,
      { label: Commons.I18n.t("common.paste"), icon: "files.paste", keys: "Ctrl+V", enabled: field.canPaste, run: function() { field.paste() } },
      { separator: true },
      all
    ]
  }

  Keys.onPressed: function(event) {
    if (root.opened) {
      if (event.key === Qt.Key_Escape || Util.opensMenu(event)) root.menu.close()
      else root.menu.handleKey(event)
      event.accepted = true
    } else if (Util.opensMenu(event)) {
      const caret = root.field.cursorRectangle
      root.openAt(Util.clamp(caret.x, 0, root.width), caret.y + caret.height)
      event.accepted = true
    }
  }

  Connections {
    target: root.field
    function onActiveFocusChanged() { if (root.opened && !root.field.activeFocus) root.menu.close() }
  }

  // Whether a press at x lands on the selection. positionAt gives the caret
  // place nearest the press, so a press on the last half of the last selected
  // character gives the selection's end, as one past it does: the edge of
  // that character tells them apart. positionToRectangle leaves out the
  // field's padding, which positionAt takes off.
  function onSelection(at, x) {
    const field = root.field
    if (field.selectionStart === field.selectionEnd) return false
    if (at > field.selectionStart && at < field.selectionEnd) return true
    const textX = x - (field.leftPadding || 0)
    if (at === field.selectionEnd) return textX <= field.positionToRectangle(at).x
    if (at === field.selectionStart) return textX >= field.positionToRectangle(at).x
    return false
  }

  // The right button puts the caret where it is pressed, except on what is
  // already selected.
  MouseArea {
    anchors.fill: parent
    acceptedButtons: Qt.RightButton
    onClicked: function(mouse) {
      InputMode.pointerMoved()
      const field = root.field
      if (!field.activeFocus) field.forceActiveFocus(Qt.MouseFocusReason)
      const at = field.positionAt(mouse.x, mouse.y)
      if (!field.readOnly && !root.onSelection(at, mouse.x)) {
        field.deselect()
        field.cursorPosition = at
      }
      root.openAt(mouse.x, mouse.y)
    }
  }

  // Made the first time it is asked for: most fields never are.
  Loader {
    id: loader
    active: false
    sourceComponent: ContextMenu {
      parent: root.Window.window ? root.Window.window.contentItem : root
      focus: false
    }
  }
}
