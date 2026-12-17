import Quickshell
import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// The bar's buttons (shell/Ui/WidgetButton.qml, BarIconButton.qml) with what
// a screen reader is told of each: a label, an icon with a tooltip, the same
// icon after its tooltip is emptied (as a widget does while its panel is
// open), an icon named by accessibleName, and an icon with neither. Prints
// one "RENDER name <which> <name>|<description>|<ignored>" a button.
//
//   tools/shell-render ../tools/shell-render.d/BarNamesGallery.qml shot:0x0
Item {
  id: root

  property var shell: null
  property var manifest: null
  property string karchyPath: ""
  property bool opened: false

  function open(payload) { root.opened = true }
  function close() { root.opened = false }

  function told(which, button) {
    console.log("RENDER name", which, button.Accessible.name + "|" + button.Accessible.description + "|" + button.Accessible.ignored)
  }

  FloatingWindow {
    visible: root.opened
    implicitWidth: 320
    implicitHeight: 60
    color: Commons.Color.bar.background

    Row {
      x: 10; y: 10
      // i18n: ignore (a test's made-up words)
      WidgetButton { id: label; text: "12:43"; tooltipText: "Wednesday\n16 December" }
      // i18n: ignore
      BarIconButton { id: icon; text: Icons.glyph("brand.karchy"); tooltipText: "4 containers running\nPodman" }
      // i18n: ignore
      BarIconButton { id: emptied; text: Icons.glyph("brand.karchy"); tooltipText: "Clipboard" }
      // i18n: ignore
      BarIconButton { id: named; text: Icons.glyph("brand.karchy"); accessibleName: "Menu" }
      BarIconButton { id: nameless; text: Icons.glyph("brand.karchy") }
    }
    Timer {
      interval: 300
      running: root.opened
      onTriggered: {
        emptied.tooltipText = ""
        root.told("label", label)
        root.told("icon", icon)
        root.told("emptied", emptied)
        root.told("named", named)
        root.told("nameless", nameless)
      }
    }
  }
}
