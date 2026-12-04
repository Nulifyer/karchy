import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// Settings › Accessibility (D-341), in the order of Windows' Accessibility
// pages: text size, visual effects, the mouse pointer, the magnifier and the
// contrast themes, then the keyboard. Everything but the text size goes
// through karchy-settings-accessibility; the text size is the slider of
// Settings › Fonts.
ColumnLayout {
  id: root
  spacing: Style.spacing.xxl

  // The Settings window (set by its Loader): the link at the page's end.
  property var settings: null
  // A change of this page's still running: Settings keeps the page while it
  // does (D-192), so leaving the page or closing the window doesn't cut it off.
  readonly property bool actionRunning: setProc.running || queue.length > 0 || textSize.running
  readonly property bool wide: width >= Style.spacing.formWide

  // `karchy-settings-accessibility status`.
  property var values: ({})
  // Why the last change was refused, as the command said it.
  property string error: ""

  // The level the magnifier turns on at, as stops of a slider; any percentage
  // from 105 to 1000 can be set from a terminal.
  readonly property var zoomStops: [125, 150, 175, 200, 250, 300, 400, 500, 600, 800, 1000]
  readonly property var zoomIncrements: [5, 10, 25, 50, 100, 150, 200, 400]

  function value(setting, fallback) {
    var v = chosen[setting] !== undefined ? chosen[setting] : values[setting]
    return v === undefined || v === null ? fallback : v
  }

  function nearestZoomStop(percent) {
    var best = 0
    for (var i = 1; i < zoomStops.length; i++)
      if (Math.abs(zoomStops[i] - percent) < Math.abs(zoomStops[best] - percent)) best = i
    return best
  }

  // Each change runs in turn, none dropped: a setting's request waiting
  // behind another is replaced by its newer one. `chosen` is what a control
  // shows until the command has answered, so a slider stays where it was put.
  property var queue: []
  property string running: ""
  property var chosen: ({})

  function change(setting, args, shown) {
    root.error = ""
    if (shown !== undefined) {
      var c = Object.assign({}, chosen)
      c[setting] = shown
      chosen = c
    }
    var waiting = queue.filter(function(request) { return request.setting !== setting })
    waiting.push({ setting: setting, args: args })
    queue = waiting
    runNext()
  }
  function set(setting, wanted) { change(setting, ["set", setting, String(wanted)], wanted) }
  function runNext() {
    if (setProc.running || queue.length === 0) return
    var next = queue[0]
    queue = queue.slice(1)
    running = next.setting
    setProc.command = ["karchy-settings-accessibility"].concat(next.args)
    setProc.running = true
  }
  function busy(setting) {
    if (running === setting) return true
    for (var i = 0; i < queue.length; i++) if (queue[i].setting === setting) return true
    return false
  }

  function load(text) {
    try {
      root.values = JSON.parse(text).values || {}
      // The command has answered for everything asked of it.
      if (queue.length === 0) root.chosen = ({})
    } catch (e) {}
  }

  function refresh() {
    if (!setProc.running && !statusProc.running) statusProc.running = true
    if (!keysProc.running) keysProc.running = true
  }

  Component.onCompleted: refresh()

  Process {
    id: statusProc
    command: ["karchy-settings-accessibility", "status"]
    stdout: StdioCollector { waitForEnd: true; onStreamFinished: root.load(text) }
  }

  Process {
    id: setProc
    stdout: StdioCollector { waitForEnd: true; onStreamFinished: if (text.trim() !== "") root.load(text) }
    stderr: StdioCollector { waitForEnd: true; onStreamFinished: root.error = text.trim() }
    onExited: function(exitCode) {
      root.running = ""
      // Refused: the controls show what is so again.
      if (exitCode !== 0 && root.queue.length === 0) { root.chosen = ({}); statusProc.running = true }
      root.runNext()
    }
  }

  // What changes behind the page shows at once: the magnifier's keys (its
  // zoom, published by Hyprland's Lua), a theme chosen elsewhere, and
  // `karchy-settings-accessibility` in a terminal.
  FolderWatch {
    folders: [Quickshell.env("XDG_RUNTIME_DIR") || "/tmp",
      Quickshell.env("HOME") + "/.local/state/karchy/current",
      (Quickshell.env("XDG_CONFIG_HOME") || Quickshell.env("HOME") + "/.config") + "/karchy"]
    names: {
      var watched = {}
      watched[folders[0]] = ["karchy-magnifier"]
      watched[folders[1]] = ["theme.name"]
      watched[folders[2]] = ["accessibility.json"]
      return watched
    }
    onChanged: root.refresh()
  }

  // The magnifier's keys as they are bound now, for the (i) beside its name:
  // they can be changed in Settings › Keybindings.
  property var magnifierKeys: ({ "in": "Super + Ctrl + =", "out": "Super + Ctrl + -", "off": "Super + Ctrl + Escape" })
  Process {
    id: keysProc
    command: ["karchy-settings-keybindings", "list", "--json"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var names = { "Magnifier zoom in": "in", "Magnifier zoom out": "out", "Magnifier off": "off" } // i18n: ignore (the bindings' names)
        var keys = ({})
        try {
          var rows = JSON.parse(text).rows || []
          for (var i = 0; i < rows.length; i++) {
            var which = names[rows[i].action]
            if (which && !keys[which] && rows[i].state !== "removed" && rows[i].labels && rows[i].labels.length > 0)
              keys[which] = rows[i].labels.join(" + ")
          }
          root.magnifierKeys = keys
        } catch (e) {}
      }
    }
  }
  readonly property string magnifierKeysText: {
    var parts = []
    if (magnifierKeys["in"]) parts.push(Commons.I18n.t("accessibility.keyZoomIn").arg(magnifierKeys["in"]))
    if (magnifierKeys["out"]) parts.push(Commons.I18n.t("accessibility.keyZoomOut").arg(magnifierKeys["out"]))
    if (magnifierKeys["off"]) parts.push(Commons.I18n.t("accessibility.keyOff").arg(magnifierKeys["off"]))
    parts.push(Commons.I18n.t("accessibility.keysWhere"))
    return parts.join(" ")
  }

  PageHeader {
    title: Commons.I18n.t("accessibility.title")
    explanation: Commons.I18n.t("accessibility.ownLines")
    ConfigFileLink { closes: root.settings; file: ".config/hypr/looknfeel.lua" }
  }

  InlineMessage {
    kind: "error"
    text: root.error !== "" ? Commons.I18n.t("accessibility.failed") : ""
    details: root.error
    dismissible: true
    onDismissed: root.error = ""
  }

  Section {
    title: Commons.I18n.t("accessibility.textSize")

    GridLayout {
      Layout.fillWidth: true
      columns: root.wide ? 2 : 1
      columnSpacing: Style.spacing.xxl
      rowSpacing: Style.spacing.md

      // One size for the whole desktop, as Windows has one: the shell, apps
      // and terminals. A display's own size is its scale, under Displays.
      SettingsLabel { text: Commons.I18n.t("accessibility.textSize") }
      TextSizeSlider { id: textSize }
    }
  }

  Section {
    title: Commons.I18n.t("accessibility.visualEffects")

    SettingRow {
      label: Commons.I18n.t("accessibility.transparency")
      info: Commons.I18n.t("accessibility.transparencyInfo")
      checked: root.value("transparency", true) === true
      busy: root.busy("transparency")
      onToggled: root.set("transparency", !checked)
    }
    SettingRow {
      label: Commons.I18n.t("accessibility.animations")
      checked: root.value("animations", true) === true
      busy: root.busy("animations")
      onToggled: root.set("animations", !checked)
    }
  }

  Section {
    title: Commons.I18n.t("accessibility.pointer")

    GridLayout {
      Layout.fillWidth: true
      columns: root.wide ? 2 : 1
      columnSpacing: Style.spacing.xxl
      rowSpacing: Style.spacing.md

      // Windows' fifteen sizes: each step half of the smallest again. The
      // size shows while it is dragged and is set when the slider is let go
      // and at each key step.
      RowLayout {
        Layout.preferredWidth: Style.spacing.formLabelWidth
        Layout.maximumWidth: root.wide ? Style.spacing.formLabelWidth : -1
        spacing: Style.spacing.sm
        SettingsLabel { Layout.preferredWidth: implicitWidth; text: Commons.I18n.t("accessibility.pointerSize") }
        InfoTip {
          Layout.alignment: Qt.AlignVCenter
          subject: Commons.I18n.t("accessibility.pointerSizeName")
          text: Commons.I18n.t("accessibility.pointerRestart")
        }
        Item { Layout.fillWidth: true }
      }
      PageSlider {
        id: pointerSlider
        // A drag lands on a step; a size between two, set from a terminal,
        // shows as it is.
        function stepped(v) { return minimum + Math.round((v - minimum) / step) * step }
        readonly property int px: pointerSlider.dragging
          ? pointerSlider.stepped(pointerSlider.liveValue) : Number(root.value("pointerSize", 24))

        accessibleName: Commons.I18n.tn("accessibility.pointerSizeValue", pointerSlider.px).arg(Commons.I18n.formatNumber(pointerSlider.px))
        minimum: 24
        maximum: 192
        step: 12
        integer: true
        value: Number(root.value("pointerSize", 24))
        onReleased: function(v) { root.set("pointerSize", pointerSlider.stepped(v)) }
        valueText: pointerSlider.px + " px"
      }
    }
  }

  // The magnifier, as Windows': a switch, the level it turns on at and how
  // far a key press zooms. Its zoom follows the keys while the page is open.
  Section {
    title: Commons.I18n.t("accessibility.magnifier")
    info: root.magnifierKeysText
    subtitle: root.values.magnifier === true && root.values.zoom !== root.value("zoomLevel", 200)
      ? Commons.I18n.t("accessibility.nowAt").arg(Commons.I18n.formatNumber(root.values.zoom)) : ""

    SettingRow {
      label: Commons.I18n.t("accessibility.magnifier")
      checked: root.values.magnifier === true
      busy: root.busy("magnifier")
      onToggled: root.change("magnifier", ["magnifier", checked ? "off" : "on"])
    }

    GridLayout {
      Layout.fillWidth: true
      columns: root.wide ? 2 : 1
      columnSpacing: Style.spacing.xxl
      rowSpacing: Style.spacing.md

      SettingsLabel { text: Commons.I18n.t("accessibility.zoomLevel") }
      PageSlider {
        id: zoomSlider
        readonly property int percent: zoomSlider.dragging
          ? root.zoomStops[Math.round(zoomSlider.liveValue)] : Number(root.value("zoomLevel", 200))

        accessibleName: Commons.I18n.t("accessibility.zoomLevelValue").arg(Commons.I18n.formatNumber(zoomSlider.percent))
        minimum: 0
        maximum: root.zoomStops.length - 1
        step: 1
        integer: true
        tickCount: root.zoomStops.length
        value: root.nearestZoomStop(Number(root.value("zoomLevel", 200)))
        onReleased: function(v) { root.set("zoomLevel", root.zoomStops[Math.round(v)]) }
        valueText: zoomSlider.percent + "%"
      }

      SettingsLabel { text: Commons.I18n.t("accessibility.zoomIncrement") }
      Dropdown {
        Layout.fillWidth: true
        showLabel: false
        accessibleName: Commons.I18n.t("accessibility.zoomIncrement")
        options: root.zoomIncrements.map(function(percent) { return { value: String(percent), label: percent + "%" } })
        value: String(root.value("zoomIncrement", 100))
        busy: root.busy("zoomIncrement")
        onChanged: function(wanted) {
          if (wanted !== String(root.value("zoomIncrement", 100))) root.set("zoomIncrement", Number(wanted))
        }
      }
    }
  }

  // A contrast theme is a theme like any other (Appearance lists both); None
  // brings back the theme in use before it.
  Section {
    title: Commons.I18n.t("accessibility.contrastThemes")

    GridLayout {
      Layout.fillWidth: true
      columns: root.wide ? 2 : 1
      columnSpacing: Style.spacing.xxl
      rowSpacing: Style.spacing.md

      SettingsLabel { text: Commons.I18n.t("accessibility.contrastTheme") }
      RowLayout {
        spacing: Style.spacing.md
        ButtonGroup {
          accessibleName: Commons.I18n.t("accessibility.contrastTheme")
          options: [
            { value: "none", label: Commons.I18n.t("accessibility.none") },
            { value: "dark", label: Commons.I18n.t("accessibility.dark") },
            { value: "light", label: Commons.I18n.t("accessibility.light") }
          ]
          value: String(root.value("contrast", "none"))
          onChanged: function(wanted) {
            if (wanted !== String(root.value("contrast", "none"))) root.set("contrast", wanted)
          }
        }
        Spinner {
          Layout.alignment: Qt.AlignVCenter
          running: root.busy("contrast")
          visible: running
        }
        Item { Layout.fillWidth: true }
      }
    }
  }

  // What Windows keeps under Keyboard and karchy has on other pages.
  Section {
    title: Commons.I18n.t("accessibility.keyboard")

    GridLayout {
      Layout.fillWidth: true
      columns: root.wide ? 2 : 1
      columnSpacing: Style.spacing.xxl
      rowSpacing: Style.spacing.md

      SettingsLabel { text: Commons.I18n.t("accessibility.keyRepeat") }
      Button {
        focusable: true
        bordered: true
        text: Commons.I18n.t("accessibility.openInput")
        accessibleName: Commons.I18n.t("accessibility.openInputName")
        onClicked: if (root.settings) root.settings.open(JSON.stringify({ section: "input", item: "key-repeat-rate" }))
      }
    }
  }
}
