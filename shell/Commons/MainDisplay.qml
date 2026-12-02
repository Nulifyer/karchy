pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import "MainDisplayModel.js" as Model

// The main display, once for the whole shell (D-251): the one chosen in
// Settings › Displays ("Make this my main display"), or the one standing in
// for it while it is off (MainDisplayModel.js).
//
//   MainDisplay.name             "DP-3", "" with no display
//   MainDisplay.screen           its Quickshell screen, null with none
//   MainDisplay.focusedScreen()  the focused display's screen, else the main one
//   MainDisplay.ordered(list)    displays ({ name }) in Settings' order, main first
Singleton {
  id: root

  // Read in full on first use: a singleton is made when something first asks,
  // and that first answer must already be the chosen display.
  readonly property var rows: Model.parseBlocks(state.text())

  // Hyprland's monitors that Qt also has a screen for.
  readonly property var monitors: {
    var names = Quickshell.screens.map(function(screen) { return screen.name })
    var values = Hyprland.monitors.values
    var out = []
    for (var i = 0; i < values.length; i++)
      if (names.indexOf(values[i].name) >= 0) out.push({ name: values[i].name, id: values[i].id })
    // Before Hyprland has listed its monitors, Qt's order stands in for its ids.
    if (out.length === 0) for (var j = 0; j < names.length; j++) out.push({ name: names[j], id: j })
    return out
  }

  readonly property string name: Model.mainName(root.rows, root.monitors)
  readonly property var screen: screenNamed(root.name)

  function screenNamed(name) {
    var screens = Quickshell.screens
    for (var i = 0; i < screens.length; i++) if (screens[i].name === name) return screens[i]
    return screens.length > 0 ? screens[0] : null
  }

  function ordered(displays) {
    return Model.ordered(displays || [], root.rows, root.name)
  }

  function focusedScreen() {
    var monitor = Hyprland.focusedMonitor
    var name = monitor ? String(monitor.name || "") : ""
    var screens = Quickshell.screens
    for (var i = 0; i < screens.length; i++) if (screens[i].name === name) return screens[i]
    return root.screen
  }

  FileView {
    id: state
    path: (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state") + "/karchy/monitor-workspaces"
    blockLoading: true
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
  }
}
