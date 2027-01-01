import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import Karchy.TaskManager
import "Model.js" as Model

// Task manager (D-351): what uses the computer and how to stop it, laid out as
// Windows' Task Manager. Processes, Performance and Services are the pages;
// under them, links to Settings › Startup apps, Virtual machines and
// Containers, which open those windows. It runs in a process of its own
// (shell/task-manager.qml) and is made at sign-in and kept hidden, so
// Ctrl+Shift+Esc only shows it.
//
// The figures come from Karchy.TaskManager's Sampler (native/task-manager),
// which reads once a second while the window shows and isn't paused, and not
// at all otherwise, unless the kernel reports memory or disk pressure, when
// it records the minute in memory so the graphs aren't empty when the window
// opens on a struggling computer.
//
// Ending: End task closes the app's windows through Hyprland, as their close
// button does, so the app can ask to save; a unit without a window is sent
// SIGTERM. The row says "Closing…"; still there after 5 seconds it says "Not
// closing" and End task becomes Force stop, which kills every process of the
// unit (cgroup.kill). No confirmation, as in Windows, except for what ends the
// session or this window (Hyprland, the shell, Task manager itself). A virtual
// machine shuts down and a container stops through their own commands.
//
// Summary view: a double-click in Performance hides this window and shows a
// small one of the devices that stays above the others (SummaryWindow.qml).
// One of the two is open at a time, and opening Task manager again by its key
// or its command brings this one back. A floating window comes back where it
// was; a tile is tiled anew.
//
// Narrow (a tile beside other windows): the sidebar goes behind a
// SidebarSwitcher, Processes is one list with one figure, Performance's
// device list is the page and a device opens its own.
Item {
  id: root

  property var shell: null
  property var manifest: null
  property bool opened: false
  // "processes", "performance" or "services".
  property string page: "processes"
  property bool paused: false
  // How Processes lists what runs, as chosen in its View menu and kept for
  // the person. `tree`: apps with their processes under them, or every
  // process a row of its own.
  property bool viewTree: true
  property bool viewGrouped: true
  property bool viewContainers: true
  function setView(name, value) {
    root[name] = value
    viewFile.setText(JSON.stringify({ tree: root.viewTree, groupByType: root.viewGrouped, containers: root.viewContainers }, null, 1) + "\n")
  }
  FileView {
    id: viewFile
    path: (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state") + "/karchy/task-manager/view.json"
    blockLoading: true
    atomicWrites: true
    printErrors: false
    onLoaded: {
      var v = Model.viewFrom(text())
      root.viewTree = v.tree
      root.viewGrouped = v.groupByType
      root.viewContainers = v.containers
    }
  }
  // A row `open` asked for: "vm:<name>", "container:<id>", a unit, or "".
  property string wanted: ""
  property string selectedKey: ""
  property string performanceDevice: "cpu"
  // Narrow Performance: the device list, or one device ("" for the list).
  property string narrowDevice: ""
  property string servicesScope: "system"

  // Unit key -> { since, forced }: an ending under way (Model.endingState).
  property var endings: ({})
  property double now: Date.now()
  property string errorText: ""
  property string errorDetails: ""
  property var pendingConfirm: null

  // For tools/shell-render: the window that is open.
  readonly property var activeWindow: summary.shown ? summary.window : window
  readonly property string windowTitle: "Task manager" // i18n: ignore (Hyprland's rules match it)
  readonly property bool narrow: window.width < Style.spacing.windowNarrow

  // The figures are read only while someone can see them.
  readonly property bool sampling: (root.opened && window.visible && !root.paused) || summary.shown
  Binding { target: Sampler; property: "devicesOnly"; value: summary.shown && !root.opened }
  Binding { target: Sampler; property: "active"; value: root.sampling }
  Binding { target: Sampler; property: "networkPerApp"; value: root.sampling && root.opened && root.page === "processes" }
  Binding { target: Sampler; property: "windows"; value: root.windowList }

  // The windows Hyprland has, for which units are apps and which windows End
  // task closes. Read again when one opens, closes or changes title.
  readonly property var windowList: Hyprland.toplevels.values.map(function(t) {
    var o = t.lastIpcObject || {}
    return { pid: Number(o.pid) || 0, address: String(o.address || ""), "class": String(o["class"] || ""), title: String(o.title || t.title || "") }
  }).filter(function(w) { return w.pid > 0 })
  Connections {
    target: Hyprland
    function onRawEvent(event) {
      if (["openwindow", "closewindow", "windowtitlev2", "movewindowv2"].indexOf(event.name) !== -1) refreshWindows.restart()
    }
  }
  Timer { id: refreshWindows; interval: 150; onTriggered: Hyprland.refreshToplevels() }
  Component.onCompleted: Hyprland.refreshToplevels()

  // Whether the two windows the sidebar links to are installed (D-164:
  // both are things people add and remove), as their launcher entries tell:
  // Virtual machines by QEMU (karchy-vms.desktop's TryExec), Containers by
  // its package's entry. Looked at each time the window opens.
  property bool hasVms: false
  property bool hasContainers: false
  Process {
    id: installedProc
    command: ["sh", "-c", "command -v qemu-system-x86_64 >/dev/null && echo vms; [ -e /usr/share/applications/karchy-containers.desktop ] && echo containers; exit 0"]
    stdout: StdioCollector {
      onStreamFinished: {
        root.hasVms = /\bvms\b/.test(text)
        root.hasContainers = /\bcontainers\b/.test(text)
      }
    }
  }
  onOpenedChanged: if (opened) installedProc.running = true

  // System services, for the sidebar's "1 failed" while the window is open.
  ServiceList {
    id: failedWatch
    scope: "system"
    active: root.opened
  }
  readonly property int failedServices: failedWatch.failedCount || 0

  readonly property string statusLine: Commons.I18n.fill(Commons.I18n.t("taskManager.statusLine"),
    [Model.percentWhole(Sampler.totals.cpu), Model.percentWhole(Sampler.totals.memoryPercent)])

  function open(payloadJson) {
    var p = Model.parse(payloadJson)
    if (p.page === "processes" || p.page === "performance" || p.page === "services") root.page = p.page
    else if (!root.opened) root.page = summary.shown ? "performance" : "processes"
    root.wanted = p.select ? String(p.select) : ""
    if (root.wanted !== "") root.page = "processes"
    if (p.summary && !root.opened) {
      summary.show(String(p.summary))
      return
    }
    // The one before the other, so the readings go on without a gap.
    if (!root.opened) ownPlace.returning = summary.shown
    root.opened = true
    summary.hide()
    Hyprland.refreshToplevels()
  }

  // Performance's small window in this one's place: "all" or a device's id.
  function showSummary(view) {
    ownPlace.remember(function() {
      root.paused = false
      summary.show(view)
      root.close()
    })
  }

  // The full view again, on the device that was double-clicked.
  function leaveSummary(device) {
    if (device) {
      root.performanceDevice = device
      root.narrowDevice = device
    }
    root.open("{}")
  }

  SummaryWindow {
    id: summary
    onFullViewAsked: function(device) { root.leaveSummary(device) }
  }

  // Where this window was when the summary took its place, for when it comes
  // back: a floating one, on the monitor it was on.
  QtObject {
    id: ownPlace
    property var kept: null
    property bool returning: false
    readonly property bool restores: returning && kept !== null
    function remember(then) {
      desktop.look(function(now) {
        ownPlace.kept = null
        var w = now.clients.find(function(c) { return c["class"] === Quickshell.appId && c.title === root.windowTitle })
        if (w && w.floating && !w.fullscreen)
          ownPlace.kept = { monitor: w.monitor, x: w.at[0], y: w.at[1], width: w.size[0], height: w.size[1] }
        then()
      })
    }
  }
  HyprlandLook { id: desktop }
  Connections {
    target: Hyprland
    enabled: root.opened && ownPlace.restores
    function onRawEvent(event) {
      if (event.name !== "openwindow") return
      var data = String(event.data)
      if (!data.endsWith("," + Quickshell.appId + "," + root.windowTitle)) return
      var address = "0x" + data.split(",")[0]
      var kept = ownPlace.kept
      desktop.look(function(now) {
        ownPlace.returning = false
        var w = now.clients.find(function(c) { return c.address === address })
        if (!w || !w.floating) return
        if (w.monitor === kept.monitor) desktop.place(address, kept)
        else ownSize.refit(true)
      })
    }
  }

  function toggle() {
    if (root.opened && window.visible) root.close()
    else root.open("{}")
  }

  function close() {
    if (!root.opened) return
    root.opened = false
    root.pendingConfirm = null
    root.narrowDevice = ""
    if (root.shell && root.manifest) root.shell.hide(root.manifest.id)
  }

  // ------------------------------------------------------------ ending

  function row(key) {
    var r = key ? Sampler.units.get(key) : null
    return r && r.key ? r : null
  }

  // What the header offers for the selected row.
  function actionFor(r) {
    if (!r) return ""
    if (r.rowType === "group") return ""
    if (r.kind === "vm") return "vm"
    if (r.kind === "container") return "container"
    if (!r.mine) return "system"
    return "end"
  }

  function endTask(key) {
    var r = root.row(key)
    if (!r) return
    if (r.critical && !(root.pendingConfirm && root.pendingConfirm.confirmed)) {
      root.pendingConfirm = { key: key, kind: "end",
        message: Commons.I18n.fill(Commons.I18n.t(r.isSelf ? "taskManager.endSelfAsk" : "taskManager.endCriticalAsk"), [r.name]),
        confirmText: Commons.I18n.t("taskManager.endTask") }
      return
    }
    var e = Object.assign({}, root.endings)
    e[key] = { since: Date.now(), forced: false }
    root.endings = e
    if (r.rowType === "process") { Sampler.terminatePid(r.mainPid); return }
    // Windows close as their own close button closes them, so the app can
    // ask to save; anything without a window is asked by signal.
    var closed = 0
    root.windowList.forEach(function(w) {
      if ((r.pids || []).indexOf(w.pid) !== -1 && w.address !== "") {
        Hyprland.dispatch("closewindow address:" + w.address)
        closed++
      }
    })
    if (closed === 0) Sampler.terminate(key)
  }

  // End task on the selected row: Force stop once it has had its time.
  function endSelected() {
    var key = root.selectedKey
    var r = root.row(key)
    if (!r) return
    var a = root.actionFor(r)
    if (a === "vm") { root.stopVm(key, false); return }
    if (a === "container") { root.stopContainer(key); return }
    if (a !== "end") return
    var state = root.endingState(key)
    if (state === "notClosing" || state === "stopping") root.forceStop(key)
    else if (state === "") root.endTask(key)
  }

  // A system service's row leads to it in Services.
  property string serviceWanted: ""
  function showService(unit) {
    root.servicesScope = "system"
    root.serviceWanted = String(unit || "")
    root.page = "services"
    root.selectedKey = ""
  }

  function forceStop(key) {
    var r = root.row(key)
    if (!r) return
    var e = Object.assign({}, root.endings)
    e[key] = { since: Date.now(), forced: true }
    root.endings = e
    if (r.rowType === "process") Sampler.killPid(r.mainPid)
    else Sampler.forceStop(key)
  }

  function setSuspended(key, frozen) {
    var r = root.row(key)
    if (!r) return
    Sampler.suspend(key, frozen)
  }

  function endingState(key) {
    var r = root.row(key)
    return Model.endingState(root.endings[key], root.now, r ? r.stuck : false)
  }

  // An ending whose row is gone is finished; the clock runs only while one
  // is under way.
  Timer {
    interval: 500
    repeat: true
    running: Object.keys(root.endings).length > 0
    onTriggered: {
      root.now = Date.now()
      var left = {}
      var changed = false
      for (var k in root.endings) {
        if (root.row(k)) left[k] = root.endings[k]
        else changed = true
      }
      if (changed) root.endings = left
      if (changed && root.selectedKey !== "" && !root.row(root.selectedKey)) root.selectedKey = ""
    }
  }

  Connections {
    target: Sampler
    function onActionFailed(id, reason) {
      var r = root.row(id)
      root.errorText = Commons.I18n.fill(Commons.I18n.t("taskManager.couldntStop"), [r ? r.name : id])
      root.errorDetails = String(reason || "")
      var e = Object.assign({}, root.endings)
      delete e[id]
      root.endings = e
    }
  }

  // A virtual machine and a container end through their own commands, so a
  // VM shuts down cleanly and a container's engine knows it stopped.
  Process {
    id: actionProc
    property string key: ""
    property string label: ""
    stderr: StdioCollector { id: actionErr }
    onExited: function(code) {
      if (code === 0 || code === 130) return
      root.errorText = Commons.I18n.fill(Commons.I18n.t("taskManager.couldntStop"), [label])
      root.errorDetails = actionErr.text.trim()
      var e = Object.assign({}, root.endings)
      delete e[key]
      root.endings = e
    }
  }
  function runAction(key, argv, label) {
    if (actionProc.running) return
    var e = Object.assign({}, root.endings)
    e[key] = { since: Date.now(), forced: false }
    root.endings = e
    actionProc.key = key
    actionProc.label = label
    actionProc.command = argv
    actionProc.running = true
  }
  function stopVm(key, force) {
    var r = root.row(key)
    if (!r) return
    if (force && !(root.pendingConfirm && root.pendingConfirm.confirmed)) {
      root.pendingConfirm = { key: key, kind: "vmForce",
        message: Commons.I18n.fill(Commons.I18n.t("vms.forceOffAsk"), [r.name]),
        confirmText: Commons.I18n.t("vms.forceOff") }
      return
    }
    root.runAction(key, ["karchy-vm", force ? "kill" : "stop", r.vmName], r.name)
  }
  function stopContainer(key) {
    var r = root.row(key)
    if (r) root.runAction(key, ["karchy-containers", "stop", r.containerId], r.name)
  }
  function openElsewhere(argv) {
    Util.execArgv(argv)
  }

  // ------------------------------------------------------------ window

  OwnSize {
    id: ownSize
    title: root.windowTitle
    active: root.opened && !ownPlace.restores
    width: window.implicitWidth
    height: window.implicitHeight
  }

  FloatingWindow {
    id: window
    visible: root.opened
    title: root.windowTitle
    color: Commons.Color.background
    readonly property var fitScreen: Hyprland.focusedMonitor && Hyprland.focusedMonitor.lastIpcObject
      ? Hyprland.focusedMonitor.lastIpcObject : null
    readonly property real screenWidth: fitScreen ? fitScreen.width / fitScreen.scale : 1280
    readonly property real screenHeight: fitScreen ? fitScreen.height / fitScreen.scale : 800
    implicitWidth: Math.round(Math.min(Style.size(1040), screenWidth * 0.85))
    implicitHeight: Math.round(Math.min(Style.size(640), screenHeight * 0.85))

    onVisibleChanged: {
      if (!visible && root.opened) root.close()
      if (visible) Qt.callLater(function() { if (pageLoader.item && pageLoader.item.takeFocus) pageLoader.item.takeFocus() })
    }

    Shortcut {
      sequence: "Ctrl+F"
      enabled: root.opened && !confirmDialog.opened
      onActivated: if (pageLoader.item && pageLoader.item.focusFilter) pageLoader.item.focusFilter()
    }

    GridLayout {
      id: frame
      anchors.fill: parent
      columns: root.narrow ? 1 : 2
      columnSpacing: 0
      rowSpacing: 0
      Keys.onEscapePressed: root.close()

      // ---------- Sidebar ----------
      Rectangle {
        id: sidebar
        visible: !root.narrow
        Layout.fillHeight: true
        Layout.preferredWidth: Style.size(220)
        color: Util.alpha(Commons.Color.foreground, Style.opacity.faint)

        ColumnLayout {
          anchors.fill: parent
          anchors.margins: Style.spacing.panelPadding
          spacing: Style.spacing.xs

          ColumnLayout {
            Layout.fillWidth: true
            Layout.bottomMargin: Style.spacing.md
            spacing: Style.spacing.xxs
            Text {
              text: Commons.I18n.t("taskManager.title")
              color: Commons.Color.textSecondary
              font.family: Style.font.family
              font.pixelSize: Style.font.title
              font.bold: true
            }
            Text {
              Layout.fillWidth: true
              text: root.statusLine
              color: Commons.Color.textSecondary
              font.family: Style.font.family
              font.pixelSize: Style.font.bodySmall
              font.features: { "tnum": 1 }
              elide: Text.ElideRight
            }
          }

          Repeater {
            model: [
              { page: "processes", icon: "task.processes", label: Commons.I18n.t("taskManager.processes") },
              { page: "performance", icon: "task.performance", label: Commons.I18n.t("taskManager.performance") },
              { page: "services", icon: "task.services", label: Commons.I18n.t("taskManager.services") }
            ]
            delegate: Button {
              required property var modelData
              Layout.fillWidth: true
              focusable: true
              leftAlign: true
              iconText: Icons.glyph(modelData.icon)
              text: modelData.page === "services" && root.failedServices > 0
                ? modelData.label + "  " + Commons.I18n.fill(Commons.I18n.tn("taskManager.failedCount", root.failedServices), [Commons.I18n.formatCount(root.failedServices)])
                : modelData.label
              selected: root.page === modelData.page
              onClicked: { root.page = modelData.page; root.selectedKey = "" }
            }
          }

          PanelSeparator { Layout.fillWidth: true; Layout.topMargin: Style.spacing.md; Layout.bottomMargin: Style.spacing.md }

          Button {
            Layout.fillWidth: true
            focusable: true
            leftAlign: true
            iconText: Icons.glyph("task.startup")
            trailingIconText: Icons.glyph("ui.open-external")
            text: Commons.I18n.t("taskManager.startupApps")
            tooltipText: Commons.I18n.t("taskManager.opensSettings")
            onClicked: root.openElsewhere(["karchy-settings", "startup"])
          }
          Button {
            Layout.fillWidth: true
            visible: root.hasVms
            focusable: true
            leftAlign: true
            iconText: Icons.glyph("vms")
            trailingIconText: Icons.glyph("ui.open-external")
            text: Commons.I18n.t("taskManager.virtualMachines")
            tooltipText: Commons.I18n.t("taskManager.opensVms")
            onClicked: root.openElsewhere(["karchy-vm", "manage"])
          }
          Button {
            Layout.fillWidth: true
            visible: root.hasContainers
            focusable: true
            leftAlign: true
            iconText: Icons.glyph("containers")
            trailingIconText: Icons.glyph("ui.open-external")
            text: Commons.I18n.t("taskManager.containers")
            tooltipText: Commons.I18n.t("taskManager.opensContainers")
            onClicked: root.openElsewhere(["karchy-containers", "open"])
          }

          Item { Layout.fillHeight: true }
        }
      }

      // The same sidebar in a narrow window, behind its menu button.
      SidebarSwitcher {
        id: switcher
        visible: root.narrow
        Layout.fillWidth: true
        title: Commons.I18n.t("taskManager.title")
        status: root.statusLine
        value: root.page
        options: [
          { value: "processes", label: Commons.I18n.t("taskManager.processes"), icon: Icons.glyph("task.processes") },
          { value: "performance", label: Commons.I18n.t("taskManager.performance"), icon: Icons.glyph("task.performance") },
          { value: "services", label: Commons.I18n.t("taskManager.services"), icon: Icons.glyph("task.services"),
            detail: root.failedServices > 0 ? Commons.I18n.fill(Commons.I18n.tn("taskManager.failedCount", root.failedServices), [Commons.I18n.formatCount(root.failedServices)]) : "" },
          { value: "link:startup", label: Commons.I18n.t("taskManager.startupApps"), icon: Icons.glyph("task.startup"), detail: Commons.I18n.t("taskManager.opensWindow"), separator: true }
        ].concat(root.hasVms ? [{ value: "link:vms", label: Commons.I18n.t("taskManager.virtualMachines"), icon: Icons.glyph("vms"), detail: Commons.I18n.t("taskManager.opensWindow") }] : [])
         .concat(root.hasContainers ? [{ value: "link:containers", label: Commons.I18n.t("taskManager.containers"), icon: Icons.glyph("containers"), detail: Commons.I18n.t("taskManager.opensWindow") }] : [])
        onChanged: function(value) {
          if (value === "link:startup") root.openElsewhere(["karchy-settings", "startup"])
          else if (value === "link:vms") root.openElsewhere(["karchy-vm", "manage"])
          else if (value === "link:containers") root.openElsewhere(["karchy-containers", "open"])
          else { root.page = value; root.selectedKey = ""; root.narrowDevice = "" }
        }
      }

      // ---------- Page ----------
      Item {
        Layout.fillWidth: true
        Layout.fillHeight: true

        // A page is given the window as it is made, so none of its
        // bindings sees it missing.
        Loader {
          id: pageLoader
          anchors.fill: parent
          anchors.leftMargin: root.narrow ? Style.spacing.panelPadding : Style.spacing.panelPadding * 2
          anchors.rightMargin: anchors.leftMargin
          anchors.topMargin: Style.spacing.panelPadding
          anchors.bottomMargin: Style.spacing.panelPadding
          readonly property string file: !root.opened ? ""
            : root.page === "performance" ? "PerformancePage.qml"
            : root.page === "services" ? "ServicesPage.qml"
            : "ProcessesPage.qml"
          onFileChanged: {
            if (file === "") setSource("")
            else setSource(file, { window: root })
          }
          Component.onCompleted: if (file !== "") setSource(file, { window: root })
        }
      }
    }

    ConfirmDialog {
      id: confirmDialog
      anchors.fill: parent
      ownsKeys: true
      property Item returnFocus: null
      opened: root.pendingConfirm !== null
      onOpenedChanged: if (opened) returnFocus = frame.Window.activeFocusItem
      message: root.pendingConfirm ? root.pendingConfirm.message : ""
      confirmText: root.pendingConfirm ? root.pendingConfirm.confirmText : ""
      onCanceled: {
        root.pendingConfirm = null
        if (returnFocus) returnFocus.forceActiveFocus()
      }
      onConfirmed: {
        var p = root.pendingConfirm
        root.pendingConfirm = Object.assign({}, p, { confirmed: true })
        if (p.kind === "end") root.endTask(p.key)
        else if (p.kind === "vmForce") root.stopVm(p.key, true)
        root.pendingConfirm = null
        if (returnFocus) returnFocus.forceActiveFocus()
      }
    }
  }
}
