import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui

BarWidget {
  id: root
  moduleName: "karchy.workspaces"

  // Every monitor has workspaces 1-10 of its own, which Hyprland numbers in a
  // block of ten per monitor: 1-10, 11-20, and so on (see
  // default/hypr/monitor-workspaces.lua). Each bar shows its own monitor's block,
  // numbered 1-10, and the one that monitor shows, whichever monitor has focus.
  readonly property int slots: 10

  readonly property var monitor: {
    var window = root.QsWindow.window
    var screen = window ? window.screen : null
    return screen ? Hyprland.monitorFor(screen) : Hyprland.focusedMonitor
  }
  readonly property string monitorName: root.monitor ? root.monitor.name : ""

  // Connector -> block, from the file Hyprland keeps them in.
  property var blocks: ({})

  function readBlocks(text) {
    var next = {}
    var lines = String(text || "").split("\n")
    for (var i = 0; i < lines.length; i++) {
      var fields = lines[i].split("\t")
      if (fields.length >= 3 && fields[1] !== "") next[fields[1]] = parseInt(fields[0], 10)
    }
    root.blocks = next
  }

  FileView {
    path: (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state") + "/karchy/monitor-workspaces"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: root.readBlocks(text())
    onLoadFailed: root.readBlocks("")
  }

  function blockOf(id) {
    return Math.floor((id - 1) / root.slots)
  }

  function slotOf(id) {
    return (id - 1) % root.slots + 1
  }

  function activeWorkspaceId() {
    return root.monitor && root.monitor.activeWorkspace ? root.monitor.activeWorkspace.id : -1
  }

  // Until Hyprland has written the file, the workspace a monitor shows is in
  // its own block.
  readonly property int block: {
    var block = root.blocks[root.monitorName]
    if (block !== undefined) return block
    var active = root.activeWorkspaceId()
    return active > 0 ? root.blockOf(active) : 0
  }

  function workspaceById(id) {
    var values = Hyprland.workspaces.values
    for (var i = 0; i < values.length; i++) {
      if (values[i].id === id) return values[i]
    }

    return null
  }

  // The first five of the monitor's own, and any of the rest that exist. After
  // them come workspaces that are only visiting: those of a monitor that is
  // unplugged, which had no room to join this one's.
  function workspaceIds() {
    var base = root.block * root.slots
    var ids = [base + 1, base + 2, base + 3, base + 4, base + 5]
    var guests = []
    var values = Hyprland.workspaces.values

    for (var i = 0; i < values.length; i++) {
      var id = values[i].id
      if (id <= 0) continue
      if (root.blockOf(id) === root.block) {
        if (ids.indexOf(id) === -1) ids.push(id)
      } else if (values[i].monitor && values[i].monitor.name === root.monitorName) {
        guests.push(id)
      }
    }

    ids.sort(function(left, right) { return left - right })
    guests.sort(function(left, right) { return left - right })
    return ids.concat(guests)
  }

  function dispatch(expression) {
    if (root.bar) root.bar.run("hyprctl dispatch " + Util.shellQuote(expression))
  }

  function focusWorkspace(id) {
    if (root.blockOf(id) === root.block) {
      root.dispatch("o.workspaces.focus(" + root.slotOf(id) + ", \"" + root.monitorName + "\")")
    } else {
      root.dispatch("hl.dsp.focus({ workspace = \"" + id + "\" })")
    }
  }

  // Windows that asked for focus and were not given it, by address: the
  // workspace holding one is drawn in the bar's urgent color. Hyprland says so
  // in its "urgent" event and keeps the mark until the window is focused. Here
  // it also goes once another window on the same workspace is focused, since
  // the workspace has been looked at by then, and when the window closes.
  // Quickshell's own workspace.urgent drops the mark on any switch to the
  // workspace, and a request made under the lock screen switches there and
  // back (default/hypr/activation.lua), so it would be lost.
  property var urgentWindows: ({})

  function toplevelByAddress(address) {
    var values = Hyprland.toplevels.values
    for (var i = 0; i < values.length; i++) {
      if (values[i].address === address) return values[i]
    }

    return null
  }

  function markUrgent(address) {
    if (address === "" || root.urgentWindows[address] === true) return
    var active = Hyprland.activeToplevel
    if (active && active.address === address) return
    var next = Object.assign({}, root.urgentWindows)
    next[address] = true
    root.urgentWindows = next
  }

  function clearUrgent(addresses) {
    var next = null
    for (var i = 0; i < addresses.length; i++) {
      if (root.urgentWindows[addresses[i]] !== true) continue
      if (next === null) next = Object.assign({}, root.urgentWindows)
      delete next[addresses[i]]
    }
    if (next !== null) root.urgentWindows = next
  }

  function windowFocused(address) {
    if (address === "" || Object.keys(root.urgentWindows).length === 0) return
    var addresses = [address]
    var toplevel = root.toplevelByAddress(address)
    var neighbours = toplevel && toplevel.workspace ? toplevel.workspace.toplevels.values : []
    for (var i = 0; i < neighbours.length; i++) addresses.push(neighbours[i].address)
    root.clearUrgent(addresses)
  }

  function holdsUrgent(workspace) {
    var toplevels = workspace.toplevels.values
    for (var i = 0; i < toplevels.length; i++) {
      if (root.urgentWindows[toplevels[i].address] === true) return true
    }

    return false
  }

  // A wheel notch moves one entry along the row, and a touchpad adds up its
  // smaller deltas until they make a notch's worth.
  property real wheelAccumulator: 0

  function scrollWorkspaces(delta) {
    var wheel = Util.wheelSteps(root.wheelAccumulator, delta)
    root.wheelAccumulator = wheel.remainder
    if (wheel.steps === 0) return

    // Holds at either end rather than wrapping, so a touchpad swipe that runs
    // long stops on the last workspace.
    var ids = root.workspaceIds()
    var index = ids.indexOf(root.activeWorkspaceId())
    if (index === -1) return
    var target = ids[Util.clamp(index - wheel.steps, 0, ids.length - 1)]
    if (target !== ids[index]) root.focusWorkspace(target)
  }

  // The workspace each monitor shows names its layout in its tooltip. The
  // layout is chosen in Settings › Appearance (one workspace with Super + L);
  // a click on the workspace on screen does nothing (D-253).
  property string activeMode: "dwindle"
  property bool modeStale: false

  function modeText(mode) {
    if (mode === "scrolling") return Commons.I18n.t("workspaces.layout.scrolling")
    if (mode === "floating") return Commons.I18n.t("workspaces.layout.floating")
    return Commons.I18n.t("workspaces.layout.tiling")
  }

  // A layout only changes through the layout commands, which ask for a refresh,
  // or a config reload, so each workspace's mode is read once and cached rather
  // than running the script on every workspace switch.
  property var modeCache: ({})
  property int modeGeneration: 0
  property int modeProcWorkspace: -1
  property int modeProcGeneration: 0

  function showActiveMode() {
    var mode = root.modeCache[root.activeWorkspaceId()]
    if (mode !== undefined) root.activeMode = mode
    else readMode()
  }

  function readMode() {
    if (modeProc.running) {
      root.modeStale = true
      return
    }
    var id = root.activeWorkspaceId()
    if (id === -1) return
    root.modeProcWorkspace = id
    root.modeProcGeneration = root.modeGeneration
    modeProc.command = ["karchy-hyprland-workspace-layout-current", String(id)]
    modeProc.running = true
  }

  function refresh() {
    root.modeCache = ({})
    root.modeGeneration++
    readMode()
  }

  Component.onCompleted: refresh()
  onMonitorChanged: root.showActiveMode()

  Connections {
    target: root.monitor
    function onActiveWorkspaceChanged() { root.showActiveMode() }
  }

  Connections {
    target: Hyprland
    function onRawEvent(event) {
      var name = event ? String(event.name) : ""
      if (name === "configreloaded") root.refresh()
      else if (name === "urgent") root.markUrgent(String(event.data))
      else if (name === "activewindowv2") root.windowFocused(String(event.data))
      else if (name === "closewindow") root.clearUrgent([String(event.data)])
      // Quickshell credits every workspace switch to the focused monitor, as
      // the event doesn't say which one switched, and misses the workspace a
      // monitor falls back to when its own is moved away. Moving workspaces
      // between monitors switches the others, so ask Hyprland for the truth.
      // A workspace that changes number is only learned by asking too. Every
      // bar shares what Hyprland answers, so one asks after a plain switch.
      var switched = name === "workspacev2" && root.monitor !== null && root.monitor.focused
      if (switched || name === "moveworkspacev2" || name === "changeworkspaceid") {
        Hyprland.refreshMonitors()
        Hyprland.refreshWorkspaces()
      }
    }
  }

  Process {
    id: modeProc
    stdout: StdioCollector {
      onStreamFinished: {
        var mode = text.trim()
        // A read that started before a refresh may predate the change.
        if (!mode || root.modeProcGeneration !== root.modeGeneration) return
        root.modeCache[root.modeProcWorkspace] = mode
        if (root.modeProcWorkspace === root.activeWorkspaceId()) root.activeMode = mode
      }
    }
    onExited: {
      if (!root.modeStale) return
      root.modeStale = false
      // Deferred: the process still reports running while it signals exit.
      Qt.callLater(root.showActiveMode)
    }
  }

  // Super + L and the default layout change the mode without a focus change,
  // so they ask every bar to read it again.
  ShellIpc {
    target: "karchy.workspaces"

    function refresh(): void { root.broadcast("refresh") }
  }

  readonly property real trailingGap: root.vertical ? 0 : Style.sizeReal(1.5)

  // What the bar's text stands on: its own color, or, where the bar is clear
  // or glassy and the text color was picked against the wallpaper, the end
  // of the scale that color was picked against.
  readonly property color barSurface: {
    var bg = root.bar.background
    if (bg.a >= 0.5) return Qt.rgba(bg.r, bg.g, bg.b, 1)
    return Util.luminance(root.bar.barForeground) > 0.18 ? Qt.rgba(0, 0, 0, 1) : Qt.rgba(1, 1, 1, 1)
  }
  readonly property color emptyForeground: Commons.Color.secondaryText(root.bar.barForeground, root.barSurface)
  readonly property color shownFill: Style.selectedFillFor(root.bar.barForeground, Commons.Color.accent)
  // The current workspace's mark: the accent held to 3:1 on the bar and on
  // the selected fill over it.
  readonly property color shownMark: Commons.Color.ensureContrastLightness(Commons.Color.accent,
    [root.barSurface, Util.mix(Qt.rgba(root.shownFill.r, root.shownFill.g, root.shownFill.b, 1), root.barSurface, root.shownFill.a)], Commons.Color.graphicContrast)

  implicitWidth: grid.implicitWidth + trailingGap
  implicitHeight: grid.implicitHeight

  GridLayout {
    id: grid
    anchors.fill: parent
    anchors.rightMargin: root.trailingGap
    columns: root.vertical ? 1 : root.workspaceIds().length
    columnSpacing: root.vertical ? 0 : Style.spacing.hairline
    rowSpacing: root.vertical ? Style.spacing.xxs : 0

    Repeater {
      model: root.workspaceIds()

      WidgetButton {
        required property int modelData

        readonly property var workspace: root.workspaceById(modelData)
        readonly property bool occupied: workspace !== null && workspace.toplevels.values.length > 0
        readonly property bool shown: root.monitor !== null && root.monitor.activeWorkspace !== null && root.monitor.activeWorkspace.id === modelData
        readonly property bool urgent: workspace !== null && root.holdsUrgent(workspace)
        readonly property int slot: root.slotOf(modelData)
        readonly property bool firstGuest: root.blockOf(modelData) !== root.block && index > 0 && root.blockOf(root.workspaceIds()[index - 1]) === root.block
        required property int index

        // A gap sets visiting workspaces apart from the monitor's own.
        Layout.leftMargin: firstGuest && !root.vertical ? Style.spacing.md : 0
        Layout.topMargin: firstGuest && root.vertical ? Style.spacing.md : 0

        bar: root.bar
        text: slot === root.slots ? "0" : String(slot)
        accessibleName: Commons.I18n.t("overview.workspace").arg(text)
        tooltipText: shown ? root.modeText(root.activeMode) : ""
        active: urgent
        // An empty workspace's number is quieter than a used one's and still
        // text: 4.5:1 on the bar, where half opacity was 2.3:1 on a light one.
        foreground: occupied || shown ? root.bar.barForeground : root.emptyForeground
        horizontalMargin: 6
        verticalPadding: 6
        // 24 px at the least to aim at, at either bar size.
        fixedWidth: root.vertical ? root.barSize : Style.size(24)
        fixedHeight: root.barSize
        pressable: !shown
        onPressed: function() {
          if (!shown) root.focusWorkspace(modelData)
        }

        // The workspace on screen: its number on the selected fill, and an
        // accent mark, as Windows' taskbar marks the app in front: the fill
        // alone is about 1.5:1 on the bar. The mark is under the number on a
        // horizontal bar and at its leading edge on a vertical one.
        Rectangle {
          id: shownFill
          z: -1
          visible: parent.shown
          anchors.centerIn: parent
          width: root.vertical ? parent.width - Style.spacing.md : parent.width - Style.spacing.xxs
          height: root.vertical ? parent.height - Style.spacing.xxs : parent.height - Style.spacing.md
          radius: Style.radius.control
          color: root.shownFill

          Rectangle {
            readonly property real thickness: Math.max(2, Style.size(3))
            readonly property real length: Math.max(Style.size(8), Math.min(Style.size(12), (root.vertical ? parent.height : parent.width) - Style.spacing.lg))
            width: root.vertical ? thickness : length
            height: root.vertical ? length : thickness
            radius: thickness / 2
            x: root.vertical ? (LayoutMirroring.enabled ? parent.width - width - Style.spacing.xxs : Style.spacing.xxs) : (parent.width - width) / 2
            y: root.vertical ? (parent.height - height) / 2 : parent.height - height - Style.spacing.xxs
            color: root.shownMark
          }
        }
        onWheelMoved: function(delta) { root.scrollWorkspaces(delta) }
      }
    }
  }
}
