import Quickshell
import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// The text menu (shell/Ui/TextMenu.qml) on each kind of text it is for: a
// field, a password, a number, and text that can only be selected. Prints
// "RENDER text <field> <its text>" for each edit a person makes, and
// "RENDER left <field>" when the keyboard leaves one, which an open menu
// must not make it do.
//
//   tools/shell-render ../tools/shell-render.d/TextMenuGallery.qml \
//     "menu:0x0:click=60,35 text=hello Ctrl+a right=60,35"
Item {
  id: root

  property var shell: null
  property var manifest: null
  property string karchyPath: ""
  property bool opened: false

  function open(payload) { root.opened = true }
  function close() { root.opened = false }

  FloatingWindow {
    visible: root.opened
    implicitWidth: 420
    implicitHeight: 340
    color: Commons.Color.background

    TextField {
      id: name
      x: 20; y: 20; width: 240
      onTextEdited: console.log("RENDER text name", text)
      onActiveFocusChanged: if (!activeFocus) console.log("RENDER left name")
      Keys.onEscapePressed: console.log("RENDER escape name")
    }
    TextField {
      x: 20; y: 70; width: 240
      password: true
      onTextEdited: console.log("RENDER text password", text)
    }
    NumberField {
      x: 20; y: 120; fieldWidth: 160
      value: 42
      onModified: function(value) { console.log("RENDER text number", value) }
    }
    TextEdit {
      id: words
      x: 20; y: 170; width: 300
      readOnly: true
      selectByMouse: true
      text: "Text that can only be selected" // i18n: ignore
      color: Commons.Color.foreground
      selectionColor: Style.selectionFill
      font.family: Style.font.family
      font.pixelSize: Style.font.body
      onSelectedTextChanged: console.log("RENDER selected", selectedText)
      Keys.forwardTo: [wordsMenu]
      TextMenu { id: wordsMenu }
    }
  }
}
