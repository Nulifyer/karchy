import QtQuick
import Quickshell.Hyprland
import Quickshell.Io

// Hyprland's monitors and windows as they are now, for the places of Task
// manager's two windows. Hyprland tells nobody when a window is moved or
// sized, so it is asked when the answer is needed.
Item {
  id: root
  visible: false

  property var waiting: []

  // `then({ monitors, clients })`; both empty when Hyprland doesn't answer.
  function look(then) {
    root.waiting = root.waiting.concat([then])
    if (!proc.running) proc.running = true
  }

  // A floating window to a place and size in the layout.
  function place(address, rect) {
    var window = "window = \"address:" + address + "\""
    Hyprland.dispatch("hl.dsp.window.resize({ x = " + rect.width + ", y = " + rect.height + ", relative = false, " + window + " })")
    Hyprland.dispatch("hl.dsp.window.move({ x = " + rect.x + ", y = " + rect.y + ", relative = false, " + window + " })")
  }

  Process {
    id: proc
    command: ["sh", "-c", "printf '{\"monitors\":%s,\"clients\":%s}' \"$(hyprctl -j monitors)\" \"$(hyprctl -j clients)\""]
    stdout: StdioCollector { id: out }
    onExited: {
      var now = { monitors: [], clients: [] }
      try { now = JSON.parse(out.text) } catch (e) {}
      var asked = root.waiting
      root.waiting = []
      asked.forEach(function(then) { then(now) })
    }
  }
}
