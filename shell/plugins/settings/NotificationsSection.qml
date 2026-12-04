import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// Settings › Notifications (D-112): Do not disturb, when it turns on by
// itself (D-295), the corner notifications pop up in (D-296), and what each
// app's notifications do. Do not disturb is the notification service's, read live
// from it (the panel has the same switch). The app list and its choices go
// through karchy-settings-notifications, which keeps them in
// ~/.config/karchy/notifications.json; the service watches that file.
//
// Opened from a notification's "Settings…" (`karchy-settings notifications
// app:signal`) it starts on that app's row.
ColumnLayout {
  id: root
  spacing: Style.spacing.xxl

  property var settings: null
  // A change of this page's still running: Settings keeps the page while it
  // does (D-192), so leaving the page or closing the window doesn't cut it off.
  readonly property bool actionRunning: setProc.running
  // Labels beside their controls where the page has room, above them where
  // it is narrow (the window is a tile).
  readonly property bool wide: width >= Style.spacing.formWide
  property var target: ({})
  property var apps: []
  property var automatic: ({ game: true, fullscreen: true })
  property string position: "top-right"
  property string filter: ""
  property string error: ""

  readonly property var service: settings && settings.shell ? settings.shell.serviceFor("karchy.notifications") : null
  readonly property bool doNotDisturb: service ? service.doNotDisturb === true : false
  // Why it is on by itself now, said under the switch (Windows' switch turns
  // on the same way).
  readonly property string autoReason: service && service.autoQuietOn === true ? String(service.autoQuietReason) : ""
  // The list is searchable once it is long enough to scroll.
  readonly property bool searchable: apps.length > 8
  readonly property var shownApps: {
    var needle = filter.trim().toLowerCase()
    if (needle === "") return apps
    return apps.filter(function(app) { return app.name.toLowerCase().indexOf(needle) >= 0 })
  }

  function refresh() { if (!setProc.running) statusProc.running = true }

  function load(text) {
    var read
    try { read = JSON.parse(text) } catch (e) { return }
    root.apps = read.apps || []
    if (read.automatic) root.automatic = read.automatic
    if (read.position) root.position = read.position
    Qt.callLater(root.applyTarget)
  }

  // The keyboard starts on the app the page was opened at.
  property bool targetApplied: false
  onTargetChanged: targetApplied = false
  function applyTarget() {
    var id = String((target && target.item) || "")
    if (targetApplied || id === "") return
    for (var i = 0; i < shownApps.length; i++) {
      if (shownApps[i].id !== id) continue
      targetApplied = true
      var item = appRepeater.itemAt(i)
      if (item) item.focusChoice()
      return
    }
  }

  function setMode(app, mode) {
    run(["karchy-settings-notifications", "set", app.id, mode, app.name])
  }

  function run(command) {
    if (setProc.running) return
    root.error = ""
    setProc.command = command
    setProc.running = true
  }

  function setAutomatic(name, on) {
    run(["karchy-settings-notifications", "automatic", name, on ? "on" : "off"])
  }

  Component.onCompleted: refresh()

  // A choice made in the panel shows here too, and an app shows up as soon
  // as its first notification is saved: the list is read from that file.
  Connections {
    target: root.service
    function onAppRulesChanged() { root.refresh() }
    function onSendersSaved() { root.refresh() }
  }

  Process {
    id: statusProc
    command: ["karchy-settings-notifications", "status"]
    stdout: StdioCollector { waitForEnd: true; onStreamFinished: root.load(text) }
  }

  Process {
    id: setProc
    stdout: StdioCollector { waitForEnd: true; onStreamFinished: if (text.trim() !== "") root.load(text) }
    stderr: StdioCollector { waitForEnd: true; onStreamFinished: root.error = text.trim() }
  }

  PageHeader {
    title: Commons.I18n.t("notifications.title")
    explanation: Commons.I18n.t("notifications.explanation")
  }

  InlineMessage {
    kind: "error"
    text: root.error !== "" ? Commons.I18n.t("notifications.failed") : ""
    details: root.error
    dismissible: true
    onDismissed: root.error = ""
  }

  SettingRow {
    label: Commons.I18n.t("notifications.doNotDisturb")
    enabled: root.service !== null
    checked: root.doNotDisturb
    // What the choice costs, said only while it applies.
    note: root.autoReason === "game" ? Commons.I18n.t("notifications.dndGame")
      : root.autoReason === "fullscreen" ? Commons.I18n.t("notifications.dndFullscreen")
      : root.doNotDisturb ? Commons.I18n.t("notifications.dndOn") : ""
    onToggled: if (root.service) root.service.setDoNotDisturb(!root.doNotDisturb)
  }

  // Windows' "Turn on do not disturb automatically", both on by default as
  // there. What it holds back waits in the panel, as under the switch.
  Section {
    title: Commons.I18n.t("notifications.dndAuto")
    contentSpacing: Style.spacing.xxl

    SettingRow {
      label: Commons.I18n.t("notifications.dndWhenGame")
      checked: root.automatic.game !== false
      busy: setProc.running
      onToggled: root.setAutomatic("game", !checked)
    }

    SettingRow {
      label: Commons.I18n.t("notifications.dndWhenFullscreen")
      checked: root.automatic.fullscreen !== false
      busy: setProc.running
      onToggled: root.setAutomatic("fullscreen", !checked)
    }
  }

  Section {
    title: Commons.I18n.t("notifications.popups")

    GridLayout {
      Layout.fillWidth: true
      columns: root.wide ? 2 : 1
      columnSpacing: Style.spacing.xxl
      rowSpacing: Style.spacing.md

      SettingsLabel { text: Commons.I18n.t("notifications.position") }
      Dropdown {
        objectName: "position"
        showLabel: false
        accessibleName: Commons.I18n.t("notifications.position")
        options: [
          { value: "top-right", label: Commons.I18n.t("notifications.topRight") },
          { value: "top-left", label: Commons.I18n.t("notifications.topLeft") },
          { value: "bottom-right", label: Commons.I18n.t("notifications.bottomRight") },
          { value: "bottom-left", label: Commons.I18n.t("notifications.bottomLeft") }
        ]
        value: root.position
        busy: setProc.running
        onChanged: function(value) {
          if (value !== root.position) root.run(["karchy-settings-notifications", "position", value])
        }
      }
    }
  }

  Section {
    title: Commons.I18n.t("notifications.apps")
    contentSpacing: Style.spacing.xxl

    TextField {
      objectName: "search"
      visible: root.searchable
      Layout.fillWidth: true
      placeholderText: Commons.I18n.t("notifications.searchApps")
      Accessible.name: Commons.I18n.t("notifications.searchApps")
      onTextChanged: root.filter = text
    }

    Text {
      visible: root.shownApps.length === 0
      Layout.fillWidth: true
      textFormat: Text.PlainText
      text: root.apps.length === 0 ? Commons.I18n.t("notifications.noApps")
        : Commons.I18n.t("notifications.noAppMatches").arg(root.filter.trim())
      color: Commons.Color.textSecondary
      font.family: Style.font.family
      font.pixelSize: Style.font.body
      wrapMode: Text.Wrap
    }

    ColumnLayout {
      visible: root.shownApps.length > 0
      Layout.fillWidth: true
      spacing: Style.spacing.md

      Repeater {
        id: appRepeater
        model: root.shownApps

        GridLayout {
          id: appRow
          required property var modelData
          Layout.fillWidth: true
          columns: root.wide ? 3 : 1
          columnSpacing: Style.spacing.xxl
          rowSpacing: 0

          function focusChoice() { choice.forceActiveFocus() }

          // In the form's label column, so the choices line up with the
          // controls above; a long site name keeps both of its ends.
          SettingsLabel {
            text: appRow.modelData.name
            elide: Text.ElideMiddle
          }

          ButtonGroup {
            id: choice
            Accessible.name: appRow.modelData.name
            options: [
              { value: "priority", label: Commons.I18n.t("notifications.levelPriority") },
              { value: "allow", label: Commons.I18n.t("notifications.levelAllow") },
              { value: "silent", label: Commons.I18n.t("notifications.levelSilent") },
              { value: "off", label: Commons.I18n.t("common.off") }
            ]
            value: appRow.modelData.mode
            onChanged: function(value) { root.setMode(appRow.modelData, value) }
          }

          Item { visible: root.wide; Layout.fillWidth: true; implicitHeight: 1 }
        }
      }
    }
  }
}
