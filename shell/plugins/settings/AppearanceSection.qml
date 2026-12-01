import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// Settings › Appearance: theme, wallpaper, bar and the workspace layout,
// through the same commands the menu and a terminal use, and the lock screen
// clock, saved in shell.json. Fonts and the text size are Settings › Fonts.
ColumnLayout {
  id: root
  spacing: Style.spacing.xxl

  // Set by Settings when it loads the section; the bar's style comes from it.
  property var settings: null
  // A change of this page's still running: Settings keeps the page while it
  // does (D-192), so leaving the page or closing the window doesn't cut it off.
  readonly property bool actionRunning: actionProc.running || layoutSetProc.running
  // Labels beside their controls where the page has room, above them where
  // it is narrow (the window is a tile).
  readonly property bool wide: width >= Style.spacing.formWide

  function run(command) {
    actionProc.command = ["bash", "-c", command]
    actionProc.running = true
  }

  Process { id: actionProc; onExited: root.refresh() }

  // The layout of workspaces without one of their own: dwindle (tiling),
  // scrolling or floating, read and saved by its own command.
  property string workspaceLayout: ""
  function refresh() {
    if (!layoutProc.running) layoutProc.running = true
    if (!backgroundProc.running) backgroundProc.running = true
  }
  Component.onCompleted: refresh()
  Process {
    id: layoutProc
    command: ["karchy-hyprland-workspace-layout-default"]
    stdout: StdioCollector { waitForEnd: true; onStreamFinished: root.workspaceLayout = text.trim() }
  }
  Process {
    id: layoutSetProc
    onExited: root.refresh()
  }

  // The theme in use, named as the theme picker names it ("tokyo-night" is
  // Tokyo Night), and followed while the window is open.
  property string themeName: ""
  FileView {
    path: Quickshell.env("HOME") + "/.local/state/karchy/current/theme.name"
    watchChanges: true
    onFileChanged: reload()
    onLoaded: {
      root.themeName = text().trim()
        .replace(/(^|-)([a-z])/g, function(m, dash, letter) { return dash + letter.toUpperCase() })
        .replace(/-/g, " ")
      root.refresh()
    }
  }

  // The background in use, by its file's name without the ending
  // ("2-mountain-lake"). It is a link that a new choice replaces, read again
  // when this page's own picker is done, when the theme changes (a theme
  // brings its own) and when the page is shown again.
  property string backgroundName: ""
  Process {
    id: backgroundProc
    command: ["readlink", "-f", Quickshell.env("HOME") + "/.local/state/karchy/current/background"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.backgroundName = text.trim().replace(/^.*\//, "").replace(/\.[A-Za-z0-9]+$/, "")
    }
  }

  // What is set, then "Change…". Both rows give the value the same room, so
  // the two buttons stand in one line.
  component ValueThenChange: RowLayout {
    id: row
    property string value: ""
    property string what: ""
    readonly property real valueWidth: valueText.implicitWidth
    signal change()
    Layout.fillWidth: true
    spacing: Style.spacing.xxl

    Text {
      id: valueText
      Layout.preferredWidth: Math.ceil(Math.max(themeRow.valueWidth, backgroundRow.valueWidth))
      Layout.maximumWidth: Math.max(Style.space(60), row.width - changeButton.implicitWidth - row.spacing)
      textFormat: Text.PlainText
      text: row.value
      color: Commons.Color.textSecondary
      font.family: Style.font.family
      font.pixelSize: Style.font.body
      elide: Text.ElideMiddle
    }
    Button {
      id: changeButton
      focusable: true
      bordered: true
      text: "Change…"
      accessibleName: "Change the " + row.what
      onClicked: row.change()
    }
    Item { Layout.fillWidth: true; implicitHeight: 1 }
  }

  PageHeader {
    title: "Appearance"
    explanation: "Fonts and the text size are under Fonts; monitor scale is under Displays. In VS Code, pick the color theme \"Karchy\" once and it follows every theme. Gaps, borders and animations of your own go in looknfeel.lua; bar and shell options are in shell.json."
    ConfigFileLink { closes: root.settings; file: ".config/hypr/looknfeel.lua" }
    ConfigFileLink { closes: root.settings; file: ".config/karchy/shell.json" }
  }

  GridLayout {
    Layout.fillWidth: true
    columns: root.wide ? 2 : 1
    columnSpacing: Style.spacing.xxl
    rowSpacing: Style.spacing.md

    // The value, then the button that opens its picker, as Security's rows.
    SettingsLabel { text: "Theme" }
    ValueThenChange {
      id: themeRow
      value: root.themeName
      what: "theme"
      onChange: root.run("karchy-shell shell summon karchy.image-picker '{\"source\":\"themes\"}'")
    }

    SettingsLabel { text: "Background" }
    ValueThenChange {
      id: backgroundRow
      value: root.backgroundName
      what: "background"
      onChange: root.run("background=$(karchy-theme-bg-switcher); [[ -n $background ]] && karchy-theme-bg-set \"$background\"")
    }

    SettingsLabel { text: "Bar" }
    Row {
      spacing: Style.spacing.md

      ButtonGroup {
        anchors.verticalCenter: parent.verticalCenter
        options: [
          { value: "auto", label: "Auto" },
          { value: "floating", label: "Floating" },
          { value: "docked", label: "Docked" }
        ]
        value: root.settings && root.settings.shell && root.settings.shell.bar && root.settings.shell.bar.barStyle
          ? root.settings.shell.bar.barStyle : "auto"
        onChanged: function(value) { root.run("karchy-bar style " + value) }
      }

      InfoTip {
        anchors.verticalCenter: parent.verticalCenter
        subject: "Bar"
        text: "Auto docks the bar while a window is maximized."
      }
    }

    SettingsLabel { text: "Workspace layout" }
    Row {
      spacing: Style.spacing.md

      ButtonGroup {
        anchors.verticalCenter: parent.verticalCenter
        // Scrolling is offered only while it is the layout in use (set from a
        // terminal), so the choice shown is never missing.
        options: [
          { value: "dwindle", label: "Tiling" },
          { value: "floating", label: "Floating" }
        ].concat(root.workspaceLayout === "scrolling" ? [{ value: "scrolling", label: "Scrolling" }] : [])
        value: root.workspaceLayout
        onChanged: function(value) {
          if (value === root.workspaceLayout || layoutSetProc.running) return
          layoutSetProc.command = ["karchy-hyprland-workspace-layout-default", value]
          layoutSetProc.running = true
        }
      }

      // The change itself says this in a notification.
      InfoTip {
        anchors.verticalCenter: parent.verticalCenter
        subject: "Workspace layout"
        text: "Applies to every workspace. The layout button in the bar changes one workspace."
      }
    }

    SettingsLabel { text: "Lock screen clock" }
    ToggleSwitch {
      flush: true
      readonly property var shell: root.settings ? root.settings.shell : null
      accessibleName: "Show the time and date on the lock screen"
      checked: !(shell && shell.shellConfig && shell.shellConfig.lock && shell.shellConfig.lock.clock === false)
      onToggled: {
        var on = !checked
        if (shell) shell.mutateShellConfig(function(config) {
          if (!config.lock || typeof config.lock !== "object") config.lock = {}
          config.lock.clock = on
        })
      }
    }
  }
}
