import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io

// The person's keyboard layouts and the one in use, for the bar's layout
// indicator and the lock screen (D-291). It reacts to Hyprland's events (a
// layout switched, the config reloaded with a new list) and asks nothing on
// a timer; while `watching` is false it ignores them.
QtObject {
  id: root

  // { id, name, short, latin } in order, from karchy-settings-input.
  property var layouts: []
  property int active: 0
  property bool watching: true
  // The keyboard whose layout is shown: Hyprland's main one. Each keyboard
  // holds its own layout, and the main one is the one typed on last.
  property string keyboard: ""

  readonly property var current: layouts.length > 0 ? layouts[Math.min(active, layouts.length - 1)] : null
  readonly property bool several: layouts.length > 1

  function refresh() {
    layoutsProc.running = true
    devicesProc.running = true
  }

  // The next layout, as the switch key goes (Left Alt + Left Shift).
  function next() {
    Quickshell.execDetached(["hyprctl", "switchxkblayout", "all", "next"])
  }

  Component.onCompleted: if (watching) refresh()
  onWatchingChanged: if (watching) refresh()

  property Process layoutsProc: Process {
    command: ["karchy-settings-input", "status"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        try { root.layouts = JSON.parse(text).layouts || [] } catch (e) {}
      }
    }
  }

  property Process devicesProc: Process {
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
  property Connections events: Connections {
    target: Hyprland
    enabled: root.watching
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
        root.devicesProc.running = true
      }
    }
  }
}
