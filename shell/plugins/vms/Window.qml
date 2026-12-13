import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Model.js" as Model

// The "Virtual machines" window (D-63): every VM, creating one, its settings
// while it is off, snapshots, forcing off and deleting it. A normal
// application window, like Settings: a tile on a tiling workspace, floating
// at its own size on a floating one (D-175). Everything goes through karchy-vm; this
// window only reads `karchy-vm list --json` and runs karchy-vm commands.
// While it is open, `karchy-vm watch` names each change to a VM, and the
// list is read again after a burst of them; while a running VM's page shows,
// `karchy-vm stats` streams its CPU and memory. Nothing polls.
//
// Layout (docs/architecture.md, "Panels and windows"): a sidebar of VMs drawn
// with the bar panel's VmRow (same names, icons, status lines and run
// switch), then the selected VM's page: a PageHeader with its one primary
// action, Sections for its use while it runs, its settings (Hardware, what
// most people set, and Advanced), shared folders and snapshots, and the
// actions that can't be undone apart at the bottom, each confirmed with
// Cancel focused.
//
// Keyboard: Tab walks "New VM" (the + beside the list's name), the filter,
// the VM list, then the page; j/k or Up/Down move through the list; Ctrl+F
// filters; Escape closes.
//
// Narrow (a tile beside other windows, under Style.spacing.windowNarrow): the
// list goes behind the menu button of a SidebarSwitcher, with the window's
// name beside it (the page's heading names the VM and its state); the
// button opens the list as a pane over the page, "New VM" first and then
// each VM with its state. The keyboard starts on the button and Ctrl+F
// opens the pane. The page puts its labels above their controls, a
// snapshot's date under its name, and a "Can't be undone" action's button
// under what it says.
//
// Open it with: karchy vm manage [name]
Item {
  id: root

  property var shell: null
  property var manifest: null
  property bool opened: false

  property var vms: []
  property bool loaded: false
  property bool installed: true
  // A VM's name, or "" for the new-VM page.
  property string selected: ""
  // name -> { cpu, memory, disk } from `karchy-vm stats`, while it streams.
  property var usage: ({})
  property var snapshots: []
  // When they were read: a new snapshot's suggested name is dated by it.
  property var snapshotsReadAt: new Date()
  property string error: ""
  // karchy-vm's exit status behind `error`: 3 is a missing ISO.
  property int errorStatus: 0
  property string notice: ""
  property string busy: ""
  // The shell keeps the plugin loaded while an action or the ISO chooser
  // runs (`isoTarget` is set until the chooser answers; D-192): closing the
  // window doesn't cut a create or a restore off, a follow-up (starting the
  // VM just created) still runs, and an ISO chosen for a VM's settings or to
  // boot once is still used.
  readonly property bool actionRunning: busy !== "" || isoTarget !== ""
  // The sidebar's name filter (Ctrl+F).
  property string filter: ""
  // What to do with the next path the file chooser returns: "create", "set" or
  // "boot" for an ISO, "share" for a folder to share.
  property string isoTarget: ""
  property string createIso: ""
  // The stopped VM whose Clone… form is open.
  property string cloneFor: ""

  readonly property var rows: Model.sorted(vms)
  readonly property var listRows: Model.filtered(rows, filter)
  readonly property var current: Model.find(vms, selected)
  readonly property bool currentRunning: Model.isRunning(current)
  readonly property string home: Quickshell.env("HOME")

  // The window is too narrow for the list beside the page; the page for
  // labels beside their controls.
  readonly property bool narrow: window.width < Style.spacing.windowNarrow
  readonly property bool wide: page.width >= Style.spacing.formWide
  // The list changes form with the keyboard in it (the window was tiled, or
  // floated again): the keyboard goes to the form that is there now.
  onNarrowChanged: {
    if (!root.opened) return
    var focused = frame.Window.activeFocusItem
    if (switcher.hasKeyboard) { Qt.callLater(root.focusList); return }
    for (var p = focused; p; p = p.parent)
      if (p === sidebar || p === switcher) { Qt.callLater(root.focusList); return }
  }

  // The keyboard on the VM list, or on the menu button that stands for it.
  // When a snapshot was taken: the short date and the time.
  function snapshotDate(seconds) {
    var date = new Date((Number(seconds) || 0) * 1000)
    return Commons.I18n.shortDate(date) + ", " + Commons.I18n.formatTime(date, "HH:mm")
  }

  function focusList() {
    if (root.narrow) switcher.takeFocus()
    else vmList.forceActiveFocus()
  }

  function open(payloadJson) {
    var payload = {}
    try { payload = JSON.parse(payloadJson || "{}") } catch (e) {}
    if (payload && payload.vm) root.selected = String(payload.vm)
    root.filter = ""
    root.opened = true
    root.error = ""
    root.notice = ""
    installedProc.running = true
    root.refresh()
  }

  // shell.hide calls back into close(); only the first call does anything.
  function close() {
    if (!root.opened) return
    root.opened = false
    if (root.shell && root.manifest) root.shell.hide(root.manifest.id)
  }

  function toggle() {
    if (root.opened) root.close()
    else root.open("{}")
  }

  // A read asked for while one runs is done once that one ends.
  property bool refreshQueued: false
  function refresh() {
    if (listProc.running) { root.refreshQueued = true; return }
    listProc.running = true
  }

  function refreshSnapshots() {
    if (!root.current) { root.snapshots = []; return }
    snapProc.command = ["karchy-vm", "snapshot", "list", root.selected, "--json"]
    snapProc.running = true
  }

  // Another VM's page starts at its top.
  onSelectedChanged: {
    root.snapshots = []
    root.error = ""
    root.notice = ""
    root.cloneFor = ""
    content.contentY = 0
    refreshSnapshots()
  }

  // The VM `dy` places from the selected one in the (filtered) list.
  function step(dy) {
    var list = root.listRows
    if (list.length === 0) return
    var i = -1
    for (var j = 0; j < list.length; j++) if (list[j].name === root.selected) i = j
    i = i < 0 ? 0 : Math.max(0, Math.min(list.length - 1, i + dy))
    root.selected = list[i].name
  }

  // Start a stopped VM (and show it), ask a running one to shut down: the
  // run switch, here as in the bar panel.
  function power(vm) {
    if (!vm) return
    if (Model.switchAction(vm) === "start") root.startAndOpen(vm.name)
    else root.stopVm(vm.name)
  }

  function update(text) {
    var list = Model.parse(text)
    if (list === null) return
    var hadCurrent = !!root.current
    root.vms = list
    // First load, or the selected VM was deleted: show the first VM.
    if ((!root.loaded || hadCurrent) && !root.current)
      root.selected = list.length > 0 ? Model.sorted(list)[0].name : ""
    if (!root.loaded) refreshSnapshots()
    root.loaded = true
  }

  // Run one karchy-vm command; its message or error shows at the top of the
  // page. `label` names the run in `busy`, so the control that asked for it
  // is the one that is busy ("Restoring <snapshot>", "Saving disk_size").
  // `quiet` keeps a success's message off the page: a setting's own control
  // shows the new value, and a message there would push every row down under
  // the pointer.
  function run(args, label, after, quiet) {
    if (actionProc.running) return
    root.error = ""
    root.notice = ""
    root.busy = label || ""
    actionProc.after = after || null
    actionProc.quiet = quiet === true
    actionProc.pendingParts = 3
    actionProc.command = ["karchy-vm"].concat(args)
    actionProc.running = true
  }

  // `say` shows the command's message, for a change with more to do (a
  // grown disk's partition is grown in the guest).
  function setKey(key, value, say) {
    if (!root.current) return
    root.run(["set", root.selected, key, String(value)], "Saving " + key, null, say !== true)
  }

  // Stop waits for the guest (up to 90 s), beside the page's own commands;
  // the list catches up. A guest that ignores it (exit status 4) reads
  // "Didn't shut down" from the list, and its page offers Force off.
  function forceOff(name) {
    root.ask(Commons.I18n.t("vms.forceOffAsk").arg(name), Commons.I18n.t("vms.forceOff"), function() {
      root.run(["kill", name], "Forcing off")
    })
  }

  function stopVm(name) {
    root.error = ""
    root.notice = Commons.I18n.t("vms.askedShutdown").arg(name)
    stopComponent.createObject(root, { vmName: name }).running = true
  }

  Component {
    id: stopComponent
    Process {
      id: stopProc
      property string vmName: ""
      property int parts: 2
      property int code: 0
      command: ["karchy-vm", "stop", vmName]
      stderr: StdioCollector { id: stopErr; waitForEnd: true; onStreamFinished: stopProc.part() }
      onExited: function(code) { stopProc.code = code; stopProc.part() }
      function part() {
        if (--parts > 0) return
        // Stopped, the row says so.
        root.notice = ""
        if (code !== 0 && code !== 4) {
          var said = String(stopErr.text || "").trim().replace(/^karchy-vm: /gm, "")
          root.error = said !== "" ? said.charAt(0).toUpperCase() + said.slice(1) : Commons.I18n.t("vms.didntWork")
          root.errorStatus = code
        }
        root.refresh()
        stopProc.destroy()
      }
    }
  }

  function openVm(name) { Quickshell.execDetached(["karchy-vm", "open", name]) }

  // Follow-ups live here, not in a page: a page can be gone (create swaps
  // to the new VM's page) by the time its command finishes.
  function startAndOpen(name) {
    // Quiet: the screen opens and the row says Running.
    root.run(["start", name], "Starting " + name, function() { root.openVm(name) }, true)
  }

  // Shut down and start again, up to 90 s for the guest; quiet: Restart is
  // busy meanwhile and the row says Running again.
  function restartVm(name) {
    root.run(["restart", name], "Restarting " + name, null, true)
  }

  // A stopped VM's copy, whose page then shows.
  function cloneVm(name, copy) {
    root.run(["clone", name, copy], "Cloning " + name, function() {
      root.cloneFor = ""
      root.selected = copy
    }, true)
  }

  // Quiet: the new VM's row is selected, with its own Start.
  function createVm(args, name, start) {
    root.run(args, "Creating " + name, function() {
      root.createIso = ""
      root.selected = name
      if (start) root.startAndOpen(name)
    }, true)
  }

  // The portal's file chooser, through karchy-vm (out of the shell's process).
  function chooseIso(target) {
    if (chooserProc.running) return
    root.isoTarget = target
    chooserProc.command = ["karchy-vm", "choose-iso",
      target === "boot" ? Commons.I18n.t("vms.bootOnceTitle") : Commons.I18n.t("vms.chooseIsoTitle"), root.home + "/Downloads"]
    chooserProc.running = true
  }

  // A folder to share with a Linux guest, by the same chooser.
  function chooseShare() {
    if (chooserProc.running) return
    root.isoTarget = "share"
    chooserProc.command = ["karchy-file-choose", "--folders", "--title", Commons.I18n.t("vms.chooseShareTitle"), "--folder", root.home]
    chooserProc.running = true
  }

  function isoChosen(path) {
    if (root.isoTarget === "share" && root.current) root.run(["share", "add", root.selected, path], "Adding folder", null, true)
    else if (root.isoTarget === "create") root.createIso = path
    else if (root.isoTarget === "set") root.setKey("iso", path)
    else if (root.isoTarget === "boot" && root.current) root.run(["start", root.selected, "--iso", path], "Starting " + root.selected, null, true)
    root.isoTarget = ""
  }

  // This computer's room for a new VM: free space where VMs are kept (the
  // home folder until ~/VMs exists), its memory and its CPUs.
  property double hostFree: 0
  property double hostMemory: 0
  property int hostCpus: 0
  Process {
    id: hostProc
    command: ["bash", "-c", "d=\"$HOME/VMs\"; [[ -d $d ]] || d=$HOME; df -B1 --output=avail \"$d\" | tail -n 1; awk '/^MemTotal:/ { print $2 * 1024 }' /proc/meminfo; nproc"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var lines = String(text || "").trim().split("\n")
        root.hostFree = Number(lines[0]) || 0
        root.hostMemory = Number(lines[1]) || 0
        root.hostCpus = Number(lines[2]) || 0
      }
    }
  }

  Process {
    id: listProc
    command: ["karchy-vm", "list", "--json"]
    stdout: StdioCollector { waitForEnd: true; onStreamFinished: root.update(text) }
    onExited: {
      if (!root.refreshQueued) return
      root.refreshQueued = false
      Qt.callLater(root.refresh)
    }
  }

  // Each change to a VM, while the window is open: read the list (and the
  // page's snapshots) again once a burst of them is over.
  Process {
    id: watchProc
    running: root.opened && root.installed
    command: ["karchy-vm", "watch"]
    stdout: SplitParser { onRead: function(line) { if (line !== "ready") eventSettle.restart() } }
  }
  Timer {
    id: eventSettle
    interval: 300
    onTriggered: {
      root.refresh()
      root.refreshSnapshots()
    }
  }

  // The running VM's figures, while its page shows them.
  Process {
    id: statsProc
    readonly property bool wanted: root.opened && root.currentRunning
    command: ["karchy-vm", "stats"]
    onWantedChanged: {
      running = wanted
      if (!wanted) root.usage = ({})
    }
    stdout: SplitParser {
      onRead: function(line) {
        var s = Model.parseStats(line)
        if (s) root.usage = s
      }
    }
  }

  Process {
    id: chooserProc
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var path = String(text || "").trim()
        if (path !== "") root.isoChosen(path)
        else root.isoTarget = ""
      }
    }
  }

  Process {
    id: installedProc
    command: ["bash", "-c", "command -v qemu-system-x86_64 >/dev/null && command -v spicy >/dev/null"]
    onExited: function(code) { root.installed = code === 0 }
  }

  Process {
    id: snapProc
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        root.snapshotsReadAt = new Date()
        try { root.snapshots = JSON.parse(text.trim() || "[]") } catch (e) { root.snapshots = [] }
      }
    }
  }

  // Exit and the end of each stream come in no fixed order; finish once all
  // three are in.
  Process {
    id: actionProc
    property var after: null
    property bool quiet: false
    property int pendingParts: 0
    property int exitCode: 0
    property string outText: ""
    property string errText: ""
    stdout: StdioCollector { waitForEnd: true; onStreamFinished: { actionProc.outText = text; actionProc.part() } }
    stderr: StdioCollector { waitForEnd: true; onStreamFinished: { actionProc.errText = text; actionProc.part() } }
    onExited: function(code) { exitCode = code; part() }

    function part() {
      if (--pendingParts > 0) return
      var after = actionProc.after
      actionProc.after = null
      root.busy = ""
      // 4: a restart's guest ignored the shutdown; the page says so from
      // the list, with Force off.
      if (exitCode === 4) {
        root.errorStatus = exitCode
      } else if (exitCode !== 0) {
        var said = String(errText || "").trim().replace(/^karchy-vm: /gm, "")
        // karchy-vm writes its errors as a command line's, in lower case.
        root.error = said !== "" ? said.charAt(0).toUpperCase() + said.slice(1) : Commons.I18n.t("vms.didntWork")
        root.errorStatus = exitCode
      } else {
        var out = String(outText || "").trim().split("\n")
        if (!actionProc.quiet) root.notice = out[out.length - 1] || ""
        if (typeof after === "function") Qt.callLater(after)
      }
      root.refresh()
      root.refreshSnapshots()
    }
  }

  // Keep the focused control on screen as Tab walks down a long page.
  function revealFocused(item) {
    var p = item
    while (p && p !== page) p = p.parent
    if (!p) return
    var margin = Style.spacing.panelPadding
    var top = item.mapToItem(content.contentItem, 0, 0).y
    var bottom = top + item.height
    var maxY = Math.max(0, content.contentHeight - content.height)
    if (top - margin < content.contentY) content.contentY = Math.max(0, top - margin)
    else if (bottom + margin > content.contentY + content.height)
      content.contentY = Math.min(maxY, bottom + margin - content.height)
  }

  // The shell brings the window to the front by this title when it is asked
  // for while open (shell.qml, summon), and Hyprland's rules match it.
  readonly property string windowTitle: "Virtual machines" // i18n: ignore (Hyprland's rules match it)

  // On a floating workspace the window opens at its own size (D-175).
  OwnSize {
    title: root.windowTitle
    active: root.opened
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
    implicitWidth: Math.round(Math.min(Style.size(960), screenWidth * 0.85))
    implicitHeight: Math.round(Math.min(Style.size(680), screenHeight * 0.85))

    onVisibleChanged: {
      if (!visible && root.opened) root.close()
      // Start in the VM list, so j/k, Tab and Escape work at once.
      if (visible) Qt.callLater(root.focusList)
    }

    Shortcut {
      sequence: "Ctrl+F"
      enabled: root.opened && !confirm.opened
      onActivated: root.narrow ? switcher.open() : filterField.forceActiveFocus(Qt.ShortcutFocusReason)
    }

    GridLayout {
      id: frame
      anchors.fill: parent
      // The list beside the page, or over it in a narrow window.
      columns: root.narrow ? 1 : 2
      columnSpacing: 0
      rowSpacing: 0
      readonly property Item focusedItem: frame.Window.activeFocusItem
      onFocusedItemChanged: root.revealFocused(focusedItem)
      // Back from Quick install, where Virtual machines may have just been
      // added: look for QEMU again.
      readonly property bool windowActive: frame.Window.active
      onWindowActiveChanged: if (windowActive && root.opened && !root.installed && !installedProc.running) installedProc.running = true
      // Keys the focused control leaves unhandled end up here. An open
      // dropdown's list sits in its own popup and takes Escape first.
      Keys.onEscapePressed: root.close()

      // ---------- VM list ----------
      Rectangle {
        id: sidebar
        visible: !root.narrow
        Layout.fillHeight: true
        Layout.preferredWidth: Style.size(250)
        color: Util.alpha(Commons.Color.foreground, Style.opacity.faint)

        ColumnLayout {
          anchors.fill: parent
          anchors.margins: Style.spacing.panelPadding
          spacing: Style.spacing.lg

          // The window's name, quieter than the page title beside it, with
          // the list's add action on its line.
          RowLayout {
            Layout.fillWidth: true
            spacing: Style.spacing.md

            Text {
              Layout.fillWidth: true
              text: Commons.I18n.t("vms.title")
              color: Commons.Color.textSecondary
              font.family: Style.font.family
              font.pixelSize: Style.font.title
              font.bold: true
              elide: Text.ElideRight
            }

            Button {
              id: newVmButton
              visible: root.installed
              focusable: true
              iconText: Icons.glyph("ui.add")
              tooltipText: Commons.I18n.t("vms.newVm")
              selected: root.selected === "" && root.installed
              onClicked: root.selected = ""
            }
          }

          TextField {
            id: filterField
            visible: root.rows.length > 1
            Layout.fillWidth: true
            placeholderText: Commons.I18n.t("common.filterPlaceholder")
            onTextChanged: root.filter = text
            Keys.onEscapePressed: function(event) {
              if (text !== "") text = ""
              else vmList.forceActiveFocus(Qt.TabFocusReason)
            }
            Keys.onDownPressed: vmList.forceActiveFocus(Qt.TabFocusReason)
            onAccepted: { if (root.listRows.length > 0) root.selected = root.listRows[0].name; vmList.forceActiveFocus(Qt.TabFocusReason) }
          }

          // One Tab stop; j/k or the arrows move the selection, and the page
          // follows it.
          Item {
            id: vmList
            Layout.fillWidth: true
            Layout.fillHeight: true
            activeFocusOnTab: true
            Accessible.role: Accessible.List
            Accessible.name: Commons.I18n.t("vms.title")

            Keys.onPressed: function(event) {
              InputMode.keyPressed()
              if (event.key === Qt.Key_Down || event.text === "j") { root.step(1); event.accepted = true }
              else if (event.key === Qt.Key_Up || event.text === "k") { root.step(-1); event.accepted = true }
              else if (event.key === Qt.Key_Home) { root.step(-1000); event.accepted = true }
              else if (event.key === Qt.Key_End) { root.step(1000); event.accepted = true }
            }

            Flickable {
              id: listFlick
              WheelScroll {}
              anchors.fill: parent
              clip: true
              contentHeight: vmColumn.implicitHeight
              boundsBehavior: Flickable.StopAtBounds

              Column {
                id: vmColumn
                width: listFlick.width
                spacing: Style.spacing.sm

                Repeater {
                  model: root.listRows
                  delegate: VmRow {
                    required property var modelData
                    width: vmColumn.width
                    vm: modelData
                    showOpen: false
                    brief: true
                    current: root.selected === modelData.name
                    hasCursor: pointerOver || (vmList.activeFocus && current)
                    foreground: Commons.Color.foreground
                    surface: Commons.Color.background
                    onCurrentChanged: if (current) listFlick.contentY = Math.max(0, Math.min(y, listFlick.contentHeight - listFlick.height))
                    onClicked: {
                      root.selected = modelData.name
                      vmList.forceActiveFocus(Qt.MouseFocusReason)
                    }
                    onPowerToggled: root.power(modelData)
                  }
                }

                Text {
                  visible: root.loaded && root.rows.length > 0 && root.listRows.length === 0
                  width: parent.width
                  wrapMode: Text.Wrap
                  text: Commons.I18n.t("vms.noMatch").arg(root.filter)
                  color: Commons.Color.textSecondary
                  font.family: Style.font.family
                  font.pixelSize: Style.font.bodySmall
                }
              }
            }
          }
        }
      }

      // The same list for a narrow window, behind its menu button: "New VM"
      // first, where the sidebar has its add button, then every VM with its
      // state.
      SidebarSwitcher {
        id: switcher
        visible: root.narrow && (root.installed || root.rows.length > 0)
        Layout.fillWidth: true
        title: Commons.I18n.t("vms.title")
        value: root.selected
        options: (root.installed ? [{ value: "", label: Commons.I18n.t("vms.newVm"), icon: Icons.glyph("ui.add") }] : [])
          .concat(root.rows.map(function(vm, i) {
            return { value: vm.name, label: vm.name, icon: Icons.glyph(Model.osIcon(vm.os)), detail: Model.stateText(vm),
              separator: i === 0 && root.installed }
          }))
        onChanged: function(value) { root.selected = value }
      }

      // ---------- Page ----------
      Flickable {
        id: content
        WheelScroll {}
        Layout.fillWidth: true
        Layout.fillHeight: true
        clip: true
        contentWidth: width
        contentHeight: page.implicitHeight + Style.spacing.panelPadding * 2
        boundsBehavior: Flickable.StopAtBounds

        ColumnLayout {
          id: page
          // Less room at the sides in a narrow window, where the page needs it.
          readonly property real side: root.narrow ? Style.spacing.panelPadding : Style.spacing.panelPadding * 2
          // In a window wider than the page grows, the page stays beside the
          // list (D-197).
          x: side
          y: Style.spacing.panelPadding
          width: Math.min(content.width - side * 2, Style.spacing.pageMaxWidth)
          spacing: Style.spacing.xxl

          Loader {
            Layout.fillWidth: true
            active: root.opened
            sourceComponent: !root.installed ? notInstalledPage : (root.current ? detailPage : createPage)
          }
        }
      }
    }

    ConfirmDialog {
      id: confirm
      anchors.fill: parent
      property var onYes: null
      property Item returnFocus: null
      ownsKeys: true
      confirmText: Commons.I18n.t("common.delete")
      function finish() {
        opened = false
        onYes = null
        if (returnFocus) returnFocus.forceActiveFocus()
        returnFocus = null
      }
      onCanceled: finish()
      onConfirmed: {
        var action = onYes
        finish()
        if (typeof action === "function") action()
      }
    }
  }

  // Everything this window asks about deletes, discards or forces something,
  // so the dialog opens on Cancel.
  function ask(message, confirmText, action, checkText) {
    confirm.returnFocus = frame.Window.activeFocusItem
    confirm.message = message
    confirm.confirmText = confirmText
    confirm.checkText = checkText || ""
    confirm.checked = true
    confirm.onYes = action
    confirm.opened = true
  }

  // Restoring offers to keep the current state as a snapshot first, ticked;
  // then nothing is lost, and the question says so.
  function restoreSnapshot(vm, snap) {
    root.ask("", Commons.I18n.t("vms.restore"), function() {
      var restore = function() { root.run(["snapshot", "restore", vm, snap], "Restoring " + snap) }
      if (!confirm.checked) { restore(); return }
      root.run(["snapshot", "create", vm, Model.snapshotName(new Date(), root.snapshots)], "Saving snapshot", restore)
    }, Commons.I18n.t("vms.snapshotFirst"))
    confirm.message = Qt.binding(function() {
      return (confirm.checked ? Commons.I18n.t("vms.restoreAskKept") : Commons.I18n.t("vms.restoreAsk")).arg(vm).arg(snap)
    })
  }

  // ---------- Pages ----------

  Component {
    id: notInstalledPage
    EmptyState {
      centered: true
      Layout.fillWidth: true
      iconName: "vms"
      title: Commons.I18n.t("vms.notSetUp")
      body: Commons.I18n.t("vms.installIt")
      actionText: Commons.I18n.t("vms.openQuickInstall")
      onAction: Quickshell.execDetached(["karchy-quick-install", "window", "@karchy"])
    }
  }

  Component {
    id: createPage
    ColumnLayout {
      id: form
      spacing: Style.spacing.xxl

      property string os: "linux"
      // The person typed a name or picked a system: the ISO no longer
      // fills that in.
      property bool nameEdited: false
      property bool osChosen: false
      // Typed by the person, or the usual size this computer has room for.
      property string diskTyped: ""
      property bool diskEdited: false
      readonly property string diskText: diskEdited ? diskTyped : Model.defaultDisk(root.hostFree)
      // Chosen by the person, or the system's usual size for this computer.
      property string ramChosen: ""
      readonly property string ram: ramChosen !== "" ? ramChosen : Model.defaultRam(os, root.hostMemory)
      property int cpus: os === "windows" ? 4 : 2
      property bool startNow: true
      // Create was pressed: a missing name counts as a problem from then on.
      property bool tried: false
      readonly property string name: nameField.text.trim()
      readonly property var errors: Model.createErrors({ name: name, diskText: diskText, ram: ram },
        { free: root.hostFree, memory: root.hostMemory }, root.vms, tried)
      readonly property bool valid: errors.name === "" && errors.disk === "" && errors.ram === "" && name !== ""
      readonly property bool creating: root.busy.indexOf("Creating") === 0
      // karchy-vm create's refusal of the ISO (exit status 3: moved or deleted since it was
      // chosen) goes beside the ISO, not above the page.
      readonly property string isoError: root.error !== "" && root.errorStatus === 3 ? Commons.I18n.t("vms.isoGone") : ""

      function create() {
        if (root.busy !== "") return
        form.tried = true
        if (!valid) {
          // The keyboard goes to the first field that needs a change.
          if (errors.name !== "" || name === "") nameField.forceActiveFocus()
          else if (errors.disk !== "") diskField.forceActiveFocus()
          return
        }
        var args = ["create", name, "--os", os, "--disk", Model.diskSize(diskText), "--ram", ram, "--cpus", String(cpus)]
        if (root.createIso !== "") args.push("--iso", root.createIso)
        root.createVm(args, name, startNow)
      }

      // A chosen ISO names the VM and its system, unless the person already
      // did ("Win11_24H2_English_x64.iso": win11, Windows).
      function applyIso() {
        var guess = Model.isoGuess(root.createIso, root.vms)
        if (!form.nameEdited) nameField.text = guess.name
        if (!form.osChosen && guess.os !== "") form.os = guess.os
      }
      Connections {
        target: root
        function onCreateIsoChanged() { form.applyIso() }
      }

      Component.onCompleted: {
        hostProc.running = true
        if (root.createIso !== "") applyIso()
      }

      PageHeader {
        iconName: "ui.add"
        title: Commons.I18n.t("vms.newVm")
        explanation: Commons.I18n.t("vms.newVmFolder")
      }

      Messages { visible: form.isoError === "" && (root.error !== "" || root.notice !== "") }

      Section {
        // Each row keeps a line under its field for what it says (an
        // error, or a fact about the choice), so the rows are evenly
        // spaced and nothing moves when one speaks.
        GridLayout {
          Layout.fillWidth: true
          columns: root.wide ? 2 : 1
          columnSpacing: Style.spacing.xxl
          rowSpacing: Style.spacing.xs

          // First: the ISO usually names the system, and so the VM.
          FieldLabel { text: Commons.I18n.t("vms.installerIso") }
          FieldWithError {
            error: form.isoError
            hint: root.createIso !== "" ? Commons.I18n.t("vms.bootsIso") : Commons.I18n.t("vms.emptyDisk")
            IsoPicker {
              path: root.createIso
              onBrowse: root.chooseIso("create")
              onClear: { root.createIso = ""; if (form.isoError !== "") root.error = "" }
              Item { Layout.fillWidth: true }
            }
          }

          FieldLabel { text: Commons.I18n.t("vms.name") }
          FieldWithError {
            error: form.errors.name
            TextField {
              id: nameField
              Layout.preferredWidth: Style.size(280)
              Layout.maximumWidth: Style.size(280)
              Layout.fillWidth: true
              placeholderText: Commons.I18n.t("vms.namePlaceholder")
              onTextEdited: form.nameEdited = text !== ""
              onAccepted: form.create()
            }
            Item { Layout.fillWidth: true }
          }

          FieldLabel { text: Commons.I18n.t("vms.system") }
          FieldWithError {
            ButtonGroup {
              options: [{ value: "linux", label: "Linux", icon: Icons.glyph(Model.osIcon("linux")) }, { value: "windows", label: "Windows", icon: Icons.glyph(Model.osIcon("windows")) }]
              value: form.os
              onChanged: function(value) { form.os = value; form.osChosen = true }
            }
            Item { Layout.fillWidth: true }
          }

          FieldLabel { text: Commons.I18n.t("vms.disk") }
          FieldWithError {
            error: form.errors.disk
            RowLayout {
              spacing: Style.spacing.md
              TextField {
                id: diskField
                Layout.preferredWidth: Style.size(96)
                text: form.diskText
                onTextEdited: { form.diskTyped = text; form.diskEdited = true }
                onAccepted: form.create()
              }
              Hint { text: "GB" }
              Hint {
                Layout.leftMargin: Style.spacing.lg
                visible: root.hostFree > 0
                text: Commons.I18n.t("vms.hostFree").arg(Model.formatBytes(root.hostFree))
              }
            }
            Item { Layout.fillWidth: true }
          }

          FieldLabel { text: Commons.I18n.t("vms.memory") }
          FieldWithError {
            error: form.errors.ram
            RowLayout {
              spacing: Style.spacing.lg
              Dropdown {
                Layout.preferredWidth: Style.size(160)
                showLabel: false
                value: form.ram
                options: Model.ramChoices(form.ram, root.hostMemory).map(function(s) { return { value: s, label: Model.ramLabel(s) } })
                onChanged: function(value) { form.ramChosen = value }
              }
              Hint {
                visible: root.hostMemory > 0
                text: Commons.I18n.t("vms.inThisComputer").arg(Model.formatBytes(root.hostMemory))
              }
            }
            Item { Layout.fillWidth: true }
          }

          FieldLabel { text: Commons.I18n.t("vms.cpus") }
          FieldWithError {
            RowLayout {
              spacing: Style.spacing.lg
              NumberField {
                from: 1
                to: root.hostCpus > 0 ? root.hostCpus : 64
                value: Math.min(form.cpus, to)
                onModified: function(value) { form.cpus = value }
              }
              Hint {
                visible: root.hostCpus > 0
                text: Commons.I18n.t("vms.inThisComputer").arg(Commons.I18n.formatNumber(root.hostCpus))
              }
            }
            Item { Layout.fillWidth: true }
          }
        }

        SettingRow {
          // This page's label column (FormLabel).
          labelWidth: Style.size(140)
          label: Commons.I18n.t("vms.startWhenCreated")
          checked: form.startNow
          onToggled: form.startNow = !form.startNow
        }
      }

      Button {
        focusable: true
        variant: "primary"
        text: Commons.I18n.t("vms.createVm")
        iconText: Icons.glyph("ui.add")
        enabled: root.busy === "" || form.creating
        busy: form.creating
        onClicked: form.create()
      }
    }
  }

  Component {
    id: detailPage
    ColumnLayout {
      id: detail
      spacing: Style.spacing.xxl
      // The page outlives a deleted VM by a moment.
      readonly property var vm: root.current || ({ name: "", state: "stopped", cpus: 1 })
      readonly property bool running: root.currentRunning
      readonly property bool editable: !running && root.busy === ""
      readonly property string role: Model.statusRole(vm)
      // The list is read again after each change; the rows are rebuilt only
      // when the folders change, so a mount point being typed stays put.
      readonly property string foldersJson: JSON.stringify(vm.folders || [])
      readonly property var folders: JSON.parse(foldersJson)

      // Name, state, and the one thing to do with it now.
      PageHeader {
        iconName: Model.osIcon(detail.vm.os)
        iconColor: detail.running ? Commons.Color.foreground : Commons.Color.textSecondary
        title: detail.vm.name
        status: Model.stateText(detail.vm)
        statusColor: detail.role === "success" ? Commons.Color.status.success
          : detail.role === "warning" ? Commons.Color.status.warning
          : Commons.Color.textSecondary

        Button {
          visible: detail.vm.state === "running"
          focusable: true
          text: Commons.I18n.t("vms.restart")
          iconText: Icons.glyph("system.reboot")
          bordered: true
          busy: root.busy === "Restarting " + detail.vm.name
          enabled: root.busy === "" || busy
          onClicked: root.restartVm(detail.vm.name)
        }
        Button {
          visible: detail.vm.state === "running"
          focusable: true
          text: Commons.I18n.t("vms.shutDown")
          iconText: Icons.glyph("system.power")
          bordered: true
          onClicked: root.stopVm(detail.vm.name)
        }
        Button {
          visible: !detail.running
          focusable: true
          text: Commons.I18n.t("vms.cloneMore")
          iconText: Icons.glyph("files.copy")
          bordered: true
          busy: root.busy === "Cloning " + detail.vm.name
          enabled: root.busy === "" || busy
          onClicked: {
            root.cloneFor = detail.vm.name
            Qt.callLater(function() { cloneName.text = Model.cloneName(detail.vm.name, root.vms); cloneName.forceActiveFocus(); cloneName.selectAll() })
          }
        }
        Button {
          visible: detail.vm.state === "running"
          focusable: true
          variant: "primary"
          text: Commons.I18n.t("vms.showScreen")
          iconText: Icons.glyph("display")
          onClicked: root.openVm(detail.vm.name)
        }
        Button {
          visible: !detail.running
          focusable: true
          variant: "primary"
          text: Commons.I18n.t("vms.start")
          iconText: Icons.glyph("media.play")
          busy: root.busy.indexOf("Starting") === 0
          enabled: root.busy === "" || busy
          onClicked: root.startAndOpen(detail.vm.name)
        }
      }

      // Once, for every setting, folder and snapshot below.
      Body {
        visible: detail.running
        Layout.topMargin: -Style.spacing.lg
        text: Commons.I18n.t("vms.shutDownToChangeSettings")
      }

      // Clone…: the copy's name, asked here, a free one filled in.
      GridLayout {
        id: cloneRow
        visible: root.cloneFor === detail.vm.name && !detail.running
        Layout.fillWidth: true
        columns: root.wide ? 2 : 1
        columnSpacing: Style.spacing.xxl
        rowSpacing: Style.spacing.xs
        readonly property string copy: cloneName.text.trim()
        readonly property string problem: Model.find(root.vms, copy) ? Commons.I18n.t("vms.nameTaken").arg(copy)
          : copy !== "" && !Model.validName(copy) ? Commons.I18n.t("vms.nameChars") : ""
        function go() {
          if (copy === "" || problem !== "" || root.busy !== "") return
          root.cloneVm(detail.vm.name, copy)
        }

        FieldLabel { text: Commons.I18n.t("vms.copyName") }
        FieldWithError {
          error: cloneRow.problem
          TextField {
            id: cloneName
            Layout.preferredWidth: Style.size(280)
            Layout.maximumWidth: Style.size(280)
            Layout.fillWidth: true
            Accessible.name: Commons.I18n.t("vms.copyName")
            onAccepted: cloneRow.go()
            Keys.onEscapePressed: root.cloneFor = ""
          }
          Button {
            focusable: true
            variant: "primary"
            text: Commons.I18n.t("vms.clone")
            busy: root.busy === "Cloning " + detail.vm.name
            enabled: (cloneRow.copy !== "" && cloneRow.problem === "" && root.busy === "") || busy
            onClicked: cloneRow.go()
          }
          Button {
            focusable: true
            bordered: true
            text: Commons.I18n.t("common.cancel")
            enabled: root.busy === ""
            onClicked: root.cloneFor = ""
          }
          Item { Layout.fillWidth: true }
        }
      }

      Messages {}

      // The guest ignored the last shutdown: until it stops, is asked again
      // or its screen is shown (where it can be shut down from inside).
      InlineMessage {
        Layout.fillWidth: true
        visible: Model.shutdownIgnored(detail.vm)
        kind: "warning"
        text: visible ? Commons.I18n.t("vms.ignoredRequest") : ""
        actionText: Commons.I18n.t("vms.forceOffMore")
        onAction: root.forceOff(detail.vm.name)
      }

      // Live figures from the QEMU process (`karchy-vm stats`), the list's
      // until the first reading.
      Section {
        id: usageSection
        visible: detail.vm.state === "running"
        title: Commons.I18n.t("vms.usage")
        readonly property var usage: root.usage[detail.vm.name] || ({})
        KeyValueGrid {
          Layout.fillWidth: true
          // The values start where the settings' controls do (FormLabel).
          valueColumn: Style.size(140) + Style.spacing.xxl
          rows: [
            { label: "CPU", value: usageSection.usage.cpu !== undefined
              ? Commons.I18n.tn("vms.cpuOf", detail.vm.cpus).arg(usageSection.usage.cpu).arg(Commons.I18n.formatNumber(detail.vm.cpus)) : "…" },
            { label: Commons.I18n.t("vms.memoryInUse"), value: Commons.I18n.t("vms.memOf").arg(Model.formatBytes(usageSection.usage.memory || detail.vm.mem_used)).arg(Model.ramLabel(detail.vm.ram)) },
            { label: Commons.I18n.t("vms.disk"), value: Commons.I18n.t("vms.diskUsedOf").arg(Model.formatBytes(usageSection.usage.disk || detail.vm.disk_used)).arg(Model.formatBytes(detail.vm.disk_size)) }
          ]
        }
        // The same machine in Task manager, beside the computer's other
        // apps (D-351), where its process is.
        Button {
          focusable: true
          bordered: true
          iconText: Icons.glyph("task.manager")
          trailingIconText: Icons.glyph("ui.open-external")
          text: Commons.I18n.t("vms.taskManager")
          tooltipText: Commons.I18n.t("vms.taskManagerTip")
          onClicked: Quickshell.execDetached(["karchy-task-manager", "processes", "vm:" + detail.vm.name])
        }
      }

      // What most people set: its size, its screens and sound, its network
      // and the installer.
      Section {
        title: Commons.I18n.t("vms.hardware")

        GridLayout {
          Layout.fillWidth: true
          columns: root.wide ? 2 : 1
          columnSpacing: Style.spacing.xxl
          rowSpacing: Style.spacing.md
          enabled: detail.editable

          FormLabel { text: Commons.I18n.t("vms.cpus") }
          NumberField {
            from: 1
            to: 64
            value: detail.vm.cpus
            onModified: function(value) { cpuSave.value = value; cpuSave.restart() }
            Timer { id: cpuSave; property int value: 0; interval: 600; onTriggered: root.setKey("cpus", value) }
          }

          FormLabel { text: Commons.I18n.t("vms.memory") }
          Dropdown {
            Layout.preferredWidth: Style.size(160)
            showLabel: false
            value: detail.vm.ram
            options: ramOptions(detail.vm.ram)
            onChanged: function(value) { root.setKey("ram", value) }
          }

          FormLabel { text: Commons.I18n.t("vms.diskSize") }
          // The size, then the new size in GB and Grow beside it.
          RowLayout {
            Layout.fillWidth: true
            spacing: Style.spacing.lg
            readonly property string newSize: Model.diskSize(growField.text)
            Value { text: Model.formatBytes(detail.vm.disk_size) }
            TextField {
              id: growField
              Layout.leftMargin: Style.spacing.lg
              Layout.preferredWidth: Style.size(96)
              placeholderText: Commons.I18n.t("vms.growExample").arg(Model.growSuggestion(detail.vm.disk_size))
              Accessible.name: Commons.I18n.t("vms.newDiskSize")
              onAccepted: if (growButton.enabled) growButton.clicked()
            }
            Hint { text: "GB" }
            Button {
              id: growButton
              focusable: true
              text: Commons.I18n.t("vms.grow")
              bordered: true
              enabled: Model.sizeBytes(parent.newSize) > detail.vm.disk_size
              busy: root.busy === "Saving disk_size"
              onClicked: {
                root.setKey("disk_size", parent.newSize, true)
                growField.text = ""
              }
            }
            Item { Layout.fillWidth: true }
          }

          FormLabel { text: Commons.I18n.t("vms.installerIso") }
          IsoPicker {
            path: detail.vm.iso
            onBrowse: root.chooseIso("set")
            onClear: root.setKey("iso", "")
            // Start from another ISO, this once: a rescue disc, an update.
            Button {
              visible: !detail.running
              focusable: true
              text: Commons.I18n.t("vms.bootOnce")
              bordered: true
              onClicked: root.chooseIso("boot")
            }
            Item { Layout.fillWidth: true }
          }

          FormLabel { text: Commons.I18n.t("vms.screens"); visible: detail.vm.display === "virtio" }
          ButtonGroup {
            visible: detail.vm.display === "virtio"
            options: [{ value: "1", label: "1" }, { value: "2", label: "2" }]
            value: String(detail.vm.screens || 1)
            onChanged: function(value) { root.setKey("screens", value) }
          }

          FormLabel { text: Commons.I18n.t("vms.sound") }
          ButtonGroup {
            options: [{ value: "spice", label: Commons.I18n.t("vms.inViewer") }, { value: "pipewire", label: Commons.I18n.t("vms.soundAlways") }, { value: "none", label: Commons.I18n.t("common.off") }]
            value: detail.vm.audio
            onChanged: function(value) { root.setKey("audio", value) }
          }
        }

        SettingRow {
          // This page's label column (FormLabel).
          labelWidth: Style.size(140)
          enabled: detail.editable
          label: Commons.I18n.t("vms.network")
          info: Commons.I18n.t("vms.networkInfo")
          checked: detail.vm.net === "user"
          onToggled: root.setKey("net", checked ? "none" : "user")
        }
      }

      // What the guest system is and the devices it sees: set once, when
      // the VM is made, and rarely after.
      Section {
        title: Commons.I18n.t("vms.advanced")

        GridLayout {
          Layout.fillWidth: true
          columns: root.wide ? 2 : 1
          columnSpacing: Style.spacing.xxl
          rowSpacing: Style.spacing.md
          enabled: detail.editable

          FormLabel { text: Commons.I18n.t("vms.system") }
          ButtonGroup {
            options: [{ value: "linux", label: "Linux" }, { value: "windows", label: "Windows" }]
            value: detail.vm.os
            onChanged: function(value) { root.setKey("os", value) }
          }

          FormLabel { text: Commons.I18n.t("vms.graphics") }
          ButtonGroup {
            options: [{ value: "virtio", label: "Virtio" }, { value: "qxl", label: "QXL" }, { value: "std", label: Commons.I18n.t("vms.standardVga") }]
            value: detail.vm.display
            onChanged: function(value) { root.setKey("display", value) }
          }

          FormLabel { text: Commons.I18n.t("vms.diskBus") }
          ButtonGroup {
            options: [{ value: "virtio", label: "Virtio" }, { value: "sata", label: "SATA" }]
            value: detail.vm.disk_bus
            onChanged: function(value) { root.setKey("disk_bus", value) }
          }

          FormLabel { text: Commons.I18n.t("vms.networkCard") }
          ButtonGroup {
            options: [{ value: "virtio", label: "Virtio" }, { value: "e1000e", label: "Intel e1000e" }]
            value: detail.vm.nic
            onChanged: function(value) { root.setKey("nic", value) }
          }
        }

        ColumnLayout {
          Layout.fillWidth: true
          spacing: Style.spacing.md
          enabled: detail.editable

          SettingRow {
            // This page's label column (FormLabel).
            labelWidth: Style.size(140)
            label: Commons.I18n.t("vms.uefi")
            info: Commons.I18n.t("vms.uefiInfo")
            checked: detail.vm.uefi === "yes"
            onToggled: root.setKey("uefi", checked ? "no" : "yes")
          }
          SettingRow {
            // This page's label column (FormLabel).
            labelWidth: Style.size(140)
            label: Commons.I18n.t("vms.secureBoot")
            info: Commons.I18n.t("vms.secureBootInfo")
            checked: detail.vm.secureboot === "yes"
            onToggled: root.setKey("secureboot", checked ? "no" : "yes")
          }
          SettingRow {
            // This page's label column (FormLabel).
            labelWidth: Style.size(140)
            label: Commons.I18n.t("vms.tpm")
            info: Commons.I18n.t("vms.tpmInfo")
            checked: detail.vm.tpm === "yes"
            onToggled: root.setKey("tpm", checked ? "no" : "yes")
          }
        }
      }

      // The host folders a Linux guest gets over 9p; Windows has no driver
      // for them, so a Windows VM has no such section.
      Section {
        visible: detail.vm.os === "linux"
        title: Commons.I18n.t("vms.sharedFolders")
        subtitle: detail.folders.length === 0 ? Commons.I18n.t("vms.none") : ""
        info: Commons.I18n.t("vms.sharedInfo")
        trailing: Button {
          focusable: true
          text: Commons.I18n.t("vms.addFolder")
          iconText: Icons.glyph("ui.add")
          bordered: true
          busy: root.busy === "Adding folder" || root.isoTarget === "share"
          enabled: detail.editable || busy
          onClicked: root.chooseShare()
        }

        Repeater {
          model: detail.folders
          // Its name and folder, where the guest mounts it, its access, then
          // copy and remove; on a narrow page the mount point and access go
          // on a line of their own.
          delegate: GridLayout {
            id: folderRow
            required property var modelData
            Layout.fillWidth: true
            columns: root.wide ? 4 : 3
            columnSpacing: Style.spacing.lg
            rowSpacing: Style.spacing.md

            ItemRow {
              Layout.row: 0
              Layout.column: 0
              name: folderRow.modelData.name
              detail: root.homePath(folderRow.modelData.path)
              leading: Text {
                text: Icons.glyph("files.folder")
                color: Commons.Color.textSecondary
                font.family: Icons.family
                font.pixelSize: Style.font.icon
              }
            }
            RowLayout {
              Layout.row: root.wide ? 0 : 1
              Layout.column: root.wide ? 1 : 0
              Layout.columnSpan: root.wide ? 1 : 3
              spacing: Style.spacing.lg
              enabled: detail.editable
              TextField {
                Layout.preferredWidth: Style.size(180)
                Layout.fillWidth: !root.wide
                placeholderText: "/mnt/" + folderRow.modelData.name
                text: folderRow.modelData.at
                Accessible.name: Commons.I18n.t("vms.mountPointOf").arg(folderRow.modelData.name)
                onEditingFinished: {
                  var at = text.trim()
                  if (at === folderRow.modelData.at) return
                  root.run(["share", "set", detail.vm.name, folderRow.modelData.name, "--at", at === "" ? "none" : at],
                    "Saving folder " + folderRow.modelData.name, null, true)
                }
              }
              Dropdown {
                Layout.preferredWidth: Style.size(140)
                showLabel: false
                label: Commons.I18n.t("vms.access")
                accessibleName: Commons.I18n.t("vms.accessTo").arg(folderRow.modelData.name)
                value: folderRow.modelData.read_only ? "ro" : "rw"
                options: [{ value: "rw", label: Commons.I18n.t("vms.readWrite") }, { value: "ro", label: Commons.I18n.t("vms.readOnly") }]
                busy: root.busy === "Saving access " + folderRow.modelData.name
                onChanged: function(value) {
                  root.run(["share", "set", detail.vm.name, folderRow.modelData.name, value === "ro" ? "--read-only" : "--read-write"],
                    "Saving access " + folderRow.modelData.name, null, true)
                }
              }
            }
            PanelActionButton {
              Layout.row: 0
              Layout.column: root.wide ? 2 : 1
              focusable: true
              iconText: Icons.glyph("copy")
              tooltipText: Commons.I18n.t("vms.copyMount")
              onClicked: Quickshell.execDetached(["bash", "-c", "printf %s \"$1\" | wl-copy", "copy", folderRow.modelData.mount_command])
            }
            PanelActionButton {
              Layout.row: 0
              Layout.column: root.wide ? 3 : 2
              focusable: true
              iconText: Icons.glyph("ui.delete")
              tooltipText: Commons.I18n.t("vms.stopSharing")
              hoverColor: Commons.Color.status.error
              busy: root.busy === "Removing folder " + folderRow.modelData.name
              enabled: detail.editable || busy
              onClicked: root.run(["share", "remove", detail.vm.name, folderRow.modelData.name], "Removing folder " + folderRow.modelData.name, null, true)
            }
          }
        }
      }

      Section {
        title: Commons.I18n.t("vms.snapshots")
        subtitle: root.snapshots.length === 0 ? Commons.I18n.t("vms.noSnapshots") : ""
        info: Commons.I18n.t("vms.snapshotInfo")
        // The list's add action, on its heading line.
        trailing: RowLayout {
          spacing: Style.spacing.lg
          enabled: detail.editable
          // A dated name is filled in, and kept current as snapshots come
          // and go, until the person types their own.
          TextField {
            id: snapName
            property bool edited: false
            readonly property string suggested: Model.snapshotName(root.snapshotsReadAt, root.snapshots)
            Layout.minimumWidth: Style.spacing.rowButtonWidth
            Layout.preferredWidth: Style.size(200)
            text: suggested
            onSuggestedChanged: if (!edited) text = suggested
            placeholderText: Commons.I18n.t("vms.snapshotName")
            Accessible.name: Commons.I18n.t("vms.snapshotName")
            onTextEdited: edited = text !== ""
            onAccepted: takeSnap.clicked()
          }
          Button {
            id: takeSnap
            focusable: true
            text: Commons.I18n.t("vms.takeSnapshot")
            iconText: Icons.glyph("snapshot")
            bordered: true
            readonly property string snap: snapName.text.trim() !== "" ? snapName.text.trim() : snapName.suggested
            enabled: Model.validName(snap) || busy
            busy: root.busy === "Saving snapshot"
            onClicked: {
              if (!Model.validName(snap)) return
              root.run(["snapshot", "create", detail.vm.name, snap], "Saving snapshot")
              snapName.edited = false
              snapName.text = snapName.suggested
            }
          }
        }

        Repeater {
          model: Model.newestFirst(root.snapshots)
          // One line; on a narrow page the date goes under the name.
          delegate: GridLayout {
            required property var modelData
            Layout.fillWidth: true
            columns: root.wide ? 5 : 4
            columnSpacing: Style.spacing.lg
            rowSpacing: 0

            Text {
              Layout.row: 0
              Layout.column: 0
              text: Icons.glyph("snapshot")
              color: Commons.Color.textSecondary
              font.family: Icons.family
              font.pixelSize: Style.font.icon
            }
            Value { text: modelData.name; Layout.fillWidth: true; Layout.row: 0; Layout.column: 1 }
            Text {
              Layout.row: root.wide ? 0 : 1
              Layout.column: root.wide ? 2 : 1
              Layout.columnSpan: root.wide ? 1 : 3
              text: root.snapshotDate(modelData.date)
              color: Commons.Color.textSecondary
              font.family: Style.font.family
              font.pixelSize: Style.font.bodySmall
              font.features: { "tnum": 1 }
            }
            Button {
              Layout.row: 0
              Layout.column: root.wide ? 3 : 2
              focusable: true
              text: Commons.I18n.t("vms.restoreMore")
              bordered: true
              busy: root.busy === "Restoring " + modelData.name
              enabled: detail.editable || busy
              onClicked: root.restoreSnapshot(detail.vm.name, modelData.name)
            }
            PanelActionButton {
              Layout.row: 0
              Layout.column: root.wide ? 4 : 3
              focusable: true
              iconText: Icons.glyph("ui.delete")
              tooltipText: Commons.I18n.t("vms.deleteSnapshot")
              hoverColor: Commons.Color.status.error
              busy: root.busy === "Deleting snapshot " + modelData.name
              enabled: detail.editable || busy
              onClicked: root.ask(Commons.I18n.t("vms.deleteSnapshotAsk").arg(modelData.name), Commons.I18n.t("common.delete"), function() {
                root.run(["snapshot", "delete", detail.vm.name, modelData.name], "Deleting snapshot " + modelData.name)
              })
            }
          }
        }
      }

      // Apart at the bottom: what can't be undone, each asked about first.
      Section {
        title: Commons.I18n.t("vms.cantUndo")
        DangerRow {
          visible: detail.running
          title: Commons.I18n.t("vms.forceOff")
          description: Commons.I18n.t("vms.forceOffNote")
          actionText: Commons.I18n.t("vms.forceOffMore")
          actionBusy: root.busy === "Forcing off"
          onTriggered: root.forceOff(detail.vm.name)
        }
        DangerRow {
          title: Commons.I18n.t("vms.deleteThis")
          description: (detail.running ? Commons.I18n.t("vms.deletesRunning") : Commons.I18n.t("vms.deletes")).arg(detail.vm.path)
          actionText: Commons.I18n.t("vms.deleteVm")
          actionBusy: root.busy === "Deleting"
          actionEnabled: detail.editable || actionBusy
          onTriggered: root.ask(Commons.I18n.t("vms.deleteAsk").arg(detail.vm.name), Commons.I18n.t("common.delete"), function() {
            root.run(["delete", detail.vm.name, "--yes"], "Deleting")
          })
        }
      }

      Item { Layout.preferredHeight: Style.spacing.lg }
    }
  }

  // A folder in the home as ~/…
  function homePath(path) {
    var p = String(path || "")
    return p === root.home ? "~" : p.indexOf(root.home + "/") === 0 ? "~" + p.slice(root.home.length) : p
  }

  // Memory choices, keeping a custom value from vm.conf in the list.
  function ramOptions(value) {
    var sizes = ["1G", "2G", "4G", "6G", "8G", "12G", "16G", "24G", "32G"]
    if (value && sizes.indexOf(value) === -1) sizes.unshift(value)
    return sizes.map(function(s) { return { value: s, label: Model.ramLabel(s) } })
  }

  // ---------- Small parts ----------

  // The last command's error, or its message once it worked.
  component Messages: ColumnLayout {
    Layout.fillWidth: true
    spacing: Style.spacing.md
    visible: root.error !== "" || root.notice !== ""
    InlineMessage {
      kind: "error"
      details: root.error
      dismissible: true
      onDismissed: root.error = ""
    }
    InlineMessage {
      kind: "info"
      text: root.error === "" ? root.notice : ""
      dismissible: true
      onDismissed: root.notice = ""
    }
  }

  component Body: Text {
    Layout.fillWidth: true
    wrapMode: Text.Wrap
    color: Commons.Color.textSecondary
    font.family: Style.font.family
    font.pixelSize: Style.font.bodySmall
  }

  // A field with the place for its error under it, kept while there is
  // none, so an error never moves what follows; `hint` says a fact about
  // the choice there meanwhile.
  component FieldWithError: ColumnLayout {
    property string error: ""
    property string hint: ""
    Layout.fillWidth: true
    spacing: Style.spacing.xs
    default property alias field: holder.data
    RowLayout { id: holder; Layout.fillWidth: true }
    Text {
      Layout.fillWidth: true
      Layout.preferredHeight: errorMetrics.height
      text: parent.error !== "" ? parent.error : parent.hint
      color: parent.error !== "" ? Commons.Color.status.error : Commons.Color.textSecondary
      font.family: Style.font.family
      font.pixelSize: Style.font.bodySmall
      elide: Text.ElideRight
    }
  }
  FontMetrics {
    id: errorMetrics
    font.family: Style.font.family
    font.pixelSize: Style.font.bodySmall
  }

  // A fact beside a field ("29 GB free"), quieter than the field.
  component Hint: Text {
    color: Commons.Color.textSecondary
    font.family: Style.font.family
    font.pixelSize: Style.font.body
    font.features: { "tnum": 1 }
  }

  // A label beside a FieldWithError: level with the field, above its line.
  component FieldLabel: FormLabel {
    Layout.alignment: Qt.AlignTop
    Layout.topMargin: Style.spacing.sm
  }

  // Dimmed with its controls, as a SettingRow's label is.
  component FormLabel: Text {
    Layout.preferredWidth: Style.size(140)
    Layout.alignment: Qt.AlignVCenter
    color: enabled ? Commons.Color.foreground : Commons.Color.disabledText(Commons.Color.foreground)
    font.family: Style.font.family
    font.pixelSize: Style.font.body
    elide: Text.ElideRight
  }

  component Value: Text {
    color: Commons.Color.foreground
    font.family: Style.font.family
    font.pixelSize: Style.font.body
    font.features: { "tnum": 1 }
    elide: Text.ElideMiddle
  }


  // One destructive action with what it does, in the "Can't be undone"
  // section: its button beside the words, or under them on a narrow page.
  component DangerRow: GridLayout {
    id: danger
    property string title: ""
    property string description: ""
    property string actionText: ""
    property bool actionEnabled: true
    property bool actionBusy: false
    signal triggered()
    Layout.fillWidth: true
    columns: root.wide ? 2 : 1
    columnSpacing: Style.spacing.xxl
    rowSpacing: Style.spacing.md
    ColumnLayout {
      Layout.fillWidth: true
      spacing: Style.spacing.xxs
      Text {
        Layout.fillWidth: true
        text: danger.title
        color: Commons.Color.foreground
        font.family: Style.font.family
        font.pixelSize: Style.font.body
        font.bold: true
      }
      Body { text: danger.description }
    }
    Button {
      focusable: true
      variant: "destructive"
      text: danger.actionText
      enabled: danger.actionEnabled
      busy: danger.actionBusy
      onClicked: danger.triggered()
    }
  }

  // The ISO's file name with Choose… and Clear right after it; a page adds
  // what else goes on the line, and a filler to keep them at the left.
  component IsoPicker: RowLayout {
    id: picker
    property string path: ""
    property string clearText: Commons.I18n.t("vms.clear")
    property string clearTip: Commons.I18n.t("vms.clearTip")
    signal browse()
    signal clear()
    Layout.fillWidth: true
    spacing: Style.spacing.lg
    Value {
      Layout.maximumWidth: root.wide ? Style.size(300) : Style.size(200)
      Layout.rightMargin: Style.spacing.lg
      text: picker.path !== "" ? Model.baseName(picker.path) : Commons.I18n.t("vms.none")
      color: picker.path !== "" ? Commons.Color.foreground : Commons.Color.textSecondary
    }
    Button {
      focusable: true
      text: Commons.I18n.t("vms.chooseMore")
      bordered: true
      onClicked: picker.browse()
    }
    Button {
      visible: picker.path !== ""
      focusable: true
      text: picker.clearText
      tooltipText: picker.clearTip
      bordered: true
      onClicked: picker.clear()
    }
  }
}
