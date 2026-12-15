import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "OverviewModel.js" as Model
import "../window-switcher/SwitcherModel.js" as Names

// One monitor's overview (Overview.qml): its workspace's windows above, its
// workspaces 1-10 in a strip along the bottom, as Windows' Task View has its
// desktops. The monitor that was focused on opening has the keyboard and the
// search; the others take the pointer only.
OverlayWindow {
  id: panel

  property var overview: null

  shown: overview && overview.opened
  // Found by name among Hyprland's monitors, again whenever they change, so a
  // monitor that went away and came back (one that slept and woke) is found
  // again: an answer kept from before can be a monitor that is gone.
  readonly property var monitor: {
    if (!forScreen) return null
    var list = Hyprland.monitors.values
    for (var i = 0; i < list.length; i++) if (list[i].name === forScreen.name) return list[i]
    return null
  }
  readonly property string monitorName: monitor ? monitor.name : ""
  readonly property bool hasKeyboard: monitorName !== "" && overview && monitorName === overview.keyboardMonitor
  shownKeyboardFocus: hasKeyboard ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
  WlrLayershell.namespace: "karchy-overview"

  readonly property int currentId: monitor && monitor.activeWorkspace ? monitor.activeWorkspace.id : 0
  readonly property int block: overview ? overview.blockOf(monitor) : 0
  readonly property var stripIds: {
    var list = Hyprland.workspaces.values.map(function(w) { return { id: w.id, monitor: w.monitor ? w.monitor.name : "" } })
    return Model.stripIds(panel.block, list, panel.monitorName)
  }
  readonly property string query: hasKeyboard && overview ? overview.query : ""
  // The workspace whose windows are shown: the one on screen, until another
  // is hovered or chosen in the strip, or stepped to with Page Up, Page Down
  // or the wheel, as Task View shows a desktop under the pointer. Going there
  // is still a click or Enter.
  property int browsedId: 0
  readonly property int shownId: browsedId > 0 && stripIds.indexOf(browsedId) >= 0 ? browsedId : currentId
  readonly property var shownWindows: {
    var all = overview ? overview.windows : []
    return panel.query !== "" ? Model.search(all, panel.query) : Model.workspaceWindows(all, panel.shownId)
  }
  // Same-named windows told apart ("~ (2)"), as Alt+Tab's switcher does.
  readonly property var titles: Names.distinctTitles(shownWindows.map(function(w) { return { title: w.title, appName: w.appName } }))

  // A window being dragged, and where the pointer is, in this window's
  // coordinates: the workspace under it is marked, and takes the window when
  // it is let go.
  property var dragged: null
  property point dragPoint: Qt.point(-1, -1)
  // The workspace a window was just dropped on, while the pointer is still on it.
  property int dropHoldId: 0

  // The window or workspace the keyboard is on: { zone, index }.
  property var choice: ({ zone: "windows", index: 0 })
  onShownWindowsChanged: if (choice.zone === "windows") choice = { zone: "windows", index: Math.max(0, Math.min(choice.index, shownWindows.length - 1)) }
  onQueryChanged: choice = { zone: "windows", index: 0 }
  onShownChanged: {
    if (!shown) return
    choice = { zone: "windows", index: 0 }
    browsedId = 0
    dropHoldId = 0
    enterTimer.stop()
    entering = true
  }
  onContentRevealedChanged: if (contentRevealed && entering) enterTimer.restart()

  // Just opened: the windows move from where they are into their places
  // (WindowTile), as GNOME's overview opens. Only those of the workspace on
  // screen, and only while it opens: from when it is on screen for as long
  // as the move takes.
  property bool entering: false
  Timer {
    id: enterTimer
    interval: Style.motion.slow
    onTriggered: panel.entering = false
  }

  function showWorkspace(id) {
    if (id > 0) panel.browsedId = id
  }

  readonly property real monitorScale: monitor && monitor.scale > 0 ? monitor.scale : 1
  // The monitor's size in the units windows are placed in.
  readonly property real logicalWidth: monitor ? monitor.width / monitorScale : width
  readonly property real logicalHeight: monitor ? monitor.height / monitorScale : height

  // ------------------------------------------------------------ the layout

  readonly property int margin: Style.spacing.huge * 2
  readonly property int gap: Style.spacing.huge
  readonly property int headerHeight: Style.size(28)
  readonly property int stripGap: Style.spacing.lg
  readonly property int stripTileWidth: Math.max(Style.size(64), Math.min(Style.size(180),
    Math.floor((width - 2 * margin - stripGap * (stripIds.length - 1)) / Math.max(1, stripIds.length))))
  readonly property int stripTileHeight: Math.round(stripTileWidth * logicalHeight / Math.max(1, logicalWidth))
  readonly property int stripLabelHeight: Style.font.body + Style.spacing.md * 2

  function keyName(event) {
    switch (event.key) {
    case Qt.Key_Escape: return "escape"
    case Qt.Key_Return: case Qt.Key_Enter: return "return"
    case Qt.Key_Delete: return "delete"
    case Qt.Key_Left: return "left"
    case Qt.Key_Right: return "right"
    case Qt.Key_Up: return "up"
    case Qt.Key_Down: return "down"
    case Qt.Key_Tab: return (event.modifiers & Qt.ShiftModifier) ? "backtab" : "tab"
    case Qt.Key_Backtab: return "backtab"
    case Qt.Key_PageUp: return "pageup"
    case Qt.Key_PageDown: return "pagedown"
    }
    if (event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier)) return ""
    // The number row by its key, as Hyprland's Super+digit binds take it, so
    // Shift and a digit are the same key on every layout; a keypad digit by
    // what it types.
    var slot = Model.slotOfKeycode(event.nativeScanCode)
    if (slot === 0 && !(event.modifiers & Qt.ShiftModifier) && /^[0-9]$/.test(event.text || ""))
      slot = event.text === "0" ? Model.SLOTS : parseInt(event.text, 10)
    if (slot > 0) return ((event.modifiers & Qt.ShiftModifier) ? "shift-digit:" : "digit:") + slot
    return event.text && event.text.length === 1 ? event.text : ""
  }

  // The live content, made on opening and gone on closing, with every
  // picture it took.
  Loader {
    anchors.fill: parent
    active: panel.shown
    sourceComponent: Item {
      id: view

      // Each step is an action: opening, a click and a key all land here.
      function activate() {
        if (panel.choice.zone === "strip") {
          var id = panel.stripIds[panel.choice.index]
          if (id) panel.overview.goToWorkspace(id)
        } else if (panel.shownWindows.length > 0) {
          panel.overview.goToWindow(panel.shownWindows[Math.min(panel.choice.index, panel.shownWindows.length - 1)])
        } else if (panel.query === "") {
          // A workspace with no windows, stepped to: going there is what is left.
          panel.overview.goToWorkspace(panel.shownId)
        }
      }

      // The workspace in the strip under a point, or null.
      function workspaceAt(at) {
        for (var i = 0; i < stripRepeater.count; i++) {
          var item = stripRepeater.itemAt(i)
          if (item && item.holds(at)) return item
        }
        return null
      }

      function handleKey(event) {
        InputMode.keyPressed()
        var name = panel.keyName(event)
        if (name === "") return
        var action = Model.keyAction(name, panel.overview.query)
        if (action.type === "type") return
        event.accepted = true
        if (action.type === "dismiss") panel.overview.close()
        else if (action.type === "clear") search.text = ""
        else if (action.type === "go") view.activate()
        else if (action.type === "close") {
          if (panel.choice.zone === "windows" && panel.shownWindows.length > 0) panel.overview.closeWindow(panel.shownWindows[panel.choice.index])
        } else if (action.type === "workspace") {
          panel.overview.goToWorkspace(panel.block * Model.SLOTS + action.slot)
        } else if (action.type === "move-window") {
          if (panel.choice.zone === "windows" && panel.shownWindows.length > 0)
            panel.overview.dropWindow(panel.shownWindows[panel.choice.index], panel.block * Model.SLOTS + action.slot)
        } else if (action.type === "browse") {
          view.browse(action.delta)
        } else if (action.type === "move") {
          panel.choice = Model.step(panel.choice, action.key, grid.layout.rows, grid.layout.rects,
            panel.stripIds.length, Math.max(0, panel.stripIds.indexOf(panel.shownId)))
          if (panel.choice.zone === "strip" && panel.query === "") panel.showWorkspace(panel.stripIds[panel.choice.index])
        }
      }

      // One workspace along the strip: its windows are shown, and the
      // keyboard stays in the zone it was in. Not in a search, which shows
      // every workspace's.
      function browse(delta) {
        if (panel.query !== "") return
        var id = Model.browse(panel.stripIds, panel.shownId, delta)
        panel.showWorkspace(id)
        if (panel.choice.zone === "strip") panel.choice = { zone: "strip", index: panel.stripIds.indexOf(id) }
        else panel.choice = { zone: "windows", index: 0 }
      }

      Rectangle {
        anchors.fill: parent
        color: Commons.Color.background
      }

      // A click on nothing in particular goes back, as in Task View.
      MouseArea {
        anchors.fill: parent
        onClicked: panel.overview.close()
      }

      // The wheel steps through the workspaces, a notch at a time; a
      // touchpad's small steps add up to one, started again when the
      // direction turns.
      WheelHandler {
        property real pending: 0
        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
        onWheel: function(event) {
          if (panel.dragged !== null) return
          var step = event.angleDelta.y !== 0 ? event.angleDelta.y : -event.angleDelta.x
          if (step * pending < 0) pending = 0
          pending += step
          while (Math.abs(pending) >= 120) {
            view.browse(pending > 0 ? -1 : 1)
            pending -= pending > 0 ? 120 : -120
          }
        }
      }

      // ------------------------------------------------------- the search

      Rectangle {
        id: searchBox
        visible: panel.hasKeyboard
        width: Math.min(Style.size(360), parent.width - 2 * panel.margin)
        height: Style.spacing.controlHeight
        anchors.horizontalCenter: parent.horizontalCenter
        y: panel.margin
        radius: Style.radius.control
        color: Style.normalFill
        border.width: Style.border.control
        border.color: search.activeFocus ? Style.focusBorderColor : Style.normalBorderColor

        Text {
          id: searchIcon
          anchors.left: parent.left
          anchors.leftMargin: Style.spacing.controlPaddingX
          anchors.verticalCenter: parent.verticalCenter
          text: Icons.glyph("files.search")
          color: Commons.Color.textSecondary
          font.family: Icons.family
          font.pixelSize: Style.font.icon
        }

        FilterInput {
          id: search
          anchors.left: searchIcon.right
          anchors.leftMargin: Style.spacing.md
          anchors.right: parent.right
          anchors.rightMargin: Style.spacing.controlPaddingX
          anchors.verticalCenter: parent.verticalCenter
          keyHandler: keys
          color: Commons.Color.foreground
          font.family: Style.font.family
          font.pixelSize: Style.font.body
          onTextChanged: if (panel.overview) panel.overview.query = text
          Component.onCompleted: if (panel.hasKeyboard) forceActiveFocus()

          Text {
            anchors.fill: parent
            verticalAlignment: Text.AlignVCenter
            visible: search.text === ""
            text: Commons.I18n.t("overview.search")
            color: Commons.Color.textSecondary
            font: search.font
            elide: Text.ElideRight
          }
        }

        Item {
          id: keys
          Keys.onPressed: function(event) { view.handleKey(event) }
        }
      }

      // ------------------------------------------------- the windows

      Item {
        id: grid
        z: 1
        x: panel.margin
        y: searchBox.y + searchBox.height + panel.gap
        width: parent.width - 2 * panel.margin
        height: strip.y - panel.gap - y
        // A workspace's windows where they are on screen; a search's in the
        // order it found them.
        readonly property var layout: panel.query !== ""
          ? Model.layout(panel.shownWindows.map(Model.aspectOf), width, height, panel.gap, panel.headerHeight, Math.round(height * 0.7))
          : Model.spread(panel.shownWindows, width, height, panel.gap, panel.headerHeight, Math.round(height * 0.7))

        Text {
          anchors.centerIn: parent
          visible: panel.shownWindows.length === 0
          text: panel.query !== "" ? Commons.I18n.t("overview.noMatch").arg(panel.query) : Commons.I18n.t("overview.empty")
          color: Commons.Color.textSecondary
          font.family: Style.font.family
          font.pixelSize: Style.font.title
        }

        Repeater {
          // By address, so a window keeps its tile and its still while the
          // list changes around it.
          model: ScriptModel {
            values: panel.shownWindows
            objectProp: "address"
          }

          WindowTile {
            required property var modelData
            required property int index
            readonly property var rect: grid.layout.rects[index] || ({ x: 0, y: 0, w: 1, h: 1 })
            overview: panel.overview
            window: modelData
            title: panel.titles[index] || modelData.title
            where: panel.query === "" ? "" : (Model.isMinimized(modelData) ? Commons.I18n.t("overview.minimized")
              : Commons.I18n.t("overview.workspace").arg(Model.slotOf(modelData.workspaceId)))
            chosen: panel.choice.zone === "windows" && panel.choice.index === index && panel.hasKeyboard
            headerHeight: panel.headerHeight
            dragSize: Qt.size(panel.stripTileWidth, panel.stripTileHeight)
            // Where the window is on the monitor, in the grid's coordinates:
            // the tile opens from there.
            enter: panel.entering && panel.query === "" && panel.shownId === panel.currentId
            revealed: panel.contentRevealed
            enterFrom: Model.isMinimized(modelData) || !panel.monitor ? Qt.rect(0, 0, 0, 0)
              : Qt.rect(modelData.at[0] - panel.monitor.x - grid.x, modelData.at[1] - panel.monitor.y - grid.y,
                modelData.size[0], modelData.size[1])
            onDragMoved: function(at) {
              panel.dragged = modelData
              panel.dragPoint = at
            }
            onDragEnded: function(at) {
              var target = view.workspaceAt(at)
              panel.dragged = null
              panel.dragPoint = Qt.point(-1, -1)
              if (target) {
                // The pointer rests on the workspace it dropped on: its
                // windows aren't shown until the pointer leaves it and comes
                // back, so the next window can be dragged from where it was.
                panel.dropHoldId = target.workspaceId
                panel.overview.dropWindow(modelData, target.workspaceId)
              }
            }
            onDragCanceled: {
              panel.dragged = null
              panel.dragPoint = Qt.point(-1, -1)
            }
            x: rect.x
            y: rect.y - panel.headerHeight
            width: rect.w
            height: rect.h + panel.headerHeight
          }
        }
      }

      // ------------------------------------------------ the workspaces

      // Whether the pointer moved, for every workspace of the strip at once,
      // measured on the overview, which stays put while the strip grows or
      // shrinks: a tile made again under a resting pointer sees where it
      // already was.
      PointerMoveGate {
        id: stripPointer
        referenceItem: view
      }

      Row {
        id: strip
        spacing: panel.stripGap
        anchors.horizontalCenter: parent.horizontalCenter
        y: parent.height - panel.margin - height

        Repeater {
          id: stripRepeater
          model: panel.stripIds

          WorkspaceTile {
            required property var modelData
            required property int index
            overview: panel.overview
            workspaceId: modelData
            current: modelData === panel.currentId
            shown: modelData === panel.shownId && panel.query === ""
            chosen: panel.choice.zone === "strip" && panel.choice.index === index && panel.hasKeyboard
            windows: Model.stackOrder(panel.overview ? panel.overview.windows.filter(function(w) {
              return !Model.isMinimized(w) && w.workspaceId === modelData
            }) : [])
            monitor: panel.monitor
            tileWidth: panel.stripTileWidth
            tileHeight: panel.stripTileHeight
            labelHeight: panel.stripLabelHeight
            dropHover: panel.dragged !== null && panel.dragged.workspaceId !== modelData && holds(panel.dragPoint)
            logicalWidth: panel.logicalWidth
            pointerGate: stripPointer
            // Under the pointer, its windows are shown, as in Task View, and
            // a keyboard in the strip moves to it, so Enter goes to the one
            // shown; not while a window is dragged over it, which only marks
            // the drop, nor in a search, which shows every workspace's.
            onHovered: {
              if (panel.dragged !== null || panel.dropHoldId === modelData || panel.query !== "") return
              panel.showWorkspace(modelData)
              if (panel.choice.zone === "strip" && panel.choice.index !== index) panel.choice = { zone: "strip", index: index }
            }
            onUnhovered: if (panel.dropHoldId === modelData) panel.dropHoldId = 0
          }
        }
      }
    }
  }
}
