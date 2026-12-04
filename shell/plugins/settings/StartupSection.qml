import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// Settings › Startup apps, as Windows' Settings › Apps › Startup: the apps
// that start when the person signs in, each with a switch, and Add for an
// installed app (the person's own can be removed again). Through
// karchy-settings-startup, which keeps them as XDG autostart entries in
// ~/.config/autostart, as GNOME and KDE do; a change applies at the next
// sign-in. karchy's own session parts are not listed (the command says why).
ColumnLayout {
  id: root
  spacing: Style.spacing.xxl

  property var settings: null
  property var target: ({})
  // A change still running keeps the page loaded (D-192).
  readonly property bool actionRunning: act.running

  // karchy-settings-startup status: null until the first read lands.
  property var apps: null
  property var installed: []
  property bool readFailed: false
  // The app a change is running for, for its busy switch.
  property string busyId: ""
  property string error: ""
  readonly property bool wide: width >= Style.spacing.formWide

  function refresh() { if (!act.running) statusProc.running = true }
  Component.onCompleted: refresh()

  function load(text) {
    try {
      var value = JSON.parse(text)
      root.apps = value.apps || []
      root.installed = value.installed || []
      root.readFailed = false
    } catch (e) {
      if (root.apps === null) root.readFailed = true
    }
  }

  function run(id, args) {
    if (act.running) return
    root.error = ""
    root.busyId = id
    act.command = ["karchy-settings-startup"].concat(args)
    act.running = true
  }

  function iconSource(name) {
    if (!name) return ""
    return name.charAt(0) === "/" ? Util.fileUrl(name) : Quickshell.iconPath(name, true)
  }

  Process {
    id: statusProc
    command: ["karchy-settings-startup", "status"]
    stdout: StdioCollector { waitForEnd: true; onStreamFinished: root.load(text) }
    onExited: function(code) { if (code !== 0 && root.apps === null) root.readFailed = true }
  }

  Process {
    id: act
    stdout: StdioCollector { waitForEnd: true; onStreamFinished: if (text.trim() !== "") root.load(text) }
    stderr: StdioCollector { id: actErr; waitForEnd: true }
    onExited: function(code) {
      if (code !== 0) root.error = actErr.text.trim() || Commons.I18n.t("network.commandFailed").arg(code)
      root.busyId = ""
    }
  }

  PageHeader {
    title: Commons.I18n.t("startup.title")
    status: Commons.I18n.t("startup.status")
    explanation: Commons.I18n.t("startup.explanation")
  }

  InlineMessage {
    kind: "error"
    text: root.error !== "" ? Commons.I18n.t("startup.changeFailed") : ""
    details: root.error
    dismissible: true
    onDismissed: root.error = ""
  }

  EmptyState {
    visible: root.apps === null
    Layout.fillWidth: true
    busy: !root.readFailed
    iconName: "app.launch"
    title: root.readFailed ? Commons.I18n.t("startup.readFailed") : Commons.I18n.t("startup.reading")
    actionText: root.readFailed ? Commons.I18n.t("printers.tryAgain") : ""
    actionFocusable: true
    onAction: { root.readFailed = false; root.refresh() }
  }

  EmptyState {
    visible: root.apps !== null && root.apps.length === 0
    Layout.fillWidth: true
    iconName: "app.launch"
    title: Commons.I18n.t("startup.none")
    body: Commons.I18n.t("startup.noneBody")
  }

  ColumnLayout {
    visible: root.apps !== null && root.apps.length > 0
    Layout.fillWidth: true
    spacing: Style.spacing.md

    Repeater {
      model: root.apps || []

      RowLayout {
        id: appRow
        required property var modelData
        Layout.fillWidth: true
        Layout.minimumHeight: Style.spacing.controlHeight
        spacing: Style.spacing.lg

        // The app's own icon, or the launch glyph where it has none.
        Item {
          Layout.preferredWidth: Style.font.iconLarge
          Layout.preferredHeight: Style.font.iconLarge
          Layout.alignment: Qt.AlignVCenter
          Image {
            id: appIcon
            anchors.fill: parent
            sourceSize.width: Style.font.iconLarge * 2
            sourceSize.height: Style.font.iconLarge * 2
            source: root.iconSource(appRow.modelData.icon)
          }
          Text {
            anchors.centerIn: parent
            visible: appIcon.status !== Image.Ready
            text: Icons.glyph("app.launch")
            color: Commons.Color.textSecondary
            font.family: Icons.family
            font.pixelSize: Style.font.icon
          }
        }

        // The name takes the row, as in Windows' Startup page; a long one
        // wraps to a second line before it is cut.
        Text {
          Layout.fillWidth: true
          Layout.alignment: Qt.AlignVCenter
          textFormat: Text.PlainText
          text: appRow.modelData.name
          color: Commons.Color.foreground
          font.family: Style.font.family
          font.pixelSize: Style.font.body
          wrapMode: Text.Wrap
          maximumLineCount: 2
          elide: Text.ElideRight
          // The name is part of the switch's target, as in SettingRow.
          MouseArea {
            anchors.fill: parent
            enabled: !act.running
            cursorShape: Qt.PointingHandCursor
            onClicked: appSwitch.press()
          }
        }

        // Only an app the person added; the system's are switched off.
        PanelActionButton {
          visible: appRow.modelData.added
          focusable: true
          enabled: !act.running
          iconText: Icons.glyph("ui.delete")
          tooltipText: Commons.I18n.t("startup.removeNamed").arg(appRow.modelData.name)
          Layout.alignment: Qt.AlignVCenter
          onClicked: root.run(appRow.modelData.id, ["remove", appRow.modelData.id])
        }

        ToggleSwitch {
          id: appSwitch
          flush: true
          Layout.alignment: Qt.AlignVCenter
          accessibleName: appRow.modelData.name
          checked: appRow.modelData.enabled
          busy: root.busyId === appRow.modelData.id
          enabled: !act.running || busy
          onToggled: root.run(appRow.modelData.id, ["set", appRow.modelData.id, appRow.modelData.enabled ? "off" : "on"])
        }
      }
    }
  }

  // Add: the installed apps, found by name, as the menu lists them.
  SearchableDropdown {
    id: addBox
    visible: root.apps !== null
    Layout.fillWidth: !root.wide
    Layout.preferredWidth: root.wide ? Style.size(320) : -1
    showLabel: false
    accessibleName: Commons.I18n.t("startup.addApp")
    triggerLabel: Commons.I18n.t("startup.addApp")
    placeholderText: Commons.I18n.t("startup.searchApps")
    emptyText: Commons.I18n.t("startup.noAppMatches")
    enabled: (root.installed.length > 0 && !act.running) || busy
    busy: act.running && root.busyId !== "" && !(root.apps || []).some(function(a) { return a.id === root.busyId })
    value: ""
    options: root.installed.map(function(app) { return { value: app.id, label: app.name } })
    // It stays "Add an app": the app chosen shows up as a row instead.
    onChanged: function(value) {
      if (value !== "") root.run(value, ["add", value])
      addBox.value = ""
    }
  }
}
