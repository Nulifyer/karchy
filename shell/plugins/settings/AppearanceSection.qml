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
  readonly property bool actionRunning: actionProc.running || layoutSetProc.running || installProc.running
  // Labels beside their controls where the page has room, above them where
  // it is narrow (the window is a tile).
  readonly property bool wide: width >= Style.spacing.formWide

  // The bar's settings as the shell has them (shell.json over karchy's
  // defaults), so a change made on the bar itself shows here too. A
  // background from before there were three says transparent instead.
  function barValue(key, fallback) {
    var shell = root.settings ? root.settings.shell : null
    var bar = shell && shell.shellConfig && shell.shellConfig.bar ? shell.shellConfig.bar : null
    if (!bar) return fallback
    if (key === "background" && !bar.background && bar.transparent === true) return "none"
    return bar[key] ? String(bar[key]) : fallback
  }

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

  // Install a theme: karchy-theme-install --batch clones the address, applies
  // the theme and prints its name, or prints why not; it never asks for a
  // password, so a private repository is refused rather than left waiting.
  // The address stays in the field until the theme is installed.
  property string installError: ""
  property string installedTheme: ""
  function installTheme() {
    var address = themeAddress.text.trim()
    if (installProc.running) return
    if (address === "") {
      root.installError = "Type the git address of the theme's repository."
      return
    }
    root.installError = ""
    root.installedTheme = ""
    installProc.command = ["karchy-theme-install", "--batch", address]
    installProc.running = true
  }
  Process {
    id: installProc
    stdout: StdioCollector { id: installOut; waitForEnd: true }
    onExited: function(exitCode) {
      var said = installOut.text.trim().split("\n").pop()
      if (exitCode === 0) {
        root.installedTheme = said
        themeAddress.text = ""
      } else {
        root.installError = said || "Couldn't install the theme."
      }
    }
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

  PageHeader {
    title: "Appearance"
    explanation: "Fonts and the text size are under Fonts; monitor scale is under Displays. In VS Code, pick the color theme \"Karchy\" once and it follows every theme. Gaps, borders and animations of your own go in looknfeel.lua; bar and shell options are in shell.json."
    ConfigFileLink { closes: root.settings; file: ".config/hypr/looknfeel.lua" }
    ConfigFileLink { closes: root.settings; file: ".config/karchy/shell.json" }
  }

  // Grouped as Windows' Personalization pages: the theme and background, then
  // the bar, then the windows, then the lock screen.
  Section {
    title: "Theme"

    GridLayout {
      Layout.fillWidth: true
      columns: root.wide ? 2 : 1
      columnSpacing: Style.spacing.xxl
      rowSpacing: Style.spacing.md

      // The value, then the button that opens its picker, as Security's rows.
      SettingsLabel { text: "Theme" }
      SettingValue {
        value: root.themeName
        elide: Text.ElideMiddle
        Button {
          focusable: true
          bordered: true
          text: "Change…"
          accessibleName: "Change the theme"
          onClicked: root.run("karchy-shell shell summon karchy.image-picker '{\"source\":\"themes\"}'")
        }
      }

      SettingsLabel { text: "Background" }
      SettingValue {
        value: root.backgroundName
        elide: Text.ElideMiddle
        Button {
          focusable: true
          bordered: true
          text: "Change…"
          accessibleName: "Change the background"
          onClicked: root.run("background=$(karchy-theme-bg-switcher); [[ -n $background ]] && karchy-theme-bg-set \"$background\"")
        }
      }

      // A theme from its git address, as `karchy theme install` takes it.
      // Installed means applied: the Theme row above shows it, and the
      // picker lists it.
      SettingsLabel { text: "Install a theme"; Layout.alignment: Qt.AlignTop }
      ColumnLayout {
        Layout.fillWidth: true
        spacing: Style.spacing.xs
        RowLayout {
          Layout.fillWidth: true
          spacing: Style.spacing.controlGap
          TextField {
            id: themeAddress
            Layout.fillWidth: true
            readOnly: installProc.running
            placeholderText: "https://github.com/someone/omarchy-name-theme"
            Accessible.name: "Theme's git address"
            onTextEdited: { root.installError = ""; root.installedTheme = "" }
            onAccepted: root.installTheme()
          }
          Button {
            focusable: true
            bordered: true
            text: "Install"
            accessibleName: "Install the theme"
            busy: installProc.running
            onClicked: root.installTheme()
          }
        }
        FieldNote {
          error: root.installError
          hint: installProc.running ? "Downloading and applying the theme…"
            : root.installedTheme !== "" ? "Installed " + root.installedTheme + "."
            : "Themes come from their authors, not from karchy."
        }
      }
    }
  }

  // The bar, as Windows' Taskbar settings: one setting for every display's
  // bar, each set through `karchy bar`, which the bar on screen follows.
  Section {
    title: "Bar"

    GridLayout {
      Layout.fillWidth: true
      columns: root.wide ? 2 : 1
      columnSpacing: Style.spacing.xxl
      rowSpacing: Style.spacing.md

      SettingsLabel { text: "Position" }
      ButtonGroup {
        options: [
          { value: "top", label: "Top" },
          { value: "bottom", label: "Bottom" },
          { value: "left", label: "Left" },
          { value: "right", label: "Right" }
        ]
        value: root.barValue("position", "top")
        onChanged: function(value) { root.run("karchy-bar position " + value) }
      }

      SettingsLabel { text: "Size" }
      ButtonGroup {
        options: [
          { value: "small", label: "Small" },
          { value: "large", label: "Large" }
        ]
        value: root.barValue("size", "small")
        onChanged: function(value) { root.run("karchy-bar size " + value) }
      }

      SettingsLabel { text: "Style" }
      Row {
        spacing: Style.spacing.md

        ButtonGroup {
          anchors.verticalCenter: parent.verticalCenter
          options: [
            { value: "auto", label: "Auto" },
            { value: "floating", label: "Floating" },
            { value: "docked", label: "Docked" }
          ]
          value: root.barValue("style", "auto")
          onChanged: function(value) { root.run("karchy-bar style " + value) }
        }

        InfoTip {
          anchors.verticalCenter: parent.verticalCenter
          subject: "Style"
          text: "Auto docks the bar while a window is maximized."
        }
      }

      SettingsLabel { text: "Background" }
      ButtonGroup {
        options: [
          { value: "none", label: "Clear" },
          { value: "glassy", label: "Glassy" },
          { value: "opaque", label: "Opaque" }
        ]
        value: root.barValue("background", "opaque")
        onChanged: function(value) { root.run("karchy-bar background " + value) }
      }
    }

    // Windows' "Automatically hide the taskbar" (D-298).
    SettingRow {
      label: "Automatically hide the bar"
      checked: root.barValue("autohide", "false") === "true"
      busy: actionProc.running
      onToggled: root.run("karchy-bar autohide " + (checked ? "off" : "on"))
    }
  }

  Section {
    title: "Desktop"

    GridLayout {
      Layout.fillWidth: true
      columns: root.wide ? 2 : 1
      columnSpacing: Style.spacing.xxl
      rowSpacing: Style.spacing.md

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
          text: "Applies to every workspace."
        }
      }
    }
  }

  Section {
    title: "Lock screen"

    SettingRow {
      readonly property var shell: root.settings ? root.settings.shell : null
      label: "Show the time and date"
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
