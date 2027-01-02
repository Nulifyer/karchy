import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import Karchy.TaskManager
import "Model.js" as Model

// Task manager's summary view, as Windows': the devices with a small graph
// and one figure each, or one device's graph, in a small window above the
// others on every workspace (pinned by default/hypr/apps/task-manager.lua,
// tiling and floating alike). It is dragged by any part of it. A double-click,
// Enter or its button goes back to the full window; its other button, Escape
// or Super+W closes it.
//
// It keeps its corner, and a size it was given by hand, in
// ~/.local/state/karchy/task-manager/summary.json: one place for both views,
// a size for each. While it shows, only the devices are read
// (Sampler.devicesOnly), and its graphs step once a second rather than slide,
// since it can stay open all day.
Item {
  id: root
  visible: false

  // "" while closed, "all", or the id of one device.
  property string view: ""
  readonly property bool shown: view !== ""
  readonly property alias window: window
  readonly property string windowTitle: "Task manager summary" // i18n: ignore (Hyprland's rules match it)
  // The device whose graph it is; its list again once that device is gone.
  property var device: null
  readonly property bool graphView: shown && view !== "all" && device !== null

  signal fullViewAsked(string device)

  function show(view) {
    root.openings++
    root.device = null
    root.view = view
    root.readDevice()
    root.placed = false
    desktop.look(function(now) {
      if (!root.shown) return
      var m = now.monitors.find(function(m) { return m.focused })
      if (!m) { root.placed = true; return }
      var area = Model.monitorArea(m)
      var r = Model.rectAt(root.kept.place, root.wantedSize, area)
      // Hyprland opens it there: its rule is given the place first.
      opening.command = ["hyprctl", "eval", "o.task_manager_summary_opens_at(" + (r.x - area.x) + ", " + (r.y - area.y) + ", " + r.width + ", " + r.height + ")"]
      opening.running = true
    })
  }
  // Its place is read while it is still there, then it closes.
  function hide() {
    if (!root.shown) return
    var opened = root.openings
    root.remember(function() { if (root.openings === opened) root.closed() })
  }
  function closed() {
    root.view = ""
    root.address = ""
    root.placed = false
  }
  // Counted, so that a close still under way doesn't close the next one.
  property int openings: 0

  // ------------------------------------------------------------ its place

  property bool placed: false
  property string address: ""
  property var kept: Model.summaryFrom("")
  readonly property string sizeKey: root.graphView ? "graph" : "list"
  readonly property size ownSize: root.graphView
    ? Qt.size(Style.size(300), Style.size(170))
    : Qt.size(Style.size(260), Math.max(1, Sampler.devices.count) * root.rowHeight + Style.spacing.md * 2)
  readonly property real rowHeight: Style.size(32)
  readonly property var wantedSize: root.kept[root.sizeKey] || { width: Math.round(root.ownSize.width), height: Math.round(root.ownSize.height) }

  Process { id: opening; onExited: root.placed = true }
  HyprlandLook { id: desktop }
  FileView {
    id: keptFile
    path: (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state") + "/karchy/task-manager/summary.json"
    blockLoading: true
    atomicWrites: true
    printErrors: false
    onLoaded: root.kept = Model.summaryFrom(text())
  }

  // Kept as it is now: when the pointer comes back from a drag or leaves, and
  // before it closes.
  function remember(then) {
    var address = root.address
    var key = root.sizeKey
    var own = root.wantedSize
    if (address === "") { if (then) then(); return }
    desktop.look(function(now) {
      root.keep(now, address, key, own)
      if (then) then()
    })
  }
  function keep(now, address, key, own) {
    var w = now.clients.find(function(c) { return c.address === address })
    var m = w ? now.monitors.find(function(m) { return m.id === w.monitor }) : null
    // Only as the small window: a tile being dragged floats for the while.
    if (!m || !w.floating || !w.pinned || w.fullscreen) return
    var next = Object.assign({ version: 2 }, root.kept)
    next.place = Model.placeOf({ x: w.at[0], y: w.at[1], width: w.size[0], height: w.size[1] }, Model.monitorArea(m))
    if (Math.abs(w.size[0] - own.width) > 1 || Math.abs(w.size[1] - own.height) > 1)
      next[key] = { width: w.size[0], height: w.size[1] }
    if (JSON.stringify(next) === JSON.stringify(root.kept)) return
    root.kept = next
    keptFile.setText(JSON.stringify(next, null, 1) + "\n")
  }

  // Hyprland's rule floats and pins it as it opens. Without the rule (an update
  // that brings another Hyprland leaves its configuration unread until the
  // next sign-in, karchy-hyprland-reload-guard) it opens as any window does,
  // so it asks for the same here.
  function standApart() {
    var address = root.address
    desktop.look(function(now) {
      var w = now.clients.find(function(c) { return c.address === address })
      var m = w ? now.monitors.find(function(m) { return m.id === w.monitor }) : null
      if (!m || w.pinned) return
      var window = "window = \"address:" + address + "\""
      if (!w.floating) Hyprland.dispatch("hl.dsp.window.float({ action = \"on\", " + window + " })")
      desktop.place(address, Model.rectAt(root.kept.place, root.wantedSize, Model.monitorArea(m)))
      Hyprland.dispatch("hl.dsp.window.pin({ action = \"on\", " + window + " })")
    })
  }

  // A device came or went, or the text size changed: its own size again, from
  // the same corner.
  onWantedSizeChanged: if (root.address !== "") refit.restart()
  Timer {
    id: refit
    interval: 50
    onTriggered: {
      var address = root.address
      var size = root.wantedSize
      desktop.look(function(now) {
        var w = now.clients.find(function(c) { return c.address === address })
        var m = w ? now.monitors.find(function(m) { return m.id === w.monitor }) : null
        if (!m || (w.size[0] === size.width && w.size[1] === size.height)) return
        desktop.place(address, Model.rectAt(root.kept.place, size, Model.monitorArea(m)))
      })
    }
  }

  Connections {
    target: Hyprland
    enabled: root.shown
    function onRawEvent(event) {
      var data = String(event.data)
      if (event.name === "openwindow" && data.endsWith("," + Quickshell.appId + "," + root.windowTitle)) {
        root.address = "0x" + data.split(",")[0]
        root.standApart()
      }
    }
  }

  // ------------------------------------------------------------ its devices

  function readDevice() {
    if (root.view === "" || root.view === "all") return
    var d = Sampler.devices.get(root.view)
    root.device = d && d.id ? d : null
  }
  Connections {
    target: Sampler
    enabled: root.shown
    function onTickChanged() { root.readDevice() }
  }

  FloatingWindow {
    id: window
    visible: root.shown && root.placed
    title: root.windowTitle
    color: Commons.Color.background
    implicitWidth: root.wantedSize.width
    implicitHeight: root.wantedSize.height
    minimumSize: Qt.size(Style.size(160), Style.size(80))

    // Closed from outside (Super+W).
    onVisibleChanged: if (!visible && root.shown && root.placed) root.closed()

    FocusScope {
      id: content
      anchors.fill: parent
      focus: true
      Keys.onEscapePressed: root.hide()
      Keys.onReturnPressed: root.fullViewAsked(root.graphView ? root.view : "")
      Keys.onEnterPressed: root.fullViewAsked(root.graphView ? root.view : "")
      Accessible.role: Accessible.Pane
      Accessible.name: Commons.I18n.t("taskManager.summaryView")

      HoverHandler {
        id: hover
        onHoveredChanged: root.remember()
      }

      ListView {
        id: list
        visible: !root.graphView
        anchors.fill: parent
        anchors.margins: Style.spacing.md
        clip: true
        interactive: contentHeight > height
        boundsBehavior: Flickable.StopAtBounds
        WheelScroll {}
        model: root.shown ? Sampler.devices : null
        // A taller window has taller graphs.
        readonly property real each: Math.max(root.rowHeight, Math.floor(height / Math.max(1, count)))

        delegate: RowLayout {
          id: entry
          required property var model
          readonly property string deviceId: model.id
          readonly property var roles: ({ id: model.id, kind: model.kind, value: model.value, facts: model.facts, series: model.series })
          width: list.width
          height: list.each
          spacing: Style.spacing.md

          DeviceGraph {
            Layout.preferredWidth: Math.round(list.width * 0.25)
            Layout.fillHeight: true
            Layout.topMargin: Style.spacing.xs
            Layout.bottomMargin: Style.spacing.xs
            kind: entry.model.kind
            series: Model.headline(entry.roles)
            ceiling: Model.ceilingFor(entry.roles)
          }
          Words {
            Layout.fillWidth: true
            text: entry.model.name
            elide: Text.ElideRight
          }
          Words {
            text: Model.summaryFigure(entry.roles)
            color: Commons.Color.textSecondary
          }
        }
      }

      ColumnLayout {
        visible: root.graphView
        anchors.fill: parent
        anchors.margins: Style.spacing.md
        spacing: Style.spacing.xs
        RowLayout {
          Layout.fillWidth: true
          Words {
            Layout.fillWidth: true
            text: root.device ? root.device.name : ""
            elide: Text.ElideRight
          }
          Words {
            text: root.device ? Model.summaryFigure(root.device) : ""
            color: Commons.Color.textSecondary
          }
        }
        DeviceGraph {
          Layout.fillWidth: true
          Layout.fillHeight: true
          kind: root.device ? root.device.kind : ""
          series: Model.graphSeries(root.device)[0]
          series2: Model.graphSeries(root.device)[1]
          ceiling: Model.ceilingFor(root.device)
        }
      }

      // All of it drags the window, and a double-click is the full view.
      MouseArea {
        id: mouse
        property point from
        anchors.fill: parent
        onPressed: function(event) { from = Qt.point(event.x, event.y) }
        onPositionChanged: function(event) {
          if (!pressed || Math.abs(event.x - from.x) + Math.abs(event.y - from.y) < Qt.styleHints.startDragDistance) return
          window.startSystemMove()
        }
        onDoubleClicked: function(event) {
          var entry = root.graphView ? null : list.itemAt(event.x - list.x, event.y - list.y + list.contentY)
          root.fullViewAsked(root.graphView ? root.view : entry ? entry.deviceId : "")
        }
      }

      Rectangle {
        visible: hover.hovered || fullButton.activeFocus || closeButton.activeFocus
        anchors.top: parent.top
        anchors.right: parent.right
        width: buttons.implicitWidth
        height: buttons.implicitHeight
        color: Commons.Color.background
        Row {
          id: buttons
          padding: Style.spacing.xs
          PanelActionButton {
            id: fullButton
            iconText: Icons.glyph("ui.open-external")
            tooltipText: Commons.I18n.t("taskManager.fullView")
            onClicked: root.fullViewAsked(root.graphView ? root.view : "")
          }
          PanelActionButton {
            id: closeButton
            iconText: Icons.glyph("ui.close")
            tooltipText: Commons.I18n.t("common.close")
            onClicked: root.hide()
          }
        }
      }
    }
  }

  component Words: Text {
    color: Commons.Color.foreground
    font.family: Style.font.family
    font.pixelSize: Style.font.bodySmall
    font.features: { "tnum": 1 }
    textFormat: Text.PlainText
  }

  component DeviceGraph: Rectangle {
    property string kind: ""
    property alias series: graph.series
    property alias series2: graph.series2
    property alias ceiling: graph.ceiling
    color: "transparent"
    border.width: Style.spacing.hairline
    border.color: Util.alpha(Commons.Color.foreground, Style.opacity.line)
    Graph {
      id: graph
      anchors.fill: parent
      anchors.margins: Style.spacing.hairline
      color: Commons.Color.deviceColor(parent.kind)
      color2: Commons.Color.deviceColor2(parent.kind)
      fillOpacity: 0.18
      lineWidth: 1
      slide: false
    }
  }
}
