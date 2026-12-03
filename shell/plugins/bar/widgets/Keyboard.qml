import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import qs.Ui
import qs.Commons

// The keyboard layout in use, as Windows' taskbar shows it: its short name
// (EN, DE, RU), only while two layouts or more are loaded. A click goes to
// the next layout, as the switch key does; a right-click opens Settings ›
// Input, where the layouts are chosen. It reacts to Hyprland's events (a
// layout switched, the config reloaded with a new list) and asks nothing on
// a timer.
BarWidget {
  id: root
  moduleName: "karchy.keyboard"

  // { id, name, short, latin } in order, from karchy-settings-input.
  property var layouts: []
  property int active: 0
  // The keyboard whose layout is shown: Hyprland's main one. Each keyboard
  // holds its own layout, and the main one is the one typed on last.
  property string keyboard: ""

  readonly property var current: layouts.length > 0 ? layouts[Math.min(active, layouts.length - 1)] : null

  visible: layouts.length > 1
  implicitWidth: visible ? button.implicitWidth : 0
  implicitHeight: button.implicitHeight

  function refresh() {
    layoutsProc.running = true
    devicesProc.running = true
  }

  Component.onCompleted: refresh()

  Process {
    id: layoutsProc
    command: ["karchy-settings-input", "status"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        try { root.layouts = JSON.parse(text).layouts || [] } catch (e) {}
      }
    }
  }

  Process {
    id: devicesProc
    command: ["hyprctl", "-j", "devices"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        try {
          var keyboards = JSON.parse(text).keyboards || []
          for (var i = 0; i < keyboards.length; i++) {
            if (!keyboards[i].main) continue
            root.keyboard = String(keyboards[i].name)
            root.active = Number(keyboards[i].active_layout_index) || 0
          }
        } catch (e) {}
      }
    }
  }

  // activelayout>>KEYBOARD,LAYOUT NAME; the name is xkeyboard-config's, the
  // same the layouts carry.
  Connections {
    target: Hyprland
    function onRawEvent(event) {
      var name = String(event.name)
      if (name === "configreloaded") {
        root.refresh()
      } else if (name === "activelayout") {
        var data = String(event.data)
        var comma = data.indexOf(",")
        if (root.keyboard !== "" && data.slice(0, comma) !== root.keyboard) return
        var layout = data.slice(comma + 1)
        for (var i = 0; i < root.layouts.length; i++) {
          if (root.layouts[i].name === layout) { root.active = i; return }
        }
        devicesProc.running = true
      }
    }
  }

  WidgetButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: root.current ? String(root.current.short).toUpperCase() : ""
    tooltipText: root.current ? root.current.name : ""
    onPressed: function(b) {
      if (b === Qt.RightButton) root.bar.run("karchy-settings input")
      else Quickshell.execDetached(["hyprctl", "switchxkblayout", "all", "next"])
    }
  }
}
