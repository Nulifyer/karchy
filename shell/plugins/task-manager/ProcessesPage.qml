import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import Karchy.TaskManager
import "Model.js" as Model

// Processes (D-351): the table of what runs, and the actions for the row
// chosen in it. The header holds the filter, Pause updates and the actions,
// which follow the row: End task for an app or a background unit (Force stop
// once it isn't closing), Shut down for a virtual machine, Stop for a
// container, and only "Run by the system" for what isn't the person's.
FocusScope {
  id: page

  required property Item window
  readonly property bool narrow: window.narrow
  readonly property var selected: { Sampler.tick; window.endings; return window.row(window.selectedKey) }
  readonly property string action: window.actionFor(selected)
  readonly property string ending: selected ? window.endingState(selected.key) : ""
  // Once an app hasn't closed, the button forces it; each phase keeps its
  // label while it runs (Closing: End task, Stopping: Force stop).
  readonly property bool forceNext: ending === "notClosing" || ending === "stopping" || ending === "cantStop"
  // The verdict line: "memory", "disk" or "" (Model.verdictResource).
  property string verdict: ""
  readonly property var verdictTop: { Sampler.tick; return verdict !== "" ? Sampler.units.top(Model.verdictColumn(verdict)) : ({}) }
  property string figure: "cpu"

  function takeFocus() { table.takeFocus() }
  function focusFilter() { filterField.forceActiveFocus(Qt.ShortcutFocusReason); filterField.selectAll() }

  Connections {
    target: Sampler
    function onTickChanged() {
      page.verdict = Model.verdictResource(page.verdict, Sampler.pressure)
      page.findWanted()
    }
  }
  Component.onCompleted: {
    Sampler.units.filter = ""
    page.findWanted()
  }

  // The row `open` asked for, once the sampler has it.
  function findWanted() {
    var w = page.window.wanted
    if (w === "") return
    var key = w.indexOf("vm:") === 0 ? Sampler.units.keyFor("vm", w.slice(3))
      : w.indexOf("container:") === 0 ? Sampler.units.keyFor("container", w.slice(10))
      : Sampler.units.keyFor("", w)
    if (key === "") return
    page.window.wanted = ""
    page.showRow(key)
  }

  // Goes to a row. One that is a hidden container's is listed again: asking
  // for it counts for more than the View menu's choice.
  function showRow(key) {
    var r = page.window.row(key)
    if (r && r.kind === "container" && !page.window.viewContainers) page.window.setView("viewContainers", true)
    var shown = Sampler.units.rowFor(key) || key
    page.window.selectedKey = shown
    Qt.callLater(function() { table.reveal(shown); table.takeFocus() })
  }

  // The View menu: how the rows are listed. A narrow window's list is always
  // the apps alone, sorted as one.
  function viewItems() {
    var w = page.window
    function set(name, value) {
      return function() {
        w.setView(name, value)
        // The selection goes to the row that stands for it now, or ends.
        w.selectedKey = Sampler.units.rowFor(w.selectedKey)
        if (w.selectedKey !== "") Qt.callLater(function() { table.reveal(w.selectedKey) })
      }
    }
    var containers = { label: Commons.I18n.t("taskManager.viewContainers"), checked: w.viewContainers, run: set("viewContainers", !w.viewContainers) }
    if (page.narrow) return [containers]
    return [
      { label: Commons.I18n.t("taskManager.viewTree"), checked: w.viewTree, run: set("viewTree", true) },
      { label: Commons.I18n.t("taskManager.viewList"), checked: !w.viewTree, run: set("viewTree", false) },
      { separator: true },
      { label: Commons.I18n.t("taskManager.viewGrouped"), checked: w.viewGrouped, run: set("viewGrouped", !w.viewGrouped) },
      containers
    ]
  }

  // The right-click menu and ⋯: the same entries as the header.
  function menuFor(r) {
    if (!r) return []
    var a = page.window.actionFor(r)
    var key = r.key
    if (a === "end") {
      var state = page.window.endingState(key)
      return [
        { label: Commons.I18n.t("taskManager.endTask"), icon: "task.end", keys: "Del",
          run: function() { page.window.endSelected() }, enabled: state === "" },
        { label: r.frozen ? Commons.I18n.t("taskManager.resume") : Commons.I18n.t("taskManager.suspend"),
          icon: r.frozen ? "media.play" : "task.suspend", enabled: r.rowType === "unit",
          run: function() { page.window.setSuspended(key, !r.frozen) } },
        { separator: true },
        { label: Commons.I18n.t("taskManager.forceStop"), icon: "ui.close", destructive: true,
          run: function() { page.window.forceStop(key) } }
      ]
    }
    if (a === "vm") return [
      { label: Commons.I18n.t("taskManager.openInVms"), icon: "ui.open-external",
        run: function() { page.window.openElsewhere(["karchy-vm", "manage", r.vmName]) } },
      { label: Commons.I18n.t("taskManager.shutDown"), icon: "task.end",
        run: function() { page.window.stopVm(key, false) } },
      { separator: true },
      { label: Commons.I18n.t("vms.forceOffMore"), icon: "ui.close", destructive: true,
        run: function() { page.window.stopVm(key, true) } }
    ]
    if (a === "container") return [
      { label: Commons.I18n.t("taskManager.openInContainers"), icon: "ui.open-external",
        run: function() { page.window.openElsewhere(["karchy-containers", "open", r.containerId]) } },
      { label: Commons.I18n.t("taskManager.stop"), icon: "task.end",
        run: function() { page.window.stopContainer(key) } }
    ]
    if (a === "system" && /\.service$/.test(r.unit || "")) return [
      { label: Commons.I18n.t("taskManager.openInServices"), icon: "task.services",
        run: function() { page.window.showService(r.unit) } }
    ]
    return []
  }

  ContextMenu { id: menu; parent: page.Window.window ? page.Window.window.contentItem : page }

  ColumnLayout {
    anchors.fill: parent
    spacing: Style.spacing.lg

    PageHeader {
      Layout.fillWidth: true
      title: Commons.I18n.t("taskManager.processes")

      TextField {
        id: filterField
        visible: !page.narrow
        Layout.preferredWidth: Style.size(180)
        placeholderText: Commons.I18n.t("common.filterPlaceholder")
        onTextChanged: Sampler.units.filter = text
        Keys.onEscapePressed: function(event) {
          if (text !== "") text = ""
          else table.takeFocus()
        }
        Keys.onDownPressed: table.takeFocus()
        onAccepted: table.takeFocus()
      }
      Button {
        focusable: true
        bordered: true
        iconText: Icons.glyph(page.window.paused ? "media.play" : "media.pause")
        tooltipText: page.window.paused ? Commons.I18n.t("taskManager.resumeUpdates") : Commons.I18n.t("taskManager.pauseUpdates")
        selected: page.window.paused
        onClicked: page.window.paused = !page.window.paused
      }
      ViewButton { visible: !page.narrow }

      // An app, a background unit or one process.
      Button {
        visible: page.action === "end" || page.action === ""
        focusable: true
        variant: page.ending === "notClosing" ? "destructive" : "primary"
        iconText: Icons.glyph("task.end")
        text: page.forceNext ? Commons.I18n.t("taskManager.forceStop") : Commons.I18n.t("taskManager.endTask")
        enabled: page.action === "end" && page.ending !== "cantStop"
        busy: page.ending === "closing" || page.ending === "stopping"
        onClicked: page.window.endSelected()
      }
      // A virtual machine.
      Button {
        visible: page.action === "vm" && !page.narrow
        focusable: true
        bordered: true
        iconText: Icons.glyph("ui.open-external")
        text: Commons.I18n.t("taskManager.openInVms")
        onClicked: page.window.openElsewhere(["karchy-vm", "manage", page.selected.vmName])
      }
      Button {
        visible: page.action === "vm"
        focusable: true
        variant: "primary"
        iconText: Icons.glyph("task.end")
        text: Commons.I18n.t("taskManager.shutDown")
        busy: page.ending === "closing"
        onClicked: page.window.stopVm(page.selected.key, false)
      }
      // A container.
      Button {
        visible: page.action === "container" && !page.narrow
        focusable: true
        bordered: true
        iconText: Icons.glyph("ui.open-external")
        text: Commons.I18n.t("taskManager.openInContainers")
        onClicked: page.window.openElsewhere(["karchy-containers", "open", page.selected.containerId])
      }
      Button {
        visible: page.action === "container"
        focusable: true
        variant: "primary"
        iconText: Icons.glyph("task.end")
        text: Commons.I18n.t("taskManager.stop")
        busy: page.ending === "closing"
        onClicked: page.window.stopContainer(page.selected.key)
      }
      // What the system runs.
      Text {
        visible: page.action === "system"
        Layout.alignment: Qt.AlignVCenter
        text: Commons.I18n.t("taskManager.runBySystem")
        color: Commons.Color.textSecondary
        font.family: Style.font.family
        font.pixelSize: Style.font.bodySmall
      }
      Button {
        visible: page.action === "system" && /\.service$/.test(page.selected ? page.selected.unit || "" : "") && !page.narrow
        focusable: true
        bordered: true
        iconText: Icons.glyph("task.services")
        text: Commons.I18n.t("taskManager.openInServices")
        onClicked: page.window.showService(page.selected.unit)
      }
      Button {
        id: moreButton
        // What isn't in the header: Suspend and Force stop, Force off; in a
        // narrow window also "Open in…".
        visible: page.menuFor(page.selected).length > 0 && (page.action !== "system" || page.narrow)
        focusable: true
        bordered: true
        iconText: Icons.glyph("ui.more")
        tooltipText: Commons.I18n.t("taskManager.more")
        onClicked: menu.openAt(moreButton, 0, moreButton.height, page.menuFor(page.selected))
      }
    }

    // A narrow window: the filter and the figure under the header.
    RowLayout {
      visible: page.narrow
      Layout.fillWidth: true
      spacing: Style.spacing.md
      TextField {
        id: narrowFilter
        Layout.fillWidth: true
        placeholderText: Commons.I18n.t("common.filterPlaceholder")
        text: filterField.text
        onTextChanged: if (filterField.text !== text) filterField.text = text
        Keys.onEscapePressed: if (text !== "") text = ""; else table.takeFocus()
        Keys.onDownPressed: table.takeFocus()
      }
      Dropdown {
        showLabel: false
        label: Commons.I18n.t("taskManager.figure")
        accessibleName: Commons.I18n.t("taskManager.figure")
        Layout.preferredWidth: Style.size(130)
        value: page.figure
        options: Model.columns(Sampler.available).map(function(c) { return { value: c, label: Model.columnName(c) } })
        onChanged: function(value) { page.figure = value }
      }
      ViewButton {}
    }

    InlineMessage {
      visible: page.window.errorText !== ""
      Layout.fillWidth: true
      kind: "error"
      text: page.window.errorText
      details: page.window.errorDetails
      dismissible: true
      onDismissed: { page.window.errorText = ""; page.window.errorDetails = "" }
    }
    InlineMessage {
      visible: Sampler.error !== ""
      Layout.fillWidth: true
      kind: "error"
      text: Commons.I18n.t("taskManager.cantReadProcesses")
      details: Sampler.error
      actionText: Commons.I18n.t("taskManager.tryAgain")
      onAction: Sampler.step(0)
    }
    // Memory or the disk holds programs up: say which, and who uses the most.
    InlineMessage {
      visible: page.verdict !== ""
      Layout.fillWidth: true
      kind: "warning"
      text: Model.verdictText(page.verdict,
        page.verdict === "memory" ? Sampler.pressure.memoryFull : Sampler.pressure.ioFull,
        page.verdictTop && page.verdictTop.key ? page.verdictTop : null)
      actionText: page.verdictTop && page.verdictTop.key
        ? Commons.I18n.fill(Commons.I18n.t("taskManager.showRow"), [page.verdictTop.parentName || page.verdictTop.name]) : ""
      onAction: {
        if (!page.narrow) {
          Sampler.units.sortKey = Model.verdictColumn(page.verdict)
          Sampler.units.descending = true
        } else page.figure = Model.verdictColumn(page.verdict)
        page.showRow(page.verdictTop.key)
      }
    }

    UsageTable {
      id: table
      visible: !noMatch.visible
      Layout.fillWidth: true
      Layout.fillHeight: true
      window: page.window
      narrow: page.narrow
      figure: page.figure
      onMenuRequested: function(key, item, x, y) {
        var list = page.menuFor(page.window.row(key))
        if (list.length > 0) menu.openAt(item, x, y, list)
      }
    }

    EmptyState {
      id: noMatch
      visible: filterField.text !== "" && table.count === 0
      centered: true
      Layout.fillWidth: true
      Layout.fillHeight: true
      iconName: "task.processes"
      title: Commons.I18n.fill(Commons.I18n.t("taskManager.noMatch"), [filterField.text])
      // What the filter finds may be a container the View menu hides.
      readonly property bool hidden: Sampler.units.hiddenMatches > 0
      actionText: Commons.I18n.t(hidden ? "taskManager.viewContainers" : "taskManager.clearFilter")
      onAction: {
        if (hidden) page.window.setView("viewContainers", true)
        else filterField.text = ""
        table.takeFocus()
      }
    }
  }

  component ViewButton: Button {
    id: viewButton
    focusable: true
    bordered: true
    iconText: Icons.glyph("files.view.list")
    tooltipText: Commons.I18n.t("taskManager.view")
    onClicked: menu.openAt(viewButton, 0, viewButton.height, page.viewItems())
  }
}
