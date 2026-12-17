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
// Every command runs through Actions.qml, one at a time on a VM and any
// number on different VMs: the control that asked is busy from the click,
// the VM's row and page header say what is under way ("Cloning… 0:12"),
// what conflicts with it on that VM waits, and it is done once the list
// shows the result. A failure stays on the VM's page with Try again (and
// marks its row) until the next action; a result that comes in while
// another VM's page shows is said there too, naming the VM, with Show.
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
// The right button on a VM in the list opens a menu of what its page offers
// (Model.js, vmMenu), as do the menu key and Shift+F10.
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
  // A result for a VM other than the one shown: { name, kind, text }.
  property var elsewhere: null
  // A setting saved on the page: { name, key, state: "saving" | "saved" }.
  property var saveState: ({})
  // The new VM being made, by name, while its create runs.
  property string creating: ""
  // The shell keeps the plugin loaded while an action or the ISO chooser
  // runs (`isoTarget` is set until the chooser answers; D-192): closing the
  // window doesn't cut a create or a restore off, a follow-up (starting the
  // VM just created) still runs, and an ISO chosen for a VM's settings or to
  // boot once is still used.
  readonly property bool actionRunning: Object.keys(actions.ops).length > 0 || isoTarget !== ""
  // The sidebar's name filter (Ctrl+F).
  property string filter: ""
  // What to do with the next path the file chooser returns: "create", "set" or
  // "boot" for an ISO, "disk" for a disk image to make a VM from (until
  // karchy-vm has looked at it), "share" for a folder to share.
  property string isoTarget: ""
  property string createIso: ""
  // The disk image the New VM page makes the VM from: the file chosen, what
  // karchy-vm says it holds ({ path, format, size, used, firmware, os }), or
  // why it can't be a VM's disk.
  property string createDiskPath: ""
  property var createDisk: null
  property string createDiskError: ""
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
    listProc.gen = actions.beginRead()
    listProc.running = true
  }

  // What is under way on a VM (Model.activity), the window's own request
  // first.
  function activityOf(vm) {
    if (!vm) return null
    if (killProc.running && killProc.vmName === vm.name) return { action: "kill", since: killProc.since }
    return Model.activity(vm, actions.local(vm.name))
  }
  // The control that is busy on VM `name` ("restart", "restore:<snapshot>").
  function tagOf(name) { return actions.tag(name) }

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
    root.saveState = ({})
    if (root.elsewhere && root.elsewhere.name === root.selected) root.elsewhere = null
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
    if (!vm || root.activityOf(vm)) return
    if (Model.switchAction(vm) === "start") root.startAndOpen(vm.name)
    else root.stopVm(vm.name)
  }

  function update(text, gen) {
    var list = Model.parse(text)
    if (list !== null) {
      var hadCurrent = !!root.current
      root.vms = list
      // First load, or the selected VM was deleted: show the first VM, with
      // the keyboard on the list if it was on the page that went.
      if ((!root.loaded || hadCurrent) && !root.current) {
        root.selected = list.length > 0 ? Model.sorted(list)[0].name : ""
        if (root.loaded) Qt.callLater(root.keepFocus)
      }
      if (!root.loaded) refreshSnapshots()
      root.loaded = true
    }
    actions.endRead(gen)
  }

  // Run one karchy-vm command on VM `name` (Actions.qml). `tag` names the
  // control that is busy ("restore:<snapshot>"); `after` runs once it is
  // done and worked. `say` puts the command's message on the page when it
  // is done (a restored snapshot, a grown disk with more to do in the
  // guest); otherwise the controls, the row and the header show the result.
  function act(name, action, args, tag, after, say) {
    if (root.selected === name) {
      root.error = ""
      root.notice = ""
    }
    var ok = actions.run(name, action, args, tag, after)
    if (ok && say === true) root.sayFor[name] = true
    return ok
  }
  property var sayFor: ({})

  // A setting is saved by its own command; its section says Saving… and
  // then Saved once the list has the new value. The settings stay usable
  // while one saves: a change made meanwhile waits its turn (setQueue).
  property var setQueue: []
  function setKey(key, value, say) {
    if (!root.current) return
    var name = root.selected
    var o = actions.op(name)
    if (o && o.action.indexOf("set:") === 0) {
      root.setQueue = root.setQueue.filter(function(q) { return !(q.name === name && q.key === key) })
        .concat([{ name: name, key: key, value: value, say: say }])
      return
    }
    if (root.act(name, "set:" + key, ["set", name, key, String(value)], "set:" + key, null, say === true))
      root.saveState = { name: name, key: key, state: "saving" }
  }
  function nextSet(name) {
    for (var i = 0; i < root.setQueue.length; i++) {
      var q = root.setQueue[i]
      if (q.name !== name) continue
      root.setQueue = root.setQueue.slice(0, i).concat(root.setQueue.slice(i + 1))
      if (root.act(name, "set:" + q.key, ["set", name, q.key, String(q.value)], "set:" + q.key, null, q.say === true))
        root.saveState = { name: name, key: q.key, state: "saving" }
      return
    }
  }

  // Force off cuts in on a shutdown that is waiting for the guest.
  function forceOff(name) {
    root.ask(Commons.I18n.t("vms.forceOffAsk").arg(name), Commons.I18n.t("vms.forceOff"), function() {
      if (killProc.running || (actions.op(name) && actions.op(name).action !== "stop")) return
      // Its own run beside the waiting stop's.
      killProc.command = ["karchy-vm", "kill", name]
      killProc.vmName = name
      killProc.since = Math.floor(Date.now() / 1000)
      killProc.running = true
    })
  }
  Process {
    id: killProc
    property string vmName: ""
    property int since: 0
    onExited: root.refresh()
  }

  // Waits for the guest (up to 90 s): "Shutting down… 0:23" meanwhile. A
  // guest that ignores it (exit status 4) reads "Didn't shut down" from the
  // list, and its page offers Force off.
  function stopVm(name) {
    root.act(name, "stop", ["stop", name], "stop")
  }

  function openVm(name) { Quickshell.execDetached(["karchy-vm", "open", name]) }

  // Follow-ups live here, not in a page: a page can be gone (create swaps
  // to the new VM's page) by the time its command finishes. The screen
  // opens once the VM runs, if its page is still the one shown.
  function startAndOpen(name, args, tag) {
    root.act(name, "start", args || ["start", name], tag || "start", function() {
      if (root.selected === name) root.openVm(name)
    })
  }

  // Shut down and start again, up to 90 s for the guest.
  function restartVm(name) {
    root.act(name, "restart", ["restart", name], "restart")
  }

  // A stopped VM's copy; its page shows when done, if the original's still
  // does, else the result is said where the person is.
  function cloneVm(name, copy) {
    root.act(name, "clone", ["clone", name, copy], "clone", function() {
      if (root.cloneFor === name) root.cloneFor = ""
      if (root.selected === name) {
        root.selected = copy
        Qt.callLater(root.focusList)
      }
    })
  }

  function takeSnapshot(name, snap) {
    root.act(name, "snapshot-create", ["snapshot", "create", name, snap], "snapshot")
  }

  function askDelete(name) {
    root.ask(Commons.I18n.t("vms.deleteAsk").arg(name), Commons.I18n.t("common.delete"), function() {
      root.act(name, "delete", ["delete", name, "--yes"], "delete")
    })
  }

  function showInTaskManager(name) { Quickshell.execDetached(["karchy-task-manager", "processes", "vm:" + name]) }

  // The menu of the VM selected, at a point of `item`. What it runs is
  // checked again when it is chosen: an action may have started meanwhile.
  function openVmMenu(vm, item, x, y) {
    var name = vm.name
    function free(run) {
      return function() {
        var now = Model.find(root.vms, name)
        if (now && !root.activityOf(now)) run()
      }
    }
    menu.openAt(item, x, y, Util.menuEntries(Model.vmMenu(vm, root.activityOf(vm)), function(entry) {
      switch (entry.id) {
        case "screen": return { label: Commons.I18n.t("vms.showScreen"), icon: "display", run: function() { root.openVm(name) } }
        case "start": return { label: Commons.I18n.t("vms.start"), icon: "media.play", run: free(function() { root.startAndOpen(name) }) }
        case "restart": return { label: Commons.I18n.t("vms.restart"), icon: "system.reboot", run: free(function() { root.restartVm(name) }) }
        case "stop": return { label: Commons.I18n.t("vms.shutDown"), icon: "system.power", run: free(function() { root.stopVm(name) }) }
        case "clone": return { label: Commons.I18n.t("vms.cloneMore"), icon: "files.copy", run: free(function() { root.selected = name; pageLoader.item.startClone() }) }
        case "snapshot": return { label: Commons.I18n.t("vms.takeSnapshot"), icon: "snapshot",
          run: free(function() { root.takeSnapshot(name, Model.snapshotName(new Date(), root.snapshots)) }) }
        case "taskManager": return { label: Commons.I18n.t("common.openInTaskManager"), icon: "task.manager", run: function() { root.showInTaskManager(name) } }
        case "files": return { label: Commons.I18n.t("vms.showInFiles"), icon: "files", run: function() { Quickshell.execDetached(["xdg-open", vm.path]) } }
        case "forceOff": return { label: Commons.I18n.t("vms.forceOffMore"), icon: "ui.close", destructive: true, run: function() { root.forceOff(name) } }
        case "delete": return { label: Commons.I18n.t("vms.deleteVm"), icon: "ui.delete", destructive: true, run: free(function() { root.askDelete(name) }) }
      }
    }))
  }

  // The new VM's page shows when it is made, if the New VM page still does.
  function createVm(args, name, start) {
    root.creating = name
    root.act(name, "create", args, "create", function() {
      root.createIso = ""
      root.clearDisk()
      if (root.selected === "") {
        root.selected = name
        Qt.callLater(root.focusList)
      }
      if (start) root.startAndOpen(name)
    })
  }

  // A run is over and shows: say what it did where it applies.
  function settled(name, op) {
    var failed = op.code !== 0 && op.code !== 4
    var said = String(failed ? op.err : op.out).trim().replace(/^karchy-vm: /gm, "")
    var lines = said.split("\n")
    var last = lines[lines.length - 1] || ""
    if (op.action === "create") root.creating = ""
    if (root.saveState.name === name && op.tag === "set:" + root.saveState.key)
      root.saveState = failed ? ({}) : { name: name, key: root.saveState.key, state: "saved" }
    var wantedSay = root.sayFor[name] === true
    if (wantedSay) { var s = Object.assign({}, root.sayFor); delete s[name]; root.sayFor = s }
    var here = root.selected === name || (op.action === "create" && root.selected === "")
    if (here) {
      if (failed) {
        // karchy-vm kept it on the VM (shown with Try again), unless it
        // failed before it knew the VM: then it is said here.
        var vm = Model.find(root.vms, name)
        if (!vm || !vm.failed) {
          root.error = said !== "" ? said.charAt(0).toUpperCase() + said.slice(1) : Commons.I18n.t("vms.didntWork")
          root.errorStatus = op.code
        }
      } else if (wantedSay) root.notice = last
    } else if (failed) {
      root.elsewhere = { name: name, kind: "error", text: Commons.I18n.t("vms.resultFor").arg(name).arg(Model.failureLabel(op.action)),
        details: said, gone: op.action === "create" }
    } else if (["clone", "create", "snapshot-restore", "set:disk_size", "delete"].indexOf(op.action) !== -1) {
      root.elsewhere = { name: name, kind: "info", text: last, gone: op.action === "delete" }
    }
    if (op.action.indexOf("set:") === 0) root.nextSet(name)
    root.refreshSnapshots()
    Qt.callLater(root.keepFocus)
  }

  // The keyboard was on a control that went with the change (Start once the
  // VM runs, a snapshot's row, a deleted VM's page): it goes to the page's
  // main action, else the list, instead of nowhere.
  function keepFocus() {
    var f = frame.Window.activeFocusItem
    if (f && f.visible && f !== frame && f !== window.contentItem) {
      for (var p = f; p; p = p.parent) if (!p.visible) { f = null; break }
      if (f) return
    }
    if (pageLoader.item && typeof pageLoader.item.focusMain === "function" && pageLoader.item.focusMain()) return
    root.focusList()
  }

  // The portal's file chooser, through karchy-vm (out of the shell's process).
  function chooseIso(target) {
    if (chooserProc.running) return
    root.isoTarget = target
    chooserProc.command = ["karchy-vm", "choose-iso",
      target === "boot" ? Commons.I18n.t("vms.bootOnceTitle") : Commons.I18n.t("vms.chooseIsoTitle"), root.home + "/Downloads"]
    chooserProc.running = true
  }

  // A disk image to make a VM from, by the same chooser.
  function chooseDisk() {
    if (chooserProc.running || imageProc.running) return
    root.isoTarget = "disk"
    chooserProc.command = ["karchy-vm", "choose-disk", Commons.I18n.t("vms.chooseDiskTitle"), root.home + "/Downloads"]
    chooserProc.running = true
  }

  function clearDisk() {
    root.createDiskPath = ""
    root.createDisk = null
    root.createDiskError = ""
  }

  // A folder to share with a Linux guest, by the same chooser.
  function chooseShare() {
    if (chooserProc.running) return
    root.isoTarget = "share"
    chooserProc.command = ["karchy-file-choose", "--folders", "--title", Commons.I18n.t("vms.chooseShareTitle"), "--folder", root.home]
    chooserProc.running = true
  }

  function isoChosen(path) {
    if (root.isoTarget === "share" && root.current) root.act(root.selected, "share", ["share", "add", root.selected, path], "share-add")
    else if (root.isoTarget === "create") root.createIso = path
    else if (root.isoTarget === "disk") {
      // The picker stays busy while karchy-vm looks at the file.
      root.clearDisk()
      root.createDiskPath = path
      imageProc.command = ["karchy-vm", "__image", path]
      imageProc.running = true
      return
    }
    else if (root.isoTarget === "set") root.setKey("iso", path)
    else if (root.isoTarget === "boot" && root.current) root.startAndOpen(root.selected, ["start", root.selected, "--iso", path], "boot")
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

  Actions {
    id: actions
    clockWanted: root.opened && (root.creating !== "" || root.vms.some(function(vm) { return !!root.activityOf(vm) }))
    onEnded: root.refresh()
    onSettled: function(name, op) { root.settled(name, op) }
  }

  Process {
    id: listProc
    property int gen: 0
    command: ["karchy-vm", "list", "--json"]
    stdout: StdioCollector { waitForEnd: true; onStreamFinished: root.update(text, listProc.gen) }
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
    command: ["setpriv", "--pdeathsig", "TERM", "karchy-vm", "watch"]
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

  // What the chosen disk image holds, or why it can't be a VM's disk.
  Process {
    id: imageProc
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var image = Model.parseImage(text)
        if (image && image.path === root.createDiskPath) root.createDisk = image
      }
    }
    stderr: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var said = String(text || "").trim().replace(/^karchy-vm: /gm, "")
        if (said !== "") root.createDiskError = said.charAt(0).toUpperCase() + said.slice(1)
      }
    }
    onExited: if (root.isoTarget === "disk") root.isoTarget = ""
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
      // The same list again changes nothing, so a snapshot's buttons keep
      // the keyboard.
      onStreamFinished: {
        root.snapshotsReadAt = new Date()
        var list = []
        try { list = JSON.parse(text.trim() || "[]") } catch (e) {}
        if (JSON.stringify(list) !== JSON.stringify(root.snapshots)) root.snapshots = list
      }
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
              else if (Util.opensMenu(event)) {
                for (var i = 0; i < vmRows.count; i++) {
                  var row = vmRows.itemAt(i)
                  if (!row || !row.current) continue
                  row.reveal()
                  root.openVmMenu(row.vm, row, Style.size(40), row.height)
                }
                event.accepted = true
              }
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
                  id: vmRows
                  model: root.listRows
                  delegate: VmRow {
                    id: listRow
                    required property var modelData
                    width: vmColumn.width
                    vm: modelData
                    showOpen: false
                    brief: true
                    activity: root.activityOf(modelData)
                    now: actions.now
                    current: root.selected === modelData.name
                    hasCursor: pointerOver || (vmList.activeFocus && current)
                    foreground: Commons.Color.foreground
                    // The sidebar's own tint under the rows.
                    surface: Qt.tint(Commons.Color.background, sidebar.color)
                    function reveal() { listFlick.contentY = Math.max(0, Math.min(y, listFlick.contentHeight - listFlick.height)) }
                    onCurrentChanged: if (current) reveal()
                    onClicked: {
                      root.selected = modelData.name
                      vmList.forceActiveFocus(Qt.MouseFocusReason)
                    }
                    onPowerToggled: root.power(modelData)
                    onMenuRequested: function(x, y) {
                      root.selected = modelData.name
                      vmList.forceActiveFocus(Qt.MouseFocusReason)
                      root.openVmMenu(modelData, listRow, x, y)
                    }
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
            return { value: vm.name, label: vm.name, icon: Icons.glyph(Model.osIcon(vm.os)), detail: Model.stateText(vm, root.activityOf(vm), actions.now),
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
            id: pageLoader
            Layout.fillWidth: true
            active: root.opened
            sourceComponent: !root.installed ? notInstalledPage : (root.current ? detailPage : createPage)
          }
        }
      }
    }

    ContextMenu { id: menu; parent: window.contentItem }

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
  // then nothing is lost, and the question says so. Restore… is busy
  // through both: "Taking snapshot…", then "Restoring…".
  function restoreSnapshot(vm, snap) {
    root.ask("", Commons.I18n.t("vms.restore"), function() {
      var tag = "restore:" + snap
      var restore = function() { root.act(vm, "snapshot-restore", ["snapshot", "restore", vm, snap], tag, null, true) }
      if (!confirm.checked) { restore(); return }
      root.act(vm, "snapshot-create", ["snapshot", "create", vm, Model.snapshotName(new Date(), root.snapshots)], tag,
        function() { Qt.callLater(restore) })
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
      // A disk image keeps its own size unless a larger one is typed.
      readonly property var image: root.createDisk
      readonly property string diskText: diskEdited ? diskTyped
        : image ? Model.diskGb(image.size) : Model.defaultDisk(root.hostFree)
      // Chosen by the person, or the system's usual size for this computer.
      property string ramChosen: ""
      readonly property string ram: ramChosen !== "" ? ramChosen : Model.defaultRam(os, root.hostMemory)
      property int cpus: os === "windows" ? 4 : 2
      property bool startNow: true
      // Create was pressed: a missing name counts as a problem from then on.
      property bool tried: false
      readonly property string name: nameField.text.trim()
      readonly property var errors: Model.createErrors({ name: name, diskText: diskText, diskEdited: diskEdited, ram: ram, image: image },
        { free: root.hostFree, memory: root.hostMemory }, root.vms, tried)
      readonly property bool valid: errors.name === "" && errors.disk === "" && errors.ram === "" && name !== ""
        && errors.image === "" && root.createDiskError === "" && (root.createDiskPath === "" || image !== null)
      readonly property bool creating: root.creating !== ""
      // karchy-vm create's refusal of the ISO (exit status 3: moved or deleted since it was
      // chosen) goes beside the ISO, not above the page.
      readonly property string isoError: root.error !== "" && root.errorStatus === 3 ? Commons.I18n.t("vms.isoGone") : ""
      // The same for the disk image (exit status 5), in karchy-vm's words,
      // and what it said when the file was chosen.
      readonly property string imageError: root.createDiskError !== "" ? root.createDiskError
        : root.error !== "" && root.errorStatus === 5 ? root.error : errors.image

      function create() {
        if (form.creating) return
        form.tried = true
        if (!valid) {
          // The keyboard goes to the first field that needs a change.
          if (errors.name !== "" || name === "") nameField.forceActiveFocus()
          else if (errors.disk !== "") diskField.forceActiveFocus()
          return
        }
        var args = ["create", name, "--os", os, "--ram", ram, "--cpus", String(cpus)]
        if (!image || diskEdited) args.push("--disk", Model.diskSize(diskText))
        if (image) args.push("--from", image.path)
        if (root.createIso !== "") args.push("--iso", root.createIso)
        root.createVm(args, name, startNow)
      }

      // A chosen ISO names the VM and its system, unless the person already
      // did ("Win11_24H2_English_x64.iso": win11, Windows). A disk image
      // does so before the ISO: it is the system the VM starts, and its
      // partitions say when that is Windows.
      function applyIso() {
        var guess = Model.isoGuess(form.image ? form.image.path : root.createIso, root.vms)
        if (form.image && form.image.os !== "") guess.os = form.image.os
        if (!form.nameEdited) nameField.text = guess.name
        if (!form.osChosen && guess.os !== "") form.os = guess.os
      }
      Connections {
        target: root
        function onCreateIsoChanged() { form.applyIso() }
        function onCreateDiskChanged() { form.applyIso() }
      }

      Component.onCompleted: {
        hostProc.running = true
        if (root.createIso !== "" || form.image) applyIso()
      }

      PageHeader {
        iconName: "ui.add"
        title: Commons.I18n.t("vms.newVm")
        explanation: Commons.I18n.t("vms.newVmFolder")
      }

      Elsewhere {}
      Messages { visible: form.isoError === "" && !(root.error !== "" && root.errorStatus === 5) && (root.error !== "" || root.notice !== "") }

      Section {
        // The page's two columns (docs/architecture.md, Alignment): labels at
        // the left edge, controls from the control column to the right
        // edge. Each row keeps a line under its field for what it says (a
        // fact about the choice, or what is wrong with it), so the rows are
        // evenly spaced and nothing moves when one speaks; the rows stand
        // further apart than a note from its field, so a note reads as the
        // field's above it.
        GridLayout {
          Layout.fillWidth: true
          columns: root.wide ? 2 : 1
          columnSpacing: Style.spacing.xxl
          rowSpacing: root.wide ? Style.spacing.xxl : Style.spacing.md

          // First: the ISO usually names the system, and so the VM.
          FieldLabel { text: Commons.I18n.t("vms.installerIso") }
          FieldWithNote {
            error: form.isoError
            hint: root.createIso === "" ? (root.createDiskPath === "" ? Commons.I18n.t("vms.emptyDisk") : "")
              : root.createDiskPath === "" ? Commons.I18n.t("vms.bootsIso") : Commons.I18n.t("vms.isoInDrive")
            IsoPicker {
              path: root.createIso
              choosing: root.isoTarget === "create"
              onBrowse: root.chooseIso("create")
              onClear: { root.createIso = ""; if (form.isoError !== "") root.error = "" }
            }
          }

          // Or a disk that already holds a system, from this or another
          // VM program.
          FieldLabel { text: Commons.I18n.t("vms.existingDisk") }
          FieldWithNote {
            error: form.imageError
            hint: form.image ? Commons.I18n.t("vms.diskCopied") : ""
            IsoPicker {
              path: root.createDiskPath
              choosing: root.isoTarget === "disk"
              clearTip: Commons.I18n.t("vms.clearDiskTip")
              onBrowse: root.chooseDisk()
              onClear: { root.clearDisk(); if (root.errorStatus === 5) root.error = "" }
            }
          }

          FieldLabel { text: Commons.I18n.t("vms.name") }
          FieldWithNote {
            error: form.errors.name
            TextField {
              id: nameField
              Layout.fillWidth: true
              placeholderText: Commons.I18n.t("vms.namePlaceholder")
              onTextEdited: form.nameEdited = text !== ""
              onAccepted: form.create()
            }
          }

          FieldLabel { text: Commons.I18n.t("vms.system") }
          FieldWithNote {
            ButtonGroup {
              options: [{ value: "linux", label: "Linux", icon: Icons.glyph(Model.osIcon("linux")) }, { value: "windows", label: "Windows", icon: Icons.glyph(Model.osIcon("windows")) }]
              value: form.os
              onChanged: function(value) { form.os = value; form.osChosen = true }
            }
            Item { Layout.fillWidth: true }
          }

          FieldLabel { text: Commons.I18n.t("vms.disk") }
          FieldWithNote {
            error: form.errors.disk
            hint: form.image ? Commons.I18n.t("vms.imageSize")
              : root.hostFree > 0 ? Commons.I18n.t("vms.hostFree").arg(Model.formatBytes(root.hostFree)) : ""
            TextField {
              id: diskField
              Layout.fillWidth: true
              text: form.diskText
              onTextEdited: { form.diskTyped = text; form.diskEdited = true }
              onAccepted: form.create()
            }
            Unit { text: "GB" }
          }

          FieldLabel { text: Commons.I18n.t("vms.memory") }
          FieldWithNote {
            error: form.errors.ram
            hint: root.hostMemory > 0 ? Commons.I18n.t("vms.inThisComputer").arg(Model.formatBytes(root.hostMemory)) : ""
            Dropdown {
              Layout.fillWidth: true
              showLabel: false
              value: form.ram
              options: Model.ramChoices(form.ram, root.hostMemory).map(function(s) { return { value: s, label: Model.ramLabel(s) } })
              onChanged: function(value) { form.ramChosen = value }
            }
          }

          FieldLabel { text: Commons.I18n.t("vms.cpus") }
          FieldWithNote {
            hint: root.hostCpus > 0 ? Commons.I18n.t("vms.inThisComputer").arg(Commons.I18n.formatNumber(root.hostCpus)) : ""
            WideNumberField {
              from: 1
              to: root.hostCpus > 0 ? root.hostCpus : 64
              value: Math.min(form.cpus, to)
              onModified: function(value) { form.cpus = value }
            }
          }
        }

        SettingRow {
          label: Commons.I18n.t("vms.startWhenCreated")
          checked: form.startNow
          onToggled: form.startNow = !form.startNow
        }
      }

      RowLayout {
        Layout.fillWidth: true
        spacing: Style.spacing.xxl

        Button {
          focusable: true
          variant: "primary"
          text: Commons.I18n.t("vms.createVm")
          iconText: Icons.glyph("ui.add")
          busy: form.creating
          onClicked: form.create()
        }
        // A disk image takes a while to copy: how long it has been at it.
        Text {
          Layout.fillWidth: true
          visible: form.creating && form.image !== null
          text: Model.activityText(Model.copying(actions.local(root.creating)), actions.now)
          elide: Text.ElideRight
          color: Commons.Color.textSecondary
          font.family: Style.font.family
          font.pixelSize: Style.font.body
        }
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
      // What is under way on it, from here or elsewhere; what conflicts
      // with it waits.
      readonly property var activity: root.activityOf(root.current)
      readonly property bool busy: !!activity
      readonly property string tag: root.tagOf(vm.name)
      // The header keeps its buttons through a start or a restart, so the
      // busy one stays where it was pressed.
      readonly property bool starting: tag === "start" || tag === "boot"
      readonly property bool restarting: tag === "restart"
      readonly property bool editable: !running && !busy
      // The settings stay usable while one of them saves.
      readonly property bool settable: !running && (!busy || tag.indexOf("set:") === 0)
      readonly property string role: Model.statusRole(vm, activity)
      readonly property var failure: Model.failure(vm, activity)
      // The keyboard on the page's main action, if it has one to take it.
      function focusMain() {
        var b = startButton.visible ? startButton : showButton.visible ? showButton : null
        if (!b) return false
        b.forceActiveFocus()
        return true
      }
      // Clone…: the form for the copy's name, with the keyboard in it.
      function startClone() {
        root.cloneFor = detail.vm.name
        Qt.callLater(function() { cloneName.text = Model.cloneName(detail.vm.name, root.vms); cloneName.forceActiveFocus(); cloneName.selectAll() })
      }
      // Which section a saved setting is in, for its Saving… and Saved.
      function saveNote(keys) {
        var s = root.saveState
        if (s.name !== vm.name || keys.indexOf(s.key) === -1) return ""
        return s.state === "saving" ? Commons.I18n.t("vms.savingDots") : Commons.I18n.t("vms.saved")
      }
      // The list is read again after each change; the rows are rebuilt only
      // when the folders change, so a mount point being typed stays put.
      readonly property string foldersJson: JSON.stringify(vm.folders || [])
      readonly property var folders: JSON.parse(foldersJson)

      // Name, state, and the one thing to do with it now.
      PageHeader {
        iconName: Model.osIcon(detail.vm.os)
        iconColor: detail.running ? Commons.Color.foreground : Commons.Color.textSecondary
        title: detail.vm.name
        status: Model.stateText(detail.vm, detail.activity, actions.now)
        statusColor: detail.role === "success" ? Commons.Color.status.success
          : detail.role === "warning" ? Commons.Color.status.warning
          : detail.role === "error" ? Commons.Color.status.error
          : Commons.Color.textSecondary

        // Each stays while its own run goes on, even once the state it was
        // for has gone (a restart's VM is off for a moment).
        Button {
          visible: (detail.vm.state === "running" && !detail.starting) || busy
          focusable: true
          text: Commons.I18n.t("vms.restart")
          iconText: Icons.glyph("system.reboot")
          bordered: true
          busy: detail.tag === "restart"
          enabled: !detail.busy || busy
          onClicked: root.restartVm(detail.vm.name)
        }
        Button {
          visible: (detail.vm.state === "running" && !detail.starting && !detail.restarting) || busy
          focusable: true
          text: Commons.I18n.t("vms.shutDown")
          iconText: Icons.glyph("system.power")
          bordered: true
          busy: detail.tag === "stop"
          enabled: !detail.busy || busy
          onClicked: root.stopVm(detail.vm.name)
        }
        Button {
          visible: (!detail.running && !detail.starting && !detail.restarting) || busy
          focusable: true
          text: Commons.I18n.t("vms.cloneMore")
          iconText: Icons.glyph("files.copy")
          bordered: true
          // The form's Clone holds the spinner while the form shows.
          busy: detail.tag === "clone" && !cloneRow.visible
          enabled: !detail.busy || busy
          onClicked: detail.startClone()
        }
        Button {
          id: showButton
          visible: detail.vm.state === "running" && !detail.starting
          focusable: true
          variant: "primary"
          text: Commons.I18n.t("vms.showScreen")
          iconText: Icons.glyph("display")
          onClicked: root.openVm(detail.vm.name)
        }
        Button {
          id: startButton
          visible: (!detail.running && !detail.restarting) || busy
          focusable: true
          variant: "primary"
          text: Commons.I18n.t("vms.start")
          iconText: Icons.glyph("media.play")
          busy: detail.tag === "start"
          enabled: !detail.busy || busy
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
          if (copy === "" || problem !== "" || detail.busy) return
          root.cloneVm(detail.vm.name, copy)
        }

        FieldLabel { text: Commons.I18n.t("vms.copyName") }
        FieldWithNote {
          error: cloneRow.problem
          TextField {
            id: cloneName
            Layout.fillWidth: true
            Accessible.name: Commons.I18n.t("vms.copyName")
            readOnly: detail.tag === "clone"
            onAccepted: cloneRow.go()
            Keys.onEscapePressed: root.cloneFor = ""
          }
          Button {
            focusable: true
            variant: "primary"
            text: Commons.I18n.t("vms.clone")
            busy: detail.tag === "clone"
            enabled: (cloneRow.copy !== "" && cloneRow.problem === "" && !detail.busy) || busy
            Layout.minimumWidth: Style.spacing.rowButtonWidth
            onClicked: cloneRow.go()
          }
          Button {
            focusable: true
            bordered: true
            text: Commons.I18n.t("common.cancel")
            enabled: detail.tag !== "clone"
            Layout.minimumWidth: Style.spacing.rowButtonWidth
            onClicked: root.cloneFor = ""
          }
        }
      }

      Elsewhere {}
      Messages {}

      // Its last action failed, whoever asked (karchy-vm keeps it): what,
      // why behind Details, Try again, until the next action or Dismiss.
      InlineMessage {
        Layout.fillWidth: true
        visible: !!detail.failure
        kind: "error"
        // The reason, karchy-vm's last line ("QEMU: could not open disk
        // image …"); all it said behind Details. The header says what failed.
        readonly property var lines: visible ? String(detail.failure.message || "").trim().split("\n") : []
        readonly property string reason: lines.length > 0 ? lines[lines.length - 1] : ""
        // karchy-vm's own words begin a sentence; a program's ("qemu-system-
        // x86_64: …") keep its name as written.
        text: !visible ? "" : reason === "" ? Model.failureLabel(detail.failure.action) + "."
          : /^\S+:\s/.test(reason) ? reason : reason.charAt(0).toUpperCase() + reason.slice(1)
        details: lines.length > 1 ? lines.join("\n") : ""
        readonly property bool canRetry: visible && (!!actions.failedRuns[detail.vm.name] || !!Model.retryArgs(detail.vm))
        actionText: canRetry ? Commons.I18n.t("vms.tryAgain") : ""
        onAction: {
          if (actions.retry(detail.vm.name)) return
          var args = Model.retryArgs(detail.vm)
          if (args) root.act(detail.vm.name, args[0], args, args[0])
        }
        dismissible: true
        onDismissed: {
          actions.forget(detail.vm.name)
          Quickshell.execDetached(["karchy-vm", "__dismiss", detail.vm.name])
        }
      }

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
          // The values start where the settings' controls do.
          valueColumn: Style.spacing.formControlColumn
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
          onClicked: root.showInTaskManager(detail.vm.name)
        }
      }

      // What most people set: its size, its screens and sound, its network
      // and the installer.
      Section {
        title: Commons.I18n.t("vms.hardware")
        trailing: SaveNote { text: detail.saveNote(["cpus", "ram", "disk_size", "iso", "screens", "audio", "net"]) }

        GridLayout {
          Layout.fillWidth: true
          columns: root.wide ? 2 : 1
          columnSpacing: Style.spacing.xxl
          rowSpacing: Style.spacing.md
          enabled: detail.settable

          FormLabel { text: Commons.I18n.t("vms.cpus") }
          WideNumberField {
            from: 1
            to: 64
            value: detail.vm.cpus
            onModified: function(value) { cpuSave.value = value; cpuSave.restart() }
            Timer { id: cpuSave; property int value: 0; interval: 600; onTriggered: root.setKey("cpus", value) }
          }

          FormLabel { text: Commons.I18n.t("vms.memory") }
          Dropdown {
            Layout.fillWidth: true
            showLabel: false
            value: detail.vm.ram
            options: ramOptions(detail.vm.ram)
            busy: detail.tag === "set:ram"
            onChanged: function(value) { root.setKey("ram", value) }
          }

          FormLabel { text: Commons.I18n.t("vms.diskSize") }
          // The size in its field, as every setting here shows its value;
          // a larger one typed there is what Grow makes it. What was typed
          // stays until the disk has that size, so a Grow that failed can
          // be pressed again.
          RowLayout {
            Layout.fillWidth: true
            spacing: Style.spacing.controlGap
            readonly property string newSize: Model.diskSize(growField.text)
            TextField {
              id: growField
              property bool edited: false
              readonly property string current: Model.diskGb(detail.vm.disk_size)
              Layout.fillWidth: true
              text: current
              onCurrentChanged: { edited = false; text = current }
              // Another VM's page starts from its own size.
              readonly property string vmName: detail.vm.name
              onVmNameChanged: { edited = false; text = current }
              onTextEdited: edited = text !== current
              Accessible.name: Commons.I18n.t("vms.diskSize")
              onAccepted: if (growButton.enabled) growButton.clicked()
              Keys.onEscapePressed: function(event) {
                if (!edited) { event.accepted = false; return }
                edited = false
                text = current
              }
            }
            Unit { text: "GB" }
            Button {
              id: growButton
              Layout.leftMargin: Style.spacing.xxl - Style.spacing.controlGap
              Layout.minimumWidth: Style.spacing.rowButtonWidth
              focusable: true
              text: Commons.I18n.t("vms.grow")
              bordered: true
              enabled: Model.sizeBytes(parent.newSize) > detail.vm.disk_size
              busy: detail.tag === "set:disk_size"
              onClicked: root.setKey("disk_size", parent.newSize, true)
            }
          }

          FormLabel { text: Commons.I18n.t("vms.installerIso") }
          IsoPicker {
            path: detail.vm.iso
            choosing: root.isoTarget === "set" || detail.tag === "set:iso"
            onBrowse: root.chooseIso("set")
            onClear: root.setKey("iso", "")
            // Start from another ISO, this once: a rescue disc, an update.
            Button {
              visible: !detail.running || busy
              focusable: true
              text: Commons.I18n.t("vms.bootOnce")
              bordered: true
              busy: root.isoTarget === "boot" || detail.tag === "boot"
              onClicked: root.chooseIso("boot")
            }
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

          // What the VM can reach, said under the choice: it decides what
          // code in the VM gets at, so it isn't left behind an (i).
          FieldLabel { text: Commons.I18n.t("vms.network") }
          FieldWithNote {
            hint: detail.vm.net === "user" ? Commons.I18n.t("vms.networkInfo")
              : detail.vm.net === "passt" ? Commons.I18n.t("vms.networkOutsideInfo") : ""
            ButtonGroup {
              accessibleName: Commons.I18n.t("vms.network")
              options: [{ value: "user", label: Commons.I18n.t("vms.networkShared") }, { value: "passt", label: Commons.I18n.t("vms.networkOutside") }, { value: "none", label: Commons.I18n.t("common.off") }]
              value: detail.vm.net
              onChanged: function(value) { root.setKey("net", value) }
            }
          }
        }
      }

      // What the guest system is and the devices it sees: set once, when
      // the VM is made, and rarely after.
      Section {
        title: Commons.I18n.t("vms.advanced")
        trailing: SaveNote { text: detail.saveNote(["os", "display", "disk_bus", "nic", "uefi", "secureboot", "tpm"]) }

        GridLayout {
          Layout.fillWidth: true
          columns: root.wide ? 2 : 1
          columnSpacing: Style.spacing.xxl
          rowSpacing: Style.spacing.md
          enabled: detail.settable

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

          SettingRow {
            enabled: detail.settable || busy
            busy: detail.tag === "set:uefi"
            label: Commons.I18n.t("vms.uefi")
            info: Commons.I18n.t("vms.uefiInfo")
            checked: detail.vm.uefi === "yes"
            onToggled: root.setKey("uefi", checked ? "no" : "yes")
          }
          SettingRow {
            enabled: detail.settable || busy
            busy: detail.tag === "set:secureboot"
            label: Commons.I18n.t("vms.secureBoot")
            info: Commons.I18n.t("vms.secureBootInfo")
            checked: detail.vm.secureboot === "yes"
            onToggled: root.setKey("secureboot", checked ? "no" : "yes")
          }
          SettingRow {
            enabled: detail.settable || busy
            busy: detail.tag === "set:tpm"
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
        subtitle: detail.folders.length === 0 && !detail.tag.startsWith("share") ? Commons.I18n.t("vms.none") : ""
        info: Commons.I18n.t("vms.sharedInfo")
        trailing: Button {
          focusable: true
          text: Commons.I18n.t("vms.addFolder")
          iconText: Icons.glyph("ui.add")
          bordered: true
          busy: detail.tag === "share-add" || root.isoTarget === "share"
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
                  root.act(detail.vm.name, "share", ["share", "set", detail.vm.name, folderRow.modelData.name, "--at", at === "" ? "none" : at],
                    "share-at:" + folderRow.modelData.name)
                }
              }
              Dropdown {
                Layout.preferredWidth: Style.size(140)
                showLabel: false
                label: Commons.I18n.t("vms.access")
                accessibleName: Commons.I18n.t("vms.accessTo").arg(folderRow.modelData.name)
                value: folderRow.modelData.read_only ? "ro" : "rw"
                options: [{ value: "rw", label: Commons.I18n.t("vms.readWrite") }, { value: "ro", label: Commons.I18n.t("vms.readOnly") }]
                busy: detail.tag === "share-access:" + folderRow.modelData.name
                onChanged: function(value) {
                  root.act(detail.vm.name, "share", ["share", "set", detail.vm.name, folderRow.modelData.name, value === "ro" ? "--read-only" : "--read-write"],
                    "share-access:" + folderRow.modelData.name)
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
              busy: detail.tag === "share-remove:" + folderRow.modelData.name
              enabled: detail.editable || busy
              onClicked: root.act(detail.vm.name, "share", ["share", "remove", detail.vm.name, folderRow.modelData.name], "share-remove:" + folderRow.modelData.name)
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
          // Under the heading on a narrow page, the field gives way.
          Layout.fillWidth: true
          spacing: Style.spacing.controlGap
          // A dated name is filled in, and kept current as snapshots come
          // and go, until the person types their own.
          TextField {
            id: snapName
            property bool edited: false
            readonly property string suggested: Model.snapshotName(root.snapshotsReadAt, root.snapshots)
            // Its own width where there is room; in a narrow page it gives
            // way (a layout only shrinks what may fill).
            Layout.fillWidth: true
            Layout.minimumWidth: Style.spacing.rowButtonWidth
            Layout.preferredWidth: Style.size(200)
            Layout.maximumWidth: Style.size(200)
            enabled: detail.editable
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
            enabled: (detail.editable && Model.validName(snap)) || busy
            busy: detail.tag === "snapshot"
            onClicked: {
              if (!Model.validName(snap)) return
              root.takeSnapshot(detail.vm.name, snap)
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
              busy: detail.tag === "restore:" + modelData.name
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
              busy: detail.tag === "snapdel:" + modelData.name
              enabled: detail.editable || busy
              onClicked: root.ask(Commons.I18n.t("vms.deleteSnapshotAsk").arg(modelData.name), Commons.I18n.t("common.delete"), function() {
                root.act(detail.vm.name, "snapshot-delete", ["snapshot", "delete", detail.vm.name, modelData.name], "snapdel:" + modelData.name)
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
          // The way out of a shutdown the guest takes its time over.
          actionBusy: killProc.running && killProc.vmName === detail.vm.name
          actionEnabled: !detail.busy || detail.activity.action === "stop" || actionBusy
          onTriggered: root.forceOff(detail.vm.name)
        }
        DangerRow {
          title: Commons.I18n.t("vms.deleteThis")
          description: (detail.running ? Commons.I18n.t("vms.deletesRunning") : Commons.I18n.t("vms.deletes")).arg(detail.vm.path)
          actionText: Commons.I18n.t("vms.deleteVm")
          actionBusy: detail.tag === "delete"
          actionEnabled: detail.editable || actionBusy
          onTriggered: root.askDelete(detail.vm.name)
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

  // A result for another VM than the one shown ("arch: Couldn't start"),
  // with Show to go to it, until dismissed or that VM is shown.
  component Elsewhere: InlineMessage {
    Layout.fillWidth: true
    kind: root.elsewhere ? root.elsewhere.kind : "info"
    text: root.elsewhere ? root.elsewhere.text : ""
    details: root.elsewhere && root.elsewhere.details ? root.elsewhere.details : ""
    actionText: root.elsewhere && !root.elsewhere.gone ? Commons.I18n.t("vms.show") : ""
    onAction: { var name = root.elsewhere.name; root.elsewhere = null; root.selected = name }
    dismissible: true
    onDismissed: root.elsewhere = null
  }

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

  // "Saving…", then "Saved", on a settings section's heading line, where
  // it moves nothing.
  component SaveNote: Text {
    color: Commons.Color.textSecondary
    font.family: Style.font.family
    font.pixelSize: Style.font.bodySmall
  }

  component Body: Text {
    Layout.fillWidth: true
    wrapMode: Text.Wrap
    color: Commons.Color.textSecondary
    font.family: Style.font.family
    font.pixelSize: Style.font.bodySmall
  }

  // A field with the line for its note under it (FieldNote): a fact about
  // the choice ("595 GB free"), or what is wrong with what was typed. The
  // line is kept while there is nothing to say, so the rows keep one pitch
  // and an error never moves what follows.
  component FieldWithNote: ColumnLayout {
    property string error: ""
    property string hint: ""
    Layout.fillWidth: true
    spacing: Style.spacing.xs
    default property alias field: holder.data
    RowLayout { id: holder; Layout.fillWidth: true; spacing: Style.spacing.controlGap }
    FieldNote { hint: parent.hint; error: parent.error }
  }

  // A number field as wide as the control column, its number at the start,
  // as Settings › Power has them.
  component WideNumberField: NumberField {
    Layout.fillWidth: true
    Layout.preferredWidth: Style.spacing.dropdownWidth
    fieldWidth: width
    horizontalAlignment: Qt.AlignLeft
  }

  // The unit after a field ("GB"), quieter than the field.
  component Unit: Text {
    color: Commons.Color.textSecondary
    font.family: Style.font.family
    font.pixelSize: Style.font.body
  }

  // A label beside a FieldWithNote: level with the field, above its note.
  component FieldLabel: FormLabel { Layout.alignment: Qt.AlignTop }

  // The page's label column, Settings' own (SettingsLabel); dimmed with its
  // controls, as a SettingRow's label is.
  component FormLabel: SettingsLabel {
    color: enabled ? Commons.Color.foreground : Commons.Color.disabledText(Commons.Color.foreground)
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

  // The ISO's file name where the controls start, with Choose… and Clear at
  // the end of the row (SettingValue); a page adds what else goes there.
  component IsoPicker: SettingValue {
    id: picker
    property string path: ""
    // The chooser is open, or what was chosen is being saved.
    property bool choosing: false
    property string clearText: Commons.I18n.t("vms.clear")
    property string clearTip: Commons.I18n.t("vms.clearTip")
    signal browse()
    signal clear()
    value: picker.path !== "" ? Model.baseName(picker.path) : Commons.I18n.t("vms.none")
    valueColor: picker.path !== "" ? Commons.Color.foreground : Commons.Color.textSecondary
    elide: Text.ElideMiddle
    Button {
      focusable: true
      text: Commons.I18n.t("vms.chooseMore")
      bordered: true
      busy: picker.choosing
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
