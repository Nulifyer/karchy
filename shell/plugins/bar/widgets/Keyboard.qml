import QtQuick
import Quickshell
import qs.Ui
import qs.Commons

// The keyboard layout in use, as Windows' taskbar shows it: its short name
// (EN, DE, RU), only while two layouts or more are loaded. A click goes to
// the next layout, as the switch key does; a right-click opens Settings ›
// Input, where the layouts are chosen. The layouts and the one in use come
// from Ui/KeyboardLayouts, which the lock screen shares.
BarWidget {
  id: root
  moduleName: "karchy.keyboard"

  KeyboardLayouts { id: keyboard }

  visible: keyboard.several
  implicitWidth: visible ? button.implicitWidth : 0
  implicitHeight: button.implicitHeight

  WidgetButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: keyboard.current ? String(keyboard.current.short).toUpperCase() : ""
    tooltipText: keyboard.current ? keyboard.current.name : ""
    onPressed: function(b) {
      if (b === Qt.RightButton) root.bar.run("karchy-settings input")
      else keyboard.next()
    }
  }
}
