import QtQuick
import QtQuick.Controls
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Model.js" as Model

// Containers in the bar (D-63): an icon with a count that shows only while
// containers run, so one left running in the background is never forgotten.
// A dot at the icon's corner, as the bell's for unseen notifications, marks
// a container with a problem (D-361, Model.problem): unhealthy, restarting,
// or stopped by a failure; the tooltip names them. Its panel answers "what
// runs, and is it OK?": the containers with a problem first, then up to six
// in all with their run switch and "Open <port>". Enter (or the pop-out button in the header)
// opens the window (Window.qml) at the container under the cursor; logs,
// Compose projects, images, removing and pruning live there. Both read the
// same Model.js and draw the same ContainerRow. Everything goes through
// `karchy-containers`, which answers for Podman or Docker, whichever is
// installed, and for Podman when both are (D-164); the panel then says that
// Docker's containers aren't the ones listed.
//
// No polling while closed: `karchy-containers watch` streams container
// events, and the count is read again after each burst. With neither engine
// installed the watcher exits at once and the icon stays hidden until
// `karchy-shell karchy.containers refresh` (the Podman feature calls it), or
// the next start of the shell.
Panel {
  id: root
  moduleName: "karchy.containers"
  ipcTarget: "karchy.containers"
  // manageIpc: false so this panel can own the target's one IpcHandler —
  // needed for refresh below.
  manageIpc: false

  property bool engineAvailable: false
  property string engine: ""
  // The other engine, when both are installed, and the command to type for
  // the one in use (karchy-containers summary).
  property string also: ""
  property string cli: ""
  property var running: []
  // The stopped containers (karchy-containers summary), for the ones a
  // failure stopped.
  property var stopped: []
  // Those with a problem, worst first, and the color of the worst.
  readonly property var problemList: Model.problems(running.concat(stopped))
  readonly property string problemRole: Model.worstRole(problemList)
  readonly property color problemColor: problemRole === "error" ? Commons.Color.status.error : Commons.Color.status.warning
  // The full list, read only while the panel is open.
  property var containers: []
  // Container id or project name -> the action under way.
  property var busy: ({})
  property int watchBackoff: 5000
  property bool watchRestartNow: false
  property int cursorIndex: -1
  // Which of the cursor row's controls the keyboard is on (h/l); -1 the row
  // itself, where Enter opens the window at that container.
  property int actionIndex: -1
  property int lastRow: -1

  readonly property int runningCount: running.length
  readonly property bool shown: runningCount > 0 || opened
  // The panel lists at most this many; the window has the rest.
  readonly property int maxRows: 6
  readonly property var allRows: Model.panelRows(containers)
  readonly property var rows: allRows.slice(0, maxRows)
  readonly property int moreCount: Math.max(0, allRows.length - rows.length)

  visible: shown
  implicitWidth: shown ? button.implicitWidth : 0
  implicitHeight: shown ? button.implicitHeight : 0

  function refresh() {
    if (!watchProc.running && !watchRestart.running && !watchRestartNow) watchProc.running = true
    summaryProc.request()
    if (opened) listProc.request()
  }

  function setBusy(key, action) {
    var next = Object.assign({}, busy)
    if (action) next[key] = action
    else delete next[key]
    busy = next
  }

  function act(key, args) {
    setBusy(key, Model.busyLabel(args))
    var proc = actionComponent.createObject(root, { key: key, command: ["karchy-containers"].concat(args) })
    proc.running = true
  }

  // Pages open in their own windows, which take the focus.
  function openPort(c) {
    if (!c || !Model.isRunning(c) || !c.ports || c.ports.length === 0) return
    Quickshell.execDetached(["xdg-open", Model.portUrl(c.ports[0])])
    root.close()
  }
  function power(c) {
    if (!c || busy[c.id]) return
    act(c.id, [Model.switchAction(c), c.id])
  }
  // The window, at the container the cursor is (or last was) on.
  function manage() {
    var c = lastRow >= 0 && lastRow < rows.length ? rows[lastRow] : null
    Quickshell.execDetached(["karchy-containers", "open"].concat(c ? [c.name] : []))
    root.close()
  }

  function actionsFor(c) {
    if (!c) return []
    // As the row shows them: "Open <port>" only while it runs.
    return (Model.isRunning(c) && c.ports && c.ports.length > 0 ? ["open"] : []).concat(["power"])
  }

  // The pop-out button in the header is the last stop.
  function moveCursor(dy) {
    var count = rows.length + 1
    cursorIndex = cursorIndex < 0 ? 0 : (cursorIndex + dy + count) % count
    actionIndex = -1
  }
  function moveAction(dx) {
    var c = cursorContainer()
    if (!c) return
    actionIndex = Math.max(-1, Math.min(actionsFor(c).length - 1, actionIndex + dx))
  }
  function cursorContainer() {
    return cursorIndex >= 0 && cursorIndex < rows.length ? rows[cursorIndex] : null
  }
  function activateCursor() {
    if (cursorIndex === rows.length) { manage(); return }
    var c = cursorContainer()
    if (!c) return
    var action = actionIndex >= 0 ? actionsFor(c)[actionIndex] : ""
    if (action === "open") openPort(c)
    else if (action === "power") power(c)
    else manage()
  }

  onCursorIndexChanged: if (cursorIndex >= 0 && cursorIndex < rows.length) lastRow = cursorIndex
  onOpenedChanged: {
    cursorIndex = -1
    actionIndex = -1
    lastRow = -1
    if (opened) refresh()
  }
  onRowsChanged: if (cursorIndex > rows.length) cursorIndex = rows.length

  ShellIpc {
    target: "karchy.containers"

    function open() { root.open() }
    function close() { root.close() }
    function show() { root.open() }
    function hide() { root.close() }
    function toggle() { if (root.shown) root.toggle() }
    // An engine was added or removed: every bar starts watching afresh.
    function refresh() { root.rewatchAll() }
  }

  // Start watching afresh, as after an engine was added or removed.
  function rewatch() {
    watchBackoff = 5000
    watchRestart.stop()
    if (watchProc.running) {
      watchRestartNow = true
      watchProc.running = false
    }
    refresh()
  }

  // Each monitor's bar has its own instance, with its own watcher, but the IPC
  // target reaches only one of them: hand the refresh on to all, as the VMs
  // widget does. Otherwise a bar that found no engine when the shell started
  // stays hidden after the Podman feature is set up.
  function rewatchAll() {
    var items = bar && typeof bar.moduleWidgets === "function" ? bar.moduleWidgets(moduleName) : [root]
    if (items.length === 0) items = [root]
    for (var i = 0; i < items.length; i++) {
      if (items[i] && typeof items[i].rewatch === "function") items[i].rewatch()
    }
  }

  // Streams one line per container event; "ready" first.
  Process {
    id: watchProc
    command: ["karchy-containers", "watch"]
    running: true
    stdout: SplitParser {
      onRead: function(line) {
        if (line === "ready") {
          root.engineAvailable = true
          root.watchBackoff = 5000
          root.refresh()
        } else {
          eventSettle.restart()
        }
      }
    }
    onExited: function(code) {
      if (root.watchRestartNow) {
        root.watchRestartNow = false
        watchProc.running = true
        return
      }
      if (code === 3) {
        // No engine: nothing can run, so nothing to show or watch.
        root.engineAvailable = false
        root.running = []
        root.containers = []
        return
      }
      watchRestart.interval = root.watchBackoff
      root.watchBackoff = Math.min(root.watchBackoff * 2, 300000)
      watchRestart.start()
    }
  }

  Timer { id: watchRestart; onTriggered: watchProc.running = true }
  // Compose starts and stops several containers at once; read once after.
  Timer { id: eventSettle; interval: 400; onTriggered: root.refresh() }
  // Status text ("Up 5 minutes") only changes with time, so only an open
  // panel reads it again.
  Timer { interval: 10000; repeat: true; running: root.opened; onTriggered: root.refresh() }

  Query {
    id: summaryProc
    command: ["karchy-containers", "summary"]
    onResult: function(text) {
      // No answer means no engine (any more): nothing runs.
      var data = Model.parse(text, null)
      root.engine = data ? data.engine || "" : ""
      root.also = data ? data.also || "" : ""
      root.cli = data ? data.cli || "" : ""
      root.running = data ? data.running || [] : []
      root.stopped = data ? data.stopped || [] : []
      // A container counted as restarting stops counting so a while after
      // its last restart: read again then.
      var lapse = Model.restartLapse(root.running.concat(root.stopped))
      if (lapse > 0) {
        restartLapse.interval = lapse
        restartLapse.restart()
      } else {
        restartLapse.stop()
      }
    }
  }
  Timer { id: restartLapse; onTriggered: root.refresh() }

  Query {
    id: listProc
    command: ["karchy-containers", "list"]
    onResult: function(text) {
      var data = Model.parse(text, null)
      root.containers = data ? data.containers || [] : []
    }
  }

  Component {
    id: actionComponent
    Process {
      property string key: ""
      onExited: {
        root.setBusy(key, "")
        root.refresh()
        destroy()
      }
    }
  }

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: Icons.glyph("containers")
    labelText: root.runningCount > 0 && !vertical ? Commons.I18n.formatNumber(root.runningCount) : ""
    slotSize: Style.bar.iconSlot * (labelText !== "" ? 1.6 : 1)
    tooltipText: root.opened ? "" : Model.tooltip(root.running, root.stopped)
    onPressed: function(b) {
      if (b === Qt.RightButton) root.manage()
      else root.toggle()
    }

    // A container has a problem: a dot at the icon's top-right corner, as
    // the bell's (notifications/Panel.qml), in the worst problem's color.
    Rectangle {
      visible: root.problemList.length > 0
      width: Style.size(5)
      height: width
      radius: width / 2
      antialiasing: true
      color: root.problemColor
      readonly property real reach: Style.bar.iconSize * 0.45 + Style.spacing.hairline
      x: Math.round(button.iconCenterX + reach - width / 2)
      y: Math.round(button.iconCenterY - reach - height / 2)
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
      onTextKey: function(t) {
        if (t === "m") root.manage()
        else if (t === "o") root.openPort(root.cursorContainer())
      }

      Column {
        id: column
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        spacing: Style.spacing.panelGap

        PanelHero {
          iconText: Icons.glyph("containers")
          title: Commons.I18n.t("containers.title")
          meta: root.problemList.length > 0
              ? Commons.I18n.tn("containers.runningProblems", root.problemList.length).arg(Commons.I18n.formatNumber(root.runningCount)).arg(Commons.I18n.formatNumber(root.problemList.length))
            : root.runningCount === 0 ? Commons.I18n.t("containers.noneRunning")
            : Commons.I18n.tn("containers.running", root.runningCount).arg(Commons.I18n.formatNumber(root.runningCount))
          metaColor: root.problemList.length > 0 ? root.problemColor
            : root.runningCount > 0 ? Commons.Color.status.success : dim
          fontFamily: root.bar.fontFamily
          // Pop out: the same things, and everything else, as a window.
          trailingControl: Component {
            PanelActionButton {
              iconText: Icons.glyph("ui.open-external")
              tooltipText: Commons.I18n.t("containers.openWindow")
              foreground: root.panelText
              fontFamily: root.bar.fontFamily
              hasCursor: root.cursorIndex === root.rows.length
              onClicked: root.manage()
              onHovered: function(h) { if (h) root.cursorIndex = root.rows.length }
            }
          }
        }

        // Loaded with nothing running, the hero's "None running" says it all.
        PanelSeparator {
          visible: root.rows.length > 0 || !listProc.loaded || bothNote.visible
          foreground: root.panelText
        }

        Column {
          visible: root.rows.length > 0
          width: parent.width
          spacing: Style.spacing.md

          Repeater {
            model: root.rows
            delegate: ContainerRow {
              required property var modelData
              required property int index
              width: parent.width
              container: modelData
              busyText: root.busy[modelData.id] || ""
              hasCursor: root.cursorIndex === index
              // The pointer on a row hovers the row; only the keyboard cursor
              // marks which of its controls Enter would use.
              actionCursor: root.cursorIndex === index && InputMode.keyboard ? root.actionIndex : -1
              foreground: root.panelText
              surface: root.panelSurface
              fontFamily: root.bar.fontFamily
              onPointerEntered: { root.cursorIndex = index; root.actionIndex = -1 }
              onActionHovered: function(i) { root.cursorIndex = index; root.actionIndex = i }
              onClicked: { root.cursorIndex = index; root.manage() }
              onOpenRequested: root.openPort(modelData)
              onPowerToggled: root.power(modelData)
            }
          }

          // The rest are in the window: a link to it.
          Button {
            visible: root.moreCount > 0
            leftAlign: true
            text: Commons.I18n.tn("containers.moreInWindow", root.moreCount).arg(Commons.I18n.formatNumber(root.moreCount))
            iconText: Icons.glyph("ui.open-external")
            foreground: Commons.Color.secondaryText(root.panelText, root.panelSurface)
            fontFamily: root.bar.fontFamily
            fontSize: Style.font.caption
            onClicked: root.manage()
          }
        }

        EmptyState {
          visible: root.rows.length === 0 && !listProc.loaded
          width: parent.width
          iconName: "containers"
          busy: true
          title: Commons.I18n.t("containers.reading")
          foreground: root.panelText
          surface: root.panelSurface
          fontFamily: root.bar.fontFamily
        }

        // Both engines: which one this is, and why behind the (i).
        Row {
          id: bothNote
          visible: bothText.text !== ""
          spacing: Style.spacing.sm

          Text {
            id: bothText
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: Model.bothShort(root.also)
            color: Commons.Color.secondaryText(root.panelText, root.panelSurface)
            font.family: root.bar.fontFamily
            font.pixelSize: Style.font.caption
          }

          InfoTip {
            anchors.verticalCenter: parent.verticalCenter
            subject: bothText.text
            text: Model.bothWhy(root.engine)
          }
        }
      }
    }
  }

  // A read that can be asked for again while running; it runs once more
  // after, so the newest state always lands.
  component Query: Process {
    id: query
    property bool again: false
    property bool loaded: false
    signal result(string text)

    function request() {
      if (running) again = true
      else running = true
    }

    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        query.loaded = true
        query.result(text)
      }
    }
    onExited: if (again) {
      again = false
      running = true
    }
  }
}
