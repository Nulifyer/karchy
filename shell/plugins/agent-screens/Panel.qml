import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Model.js" as Model

// Agent screens in the bar (D-367): an icon with a count that is there only
// while an agent has a screen open, and a panel that says what each one has
// open, for which project and chat, and when it closes by itself. A click on
// one opens the live view (Window.qml); Close ends the screen and every
// program on it.
//
// Nothing polls: `karchy-agent-screen` tells the shell over `karchy-shell
// karchy.agent-screens refresh` when a screen starts or ends, and the widget
// reads the list once at load, which catches screens that outlived a shell
// restart. A row watches its screen's state.json while the panel is open.
Panel {
  id: root
  moduleName: "karchy.agent-screens"
  ipcTarget: "karchy.agent-screens"
  // Owns its IpcHandler for the refresh method below.
  manageIpc: false

  property var screens: []
  property bool refreshQueued: false
  // Names on their way out, and those that couldn't be closed.
  property var closing: ({})
  property var failed: ({})
  property int cursorIndex: -1
  property bool onClose: false
  property double now: Date.now()
  readonly property int count: screens.length
  // Stays while open, so closing the last one doesn't pull the panel away.
  readonly property bool shown: count > 0 || opened
  readonly property Item openPanelIndicatorItem: opened ? button : null

  visible: shown
  implicitWidth: shown ? button.implicitWidth : 0
  implicitHeight: shown ? button.implicitHeight : 0

  function refresh() {
    if (listProc.running) { refreshQueued = true; return }
    listProc.running = true
  }

  // Every bar's widget (one per monitor).
  function refreshAll() {
    var items = bar && typeof bar.moduleWidgets === "function" ? bar.moduleWidgets(moduleName) : [root]
    for (var i = 0; i < items.length; i++)
      if (items[i] && typeof items[i].refresh === "function") items[i].refresh()
  }

  function update(text) {
    var list = Model.parse(text)
    if (list === null) return
    // The cursor stays with its screen; when that one has closed, a second
    // Enter must not close the next.
    var at = cursorIndex >= 0 && cursorIndex < count ? screens[cursorIndex].name : ""
    var now = at !== "" ? list.findIndex(function(s) { return s.name === at }) : -1
    if (now < 0) onClose = false
    screens = list
    cursorIndex = now >= 0 ? now : Math.min(cursorIndex, count - 1)
  }

  function mark(which, name, on) {
    var next = {}
    for (var key in root[which]) next[key] = true
    if (on) next[name] = true
    else delete next[name]
    root[which] = next
  }

  function closeScreen(screen) {
    if (!screen || closing[screen.name]) return
    mark("failed", screen.name, false)
    mark("closing", screen.name, true)
    stopper.createObject(root, { screenName: screen.name })
  }

  Component {
    id: stopper
    Process {
      property string screenName: ""
      command: ["karchy-agent-screen", "stop", "--from-panel", screenName]
      running: true
      onExited: function(code) {
        root.mark("closing", screenName, false)
        root.mark("failed", screenName, code !== 0)
        root.refreshAll()
        destroy()
      }
    }
  }

  // The live view, which shows one screen at a time.
  function watchScreen(screen) {
    if (!screen) return
    close()
    Quickshell.execDetached(["karchy-shell", "shell", "summon", "karchy.agent-screens", JSON.stringify({ screen: screen })])
  }

  function moveCursor(dy) {
    if (count === 0) return
    cursorIndex = cursorIndex < 0 ? (dy > 0 ? 0 : count - 1) : (cursorIndex + dy + count) % count
    onClose = false
  }

  Component.onCompleted: refresh()

  onOpenedChanged: {
    if (!opened) return
    cursorIndex = -1
    onClose = false
    failed = ({})
    now = Date.now()
    refresh()
  }

  Process {
    id: listProc
    command: ["karchy-agent-screen", "list", "--all", "--json"]
    stdout: StdioCollector { waitForEnd: true; onStreamFinished: root.update(text) }
    onExited: {
      if (root.refreshQueued) {
        root.refreshQueued = false
        Qt.callLater(root.refresh)
      }
    }
  }

  ShellIpc {
    target: "karchy.agent-screens"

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
    text: Icons.glyph("agent-screens")
    labelText: root.count > 0 && !vertical ? Commons.I18n.formatNumber(root.count) : ""
    slotSize: Style.bar.iconSlot * (labelText !== "" ? 1.6 : 1)
    tooltipText: Commons.I18n.tn("agentScreens.openCount", root.count).arg(Commons.I18n.formatNumber(root.count))
    onPressed: root.toggle()
  }

  KeyboardPanel {
    id: panel
    anchorItem: button
    owner: root
    bar: root.bar
    open: root.opened
    focusTarget: panel.loadedContent
    contentWidth: panel.fittedContentWidth(Style.size(460))
    contentHeight: panel.fittedContentHeight(panel.loadedContentHeight)

    content: PanelKeyCatcher {
      anchors.fill: parent
      implicitHeight: column.implicitHeight
      onMoveRequested: function(dx, dy) {
        if (dy !== 0) root.moveCursor(dy)
        else if (dx !== 0 && root.cursorIndex >= 0) root.onClose = dx > 0
      }
      onActivateRequested: {
        var screen = root.screens[root.cursorIndex]
        if (root.onClose) root.closeScreen(screen)
        else root.watchScreen(screen)
      }
      onCloseRequested: root.close()
      onTabRequested: function(direction) { root.switchPanel(direction) }

      // The minutes change on the minute, so the clock wakes only then.
      Timer {
        id: minute
        running: root.opened && root.count > 0
        interval: Model.nextChange(closings(), root.now)
        onTriggered: { root.now = Date.now(); restart() }
        function closings() {
          var times = []
          for (var i = 0; i < rows.count; i++) {
            var item = rows.itemAt(i)
            if (item && item.closes > 0) times.push(item.closes)
          }
          return times
        }
      }

      Column {
        id: column
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        spacing: Style.spacing.panelGap

        PanelHero {
          iconText: Icons.glyph("agent-screens")
          title: Commons.I18n.t("agentScreens.title")
          meta: root.count > 0 ? Commons.I18n.t("agentScreens.running").arg(Commons.I18n.formatNumber(root.count)) : Commons.I18n.t("agentScreens.noneRunning")
          metaColor: root.count > 0 ? Commons.Color.status.success : dim
          fontFamily: root.bar.fontFamily
        }

        PanelSeparator { foreground: root.panelText }

        Column {
          visible: root.count > 0
          width: parent.width
          spacing: Style.spacing.sm

          Repeater {
            id: rows
            model: root.screens
            delegate: ScreenRow {
              required property var modelData
              required property int index
              width: parent.width
              screenInfo: modelData
              now: root.now
              closing: !!root.closing[modelData.name]
              failed: !!root.failed[modelData.name]
              hasCursor: root.cursorIndex === index
              closeHasCursor: hasCursor && root.onClose && InputMode.keyboard
              foreground: root.panelText
              surface: root.panelSurface
              fontFamily: root.bar.fontFamily
              // A command moved its closing time: read against now.
              onClosesChanged: root.now = Date.now()
              onPointerEntered: { root.cursorIndex = index; root.onClose = false }
              onCloseHovered: { root.cursorIndex = index; root.onClose = true }
              onOpenRequested: root.watchScreen(modelData)
              onCloseRequested: root.closeScreen(modelData)
            }
          }
        }

        EmptyState {
          visible: root.count === 0
          width: parent.width
          iconName: "agent-screens"
          title: Commons.I18n.t("agentScreens.none")
          foreground: root.panelText
          surface: root.panelSurface
          fontFamily: root.bar.fontFamily
        }
      }
    }
  }
}
