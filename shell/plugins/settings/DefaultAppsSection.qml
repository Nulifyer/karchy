import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// Settings › Default apps (D-37), through karchy-settings-default-apps. Writes
// ~/.config/mimeapps.list, the same file Files' Open with › Always
// uses, so both always agree.
ColumnLayout {
  id: root
  spacing: Style.spacing.xxl

  // The Settings window (set by its Loader), which a config file link closes.
  property var settings: null
  // A change of this page's still running: Settings keeps the page while it
  // does (D-192), so leaving the page or closing the window doesn't cut it off.
  readonly property bool actionRunning: setProc.running
  property var roles: ({})
  property string error: ""
  readonly property bool wide: width >= Style.spacing.formWide
  // Grouped as Windows' Default apps: the apps people pick by what they are,
  // then what opens each kind of file.
  readonly property var groups: [
    { title: Commons.I18n.t("defaultApps.apps"), roles: [
      { id: "browser", label: Commons.I18n.t("defaultApps.browser") },
      { id: "files", label: Commons.I18n.t("defaultApps.files") },
      { id: "terminal", label: Commons.I18n.t("defaultApps.terminal") },
      { id: "editor", label: Commons.I18n.t("defaultApps.editor") }
    ] },
    { title: Commons.I18n.t("defaultApps.fileTypes"), roles: [
      { id: "image", label: Commons.I18n.t("defaultApps.images") },
      { id: "video", label: Commons.I18n.t("defaultApps.video") },
      { id: "music", label: Commons.I18n.t("defaultApps.music") },
      { id: "pdf", label: Commons.I18n.t("defaultApps.pdf") },
      { id: "archive", label: Commons.I18n.t("defaultApps.archives") }
    ] }
  ]

  function refresh() { if (!setProc.running) statusProc.running = true }

  function load(text) {
    try { root.roles = JSON.parse(text).roles || {} } catch (e) {}
  }

  Component.onCompleted: refresh()

  Process {
    id: statusProc
    command: ["karchy-settings-default-apps", "status"]
    stdout: StdioCollector { waitForEnd: true; onStreamFinished: root.load(text) }
  }

  Process {
    id: setProc
    stdout: StdioCollector { waitForEnd: true; onStreamFinished: if (text.trim() !== "") root.load(text) }
    stderr: StdioCollector { waitForEnd: true; onStreamFinished: root.error = text.trim() }
  }

  PageHeader {
    title: Commons.I18n.t("defaultApps.title")
    explanation: Commons.I18n.t("defaultApps.explanation")
    ConfigFileLink { closes: root.settings; file: ".config/mimeapps.list" }
  }

  InlineMessage {
    kind: "error"
    text: root.error !== "" ? Commons.I18n.t("defaultApps.changeFailed") : ""
    details: root.error
    dismissible: true
    onDismissed: root.error = ""
  }

  Repeater {
    model: root.groups
    delegate: Section {
      id: group
      required property var modelData
      title: modelData.title

      GridLayout {
        Layout.fillWidth: true
        columns: root.wide ? 2 : 1
        columnSpacing: Style.spacing.xxl
        rowSpacing: Style.spacing.md

        Repeater {
          model: group.modelData.roles
          delegate: SettingsLabel {
            required property var modelData
            required property int index
            Layout.row: root.wide ? index : index * 2
            Layout.column: 0
            text: modelData.label
          }
        }

        Repeater {
          model: group.modelData.roles
          delegate: Dropdown {
            required property var modelData
            required property int index
            readonly property var role: root.roles[modelData.id] || { current: "", choices: [] }
            Layout.row: root.wide ? index : index * 2 + 1
            Layout.column: root.wide ? 1 : 0
            Layout.fillWidth: true
            showLabel: false
            value: role.current
            options: role.choices.length > 0
              ? role.choices.map(function(c) { return { value: c.id, label: c.name } })
              : [{ value: "", label: Commons.I18n.t("defaultApps.noApp") }]
            onChanged: function(value) {
              if (value === "" || value === role.current) return
              root.error = ""
              setProc.command = ["karchy-settings-default-apps", "set", modelData.id, value]
              setProc.running = true
            }
          }
        }
      }
    }
  }
}
