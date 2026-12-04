import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// Settings › Printers (D-38, D-253), as Windows' Printers & scanners: each
// printer with its state, Set as default, Print a test page, Open print queue
// and Remove; Add a printer… finds the printers that need no driver on the
// network and by USB, or takes one by its address. Through
// karchy-settings-printers (CUPS's lpstat, lpoptions, lpadmin, lpinfo).
// Listed only where printing is installed (Settings.qml); opened without it,
// the page says so and offers Quick install's Printers & scanners.
ColumnLayout {
  id: root
  spacing: Style.spacing.xxl

  property var settings: null
  property var target: ({})
  readonly property bool actionRunning: act.running || finder.running

  // Whether CUPS is installed, as the window found it.
  readonly property bool installed: settings ? settings.printing : true
  // karchy-settings-printers status: null until the first read lands.
  property var printers: null
  property bool announcing: true
  property bool readFailed: false
  property string error: ""
  // What runs now: "add", "remove", "default", "test", with the printer.
  property string actKind: ""
  property string actName: ""
  // The printer the last test page went to.
  property string testSent: ""
  // Add a printer…: open, what was found (null while looking).
  property bool adding: false
  property var found: null
  property string addressError: ""
  readonly property bool wide: width >= Style.spacing.formWide

  function refresh() {
    if (!root.installed || act.running) return
    if (!statusProc.running) statusProc.running = true
  }
  onInstalledChanged: refresh()
  Component.onCompleted: refresh()

  function load(text) {
    try {
      var value = JSON.parse(text)
      root.printers = value.printers || []
      root.announcing = value.announcing !== false
      root.readFailed = false
      return true
    } catch (e) {
      return false
    }
  }

  function run(kind, name, args) {
    if (act.running) return
    root.error = ""
    root.addressError = ""
    root.actKind = kind
    root.actName = name
    act.command = ["karchy-settings-printers"].concat(args)
    act.running = true
  }

  function look() {
    root.found = null
    if (!finder.running) finder.running = true
  }

  function openAdd() {
    root.adding = true
    root.look()
    Qt.callLater(function() { addressField.forceActiveFocus() })
  }

  function closeAdd() {
    root.adding = false
    root.addressError = ""
    addressField.text = ""
    Qt.callLater(function() { addButton.forceActiveFocus() })
  }

  // "Default, Idle, 2 documents waiting": what Windows' list says.
  readonly property var reasonWords: ({
    "offline": Commons.I18n.t("printers.offline"), "connecting-to-device": Commons.I18n.t("printers.connecting"),
    "media-empty": Commons.I18n.t("printers.outOfPaper"), "media-needed": Commons.I18n.t("printers.outOfPaper"), "media-jam": Commons.I18n.t("printers.paperJam"),
    "toner-empty": Commons.I18n.t("printers.outOfToner"), "marker-supply-empty": Commons.I18n.t("printers.outOfToner"),
    "toner-low": Commons.I18n.t("printers.tonerLow"), "marker-supply-low": Commons.I18n.t("printers.tonerLow"),
    "door-open": Commons.I18n.t("printers.doorOpen"), "cover-open": Commons.I18n.t("printers.coverOpen")
  })
  function statusText(p) {
    var parts = []
    if (p.default) parts.push(Commons.I18n.t("printers.default"))
    var problems = (p.reasons || []).map(function(r) { return root.reasonWords[r] || "" }).filter(function(w) { return w !== "" })
    if (problems.length > 0) parts = parts.concat(problems)
    else parts.push(p.state === "printing" ? Commons.I18n.t("printers.printing") : p.state === "stopped" ? Commons.I18n.t("printers.paused") : Commons.I18n.t("printers.idle"))
    if (p.jobs > 0) parts.push(Commons.I18n.tn("printers.waiting", p.jobs).arg(Commons.I18n.formatNumber(p.jobs)))
    return parts.join(", ")
  }

  Process {
    id: statusProc
    command: ["karchy-settings-printers", "status"]
    stdout: StdioCollector { waitForEnd: true; onStreamFinished: if (!root.load(text) && root.printers === null) root.readFailed = true }
    onExited: function(code) { if (code !== 0 && root.printers === null) root.readFailed = true }
  }

  Process {
    id: act
    stdout: StdioCollector { id: actOut; waitForEnd: true }
    stderr: StdioCollector { id: actErr; waitForEnd: true }
    onExited: function(code) {
      var kind = root.actKind, name = root.actName
      root.actKind = ""
      root.actName = ""
      // 130: the password card was cancelled; nothing changed.
      if (code === 130) return
      if (code !== 0) {
        var message = actErr.text.trim() || Commons.I18n.t("printers.commandFailed").arg(code)
        if (kind === "address") root.addressError = message
        else root.error = message
        return
      }
      if (kind === "test") { root.testSent = name; return }
      root.load(actOut.text)
      if (kind === "add" || kind === "address") root.closeAdd()
      if (kind === "remove" && !root.adding) Qt.callLater(function() { addButton.forceActiveFocus() })
    }
  }

  Process {
    id: finder
    command: ["karchy-settings-printers", "discover"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: { try { root.found = JSON.parse(text).found || [] } catch (e) { root.found = [] } }
    }
    onExited: function(code) { if (code !== 0) root.found = [] }
  }

  PageHeader {
    title: Commons.I18n.t("printers.title")
    explanation: Commons.I18n.t("printers.explanation")
    Button {
      id: addButton
      visible: root.installed
      focusable: true
      bordered: true
      enabled: !root.adding
      text: Commons.I18n.t("printers.addMore")
      onClicked: root.openAdd()
    }
  }

  EmptyState {
    visible: !root.installed
    Layout.fillWidth: true
    iconName: "printer"
    title: Commons.I18n.t("printers.notInstalled")
    body: Commons.I18n.t("printers.notInstalledBody")
    actionText: Commons.I18n.t("printers.openQuickInstall")
    actionFocusable: true
    onAction: Quickshell.execDetached(["karchy-quick-install", "window", "Printers & scanners"])
  }

  InlineMessage {
    kind: "error"
    text: root.error !== "" ? Commons.I18n.t("printers.changeFailed") : ""
    details: root.error
    dismissible: true
    onDismissed: root.error = ""
  }

  // Add a printer: what was found, then by address, then Print Settings for
  // a printer that needs a driver.
  Card {
    visible: root.installed && root.adding
    Layout.fillWidth: true
    title: Commons.I18n.t("printers.add")

    EmptyState {
      visible: root.found === null
      Layout.fillWidth: true
      busy: true
      title: Commons.I18n.t("printers.looking")
    }

    Repeater {
      model: root.found || []
      ItemRow {
        required property var modelData
        name: modelData.description || modelData.model || modelData.uri
        detail: modelData.model !== "" && modelData.model !== modelData.description ? modelData.model : ""
        Button {
          focusable: true
          bordered: true
          text: Commons.I18n.t("common.add")
          accessibleName: Commons.I18n.t("printers.addNamed").arg(modelData.description || modelData.uri)
          enabled: !act.running
          busy: root.actKind === "add" && root.actName === modelData.uri
          onClicked: root.run("add", modelData.uri, ["add", modelData.uri].concat(modelData.description ? [modelData.description] : []))
        }
      }
    }

    // Nothing found: on a network that isn't trusted avahi is off
    // (karchy-network-privacy), so nothing on the network can be found.
    Note {
      visible: root.found !== null && root.found.length === 0 && root.announcing
      text: Commons.I18n.t("printers.noneFound")
    }
    InlineMessage {
      visible: root.found !== null && !root.announcing
      Layout.fillWidth: true
      kind: "info"
      text: Commons.I18n.t("printers.untrusted")
      actionText: Commons.I18n.t("printers.networkSettings")
      onAction: if (root.settings) root.settings.open(JSON.stringify({ section: "network", anchor: "saved" }))
    }

    GridLayout {
      Layout.fillWidth: true
      columns: root.wide ? 2 : 1
      columnSpacing: Style.spacing.xxl
      rowSpacing: Style.spacing.md

      SettingsLabel { text: Commons.I18n.t("printers.addressLabel") }
      // The field and its Add stay on one line at every width.
      RowLayout {
        Layout.fillWidth: true
        spacing: Style.spacing.md
        TextField {
          id: addressField
          Layout.fillWidth: true
          placeholderText: Commons.I18n.t("printers.addressPlaceholder")
          Accessible.name: Commons.I18n.t("printers.address")
          onTextEdited: root.addressError = ""
          onAccepted: addAddress.clicked()
          Keys.onEscapePressed: root.closeAdd()
        }
        Button {
          id: addAddress
          focusable: true
          bordered: true
          text: Commons.I18n.t("common.add")
          accessibleName: Commons.I18n.t("printers.addByAddress")
          enabled: addressField.text.trim() !== "" && !act.running
          busy: root.actKind === "address"
          onClicked: if (enabled) root.run("address", "", ["add-address", addressField.text.trim()])
        }
      }
    }
    Note {
      visible: root.addressError !== ""
      kind: "error"
      text: root.addressError
    }

    Flow {
      Layout.fillWidth: true
      spacing: Style.spacing.controlGap
      Button {
        focusable: true
        bordered: true
        text: Commons.I18n.t("printers.lookAgain")
        busy: finder.running
        onClicked: root.look()
      }
      // A printer that needs a driver: system-config-printer, which
      // karchy-printing installs.
      Button {
        focusable: true
        bordered: true
        text: Commons.I18n.t("printers.printSettings")
        tooltipText: Commons.I18n.t("printers.printSettingsTip")
        onClicked: Quickshell.execDetached(["system-config-printer"])
      }
      Button {
        focusable: true
        bordered: true
        text: Commons.I18n.t("common.cancel")
        onClicked: root.closeAdd()
      }
    }
  }

  EmptyState {
    visible: root.installed && root.printers === null
    Layout.fillWidth: true
    busy: !root.readFailed
    iconName: "printer"
    title: root.readFailed ? Commons.I18n.t("printers.readFailed") : Commons.I18n.t("printers.reading")
    actionText: root.readFailed ? Commons.I18n.t("printers.tryAgain") : ""
    actionFocusable: true
    onAction: { root.readFailed = false; root.refresh() }
  }

  EmptyState {
    visible: root.installed && root.printers !== null && root.printers.length === 0 && !root.adding
    Layout.fillWidth: true
    iconName: "printer"
    title: Commons.I18n.t("printers.none")
    body: Commons.I18n.t("printers.noneBody")
  }

  Repeater {
    model: root.installed ? (root.printers || []) : []

    Card {
      id: printerCard
      required property var modelData
      Layout.fillWidth: true
      iconName: "printer"
      title: modelData.description
      subtitle: root.statusText(modelData)
      readonly property bool mine: root.actName === modelData.name

      Flow {
        Layout.fillWidth: true
        spacing: Style.spacing.controlGap
        // Kept in place on the default printer, so the buttons don't move.
        Button {
          focusable: true
          bordered: true
          text: Commons.I18n.t("printers.setDefault")
          enabled: !act.running && !printerCard.modelData.default
          busy: printerCard.mine && root.actKind === "default"
          onClicked: root.run("default", printerCard.modelData.name, ["default", printerCard.modelData.name])
        }
        Button {
          focusable: true
          bordered: true
          text: Commons.I18n.t("printers.testPage")
          enabled: !act.running
          busy: printerCard.mine && root.actKind === "test"
          onClicked: { root.testSent = ""; root.run("test", printerCard.modelData.name, ["test", printerCard.modelData.name]) }
        }
        Button {
          focusable: true
          bordered: true
          text: Commons.I18n.t("printers.openQueue")
          onClicked: Qt.openUrlExternally("http://localhost:631/printers/" + encodeURIComponent(printerCard.modelData.name))
        }
        Button {
          focusable: true
          bordered: true
          variant: "destructive"
          text: Commons.I18n.t("printers.remove")
          accessibleName: Commons.I18n.t("printers.removeNamed").arg(printerCard.modelData.description)
          enabled: !act.running
          busy: printerCard.mine && root.actKind === "remove"
          onClicked: {
            var name = printerCard.modelData.name
            if (root.settings) root.settings.ask(Commons.I18n.t("printers.removeAsk").arg(printerCard.modelData.description), Commons.I18n.t("printers.remove"),
              function() { root.run("remove", name, ["remove", name]) })
            else root.run("remove", name, ["remove", name])
          }
        }
      }

      Note {
        visible: root.testSent === printerCard.modelData.name
        text: Commons.I18n.t("printers.testSent")
      }
    }
  }
}
