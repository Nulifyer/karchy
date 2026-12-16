import Quickshell
import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// The dropdowns (shell/Ui/Dropdown.qml, SearchableDropdown.qml) and a slider
// (PanelSlider.qml), for what the pointer and the keyboard do in them. Each
// list is longer than its popup shows, so it scrolls. Prints "RENDER chose
// <which> <value>" for each choice made and "RENDER slider <value>" for each
// move of the slider.
//
//   tools/shell-render ../tools/shell-render.d/DropdownGallery.qml \
//     "open:0x0:click=120,36"
Item {
  id: root

  property var shell: null
  property var manifest: null
  property string karchyPath: ""
  property bool opened: false

  function open(payload) { root.opened = true }
  function close() { root.opened = false }

  function numbered(count) {
    var out = []
    for (var i = 1; i <= count; i++) out.push({ value: "n" + i, label: "Option " + i }) // i18n: ignore
    return out
  }

  FloatingWindow {
    visible: root.opened
    implicitWidth: 560
    implicitHeight: 520
    color: Commons.Color.background

    Dropdown {
      x: 20; y: 20; width: 220
      showLabel: false
      accessibleName: "Plain" // i18n: ignore
      options: root.numbered(12)
      value: "n1"
      onChanged: function(value) { console.log("RENDER chose plain", value) }
    }

    SearchableDropdown {
      x: 300; y: 20; width: 220
      showLabel: false
      accessibleName: "Searchable" // i18n: ignore
      options: root.numbered(20)
      value: "n1"
      onChanged: function(value) { console.log("RENDER chose searchable", value) }
    }

    PanelSlider {
      x: 20; y: 440; width: 220
      minimum: 0
      maximum: 100
      step: 10
      integer: true
      value: 50
      onMoved: function(value) { console.log("RENDER slider", value) }
    }
  }
}
