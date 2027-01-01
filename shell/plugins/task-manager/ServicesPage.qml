import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import Karchy.TaskManager
import "Model.js" as Model

// Services (D-351): systemd's services, the system's or the person's own, as
// Windows' Services tab: name, description, status and how each starts. The
// chosen one opens in place (Details, Enter or a double click) with Start or
// Stop, Restart, Start automatically and its log, which follows new lines
// while it shows. A right-click on a row, or the menu key, has the same
// actions. A system service asks for the password through karchy's
// polkit prompt; a closed prompt changes nothing and says nothing.
//
// The list follows systemd's own signals (Karchy.TaskManager's ServiceList),
// so a service changed in a terminal changes here too.
FocusScope {
  id: page

  required property Item window
  readonly property bool narrow: window.narrow
  property string selectedUnit: ""
  property bool details: false
  // The chosen service's roles, from its row.
  property var service: null
  property string errorText: ""
  property string errorDetails: ""
  // Actions under way: unit -> "start" | "stop" | "restart" | "automatic".
  property var pending: ({})
  // Start or Stop: the one under way keeps its label until it ends, though
  // systemd may tell of the new state first.
  function verbFor(s) {
    if (!s) return "start"
    var p = page.pending[s.unit]
    if (p === "start" || p === "stop") return p
    return s.status === "running" ? "stop" : "start"
  }
  readonly property string serviceVerb: verbFor(service)

  function takeFocus() {
    if (page.details) backButton.forceActiveFocus(Qt.TabFocusReason)
    else list.forceActiveFocus(Qt.TabFocusReason)
  }
  function focusFilter() {
    if (page.details) page.closeDetails()
    filterField.forceActiveFocus(Qt.ShortcutFocusReason)
    filterField.selectAll()
  }
  function openDetails(unit) {
    page.selectedUnit = unit
    page.details = true
    Qt.callLater(page.takeFocus)
  }
  function closeDetails() {
    page.details = false
    Qt.callLater(page.takeFocus)
  }
  function showInProcesses(unit) {
    page.window.wanted = unit
    page.window.page = "processes"
  }
  // A service's menu, at a point of `item`.
  function openMenu(s, item, x, y) {
    var unit = s.unit
    function act(what) {
      return function() { if (!page.pending[unit] || page.pending[unit] === "automatic") page.act(what, unit) }
    }
    menu.openAt(item, x, y, Util.menuEntries(Model.serviceMenu(s, page.verbFor(s), page.pending[unit]), function(entry) {
      switch (entry.id) {
        case "details": return { label: Commons.I18n.t("common.details"), icon: "files.properties", keys: "Enter", run: function() { page.openDetails(unit) } }
        case "start": return { label: Commons.I18n.t("taskManager.svcStart"), icon: "media.play", run: act("start") }
        case "stop": return { label: Commons.I18n.t("taskManager.svcStop"), icon: "media.stop", run: act("stop") }
        case "restart": return { label: Commons.I18n.t("taskManager.svcRestart"), icon: "ui.refresh", run: act("restart") }
        case "processes": return { label: Commons.I18n.t("taskManager.showInProcesses"), icon: "task.processes", run: function() { page.showInProcesses(unit) } }
      }
    }))
  }
  function act(what, unit, value) {
    var p = Object.assign({}, page.pending)
    p[unit] = what
    page.pending = p
    page.errorText = ""
    if (what === "start") services.start(unit)
    else if (what === "stop") services.stop(unit)
    else if (what === "restart") services.restart(unit)
    else if (what === "automatic") services.setAutomatic(unit, value)
  }
  function done(unit) {
    var p = Object.assign({}, page.pending)
    delete p[unit]
    page.pending = p
  }

  // A row's Services link from Processes: that service, opened.
  Component.onCompleted: {
    if (page.window.serviceWanted !== "") {
      page.openDetails(page.window.serviceWanted)
      page.window.serviceWanted = ""
    }
  }

  ServiceList {
    id: services
    scope: page.window.servicesScope
    active: true
    filter: filterField.text
    onFailed: function(unit, message) {
      page.done(unit)
      var name = unit.replace(/\.service$/, "")
      page.errorText = Commons.I18n.fill(Commons.I18n.t("taskManager.couldntChange"), [name])
      page.errorDetails = message
    }
  }

  ContextMenu { id: menu; parent: page.Window.window ? page.Window.window.contentItem : page }

  ColumnLayout {
    anchors.fill: parent
    spacing: Style.spacing.lg
    visible: !page.details

    PageHeader {
      Layout.fillWidth: true
      title: Commons.I18n.t("taskManager.services")

      ButtonGroup {
        accessibleName: Commons.I18n.t("taskManager.services")
        options: [
          { value: "system", label: Commons.I18n.t("taskManager.servicesSystem") },
          { value: "user", label: Commons.I18n.t("taskManager.servicesYours") }
        ]
        value: page.window.servicesScope
        onChanged: function(value) {
          page.window.servicesScope = value
          page.selectedUnit = ""
        }
      }
      TextField {
        id: filterField
        visible: !page.narrow
        Layout.preferredWidth: Style.size(180)
        placeholderText: Commons.I18n.t("common.filterPlaceholder")
        Keys.onEscapePressed: if (text !== "") text = ""; else list.forceActiveFocus(Qt.TabFocusReason)
        Keys.onDownPressed: list.forceActiveFocus(Qt.TabFocusReason)
        onAccepted: list.forceActiveFocus(Qt.TabFocusReason)
      }
      Button {
        visible: !page.narrow && page.service !== null
        focusable: true
        bordered: true
        iconText: Icons.glyph(page.serviceVerb === "stop" ? "media.stop" : "media.play")
        text: page.serviceVerb === "stop" ? Commons.I18n.t("taskManager.svcStop") : Commons.I18n.t("taskManager.svcStart")
        busy: page.service !== null && (page.pending[page.service.unit] === "start" || page.pending[page.service.unit] === "stop")
        onClicked: page.act(page.serviceVerb, page.service.unit)
      }
      Button {
        visible: !page.narrow && page.service !== null
        focusable: true
        bordered: true
        iconText: Icons.glyph("ui.refresh")
        text: Commons.I18n.t("taskManager.svcRestart")
        busy: page.service !== null && page.pending[page.service.unit] === "restart"
        onClicked: page.act("restart", page.service.unit)
      }
      Button {
        visible: !page.narrow && page.service !== null
        focusable: true
        variant: "primary"
        text: Commons.I18n.t("common.details")
        onClicked: page.openDetails(page.service.unit)
      }
    }

    TextField {
      visible: page.narrow
      Layout.fillWidth: true
      placeholderText: Commons.I18n.t("common.filterPlaceholder")
      text: filterField.text
      onTextChanged: if (filterField.text !== text) filterField.text = text
      Keys.onDownPressed: list.forceActiveFocus(Qt.TabFocusReason)
    }

    InlineMessage {
      visible: page.errorText !== ""
      Layout.fillWidth: true
      kind: "error"
      text: page.errorText
      details: page.errorDetails
      dismissible: true
      onDismissed: { page.errorText = ""; page.errorDetails = "" }
    }
    InlineMessage {
      visible: services.error !== ""
      Layout.fillWidth: true
      kind: "error"
      text: Commons.I18n.t("taskManager.cantReadServices")
      details: services.error
      actionText: Commons.I18n.t("taskManager.tryAgain")
      onAction: services.reload()
    }

    // ---------- Headings ----------
    RowLayout {
      visible: !page.narrow && services.error === "" && list.count > 0
      Layout.fillWidth: true
      Layout.leftMargin: Style.spacing.rowPaddingX
      Layout.rightMargin: Style.spacing.lg
      spacing: Style.spacing.lg
      Repeater {
        model: [
          { label: Commons.I18n.t("taskManager.colName"), width: Style.size(200) },
          { label: Commons.I18n.t("taskManager.colDescription"), width: -1 },
          { label: Commons.I18n.t("taskManager.colStatus"), width: Style.size(90) },
          { label: Commons.I18n.t("taskManager.colStarts"), width: Style.size(100) }
        ]
        delegate: Text {
          required property var modelData
          Layout.preferredWidth: modelData.width
          Layout.fillWidth: modelData.width < 0
          text: modelData.label
          color: Commons.Color.textSecondary
          font.family: Style.font.family
          font.pixelSize: Style.font.caption
          elide: Text.ElideRight
          Accessible.role: Accessible.ColumnHeader
        }
      }
    }

    ListView {
      id: list
      visible: services.error === "" && count > 0
      Layout.fillWidth: true
      Layout.fillHeight: true
      clip: true
      focus: true
      model: services
      boundsBehavior: Flickable.StopAtBounds
      keyNavigationEnabled: false
      highlightFollowsCurrentItem: false
      currentIndex: -1
      reuseItems: true
      ScrollBar.vertical: ListScrollBar {}
      WheelScroll {}
      Accessible.role: Accessible.Table
      Accessible.name: Commons.I18n.t("taskManager.services")

      function moveBy(step) {
        var i = Math.max(0, Math.min(list.count - 1, list.currentIndex + step))
        list.currentIndex = i
        list.positionViewAtIndex(i, ListView.Contain)
        if (list.currentItem) page.selectedUnit = list.currentItem.unit
      }
      // With nothing chosen the keyboard still stands on a row, so the ring
      // says where it is.
      function placeCursor() {
        if (list.activeFocus && !services.loading && list.currentIndex < 0 && list.count > 0) list.currentIndex = 0
      }
      Connections {
        target: services
        function onLoadingChanged() { Qt.callLater(list.placeCursor) }
      }
      onActiveFocusChanged: { InputMode.focusCame(list); placeCursor() }
      onCountChanged: Qt.callLater(list.placeCursor)
      Keys.onPressed: function(event) {
        InputMode.keyPressed()
        var page_ = Math.max(1, Math.floor(list.height / Style.spacing.controlHeight))
        if (event.key === Qt.Key_Down || event.key === Qt.Key_J) { list.moveBy(1); event.accepted = true }
        else if (event.key === Qt.Key_Up || event.key === Qt.Key_K) { list.moveBy(-1); event.accepted = true }
        else if (event.key === Qt.Key_PageDown) { list.moveBy(page_); event.accepted = true }
        else if (event.key === Qt.Key_PageUp) { list.moveBy(-page_); event.accepted = true }
        else if (event.key === Qt.Key_Home) { list.currentIndex = 0; list.moveBy(0); event.accepted = true }
        else if (event.key === Qt.Key_End) { list.currentIndex = list.count - 1; list.moveBy(0); event.accepted = true }
        else if (event.key === Qt.Key_Space && page.selectedUnit === "") { list.moveBy(0); event.accepted = true }
        else if ((event.key === Qt.Key_Return || event.key === Qt.Key_Enter) && page.selectedUnit !== "") { page.openDetails(page.selectedUnit); event.accepted = true }
        else if (Util.opensMenu(event)) {
          var row = list.currentItem
          if (row && row.selected) {
            list.positionViewAtIndex(list.currentIndex, ListView.Contain)
            page.openMenu(row.roles, row, Style.spacing.xxl, row.height)
          }
          event.accepted = true
        }
      }

      delegate: Item {
        id: svc
        required property var model
        required property int index
        readonly property string unit: model.unit
        readonly property bool selected: unit === page.selectedUnit
        readonly property var roles: ({ unit: model.unit, name: model.name, description: model.description, status: model.status,
          starts: model.starts, since: model.since, exitCode: model.exitCode, result: model.result, memory: model.memory,
          mainPid: model.mainPid, canToggle: model.canToggle, pending: model.pending })
        width: list.width
        height: page.narrow ? Style.font.body * 2 + Style.font.caption + Style.spacing.md : Math.max(Style.spacing.controlHeight, Style.font.body * 2 + Style.spacing.sm)

        onSelectedChanged: if (selected) list.currentIndex = index
        // The chosen service, for the header and Details.
        Binding { target: page; property: "service"; value: svc.roles; when: svc.selected }
        // A service's action ends when systemd's job does.
        onRolesChanged: if (!model.pending && page.pending[unit] !== undefined) Qt.callLater(page.done, unit)

        Accessible.role: Accessible.Row
        Accessible.name: model.name + ", " + Model.serviceStatus(model.status)
        Accessible.selected: selected

        RowHighlight {
          selected: svc.selected
          hovered: svcMouse.containsMouse
          cursor: list.activeFocus && (svc.selected || (page.selectedUnit === "" && list.currentIndex === svc.index))
          control: list
        }
        MouseArea {
          id: svcMouse
          anchors.fill: parent
          hoverEnabled: true
          acceptedButtons: Qt.LeftButton | Qt.RightButton
          onPositionChanged: function(mouse) { InputMode.pointerAt(svcMouse.mapToItem(null, mouse.x, mouse.y)) }
          onPressed: {
            InputMode.pointerMoved()
            page.selectedUnit = svc.unit
            list.currentIndex = svc.index
            list.forceActiveFocus(Qt.MouseFocusReason)
          }
          onClicked: function(mouse) {
            if (mouse.button === Qt.RightButton) page.openMenu(svc.roles, svc, mouse.x, mouse.y)
            else if (page.narrow) page.openDetails(svc.unit)
          }
          onDoubleClicked: function(mouse) { if (mouse.button === Qt.LeftButton) page.openDetails(svc.unit) }
        }

        readonly property color statusColor: model.status === "failed" ? Commons.Color.status.error
          : model.status === "running" ? Commons.Color.foreground : Commons.Color.textSecondary

        RowLayout {
          visible: !page.narrow
          anchors.fill: parent
          anchors.leftMargin: Style.spacing.rowPaddingX
          anchors.rightMargin: Style.spacing.lg
          spacing: Style.spacing.lg
          Text {
            Layout.preferredWidth: Style.size(200)
            text: svc.model.name
            color: Commons.Color.foreground
            font.family: Style.font.family
            font.pixelSize: Style.font.body
            elide: Text.ElideRight
          }
          Text {
            Layout.fillWidth: true
            text: svc.model.description
            color: Commons.Color.textSecondary
            font.family: Style.font.family
            font.pixelSize: Style.font.body
            elide: Text.ElideRight
          }
          Text {
            Layout.preferredWidth: Style.size(90)
            text: Model.serviceStatus(svc.model.status)
            color: svc.statusColor
            font.family: Style.font.family
            font.pixelSize: Style.font.body
            elide: Text.ElideRight
          }
          Text {
            Layout.preferredWidth: Style.size(100)
            text: Model.serviceStarts(svc.model.starts)
            color: Commons.Color.textSecondary
            font.family: Style.font.family
            font.pixelSize: Style.font.body
            elide: Text.ElideRight
          }
        }

        RowLayout {
          visible: page.narrow
          anchors.fill: parent
          anchors.leftMargin: Style.spacing.rowPaddingX
          anchors.rightMargin: Style.spacing.md
          spacing: Style.spacing.md
          ColumnLayout {
            Layout.fillWidth: true
            spacing: 0
            Text {
              Layout.fillWidth: true
              text: svc.model.name
              color: Commons.Color.foreground
              font.family: Style.font.family
              font.pixelSize: Style.font.body
              elide: Text.ElideRight
            }
            Text {
              Layout.fillWidth: true
              text: svc.model.description
              color: Commons.Color.textSecondary
              font.family: Style.font.family
              font.pixelSize: Style.font.caption
              elide: Text.ElideRight
            }
          }
          Text {
            text: Model.serviceStatus(svc.model.status)
            color: svc.statusColor
            font.family: Style.font.family
            font.pixelSize: Style.font.bodySmall
          }
        }
      }
    }

    EmptyState {
      visible: services.error === "" && list.count === 0
      centered: true
      Layout.fillWidth: true
      Layout.fillHeight: true
      iconName: "task.services"
      busy: services.loading
      title: services.loading ? Commons.I18n.t("taskManager.readingServices")
        : Commons.I18n.fill(Commons.I18n.t("taskManager.noServiceMatch"), [filterField.text])
      actionText: !services.loading && filterField.text !== "" ? Commons.I18n.t("taskManager.clearFilter") : ""
      onAction: { filterField.text = ""; list.forceActiveFocus(Qt.TabFocusReason) }
    }
  }

  // ---------- Details ----------
  Flickable {
    id: detailsView
    visible: page.details
    anchors.fill: parent
    clip: true
    contentWidth: width
    contentHeight: detailsColumn.implicitHeight
    boundsBehavior: Flickable.StopAtBounds
    ScrollBar.vertical: ListScrollBar {}
    WheelScroll {}

    readonly property var s: page.service && page.service.unit === page.selectedUnit ? page.service : null
    readonly property string verb: page.verbFor(s)

    ColumnLayout {
      id: detailsColumn
      width: detailsView.width
      spacing: Style.spacing.xxl

      Button {
        id: backButton
        focusable: true
        leftAlign: true
        iconText: Icons.glyph("ui.chevron.left")
        text: Commons.I18n.t("taskManager.services")
        onClicked: page.closeDetails()
        Keys.onEscapePressed: page.closeDetails()
      }

      PageHeader {
        Layout.fillWidth: true
        title: detailsView.s ? detailsView.s.name : page.selectedUnit.replace(/\.service$/, "")
        status: detailsView.s ? Model.serviceStatus(detailsView.s.status) : ""
        statusColor: detailsView.s && detailsView.s.status === "failed" ? Commons.Color.status.error : Commons.Color.textSecondary

        Button {
          visible: detailsView.s !== null
          focusable: true
          bordered: true
          iconText: Icons.glyph("ui.refresh")
          text: Commons.I18n.t("taskManager.svcRestart")
          busy: detailsView.s !== null && page.pending[detailsView.s.unit] === "restart"
          onClicked: page.act("restart", detailsView.s.unit)
        }
        Button {
          visible: detailsView.s !== null
          focusable: true
          variant: "primary"
          iconText: Icons.glyph(detailsView.verb === "stop" ? "media.stop" : "media.play")
          text: detailsView.verb === "stop" ? Commons.I18n.t("taskManager.svcStop") : Commons.I18n.t("taskManager.svcStart")
          busy: detailsView.s !== null && (page.pending[detailsView.s.unit] === "start" || page.pending[detailsView.s.unit] === "stop")
          onClicked: page.act(detailsView.verb, detailsView.s.unit)
        }
      }

      InlineMessage {
        visible: page.errorText !== ""
        Layout.fillWidth: true
        kind: "error"
        text: page.errorText
        details: page.errorDetails
        dismissible: true
        onDismissed: { page.errorText = ""; page.errorDetails = "" }
      }

      Toggle {
        visible: detailsView.s !== null && detailsView.s.canToggle
        Layout.fillWidth: true
        label: Commons.I18n.t("taskManager.startAutomatically")
        description: detailsView.s ? Model.serviceStarts(detailsView.s.starts) : ""
        checked: detailsView.s !== null && (detailsView.s.starts === "startup" || detailsView.s.starts === "signin")
        busy: detailsView.s !== null && page.pending[detailsView.s.unit] === "automatic"
        onClicked: page.act("automatic", detailsView.s.unit, !checked)
      }

      KeyValueGrid {
        Layout.fillWidth: true
        rows: {
          var s = detailsView.s
          if (!s) return []
          var since = s.since > 0 ? new Date(s.since) : null
          var when = since ? Commons.I18n.fill(Commons.I18n.t("common.dateTime"), [Commons.I18n.shortDate(since), Commons.I18n.formatTime(since, Locale.ShortFormat)]) : ""
          return [
            { label: Commons.I18n.t("taskManager.colDescription"), value: s.description },
            { label: Commons.I18n.t("taskManager.unit"), value: s.unit },
            s.status === "failed"
              ? { label: Commons.I18n.t("taskManager.svcFailed"), value: s.exitCode !== 0 ? Commons.I18n.fill(Commons.I18n.t("taskManager.exitCode"), [when, s.exitCode]) : when }
              : { label: Commons.I18n.t("taskManager.since"), value: when },
            { label: Commons.I18n.t("taskManager.colStarts"), value: Model.serviceStarts(s.starts) },
            { label: Commons.I18n.t("taskManager.colMemory"), value: s.memory >= 0 ? Model.memoryText(s.memory) : "" },
            { label: Commons.I18n.t("taskManager.mainProcess"), value: s.mainPid > 0 ? String(s.mainPid) : "" }
          ].filter(function(r) { return r.value !== "" })
        }
      }

      Button {
        visible: detailsView.s !== null && detailsView.s.mainPid > 0
        focusable: true
        bordered: true
        iconText: Icons.glyph("task.processes")
        text: Commons.I18n.t("taskManager.showInProcesses")
        onClicked: page.showInProcesses(detailsView.s.unit)
      }

      // ---------- Log ----------
      Section {
        Layout.fillWidth: true
        title: Commons.I18n.t("taskManager.log")

        Note {
          visible: log.denied
          text: Commons.I18n.t("taskManager.logDenied")
        }
        Rectangle {
          visible: !log.denied
          Layout.fillWidth: true
          Layout.preferredHeight: Style.size(260)
          radius: Style.radius.control
          color: Util.alpha(Commons.Color.foreground, Style.opacity.faint)
          Flickable {
            id: logFlick
            anchors.fill: parent
            anchors.margins: Style.spacing.md
            clip: true
            contentWidth: width
            contentHeight: logText.implicitHeight
            boundsBehavior: Flickable.StopAtBounds
            ScrollBar.vertical: ListScrollBar {}
            WheelScroll {}
            // Following the end until the person scrolls up.
            property bool atEnd: true
            onContentYChanged: atEnd = contentY >= contentHeight - height - Style.spacing.md
            onContentHeightChanged: if (atEnd) contentY = Math.max(0, contentHeight - height)
            TextEdit {
              id: logText
              width: logFlick.width
              readOnly: true
              selectByMouse: true
              wrapMode: TextEdit.WrapAnywhere
              text: log.lines.join("\n")
              color: Commons.Color.foreground
              selectionColor: Style.selectionFill
              Keys.forwardTo: [logMenu]
              TextMenu { id: logMenu }
              font.family: Style.monoFontFamily
              font.pixelSize: Style.font.bodySmall
            }
          }
        }
        Button {
          visible: !log.denied && log.lines.length > 0
          focusable: true
          bordered: true
          iconText: Icons.glyph("copy")
          text: Commons.I18n.t("taskManager.copyLog")
          onClicked: Quickshell.execDetached(["bash", "-c", "printf %s \"$1\" | wl-copy", "copy", log.lines.join("\n")])
        }
      }
    }
  }

  // The service's journal: the last 200 lines, then new ones as they come,
  // only while Details shows.
  Process {
    id: log
    property var lines: []
    property bool denied: false
    readonly property string unit: page.details ? page.selectedUnit : ""
    command: page.window.servicesScope === "user"
      ? ["setpriv", "--pdeathsig", "TERM", "journalctl", "--user", "-u", unit, "-n", "200", "-f", "-q", "--no-pager", "-o", "short"]
      : ["setpriv", "--pdeathsig", "TERM", "journalctl", "-u", unit, "-n", "200", "-f", "-q", "--no-pager", "-o", "short"]
    running: unit !== "" && page.window.opened
    onUnitChanged: { lines = []; denied = false }
    stdout: SplitParser {
      onRead: function(line) {
        var next = log.lines.concat([line])
        log.lines = next.length > 1000 ? next.slice(next.length - 1000) : next
      }
    }
    stderr: SplitParser {
      onRead: function(line) {
        if (/insufficient permissions|not seeing messages/i.test(line)) log.denied = log.lines.length === 0
      }
    }
  }
}
