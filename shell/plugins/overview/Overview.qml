import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import qs.Commons
import "OverviewModel.js" as Model
import "../window-switcher/SwitcherModel.js" as Names

// The workspace overview (Super+Tab, D-315), as Windows' Task View: on each
// monitor, the windows of the workspace it shows as pictures, and a strip of
// its workspaces 1-10, each a miniature of its windows. A click goes to a
// window or a workspace, a window dropped on a workspace moves there, and
// typing searches every workspace's windows.
//
// It decides nothing about the windows themselves. Going, moving and closing
// are Hyprland dispatches; what it draws is what Hyprland reports after them.
// The pictures are stills, taken when it opens (hyprland-toplevel-export
// through Quickshell's ScreencopyView) and let go when it closes.
Item {
  id: root

  property var shell: null
  property bool opened: false
  // The monitor whose overview has the keyboard: the one focused on opening.
  property string keyboardMonitor: ""
  // What is typed in the search, on that monitor.
  property string query: ""

  function open(payloadJson) {
    if (root.opened) return
    Hyprland.refreshMonitors()
    Hyprland.refreshWorkspaces()
    Hyprland.refreshToplevels()
    root.keyboardMonitor = root.keyboardMonitorName()
    root.query = ""
    root.opened = true
  }

  // The monitor that takes the keyboard: the focused one, else the active
  // window's, else the first, so there is always one to type into.
  function keyboardMonitorName() {
    var focused = Hyprland.focusedMonitor
    if (focused) return focused.name
    var active = Hyprland.activeToplevel
    if (active && active.monitor) return active.monitor.name
    var monitors = Hyprland.monitors.values
    return monitors.length > 0 ? monitors[0].name : ""
  }

  function close() {
    root.opened = false
    root.query = ""
  }

  function toggle() {
    if (root.opened) root.close()
    else root.open("{}")
  }

  ShellIpc {
    target: "overview"
    function state(): string { return root.opened ? "open" : "closed" }
    function toggle(): void { root.toggle() }
    // What it shows, while open: each window's workspace, minimized mark and
    // place in the order (for checks and agents).
    function windows(): string {
      return JSON.stringify(root.windows.map(function(w) {
        return { address: w.address, title: w.title, app: w.app, workspace: w.workspaceName, minimizedFrom: w.minimizedFrom, focus: w.focus }
      }))
    }
    function ping(): string { return "ok" }
  }

  // ---------------------------------------------------------------- windows

  function appOf(toplevel) {
    if (!toplevel) return ""
    if (toplevel.wayland && toplevel.wayland.appId) return String(toplevel.wayland.appId)
    var ipc = toplevel.lastIpcObject
    return ipc && ipc["class"] ? String(ipc["class"]) : ""
  }

  // Every window, as the plain records OverviewModel.js reads. Read again
  // whenever Hyprland's list or one of its windows changes.
  readonly property var windows: {
    if (!root.opened) return []
    var revision = DesktopEntries.applications.values.length
    var out = []
    var values = Hyprland.toplevels.values
    for (var i = 0; i < values.length; i++) {
      var t = values[i]
      var ipc = t.lastIpcObject || {}
      var workspace = t.workspace
      var app = root.appOf(t)
      var own = app !== "" && app === Quickshell.appId
      var entry = app !== "" && !own ? DesktopEntries.heuristicLookup(app) : null
      out.push({
        address: String(t.address).toLowerCase().replace(/^0x/, ""),
        toplevel: t,
        title: Names.label(t.title, app),
        app: app,
        own: own,
        appName: entry && entry.name ? String(entry.name) : app,
        icon: entry && entry.icon ? String(entry.icon) : "",
        workspaceId: workspace ? workspace.id : 0,
        workspaceName: workspace ? String(workspace.name) : "",
        monitor: t.monitor ? t.monitor.name : "",
        minimizedFrom: Model.minimizedFrom(ipc.tags),
        focus: typeof ipc.focusHistoryID === "number" ? ipc.focusHistoryID : -1,
        at: ipc.at || [0, 0],
        size: ipc.size || [0, 0],
      })
    }
    return out
  }

  // The app's icon: its desktop entry's, else one the icon theme has under
  // the app's name; "" draws a letter (or the shell window's own icon).
  function iconSource(w) {
    if (!w || w.app === "" || w.own) return ""
    if (w.icon.charAt(0) === "/") return Util.fileUrl(w.icon)
    return (w.icon !== "" ? Quickshell.iconPath(w.icon, true) : "")
      || Quickshell.iconPath(w.app, true) || Quickshell.iconPath(w.app.toLowerCase(), true)
  }

  // Quickshell's view of a window keeps no place or size; Hyprland's answer
  // to `clients` does, read again when a window moves, opens or changes.
  Connections {
    target: Hyprland
    enabled: root.opened
    function onRawEvent(event) {
      var name = String(event.name)
      // Alt+Tab while it is open switches windows as it does anywhere: the
      // overview gives way to the switcher, as Task View does.
      if (name === "custom" && Model.isWindowSwitch(String(event.data))) {
        root.close()
        return
      }
      if (["openwindow", "closewindow", "movewindowv2", "changefloatingmode", "fullscreen", "resizewindow", "windowtitlev2"].indexOf(name) >= 0)
        Hyprland.refreshToplevels()
      if (["createworkspacev2", "destroyworkspacev2", "moveworkspacev2", "renameworkspace"].indexOf(name) >= 0)
        Hyprland.refreshWorkspaces()
    }
  }

  // ------------------------------------------------------------- workspaces

  // Connector -> block of ten, from the file Hyprland keeps them in (as the
  // bar reads it).
  property var blocks: ({})

  FileView {
    path: (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state") + "/karchy/monitor-workspaces"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: {
      var next = {}
      var lines = String(text() || "").split("\n")
      for (var i = 0; i < lines.length; i++) {
        var fields = lines[i].split("\t")
        if (fields.length >= 3 && fields[1] !== "") next[fields[1]] = parseInt(fields[0], 10)
      }
      root.blocks = next
    }
  }

  function blockOf(monitor) {
    if (!monitor) return 0
    var block = root.blocks[monitor.name]
    if (block !== undefined) return block
    var active = monitor.activeWorkspace ? monitor.activeWorkspace.id : 0
    return active > 0 ? Model.blockOf(active) : 0
  }

  function monitorOfBlock(block) {
    for (var name in root.blocks) if (root.blocks[name] === block) return name
    return ""
  }

  // ---------------------------------------------------------------- actions
  //
  // Each goes to Hyprland: the overview never moves or focuses a window
  // itself, and the workspace rules (workspace-modes.lua) see the same moves
  // as from the keys.

  function dispatch(expression) {
    Hyprland.dispatch(expression)
  }

  function quote(text) { return JSON.stringify(String(text)) }

  // A workspace by id: its slot on the monitor whose block it is in, so a
  // workspace that doesn't exist yet is made there; a visiting one by its id.
  function workspaceExpression(id) {
    var monitor = root.monitorOfBlock(Model.blockOf(id))
    if (monitor !== "") return "o.workspaces.focus(" + Model.slotOf(id) + ", " + root.quote(monitor) + ")"
    return "hl.dsp.focus({ workspace = " + root.quote(id) + " })"
  }

  function goToWorkspace(id) {
    root.close()
    root.dispatch(root.workspaceExpression(id))
  }

  function goToWindow(w) {
    var action = Model.goAction(w, 0)
    if (!action) return
    root.close()
    if (action.focus) {
      root.dispatch("o.focus_window(" + root.quote("address:0x" + action.focus) + ")")
    } else {
      // Back on the workspace it was minimized from, as from the bar's
      // minimized indicator once there.
      var go = action.workspace > 0 ? "hyprctl dispatch " + Util.shellQuote(root.workspaceExpression(action.workspace)) + " >/dev/null; " : ""
      Util.execArgv(["bash", "-c", go + "exec karchy-hyprland-window-restore " + Util.shellQuote("0x" + action.restore)])
    }
  }

  function closeWindow(w) {
    if (w) root.dispatch("hl.dsp.window.close({ window = " + root.quote("address:0x" + w.address) + " })")
  }

  function dropWindow(w, id) {
    var action = Model.dropAction(w, id)
    if (!action) return
    var monitor = root.monitorOfBlock(Model.blockOf(id))
    if (monitor !== "") {
      root.dispatch("o.workspaces.move_window_to(" + root.quote("0x" + action.address) + ", " + Model.slotOf(id) + ", " + root.quote(monitor) + ")")
    } else {
      root.dispatch("hl.dsp.window.move({ workspace = " + root.quote(id) + ", follow = false, window = " + root.quote("address:0x" + action.address) + " })")
    }
  }

  // ------------------------------------------------------------------ view

  Variants {
    model: Quickshell.screens

    OverviewScreen {
      required property var modelData
      overview: root
      forScreen: modelData
    }
  }
}
