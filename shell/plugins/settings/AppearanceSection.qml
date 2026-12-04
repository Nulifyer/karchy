import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "DisplaysModel.js" as DisplaysModel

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
  readonly property bool actionRunning: actionProc.running || layoutSetProc.running || installProc.running || backgroundSetProc.running || pickProc.running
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
    readBackground()
    if (!monitorsProc.running) monitorsProc.running = true
  }

  // The background as saved, read again after every change. A change that
  // ends while the last reading runs is read once more after it, so the page
  // never stays on what was there before.
  property bool backgroundReadAgain: false
  function readBackground() {
    if (backgroundProc.running || backgroundStatusProc.running) {
      backgroundReadAgain = true
      return
    }
    backgroundReadAgain = false
    backgroundProc.running = true
    backgroundStatusProc.running = true
  }
  function backgroundRead() {
    if (backgroundReadAgain && !backgroundProc.running && !backgroundStatusProc.running) Qt.callLater(readBackground)
  }

  // ---------------------------------------------------------- background
  //
  // As Windows' Personalize › Background (D-299): a picture, for every
  // display or one per display, or a slideshow of an album, through
  // karchy-settings-background (~/.config/karchy/background.json).
  property var background: ({ mode: "picture", displays: {}, album: "", every: 1800, shuffle: false, background: "" })
  property var monitors: []
  readonly property var shownMonitors: monitors.filter(function(m) { return m.enabled && String(m.mirrorOf || "none") === "none" })
  readonly property var monitorNumbers: DisplaysModel.numbers(shownMonitors)
  readonly property var orderedMonitors: shownMonitors.slice().sort(function(a, b) {
    return (root.monitorNumbers[a.name] || 0) - (root.monitorNumbers[b.name] || 0)
  })
  readonly property bool slideshow: background.mode === "slideshow"
  readonly property var everyChoices: [
    { value: "60", label: Commons.I18n.tn("common.minutes", 1).arg(Commons.I18n.formatNumber(1)) },
    { value: "600", label: Commons.I18n.tn("common.minutes", 10).arg(Commons.I18n.formatNumber(10)) },
    { value: "1800", label: Commons.I18n.tn("common.minutes", 30).arg(Commons.I18n.formatNumber(30)) },
    { value: "3600", label: Commons.I18n.tn("common.hours", 1).arg(Commons.I18n.formatNumber(1)) },
    { value: "21600", label: Commons.I18n.tn("common.hours", 6).arg(Commons.I18n.formatNumber(6)) },
    { value: "86400", label: Commons.I18n.tn("common.days", 1).arg(Commons.I18n.formatNumber(1)) }
  ]

  // A picture by its file's name without the ending, a folder by its name.
  function fileName(path) {
    return String(path || "").replace(/^.*\//, "").replace(/\.[A-Za-z0-9]+$/, "")
  }

  // Each change runs in turn, none dropped: a control's request waiting
  // behind another is replaced by its newer one, so what the page shows is
  // always what was saved. A control is busy while its own change waits or
  // runs. Choosing a display's picture or the album (a picker or a file
  // chooser, open as long as the person likes) runs beside them, one at a
  // time; karchy-settings-background takes the writes in turn.
  property var backgroundQueue: []
  property string backgroundRunning: ""
  property string backgroundPicking: ""
  // Why the last change was refused, as the command said it.
  property string backgroundError: ""

  function setBackground(key, args) {
    backgroundError = ""
    var queue = backgroundQueue.filter(function(request) { return request.key !== key })
    queue.push({ key: key, args: args })
    backgroundQueue = queue
    runNextBackground()
  }
  function runNextBackground() {
    if (backgroundSetProc.running || backgroundQueue.length === 0) return
    var next = backgroundQueue[0]
    backgroundQueue = backgroundQueue.slice(1)
    backgroundRunning = next.key
    backgroundSetProc.command = next.args
    backgroundSetProc.running = true
  }
  function backgroundBusy(key) {
    if (backgroundRunning === key) return true
    for (var i = 0; i < backgroundQueue.length; i++) if (backgroundQueue[i].key === key) return true
    return false
  }
  function pickBackground(key, args) {
    if (pickProc.running) return
    backgroundError = ""
    backgroundPicking = key
    pickProc.command = args
    pickProc.running = true
  }

  Process {
    id: backgroundStatusProc
    command: ["karchy-settings-background", "status"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: { try { root.background = JSON.parse(text) } catch (e) {} }
    }
    onExited: root.backgroundRead()
  }
  Process {
    id: monitorsProc
    command: ["karchy-settings-displays", "status"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: { try { root.monitors = JSON.parse(text).monitors || [] } catch (e) {} }
    }
  }
  Process {
    id: backgroundSetProc
    stderr: StdioCollector {
      waitForEnd: true
      onStreamFinished: if (text.trim() !== "") root.backgroundError = text.trim()
    }
    onExited: {
      root.backgroundRunning = ""
      root.refresh()
      root.runNextBackground()
    }
  }
  Process {
    id: pickProc
    stderr: StdioCollector {
      waitForEnd: true
      onStreamFinished: if (text.trim() !== "") root.backgroundError = text.trim()
    }
    onExited: {
      root.backgroundPicking = ""
      root.refresh()
    }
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
      root.installError = Commons.I18n.t("appearance.typeAddress")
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
        root.installError = said || Commons.I18n.t("appearance.installFailed")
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

  // A background chosen outside the page, by `karchy-settings-background`,
  // `karchy theme bg set` or Files' Set as background, shows at once
  // (D-323): its settings file and the link to the picture in use are each
  // replaced by a rename.
  FolderWatch {
    folders: [(Quickshell.env("XDG_CONFIG_HOME") || Quickshell.env("HOME") + "/.config") + "/karchy",
      Quickshell.env("HOME") + "/.local/state/karchy/current"]
    names: {
      var watched = {}
      watched[folders[0]] = ["background.json"]
      watched[folders[1]] = ["background"]
      return watched
    }
    onChanged: root.readBackground()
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
    onExited: root.backgroundRead()
  }

  PageHeader {
    title: Commons.I18n.t("appearance.title")
    explanation: Commons.I18n.t("appearance.explanation")
    ConfigFileLink { closes: root.settings; file: ".config/hypr/looknfeel.lua" }
    ConfigFileLink { closes: root.settings; file: ".config/karchy/shell.json" }
  }

  // Grouped as Windows' Personalization pages: the theme and background, then
  // the bar, then the windows, then the lock screen.
  Section {
    title: Commons.I18n.t("appearance.theme")

    GridLayout {
      Layout.fillWidth: true
      columns: root.wide ? 2 : 1
      columnSpacing: Style.spacing.xxl
      rowSpacing: Style.spacing.md

      // The value, then the button that opens its picker, as Security's rows.
      SettingsLabel { text: Commons.I18n.t("appearance.theme") }
      SettingValue {
        value: root.themeName
        elide: Text.ElideMiddle
        Button {
          focusable: true
          bordered: true
          text: Commons.I18n.t("appearance.change")
          accessibleName: Commons.I18n.t("appearance.changeTheme")
          onClicked: root.run("karchy-shell shell summon karchy.image-picker '{\"source\":\"themes\"}'")
        }
      }

      // A theme from its git address, as `karchy theme install` takes it.
      // Installed means applied: the Theme row above shows it, and the
      // picker lists it.
      SettingsLabel { text: Commons.I18n.t("appearance.installTheme"); Layout.alignment: Qt.AlignTop }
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
            Accessible.name: Commons.I18n.t("appearance.themeAddress")
            onTextEdited: { root.installError = ""; root.installedTheme = "" }
            onAccepted: root.installTheme()
          }
          Button {
            focusable: true
            bordered: true
            text: Commons.I18n.t("appearance.install")
            accessibleName: Commons.I18n.t("appearance.installName")
            busy: installProc.running
            onClicked: root.installTheme()
          }
        }
        FieldNote {
          error: root.installError
          hint: installProc.running ? Commons.I18n.t("appearance.installing")
            : root.installedTheme !== "" ? Commons.I18n.t("appearance.installed").arg(root.installedTheme)
            : Commons.I18n.t("appearance.themesFromAuthors")
        }
      }
    }
  }

  // The background, as Windows' Personalize › Background (D-299).
  Section {
    title: Commons.I18n.t("appearance.background")

    // A refused change, in the command's own words ("A display's own
    // background is a picture; …").
    InlineMessage {
      kind: "error"
      details: root.backgroundError
      dismissible: true
      onDismissed: root.backgroundError = ""
    }

    GridLayout {
      Layout.fillWidth: true
      columns: root.wide ? 2 : 1
      columnSpacing: Style.spacing.xxl
      rowSpacing: Style.spacing.md

      SettingsLabel { text: Commons.I18n.t("appearance.personalize") }
      ButtonGroup {
        options: [
          { value: "picture", label: Commons.I18n.t("appearance.picture") },
          { value: "slideshow", label: Commons.I18n.t("appearance.slideshow") }
        ]
        value: root.background.mode
        onChanged: function(value) { root.setBackground("mode", ["karchy-settings-background", "mode", value]) }
      }

      // A picture: for every display, and with several, each display's own.
      SettingsLabel { visible: !root.slideshow; text: root.orderedMonitors.length > 1 ? Commons.I18n.t("appearance.allDisplays") : Commons.I18n.t("appearance.picture") }
      SettingValue {
        visible: !root.slideshow
        value: root.backgroundName
        elide: Text.ElideMiddle
        Button {
          focusable: true
          bordered: true
          text: Commons.I18n.t("appearance.change")
          accessibleName: Commons.I18n.t("appearance.changeBackground")
          onClicked: root.run("background=$(karchy-theme-bg-switcher); [[ -n $background ]] && karchy-theme-bg-set \"$background\"")
        }
      }

    }

    // Each display's own picture, with several: "Same as all" until it has
    // one, and the way back to it beside Change….
    Repeater {
      model: !root.slideshow && root.orderedMonitors.length > 1 ? root.orderedMonitors : []

      delegate: GridLayout {
        id: displayRow
        required property var modelData
        readonly property string own: (root.background.displays || {})[modelData.key] || ""
        Layout.fillWidth: true
        columns: root.wide ? 2 : 1
        columnSpacing: Style.spacing.xxl
        rowSpacing: Style.spacing.md

        SettingsLabel {
          text: root.monitorNumbers[displayRow.modelData.name] + "  " + DisplaysModel.displayName(displayRow.modelData)
          elide: Text.ElideMiddle
        }
        SettingValue {
          value: displayRow.own !== "" ? root.fileName(displayRow.own) : Commons.I18n.t("appearance.sameAsAll")
          elide: Text.ElideMiddle
          Button {
            visible: displayRow.own !== ""
            focusable: true
            iconText: Icons.glyph("ui.undo")
            tooltipText: Commons.I18n.t("appearance.sameAsAllDisplays")
            busy: root.backgroundBusy("forget:" + displayRow.modelData.key)
            onClicked: root.setBackground("forget:" + displayRow.modelData.key, ["karchy-settings-background", "forget", displayRow.modelData.key])
          }
          Button {
            focusable: true
            bordered: true
            text: Commons.I18n.t("appearance.change")
            accessibleName: Commons.I18n.t("appearance.changeBackgroundOf").arg(DisplaysModel.displayName(displayRow.modelData))
            busy: root.backgroundPicking === "display:" + displayRow.modelData.key
            enabled: !pickProc.running || busy
            onClicked: root.pickBackground("display:" + displayRow.modelData.key, ["karchy-theme-bg-switcher", "--display", displayRow.modelData.key])
          }
        }
      }
    }

    GridLayout {
      visible: root.slideshow
      Layout.fillWidth: true
      columns: root.wide ? 2 : 1
      columnSpacing: Style.spacing.xxl
      rowSpacing: Style.spacing.md

      // The slideshow.
      SettingsLabel { visible: root.slideshow; text: Commons.I18n.t("appearance.album") }
      SettingValue {
        visible: root.slideshow
        value: root.background.album !== "" ? root.fileName(root.background.album) : Commons.I18n.t("appearance.themeBackgrounds")
        elide: Text.ElideMiddle
        Button {
          visible: root.background.album !== ""
          focusable: true
          iconText: Icons.glyph("ui.undo")
          tooltipText: Commons.I18n.t("appearance.useThemeBackgrounds")
          busy: root.backgroundBusy("album")
          onClicked: root.setBackground("album", ["karchy-settings-background", "album", "theme"])
        }
        Button {
          focusable: true
          bordered: true
          text: Commons.I18n.t("appearance.browse")
          accessibleName: Commons.I18n.t("appearance.chooseAlbum")
          busy: root.backgroundPicking === "album"
          enabled: !pickProc.running || busy
          onClicked: root.pickBackground("album", ["bash", "-c",
            'folder=$(karchy-file-choose --folders --title "$1" --folder "$(xdg-user-dir PICTURES 2>/dev/null || echo "$HOME")") && [[ -n $folder ]] && karchy-settings-background album "$folder"',
            "_", Commons.I18n.t("appearance.chooseAlbumTitle")])
        }
      }

      SettingsLabel { visible: root.slideshow; text: Commons.I18n.t("appearance.changeEvery") }
      Dropdown {
        visible: root.slideshow
        showLabel: false
        accessibleName: Commons.I18n.t("appearance.changeEvery")
        options: root.everyChoices
        value: String(root.background.every)
        busy: root.backgroundBusy("every")
        onChanged: function(value) {
          if (value !== String(root.background.every)) root.setBackground("every", ["karchy-settings-background", "every", value])
        }
      }
    }

    SettingRow {
      visible: root.slideshow
      label: Commons.I18n.t("appearance.shuffle")
      checked: root.background.shuffle === true
      busy: root.backgroundBusy("shuffle")
      onToggled: root.setBackground("shuffle", ["karchy-settings-background", "shuffle", checked ? "off" : "on"])
    }
  }

  // The bar, as Windows' Taskbar settings: one setting for every display's
  // bar, each set through `karchy bar`, which the bar on screen follows.
  Section {
    title: Commons.I18n.t("appearance.bar")

    GridLayout {
      Layout.fillWidth: true
      columns: root.wide ? 2 : 1
      columnSpacing: Style.spacing.xxl
      rowSpacing: Style.spacing.md

      SettingsLabel { text: Commons.I18n.t("appearance.position") }
      ButtonGroup {
        options: [
          { value: "top", label: Commons.I18n.t("appearance.top") },
          { value: "bottom", label: Commons.I18n.t("appearance.bottom") },
          { value: "left", label: Commons.I18n.t("appearance.left") },
          { value: "right", label: Commons.I18n.t("appearance.right") }
        ]
        value: root.barValue("position", "top")
        onChanged: function(value) { root.run("karchy-bar position " + value) }
      }

      SettingsLabel { text: Commons.I18n.t("appearance.size") }
      ButtonGroup {
        options: [
          { value: "small", label: Commons.I18n.t("appearance.small") },
          { value: "large", label: Commons.I18n.t("appearance.large") }
        ]
        value: root.barValue("size", "small")
        onChanged: function(value) { root.run("karchy-bar size " + value) }
      }

      SettingsLabel { text: Commons.I18n.t("appearance.style") }
      Row {
        spacing: Style.spacing.md

        ButtonGroup {
          anchors.verticalCenter: parent.verticalCenter
          options: [
            { value: "auto", label: Commons.I18n.t("appearance.auto") },
            { value: "floating", label: Commons.I18n.t("appearance.floating") },
            { value: "docked", label: Commons.I18n.t("appearance.docked") }
          ]
          value: root.barValue("style", "auto")
          onChanged: function(value) { root.run("karchy-bar style " + value) }
        }

        InfoTip {
          anchors.verticalCenter: parent.verticalCenter
          subject: Commons.I18n.t("appearance.style")
          text: Commons.I18n.t("appearance.styleTip")
        }
      }

      SettingsLabel { text: Commons.I18n.t("appearance.background") }
      ButtonGroup {
        options: [
          { value: "none", label: Commons.I18n.t("appearance.clear") },
          { value: "glassy", label: Commons.I18n.t("appearance.glassy") },
          { value: "opaque", label: Commons.I18n.t("appearance.opaque") }
        ]
        value: root.barValue("background", "opaque")
        onChanged: function(value) { root.run("karchy-bar background " + value) }
      }
    }
  }

  Section {
    title: Commons.I18n.t("appearance.desktop")

    GridLayout {
      Layout.fillWidth: true
      columns: root.wide ? 2 : 1
      columnSpacing: Style.spacing.xxl
      rowSpacing: Style.spacing.md

      SettingsLabel { text: Commons.I18n.t("appearance.workspaceLayout") }
      Row {
        spacing: Style.spacing.md

        ButtonGroup {
          anchors.verticalCenter: parent.verticalCenter
          // Scrolling is offered only while it is the layout in use (set from a
          // terminal), so the choice shown is never missing.
          options: [
            { value: "dwindle", label: Commons.I18n.t("appearance.tiling") },
            { value: "floating", label: Commons.I18n.t("appearance.floating") }
          ].concat(root.workspaceLayout === "scrolling" ? [{ value: "scrolling", label: Commons.I18n.t("appearance.scrolling") }] : [])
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
          subject: Commons.I18n.t("appearance.workspaceLayout")
          text: Commons.I18n.t("appearance.workspaceLayoutTip")
        }
      }
    }
  }

  Section {
    title: Commons.I18n.t("appearance.lockScreen")

    SettingRow {
      readonly property var shell: root.settings ? root.settings.shell : null
      label: Commons.I18n.t("appearance.showTimeDate")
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
