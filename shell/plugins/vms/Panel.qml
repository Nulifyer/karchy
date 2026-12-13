import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Model.js" as Model

// VMs in the bar (D-63): an icon that is there only while a VM runs, so one
// running in the background is never forgotten, and a panel that answers
// "what runs, and is it OK?": up to six VMs (running first) with their run
// switch and "Show its screen". A row, like the pop-out button in the
// header, opens the window (Window.qml) at that VM; creating, settings,
// snapshots, forcing off and deleting live there. Both read the same
// Model.js and draw the same VmRow. A VM whose guest ignored a shutdown
// says "Didn't shut down" on its row and puts a dot on the bar icon, read
// from the list, so every bar and the window agree.
//
// Nothing polls: karchy-vm tells the shell over `karchy-shell karchy.vms
// refresh` whenever a VM starts, stops or changes, and the widget reads
// `karchy-vm list --json` once at load, which catches VMs that kept running
// across a shell restart. While the panel is open and a VM runs, `karchy-vm
// stats` streams the rows' CPU and memory.
Panel {
  id: root
  moduleName: "karchy.vms"
  ipcTarget: "karchy.vms"
  // Owns its IpcHandler for the refresh method below.
  manageIpc: false

  property var vms: []
  // name -> { cpu, memory, disk } from `karchy-vm stats`, while it streams.
  property var usage: ({})
  // name -> what the panel asked for ("Starting…"), until the state moves.
  property var pending: ({})
  property bool refreshQueued: false
  property int cursorIndex: -1
  // -1: the row itself (Enter opens its page); 0, 1: its buttons.
  property int actionIndex: -1

  // The panel lists at most this many; the window has the rest.
  readonly property int maxRows: 6
  readonly property var allRows: Model.sorted(vms)
  readonly property var rows: allRows.slice(0, maxRows)
  readonly property int moreCount: Math.max(0, allRows.length - rows.length)
  readonly property var running: Model.runningNames(vms)
  readonly property bool anyRunning: running.length > 0
  readonly property var ignoredNames: Model.ignoredNames(vms)
  // Stays while open, so shutting the last VM down doesn't pull the panel
  // away mid-look.
  readonly property bool shown: anyRunning || opened
  // The count widens the button; center the open-panel mark on all of it.
  readonly property Item openPanelIndicatorItem: opened ? button : null

  visible: shown
  implicitWidth: shown ? button.implicitWidth : 0
  implicitHeight: shown ? button.implicitHeight : 0

  function refresh() {
    if (listProc.running) { refreshQueued = true; return }
    listProc.running = true
  }

  // Every bar's widget (one per screen).
  function refreshAll() {
    var items = bar && typeof bar.moduleWidgets === "function" ? bar.moduleWidgets(moduleName) : [root]
    for (var i = 0; i < items.length; i++)
      if (items[i] && typeof items[i].refresh === "function") items[i].refresh()
  }

  function update(text) {
    var list = Model.parse(text)
    if (list === null) return
    // Keep a pending label until the VM leaves the state it was in.
    var nextPending = {}
    for (var name in pending) {
      var vm = Model.find(list, name)
      if (vm && vm.state === pending[name].from && Date.now() - pending[name].at < 120000) nextPending[name] = pending[name]
    }
    pending = nextPending
    vms = list
  }

  function setPending(name, label, from) {
    var next = Object.assign({}, pending)
    next[name] = { label: label, from: from, at: Date.now() }
    pending = next
  }

  function act(vm, action) {
    if (!vm) return
    if (action === "open") {
      Quickshell.execDetached(["karchy-vm", "open", vm.name])
      close()
      return
    }
    if (action === "power") action = Model.switchAction(vm)
    if (pending[vm.name]) return
    setPending(vm.name, Model.pendingLabel(action), vm.state)
    if (action === "stop") {
      // Waits for the guest; a guest that ignores it ends with an error.
      stopComponent.createObject(root, { vmName: vm.name }).running = true
      return
    }
    // Detached: the refresh comes back over IPC.
    Quickshell.execDetached(["karchy-vm", action, vm.name])
  }

  // The window, at `vm`, or at the VM the cursor is (or last was) on.
  property int lastRow: -1
  onCursorIndexChanged: if (cursorIndex >= 0 && cursorIndex < rows.length) lastRow = cursorIndex
  function manage(vm) {
    if (!vm) vm = lastRow >= 0 && lastRow < rows.length ? rows[lastRow] : null
    close()
    Quickshell.execDetached(["karchy-vm", "manage"].concat(vm ? [vm.name] : []))
  }

  // A row's buttons as l reaches them: "Show its screen" while it runs, then
  // its switch. Enter on the row opens its page, as a click does, so Enter
  // never stops a VM.
  function actionsFor(vm) {
    if (!vm) return []
    if (vm.state === "running") return ["open", "power"]
    return ["power"]
  }

  function moveCursor(dy) {
    var count = rows.length + 1  // the pop-out button in the header is the last stop
    cursorIndex = cursorIndex < 0 ? 0 : (cursorIndex + dy + count) % count
    actionIndex = -1
  }

  function moveAction(dx) {
    if (cursorIndex < 0 || cursorIndex >= rows.length) return
    var n = actionsFor(rows[cursorIndex]).length
    actionIndex = Math.max(-1, Math.min(n - 1, actionIndex + dx))
  }

  function activateCursor() {
    if (cursorIndex === rows.length) { manage(); return }
    var vm = rows[cursorIndex]
    var actions = actionsFor(vm)
    if (actionIndex >= 0 && actionIndex < actions.length) act(vm, actions[actionIndex])
    else manage(vm)
  }

  Component.onCompleted: refresh()

  onOpenedChanged: {
    if (opened) {
      cursorIndex = -1
      actionIndex = -1
      lastRow = -1
      refresh()
    }
  }

  Component {
    id: stopComponent
    Process {
      id: stopProc
      property string vmName: ""
      command: ["karchy-vm", "stop", vmName]
      // Not off: the switch shows it on again, and a guest that ignored the
      // request reads "Didn't shut down" from the list.
      onExited: function(code) {
        if (code !== 0) {
          var next = Object.assign({}, root.pending)
          delete next[stopProc.vmName]
          root.pending = next
          root.refresh()
        }
        stopProc.destroy()
      }
    }
  }

  Process {
    id: listProc
    command: ["karchy-vm", "list", "--json"]
    stdout: StdioCollector { waitForEnd: true; onStreamFinished: root.update(text) }
    onExited: {
      if (root.refreshQueued) {
        root.refreshQueued = false
        Qt.callLater(root.refresh)
      }
    }
  }

  // Live figures only while someone is looking.
  Process {
    id: statsProc
    readonly property bool wanted: root.opened && root.anyRunning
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

  ShellIpc {
    target: "karchy.vms"

    function open(): void { root.open() }
    function close(): void { root.close() }
    function show(): void { root.open() }
    function hide(): void { root.close() }
    function toggle(): void { if (root.shown) root.toggle() }
    function refresh(): void { root.refreshAll() }
  }

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: Icons.glyph("vms")
    labelText: root.running.length > 0 && !vertical ? Commons.I18n.formatNumber(root.running.length) : ""
    slotSize: Style.bar.iconSlot * (labelText !== "" ? 1.6 : 1)
    tooltipText: (root.ignoredNames.length > 0 ? Commons.I18n.t("vms.didntShutDownNamed").arg(root.ignoredNames.join(", ")) + "\n" : "")
      + (root.running.length === 1
        ? Commons.I18n.t("vms.oneRunning").arg(root.running[0])
        : Commons.I18n.t("vms.manyRunning").arg(root.running.join(", ")))
    onPressed: function(b) {
      if (b === Qt.RightButton) root.manage()
      else root.toggle()
    }

    // A VM didn't shut down: a dot in the warning colour at the icon's
    // top-right corner, the notification bell's dot (D-112). The count sits
    // left of the icon, so the icon's centre is found from the right.
    TextMetrics {
      id: countMetrics
      font.family: button.fontFamily
      font.pixelSize: button.fontSize
      text: button.labelText
    }
    Rectangle {
      visible: root.ignoredNames.length > 0
      width: Style.size(5)
      height: width
      radius: width / 2
      antialiasing: true
      color: Commons.Color.status.warning
      readonly property real reach: Style.bar.iconSize * 0.45 + Style.spacing.hairline
      readonly property real contentWidth: button.canvasSize + (button.labelText !== "" ? countMetrics.advanceWidth + Style.space(4) : 0)
      readonly property real iconCenterX: (button.width + contentWidth) / 2 - button.canvasSize / 2
      x: Math.round(iconCenterX + reach - width / 2)
      y: Math.round(button.height / 2 - reach - height / 2)
    }
  }

  KeyboardPanel {
    id: panel
    anchorItem: button
    owner: root
    bar: root.bar
    open: root.opened
    focusTarget: panel.loadedContent
    contentWidth: panel.fittedContentWidth(Style.spacing.panelWidth)
    contentHeight: panel.fittedContentHeight(panel.loadedContentHeight)

    content: PanelKeyCatcher {
      anchors.fill: parent
      implicitHeight: column.implicitHeight
      onMoveRequested: function(dx, dy) {
        if (dy !== 0) root.moveCursor(dy)
        else if (dx !== 0) root.moveAction(dx)
      }
      onActivateRequested: if (root.cursorIndex >= 0) root.activateCursor()
      onCloseRequested: root.close()
      onTabRequested: function(direction) { root.switchPanel(direction) }
      onTextKey: function(t) { if (t === "m") root.manage() }

      Column {
        id: column
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        spacing: Style.spacing.panelGap

        PanelHero {
          iconText: Icons.glyph("vms")
          title: Commons.I18n.t("vms.title")
          meta: root.running.length > 0 ? Commons.I18n.tn("vms.runningCount", root.running.length).arg(Commons.I18n.formatNumber(root.running.length))
      : (root.vms.length > 0 ? Commons.I18n.t("vms.noneRunning") : Commons.I18n.t("vms.none"))
          metaColor: root.running.length > 0 ? Commons.Color.status.success : dim
          fontFamily: root.bar.fontFamily
          // Pop out: the same things, and everything else, as a window.
          trailingControl: Component {
            PanelActionButton {
              iconText: Icons.glyph("ui.open-external")
              tooltipText: Commons.I18n.t("vms.openWindow")
              foreground: root.panelText
              fontFamily: root.bar.fontFamily
              hasCursor: root.cursorIndex === root.rows.length
              onClicked: root.manage()
              onHovered: function(h) { if (h) root.cursorIndex = root.rows.length }
            }
          }
        }

        PanelSeparator { foreground: root.panelText }

        Column {
          visible: root.rows.length > 0
          width: parent.width
          spacing: Style.spacing.md

          Repeater {
            model: root.rows
            delegate: Column {
              id: entry
              required property var modelData
              required property int index
              // A header where a section starts: running, then stopped.
              readonly property bool firstOfSection: index === 0
                || Model.isRunning(root.rows[index - 1]) !== Model.isRunning(modelData)
              width: parent.width
              spacing: Style.spacing.md

              PanelSectionHeader {
                visible: entry.firstOfSection
                topPadding: entry.index > 0 ? Style.spacing.lg : Math.ceil(fontSize * 0.15)
                text: Model.isRunning(entry.modelData) ? Commons.I18n.t("vms.running") : Commons.I18n.t("vms.stopped")
                foreground: root.panelText
                surface: root.panelSurface
                fontFamily: root.bar.fontFamily
              }

              VmRow {
                width: parent.width
                vm: entry.modelData
                usage: root.usage[entry.modelData.name]
                pending: root.pending[entry.modelData.name] ? root.pending[entry.modelData.name].label : ""
                hasCursor: root.cursorIndex === entry.index
                // The pointer on a row hovers the row; only the keyboard
                // cursor marks which of its controls Enter would use.
                actionCursor: root.cursorIndex === entry.index && InputMode.keyboard ? root.actionIndex : -1
                foreground: root.panelText
                surface: root.panelSurface
                fontFamily: root.bar.fontFamily
                onPointerEntered: { root.cursorIndex = entry.index; root.actionIndex = -1 }
                onActionHovered: function(i) { root.cursorIndex = entry.index; root.actionIndex = i }
                onClicked: root.manage(entry.modelData)
                onOpenRequested: root.act(entry.modelData, "open")
                onPowerToggled: root.act(entry.modelData, "power")
              }
            }
          }

          Text {
            visible: root.moreCount > 0
            width: parent.width
            textFormat: Text.PlainText
            text: Commons.I18n.tn("vms.moreInWindow", root.moreCount).arg(Commons.I18n.formatNumber(root.moreCount))
            color: Commons.Color.secondaryText(root.panelText, root.panelSurface)
            font.family: root.bar.fontFamily
            font.pixelSize: Style.font.caption
          }
        }

        EmptyState {
          visible: root.rows.length === 0
          width: parent.width
          iconName: "vms"
          title: Commons.I18n.t("vms.noVms")
          foreground: root.panelText
          surface: root.panelSurface
          fontFamily: root.bar.fontFamily
        }
      }
    }
  }
}
