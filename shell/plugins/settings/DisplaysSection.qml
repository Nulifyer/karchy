import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "../panels/monitor/Model.js" as MonitorModel
import "DisplaysModel.js" as DisplaysModel

// Settings › Displays, laid out as Windows' Display page (D-236): the
// arrangement, where a click selects a display and a drag moves it; then every
// setting of the selected display, none behind a click: main display,
// mirroring, brightness, color mode and depth, HDR's SDR levels, scale,
// resolution, orientation, refresh rate and variable refresh. Saved per
// physical monitor by karchy-settings-displays, except the brightness, which
// the monitor or the backlight keeps (DisplayBrightness). Last, the night
// light for every monitor (karchy-settings-nightlight).
ColumnLayout {
  id: root
  spacing: Style.spacing.xxl

  // The Settings window, for its confirm dialog (set by its Loader).
  property var settings: null
  // A change of this page's still running: Settings keeps the page while it
  // does (D-192), so leaving the page or closing the window doesn't cut it off.
  readonly property bool actionRunning: setProc.running || nightProc.running
  property var monitors: []
  property string error: ""
  // The display whose settings show, by connector: the one picked, else the
  // main display.
  property string selectedName: ""
  readonly property string mainName: DisplaysModel.mainName(root.monitors)
  readonly property var numbers: DisplaysModel.numbers(root.monitors)
  readonly property var selected: {
    var wanted = root.selectedName !== "" ? root.selectedName : root.mainName
    var first = null
    for (var i = 0; i < root.monitors.length; i++) {
      if (root.monitors[i].name === wanted) return root.monitors[i]
      if (!first) first = root.monitors[i]
    }
    return first
  }
  // The monitors in the order of their numbers.
  readonly property var ordered: root.monitors.slice().sort(function(a, b) {
    return (root.numbers[a.name] || 99) - (root.numbers[b.name] || 99)
  })
  // A monitor's name for the page: "2  LG HDR WQHD".
  function label(monitor) { return root.numbers[monitor.name] + "  " + DisplaysModel.displayName(monitor) }
  readonly property var scalePresets: MonitorModel.SCALE_PRESETS
  // Labels beside the controls when there is room, above them when not.
  readonly property bool wide: width >= Style.spacing.formWide

  // The setting being changed, as "<monitor> <setting>": the control that
  // asked is the one that is busy.
  readonly property string applying: setProc.running && setProc.command.length > 3 && setProc.command[1] === "set"
    ? setProc.command[2] + " " + setProc.command[3] : ""

  function apply(args) {
    root.error = ""
    setProc.command = ["karchy-settings-displays"].concat(args)
    setProc.running = true
  }

  // What undoes the change in flight, asked about once it has applied.
  property var undoArgs: null
  // The slider that had the keyboard when its change was sent, as
  // "<monitor> <setting>"; "" for none.
  property string sliderFocus: ""
  // A slider's level on its way to Hyprland, by the same name: what the
  // slider shows until the monitor has it, so key steps count from where the
  // slider stands. `levelPending` is the newest one not handed over, while
  // the change before it is still being applied.
  property var levelChosen: ({})
  property var levelPending: null

  function setLevel(monitor, setting, value) {
    var chosen = Object.assign({}, root.levelChosen)
    chosen[monitor + " " + setting] = value
    root.levelChosen = chosen
    root.levelPending = ["set", monitor, setting, String(value)]
    root.sendLevel()
  }

  function sendLevel() {
    if (setProc.running || !root.levelPending) return
    var args = root.levelPending
    root.levelPending = null
    root.apply(args)
  }

  // Resolution, refresh rate, scale and rotation can leave a screen unusable,
  // so each is undone after 15 seconds unless kept. The undo puts back what
  // was saved for the monitor, or forgets it if nothing was.
  // The change being asked about, in words: "1.6x scale".
  property string changeWords: ""
  function describeChange(setting, value) {
    var v = String(value)
    switch (setting) {
    case "scale": return v === "auto" ? Commons.I18n.t("displays.changeAutoScale") : Commons.I18n.t("displays.changeScale").arg(Commons.I18n.formatNumber(Number(v)))
    case "mode": {
      var parts = v.split("@")
      return parts.length > 1 ? Commons.I18n.t("displays.changeMode").arg(parts[0].replace("x", "×")).arg(Commons.I18n.formatNumber(Math.round(Number(parts[1]) * 100) / 100)) : parts[0].replace("x", "×")
    }
    case "transform": return [Commons.I18n.t("displays.changeLandscape"), Commons.I18n.t("displays.changePortrait"), Commons.I18n.t("displays.changeLandscapeFlipped"), Commons.I18n.t("displays.changePortraitFlipped")][Number(v) % 4] || Commons.I18n.t("displays.changeOrientation")
    case "vrr": return v === "0" ? Commons.I18n.t("displays.changeVrrOff") : v === "1" ? Commons.I18n.t("displays.changeVrrAlways") : Commons.I18n.t("displays.changeVrrFullscreen")
    }
    return Commons.I18n.t("displays.changeSettings")
  }

  function applyAndAsk(monitor, setting, value, fallback) {
    root.changeWords = root.describeChange(setting, value)
    root.undoArgs = monitor.saved === null
      ? ["forget", monitor.name]
      : ["set", monitor.name, setting, String(root.savedValue(monitor, setting, fallback))]
    root.apply(["set", monitor.name, setting, String(value)])
  }

  function askToKeep() {
    var undo = root.undoArgs
    root.undoArgs = null
    if (!undo || !root.settings) return
    var words = root.changeWords
    root.settings.askToKeep(function(n) {
      return Commons.I18n.fill(Commons.I18n.tn("displays.keepAsk", n), [words, Commons.I18n.formatNumber(n)])
    }, Commons.I18n.t("displays.keep"), Commons.I18n.t("displays.goBack"), 15, function() {
      // Detached: closing Settings also undoes, and unloads this page with
      // its processes; the page reloads from Hyprland's monitor event.
      Quickshell.execDetached(["karchy-settings-displays"].concat(undo))
    })
  }

  function load(text) {
    try {
      root.monitors = JSON.parse(text).monitors || []
    } catch (e) {
      root.monitors = []
    }
    // A level the monitor has now is no longer on its way.
    var chosen = {}, left = 0
    for (var i = 0; i < root.monitors.length; i++) {
      var monitor = root.monitors[i]
      for (var setting in (monitor.saved || {})) {
        var id = monitor.name + " " + setting
        if (root.levelChosen[id] !== undefined && Number(monitor.saved[setting]) !== root.levelChosen[id]) {
          chosen[id] = root.levelChosen[id]
          left++
        }
      }
    }
    if (left > 0 || Object.keys(root.levelChosen).length > 0) root.levelChosen = chosen
  }

  function resolution(mode) { return String(mode).split("@")[0] }

  // The modes the monitor offers, and the one it runs when that is a custom
  // one (set in monitors.lua, or by a virtual machine's window): the
  // dropdowns then show it instead of standing empty.
  function modesOf(monitor) {
    var res = monitor.width + "x" + monitor.height
    for (var i = 0; i < monitor.modes.length; i++)
      if (resolution(monitor.modes[i]) === res) return monitor.modes
    return monitor.modes.concat([res + "@" + Number(monitor.refreshRate).toFixed(2)])
  }

  function resolutions(monitor) {
    var seen = {}
    var out = []
    var modes = modesOf(monitor)
    for (var i = 0; i < modes.length; i++) {
      var res = resolution(modes[i])
      if (!seen[res]) { seen[res] = true; out.push(res) }
    }
    out.sort(function(a, b) {
      var pa = a.split("x"), pb = b.split("x")
      return (pb[0] * pb[1]) - (pa[0] * pa[1])
    })
    return out
  }

  function rates(monitor, res) {
    return modesOf(monitor)
      .filter(function(m) { return resolution(m) === res })
      .map(function(m) { return { value: m, label: Commons.I18n.t("displays.hz").arg(Commons.I18n.formatNumber(Number(m.split("@")[1]), 2)) } })
  }

  // Of a resolution's modes, the one whose refresh rate is nearest the rate
  // the monitor runs now, so a new resolution keeps its refresh rate.
  function nearestRate(choices, rate) {
    var best = choices[0]
    for (var i = 1; i < choices.length; i++) {
      if (Math.abs(Number(choices[i].value.split("@")[1]) - rate) < Math.abs(Number(best.value.split("@")[1]) - rate)) best = choices[i]
    }
    return best.value
  }

  // The offered mode closest to what the monitor runs now.
  function currentMode(monitor) {
    var res = monitor.width + "x" + monitor.height
    var best = "", bestDistance = 1e9
    var modes = modesOf(monitor)
    for (var i = 0; i < modes.length; i++) {
      if (resolution(modes[i]) !== res) continue
      var d = Math.abs(Number(modes[i].split("@")[1]) - monitor.refreshRate)
      if (d < bestDistance) { bestDistance = d; best = modes[i] }
    }
    return best
  }

  function savedValue(monitor, key, fallback) {
    return monitor.saved && monitor.saved[key] !== undefined ? monitor.saved[key] : fallback
  }

  function refresh() {
    if (!setProc.running) statusProc.running = true
  }

  // ---- Night light: what karchy-settings-nightlight reports.
  property var night: ({ installed: true, on: false, schedule: false, from: "20:00", to: "07:00", temperature: 4000, until: "", userConfig: false })
  // Counts the answers, so the time fields take the saved (and tidied) value
  // after a change and keep what was typed after a refusal.
  property int nightRevision: 0
  property string nightError: ""
  property string nightErrorSetting: ""
  // The warmth being dragged, in kelvin; 0 while none is.
  property int nightPreview: 0
  // A warmth to save once the preview in flight has been shown; 0 for none.
  property int nightSaveAfterPreview: 0
  // The warmth being saved, so the slider shows it at once and further steps
  // count from it; 0 once the command has answered with it.
  property int nightWarmthPending: 0
  readonly property int nightWarmth: nightWarmthPending > 0 ? nightWarmthPending : night.temperature
  // Left is barely tinted, right is warmest.
  readonly property int nightCoolest: 6000
  readonly property int nightWarmest: 2500
  readonly property int nightStep: 100

  function loadNight(text) {
    try {
      var status = JSON.parse(text)
      if (!status || typeof status !== "object") return
      root.night = status
      root.nightRevision++
      if (status.temperature === root.nightWarmthPending) root.nightWarmthPending = 0
    } catch (e) {
    }
  }

  // One change at a time; the newest one made meanwhile runs next.
  property var nightQueued: null
  // What the change in flight changes ("power", "schedule", "from", …): the
  // control that asked is the one that is busy.
  readonly property string nightActing: !nightProc.running || nightProc.command.length < 2 ? ""
    : nightProc.command[1] === "set" ? String(nightProc.command[2] || "") : "power"

  function setNight(args) {
    if (nightProc.running) {
      root.nightQueued = args
      return
    }
    root.nightError = ""
    // A time's refusal goes under that time's field.
    root.nightErrorSetting = args[0] === "set" && (args[1] === "from" || args[1] === "to") ? args[1] : ""
    nightProc.command = ["karchy-settings-nightlight"].concat(args)
    nightProc.running = true
  }

  // Shows a warmth while the slider moves. One command at a time; a newer
  // position replaces one still waiting.
  function previewNight(kelvin) {
    root.nightPreview = kelvin
    if (nightPreviewProc.running) return
    nightPreviewProc.shown = kelvin
    nightPreviewProc.command = ["karchy-settings-nightlight", "preview", String(kelvin)]
    nightPreviewProc.running = true
  }

  // Saves the warmth, which also puts back what should be showing (nothing,
  // if the night light is off). Waits for a preview in flight, so that one
  // can't land after the save and stay on screen.
  function saveNightWarmth(kelvin) {
    root.nightPreview = 0
    root.nightWarmthPending = kelvin
    if (nightPreviewProc.running) root.nightSaveAfterPreview = kelvin
    else root.setNight(["set", "temperature", String(kelvin)])
  }

  // With hours set, the card also says when the night light next changes.
  function nightSummary() {
    if (root.night.until === "") return ""
    return (root.night.on ? Commons.I18n.t("displays.onUntil") : Commons.I18n.t("displays.offUntil")).arg(root.night.until)
  }

  // Milliseconds until the schedule next changes the night light, a moment
  // past it so the change has happened.
  function nightChangeDelay(time) {
    var parts = String(time).split(":")
    var now = new Date()
    var at = new Date(now.getFullYear(), now.getMonth(), now.getDate(), Number(parts[0]) || 0, Number(parts[1]) || 0, 3)
    if (at <= now) at.setDate(at.getDate() + 1)
    return at - now
  }

  // An open page shows the schedule's change when it happens.
  Timer {
    interval: root.nightChangeDelay(root.night.until)
    running: root.night.until !== ""
    onTriggered: nightStatusProc.running = true
  }

  Component.onCompleted: {
    refresh()
    nightStatusProc.running = true
  }

  Process {
    id: nightStatusProc
    command: ["karchy-settings-nightlight", "status"]
    stdout: StdioCollector { waitForEnd: true; onStreamFinished: root.loadNight(text) }
  }

  Process {
    id: nightProc
    stdout: StdioCollector { waitForEnd: true; onStreamFinished: if (text.trim() !== "") root.loadNight(text) }
    stderr: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        root.nightError = text.trim()
        // Refused: the slider goes back to the saved warmth.
        if (root.nightError !== "") root.nightWarmthPending = 0
      }
    }
    // The next change starts once this one has stopped, as the display
    // panel queues its brightness.
    onRunningChanged: {
      if (running) return
      var next = root.nightQueued
      root.nightQueued = null
      if (next) root.setNight(next)
    }
  }

  Process {
    id: nightPreviewProc
    property int shown: 0
    onRunningChanged: {
      if (running) return
      if (root.nightSaveAfterPreview > 0) {
        var kelvin = root.nightSaveAfterPreview
        root.nightSaveAfterPreview = 0
        root.setNight(["set", "temperature", String(kelvin)])
      } else if (root.nightPreview > 0 && root.nightPreview !== shown) {
        root.previewNight(root.nightPreview)
      }
    }
  }

  Process {
    id: statusProc
    command: ["karchy-settings-displays", "status"]
    stdout: StdioCollector { waitForEnd: true; onStreamFinished: root.load(text) }
  }

  Process {
    id: setProc
    stdout: StdioCollector { waitForEnd: true; onStreamFinished: if (text.trim() !== "") root.load(text) }
    stderr: StdioCollector { waitForEnd: true; onStreamFinished: root.error = text.trim() }
    onExited: function(exitCode) {
      if (exitCode === 0) root.askToKeep()
      else {
        root.undoArgs = null
        // Refused: the sliders show what is saved again.
        root.levelPending = null
        root.levelChosen = ({})
      }
      root.sendLevel()
    }
  }

  PageHeader {
    title: Commons.I18n.t("displays.title")
    explanation: Commons.I18n.t("displays.explanation")
    ConfigFileLink { closes: root.settings; file: ".config/hypr/monitors.lua" }
  }

  InlineMessage {
    kind: "error"
    text: root.error !== "" ? Commons.I18n.t("displays.changeFailed") : ""
    details: root.error
    dismissible: true
    onDismissed: root.error = ""
  }

  // The arrangement, then which display the settings below are for.
  ColumnLayout {
    Layout.fillWidth: true
    spacing: Style.spacing.md
    visible: root.monitors.length > 0

    DisplaysArrangement {
      Layout.fillWidth: true
      // Lower with one monitor: there is nothing to arrange.
      Layout.preferredHeight: Style.size(root.monitors.length > 1 ? 200 : 120)
      monitors: root.monitors
      selected: root.selected ? root.selected.name : ""
      numbers: root.numbers
      mainName: root.mainName
      busy: setProc.running
      onChosen: function(name) { root.selectedName = name }
      onArranged: function(args) { root.apply(["arrange"].concat(args)) }
    }

    RowLayout {
      Layout.fillWidth: true
      visible: root.monitors.length > 1
      spacing: Style.spacing.md

      ButtonGroup {
        options: root.ordered.map(function(m) { return { value: m.name, label: root.label(m) } })
        value: root.selected ? root.selected.name : ""
        onChanged: function(value) { root.selectedName = value }
      }

      Item { Layout.fillWidth: true }

      Button {
        focusable: true
        bordered: true
        text: Commons.I18n.t("displays.identify")
        onClicked: {
          identify.active = true
          if (identify.item) identify.item.show()
        }
      }
    }
  }

  // Loaded on first use: its windows are overlays on every screen.
  Loader {
    id: identify
    active: false
    source: "DisplaysIdentify.qml"
    onLoaded: item.numbers = Qt.binding(function() { return root.numbers })
  }

  // The selected display. One card that follows root.selected, not one made
  // again each time Hyprland reports the monitors: a card made again took
  // the keyboard with it, so after "Keep" it landed elsewhere on the page.
  Repeater {
    model: root.selected ? 1 : 0
    delegate: ColumnLayout {
      id: card
      readonly property var monitor: root.selected
      readonly property string mode: root.currentMode(monitor)
      readonly property bool several: root.monitors.length > 1
      readonly property bool isMain: root.mainName === card.monitor.name
      // The only monitor that is on can't be turned off; "Use this display" says so.
      // With one monitor there is nothing to switch, so no switch.
      readonly property bool lastOn: card.monitor.enabled
        && root.monitors.filter(function(m) { return m.enabled }).length === 1
      readonly property string colorMode: String(root.savedValue(card.monitor, "cm", "auto"))
      readonly property bool hdr: colorMode === "hdr" || colorMode === "hdredid"
      // Its brightness, the same as the bar's display panel shows for it.
      readonly property var brightness: DisplayBrightness.of(card.monitor.name)

      // Watched while shown, the next one's when another display is selected.
      property var watched: null
      function watchBrightness() {
        if (card.watched === card.brightness) return
        if (card.watched) card.watched.unwatch("settings-displays")
        card.watched = card.brightness
        if (card.watched) card.watched.watch("settings-displays")
      }
      onBrightnessChanged: card.watchBrightness()
      Component.onCompleted: card.watchBrightness()
      Component.onDestruction: if (card.watched) card.watched.unwatch("settings-displays")

      Layout.fillWidth: true
      spacing: Style.spacing.xxl

      Section {
        title: (card.several ? root.numbers[card.monitor.name] + "  " : "") + DisplaysModel.displayName(card.monitor)
        subtitle: card.monitor.name
        info: card.monitor.description || ""

        GridLayout {
          visible: card.several
          Layout.fillWidth: true
          columns: root.wide ? 2 : 1
          columnSpacing: Style.spacing.xxl
          rowSpacing: Style.spacing.md

          // On or off, as Windows' "Disconnect this display". The only
          // display on can't be turned off; the note says why.
          SettingRow {
            Layout.columnSpan: root.wide ? 2 : 1
            label: Commons.I18n.t("displays.useDisplay")
            checked: card.monitor.enabled
            enabled: !card.lastOn
            busy: root.applying === card.monitor.name + " enabled"
            note: card.lastOn ? Commons.I18n.t("displays.onlyOne") : ""
            onToggled: root.apply(["set", card.monitor.name, "enabled", card.monitor.enabled ? "false" : "true"])
          }

          // As Windows' check box: on for the main display, which can't be
          // turned off; choosing another moves it.
          SettingRow {
            visible: card.monitor.enabled
            Layout.columnSpan: root.wide ? 2 : 1
            label: Commons.I18n.t("displays.makeMain")
            info: Commons.I18n.t("displays.makeMainInfo")
            checked: card.isMain
            enabled: !card.isMain
            busy: root.applying === card.monitor.name + " main"
            onToggled: root.apply(["set", card.monitor.name, "main", "true"])
          }

          // Show another monitor's picture here, as for a projector.
          SettingsLabel { visible: card.monitor.enabled; text: Commons.I18n.t("displays.mirror") }
          Dropdown {
            visible: card.monitor.enabled
            Layout.fillWidth: true
            showLabel: false
            value: String(root.savedValue(card.monitor, "mirror", "none"))
            options: [{ value: "none", label: Commons.I18n.t("displays.mirrorOff") }].concat(
              root.ordered.filter(function(m) { return m.name !== card.monitor.name && m.enabled })
                .map(function(m) { return { value: m.name, label: Commons.I18n.t("displays.mirrorOf").arg(root.label(m)) } }))
            onChanged: function(value) { root.applyAndAsk(card.monitor, "mirror", value, "none") }
          }
        }
      }

      Section {
        visible: card.monitor.enabled
        title: Commons.I18n.t("displays.brightnessColor")

        GridLayout {
          visible: card.monitor.enabled
          Layout.fillWidth: true
          columns: root.wide ? 2 : 1
          columnSpacing: Style.spacing.xxl
          rowSpacing: Style.spacing.md

          // The screen's own brightness: the backlight of a laptop's screen, a
          // monitor's over DDC/CI. Applied while dragged, as the bar's display
          // panel does; not there for a monitor that doesn't take it.
          SettingsLabel { visible: card.brightness.available; text: Commons.I18n.t("displays.brightness") }
          PageSlider {
            visible: card.brightness.available
            id: brightnessSlider
            readonly property int percent: Math.round(brightnessSlider.dragging ? brightnessSlider.liveValue : card.brightness.level)
            accessibleName: Commons.I18n.t("displays.brightnessName").arg(Commons.I18n.formatNumber(brightnessSlider.percent))
            minimum: 1
            maximum: 100
            step: 1
            integer: true
            value: card.brightness.level
            onMoved: function(v) { card.brightness.set(v) }
            onReleased: function(v) { card.brightness.set(v) }
            valueText: Commons.I18n.formatNumber(brightnessSlider.percent) + "%"
          }

          // What the monitor's colors are taken to be, so apps' colors come out
          // right on it. A wide-gamut monitor shows them true with its own.
          SettingsLabel { text: Commons.I18n.t("displays.colorMode"); Layout.alignment: Qt.AlignTop }
          ColumnLayout {
            Layout.fillWidth: true
            spacing: Style.spacing.sm
            Dropdown {
              Layout.fillWidth: true
              showLabel: false
              value: card.colorMode
              options: [
                { value: "auto", label: Commons.I18n.t("displays.cmAuto") },
                { value: "srgb", label: Commons.I18n.t("displays.cmSrgb") },
                { value: "edid", label: Commons.I18n.t("displays.cmEdid") },
                { value: "dcip3", label: "DCI-P3" },
                { value: "dp3", label: Commons.I18n.t("displays.cmP3") },
                { value: "adobe", label: Commons.I18n.t("displays.cmAdobe") },
                { value: "wide", label: Commons.I18n.t("displays.cmWide") },
                { value: "hdr", label: "HDR" },
                { value: "hdredid", label: Commons.I18n.t("displays.cmHdrEdid") }
              ]
              onChanged: function(value) { root.applyAndAsk(card.monitor, "cm", value, "auto") }
            }
            InlineMessage {
              Layout.fillWidth: true
              kind: "warning"
              text: card.hdr && String(card.monitor.colorMode || "").indexOf("hdr") < 0
                ? Commons.I18n.t("displays.hdrOff") : ""
            }
          }

          // How SDR windows (most apps) look while the screen is in HDR.
          SettingsLabel { visible: card.hdr; text: Commons.I18n.t("displays.sdrBrightness") }
          SdrSlider {
            visible: card.hdr
            monitor: card.monitor
            setting: "sdrbrightness"
            name: Commons.I18n.t("displays.sdrBrightness")
            maximum: 2
          }

          SettingsLabel { visible: card.hdr; text: Commons.I18n.t("displays.sdrSaturation") }
          SdrSlider {
            visible: card.hdr
            monitor: card.monitor
            setting: "sdrsaturation"
            name: Commons.I18n.t("displays.sdrSaturation")
            maximum: 1.5
          }

          // 10-bit color: smoother gradients, if the monitor, its cable and the
          // GPU all take it. A change can blank the screen, so it asks to be kept.
          SettingsLabel { text: Commons.I18n.t("displays.colorDepth"); Layout.alignment: Qt.AlignTop }
          ColumnLayout {
            spacing: Style.spacing.sm
            ButtonGroup {
              options: [{ value: "8", label: Commons.I18n.t("displays.bit8") }, { value: "10", label: Commons.I18n.t("displays.bit10") }]
              value: String(root.savedValue(card.monitor, "bitdepth", 8))
              onChanged: function(value) { root.applyAndAsk(card.monitor, "bitdepth", value, "8") }
            }
            InlineMessage {
              Layout.fillWidth: true
              kind: "warning"
              text: String(root.savedValue(card.monitor, "bitdepth", 8)) === "10" && String(card.monitor.format || "").indexOf("2101010") < 0
                ? Commons.I18n.t("displays.still8bit") : ""
            }
          }
        }
      }

      Section {
        visible: card.monitor.enabled
        title: Commons.I18n.t("displays.scaleLayout")

        GridLayout {
          visible: card.monitor.enabled
          Layout.fillWidth: true
          columns: root.wide ? 2 : 1
          columnSpacing: Style.spacing.xxl
          rowSpacing: Style.spacing.md

          SettingsLabel { text: Commons.I18n.t("displays.scale") }
          ButtonGroup {
            readonly property var presets: MonitorModel.availableScales(root.scalePresets, card.monitor.width, card.monitor.height, card.monitor.scale)
            readonly property bool auto: root.savedValue(card.monitor, "scale", "auto") === "auto"
            // Labelled with the scale Hyprland will really use, as the display
            // panel does (3 on a 1280×800 screen is 3.2x); Auto with the one it
            // chose while it is in effect.
            options: [{ value: "auto", label: auto ? Commons.I18n.t("displays.autoScaleNow").arg(Commons.I18n.formatNumber(MonitorModel.normalizeScale(card.monitor.scale))) : Commons.I18n.t("displays.auto") }].concat(presets.map(function(p) {
              return { value: p, label: Commons.I18n.t("displays.scaleValue").arg(Commons.I18n.formatNumber(MonitorModel.cleanScale(Number(p), card.monitor.width, card.monitor.height))) }
            }))
            value: auto
              ? "auto"
              : presets[MonitorModel.matchingScaleIndex(presets, card.monitor.scale, card.monitor.width, card.monitor.height)] || ""
            onChanged: function(value) {
              var scale = value === "auto" ? "auto" : MonitorModel.cleanScale(Number(value), card.monitor.width, card.monitor.height)
              root.applyAndAsk(card.monitor, "scale", scale, "auto")
            }
          }

          SettingsLabel { text: Commons.I18n.t("displays.resolution") }
          Dropdown {
            Layout.fillWidth: true
            showLabel: false
            value: root.resolution(card.mode)
            options: root.resolutions(card.monitor)
            onChanged: function(value) {
              var choices = root.rates(card.monitor, value)
              if (choices.length > 0) root.applyAndAsk(card.monitor, "mode", root.nearestRate(choices, card.monitor.refreshRate), "preferred")
            }
          }

          SettingsLabel { text: Commons.I18n.t("displays.orientation") }
          Dropdown {
            Layout.fillWidth: true
            showLabel: false
            value: String(card.monitor.transform % 4)
            options: [
              { value: "0", label: Commons.I18n.t("displays.landscape") },
              { value: "1", label: Commons.I18n.t("displays.portrait") },
              { value: "2", label: Commons.I18n.t("displays.landscapeFlipped") },
              { value: "3", label: Commons.I18n.t("displays.portraitFlipped") }
            ]
            onChanged: function(value) { root.applyAndAsk(card.monitor, "transform", value, "0") }
          }
        }
      }

      Section {
        visible: card.monitor.enabled
        title: Commons.I18n.t("displays.refreshRate")

        GridLayout {
          visible: card.monitor.enabled
          Layout.fillWidth: true
          columns: root.wide ? 2 : 1
          columnSpacing: Style.spacing.xxl
          rowSpacing: Style.spacing.md

          SettingsLabel { text: Commons.I18n.t("displays.refreshRate") }
          Dropdown {
            Layout.fillWidth: true
            showLabel: false
            value: card.mode
            options: root.rates(card.monitor, root.resolution(card.mode))
            onChanged: function(value) { root.applyAndAsk(card.monitor, "mode", value, "preferred") }
          }

          // FreeSync / G-Sync / Adaptive-Sync. Some monitors flicker or go
          // dark with it, so a change asks to be kept like the others.
          SettingsLabel { text: Commons.I18n.t("displays.vrr") }
          Dropdown {
            Layout.fillWidth: true
            showLabel: false
            value: String(root.savedValue(card.monitor, "vrr", 0))
            options: [
              { value: "0", label: Commons.I18n.t("common.off") },
              { value: "2", label: Commons.I18n.t("displays.vrrFullscreen") },
              { value: "1", label: Commons.I18n.t("displays.vrrAlways") }
            ]
            onChanged: function(value) { root.applyAndAsk(card.monitor, "vrr", value, "0") }
          }
        }
      }

      Button {
        focusable: true
        visible: card.monitor.saved !== null
        text: Commons.I18n.t("displays.backToAutomatic")
        bordered: true
        // Forgets every choice saved for this monitor, so it asks first.
        onClicked: {
          var name = card.monitor.name
          if (root.settings) root.settings.ask(Commons.I18n.t("displays.forgetAsk").arg(DisplaysModel.displayName(card.monitor)),
            Commons.I18n.t("displays.backToAutomatic"), function() { root.apply(["forget", name]) })
        }
      }
    }
  }

  // Night light: the same switch as the display panel's, plus its hours and
  // warmth. Applies to every monitor.
  Section {
    id: nightCard
    title: Commons.I18n.t("displays.nightLight")
    subtitle: root.nightSummary()

    InlineMessage {
      Layout.fillWidth: true
      kind: "warning"
      text: root.night.installed ? "" : Commons.I18n.t("displays.needsHyprsunset")
    }

    InlineMessage {
      Layout.fillWidth: true
      kind: "info"
      text: root.night.installed && root.night.userConfig
        ? Commons.I18n.t("displays.ownHyprsunset")
        : ""
    }

    GridLayout {
      visible: root.night.installed
      Layout.fillWidth: true
      columns: root.wide ? 2 : 1
      columnSpacing: Style.spacing.xxl
      rowSpacing: Style.spacing.md

      // SettingRows, so the switches stay beside their labels on a narrow page.
      SettingRow {
        Layout.columnSpan: root.wide ? 2 : 1
        label: Commons.I18n.t("displays.nightLight")
        checked: root.night.on
        busy: root.nightActing === "power"
        onToggled: root.setNight([root.night.on ? "off" : "on"])
      }

      SettingRow {
        Layout.columnSpan: root.wide ? 2 : 1
        label: Commons.I18n.t("displays.onSchedule")
        checked: root.night.schedule
        busy: root.nightActing === "schedule"
        onToggled: root.setNight(["set", "schedule", root.night.schedule ? "off" : "on"])
      }

      // Each time with the line under it: the format, or the command's own
      // sentence about it (a time it couldn't read, hours that start and end
      // together).
      SettingsLabel { visible: root.night.schedule; text: Commons.I18n.t("displays.turnOnAt"); Layout.alignment: Qt.AlignTop }
      ColumnLayout {
        visible: root.night.schedule
        Layout.fillWidth: true
        spacing: Style.spacing.xs
        NightTimeField {
          setting: "from"
          saved: root.night.from
          Accessible.name: Commons.I18n.t("displays.turnOnAtName")
        }
        FieldNote { hint: Commons.I18n.t("displays.timeHintFrom"); error: root.nightErrorSetting === "from" ? root.nightError : "" }
      }

      SettingsLabel { visible: root.night.schedule; text: Commons.I18n.t("displays.turnOffAt"); Layout.alignment: Qt.AlignTop }
      ColumnLayout {
        visible: root.night.schedule
        Layout.fillWidth: true
        spacing: Style.spacing.xs
        NightTimeField {
          setting: "to"
          saved: root.night.to
          Accessible.name: Commons.I18n.t("displays.turnOffAtName")
        }
        FieldNote { hint: Commons.I18n.t("displays.timeHintTo"); error: root.nightErrorSetting === "to" ? root.nightError : "" }
      }

      // Any other refusal (switching it on or off, the warmth).
      InlineMessage {
        Layout.columnSpan: root.wide ? 2 : 1
        Layout.fillWidth: true
        kind: "error"
        details: root.nightErrorSetting === "" ? root.nightError : ""
        dismissible: true
        onDismissed: root.nightError = ""
      }

      SettingsLabel { text: Commons.I18n.t("displays.warmth") }
      // Tab reaches the slider; Left and Right move it a step and save.
      PageSlider {
        id: warmth
        readonly property int kelvin: warmth.dragging
          ? root.nightCoolest - Math.round(warmth.liveValue) * root.nightStep
          : root.nightWarmth

        accessibleName: Commons.I18n.t("displays.warmthName").arg(Commons.I18n.formatNumber(warmth.kelvin))
        minimum: 0
        maximum: (root.nightCoolest - root.nightWarmest) / root.nightStep
        step: 1
        integer: true
        value: (root.nightCoolest - root.nightWarmth) / root.nightStep
        onMoved: function(v) { root.previewNight(root.nightCoolest - Math.round(v) * root.nightStep) }
        onReleased: function(v) { root.saveNightWarmth(root.nightCoolest - Math.round(v) * root.nightStep) }
        valueText: Commons.I18n.t("displays.kelvin").arg(Commons.I18n.formatNumber(warmth.kelvin))
      }
    }
  }

  // A time of day, typed as hours and minutes. Saved on Enter or when the
  // field is left; a time the command refuses stays in the field with the
  // reason shown under it.
  component NightTimeField: TextField {
    property string setting: ""
    property string saved: ""
    readonly property int revision: root.nightRevision

    Layout.preferredWidth: Style.size(96)
    placeholderText: "20:00"
    inputMethodHints: Qt.ImhTime
    maximumLength: 5
    Component.onCompleted: text = saved
    onRevisionChanged: text = saved
    onEditingFinished: {
      if (text.trim() !== saved) root.setNight(["set", setting, text.trim()])
      else root.nightError = ""
    }
  }

  // A level of SDR content on an HDR screen, as a share of the standard one:
  // a slider with its percentage, as Windows sets SDR content brightness. The
  // percentage follows the drag; the level is set when the slider is let go
  // and at each key step, since every change is a monitor rule Hyprland
  // applies again.
  component SdrSlider: RowLayout {
    id: sdr

    property var monitor: null
    property string setting: ""
    property string name: ""
    property alias maximum: slider.maximum
    readonly property string id: sdr.monitor ? sdr.monitor.name + " " + sdr.setting : ""
    // This card is being taken down for its next one.
    property bool gone: false
    readonly property real level: root.levelChosen[sdr.id] !== undefined
      ? root.levelChosen[sdr.id] : Number(root.savedValue(sdr.monitor, sdr.setting, 1))
    readonly property int percent: Math.round((slider.dragging ? slider.liveValue : sdr.level) * 100)

    function set(value) {
      // The cards are made again after a change: the slider that was being
      // stepped with the keys takes the keyboard back.
      root.sliderFocus = slider.activeFocus ? sdr.id : ""
      root.setLevel(sdr.monitor.name, sdr.setting, Math.round(value * 100) / 100)
    }

    Layout.fillWidth: true
    spacing: Style.spacing.huge

    PageSlider {
      id: slider
      accessibleName: Commons.I18n.t("displays.levelName").arg(sdr.name).arg(Commons.I18n.formatNumber(sdr.percent))
      minimum: 0.5
      step: 0.05
      value: sdr.level
      onReleased: function(v) { sdr.set(v) }
      valueText: sdr.percent + "%"
      // It keeps the keyboard through every time the cards are made again
      // (once for each change, and again when Hyprland reports the monitor),
      // until the person moves on to another control.
      Component.onCompleted: if (root.sliderFocus !== "" && root.sliderFocus === sdr.id) slider.forceActiveFocus()
      Component.onDestruction: sdr.gone = true
      onActiveFocusChanged: if (!slider.activeFocus && !sdr.gone && root.sliderFocus === sdr.id) root.sliderFocus = ""
    }
  }
}
