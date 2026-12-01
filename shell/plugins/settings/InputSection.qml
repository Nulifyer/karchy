import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// Settings › Input: keyboard, mouse and touchpad, through karchy-settings-input.
// Only what is changed here is saved; everything else follows karchy's defaults.
ColumnLayout {
  id: root
  spacing: Style.spacing.xxl

  // The Settings window, for its confirm dialog (set by its Loader).
  property var settings: null
  // A change of this page's still running: Settings keeps the page while it
  // does (D-192), so leaving the page or closing the window doesn't cut it off.
  readonly property bool actionRunning: setProc.running || applySoon.running || Object.keys(pending).length > 0
  property var values: ({})
  property var saved: ({})
  property bool touchpad: false
  property string error: ""
  readonly property bool wide: width >= Style.spacing.formWide

  function refresh() { if (!setProc.running) statusProc.running = true }

  // A slider's value on its way to Hyprland: `chosen` is what the slider
  // shows meanwhile, `pending` what has not been handed over yet. A drag
  // changes the value many times a second and each save reloads Hyprland, so
  // only the newest goes, once the pointer or the key has rested a moment and
  // the save before it is done.
  property var chosen: ({})
  property var pending: ({})

  function current(setting, fallback) {
    var value = chosen[setting] !== undefined ? chosen[setting] : values[setting]
    return value === undefined || value === null ? fallback : Number(value)
  }

  function setSoon(setting, value) {
    var c = Object.assign({}, chosen), p = Object.assign({}, pending)
    c[setting] = value
    p[setting] = value
    chosen = c
    pending = p
    applySoon.restart()
  }

  function applyPending() {
    if (setProc.running) return
    var names = Object.keys(pending)
    if (names.length === 0) return
    var p = Object.assign({}, pending), setting = names[0], value = p[setting]
    delete p[setting]
    pending = p
    root.set(setting, value)
  }

  Timer {
    id: applySoon
    interval: 150
    onTriggered: root.applyPending()
  }

  function load(text) {
    try {
      var status = JSON.parse(text)
      root.values = status.values || {}
      root.saved = status.saved || {}
      root.touchpad = status.touchpad === true
      // Hyprland has what was handed over: the sliders show its values again.
      if (Object.keys(root.pending).length === 0 && !applySoon.running) root.chosen = ({})
    } catch (e) {}
  }

  function apply(args) {
    root.error = ""
    setProc.command = ["karchy-settings-input"].concat(args)
    setProc.running = true
  }

  function set(setting, value) { root.apply(["set", setting, String(value)]) }

  function resetAll() {
    if (Object.keys(root.saved).length === 0) return
    applySoon.stop()
    root.pending = ({})
    root.chosen = ({})
    root.apply(["reset", "all"])
  }

  Component.onCompleted: refresh()

  Process {
    id: statusProc
    command: ["karchy-settings-input", "status"]
    stdout: StdioCollector { waitForEnd: true; onStreamFinished: root.load(text) }
  }

  Process {
    id: setProc
    onRunningChanged: if (!running) root.applyPending()
    stdout: StdioCollector { waitForEnd: true; onStreamFinished: if (text.trim() !== "") root.load(text) }
    stderr: StdioCollector { waitForEnd: true; onStreamFinished: root.error = text.trim() }
  }

  // A value between two ends named in words, as Windows shows a speed: the
  // slider applies while it is dragged and at each key step.
  component RangeSlider: RowLayout {
    id: range

    property string setting: ""
    property string name: ""
    property string low: ""
    property string high: ""
    // What a screen reader hears for a value: "40 per second".
    property var spoken: function(value) { return String(value) }
    property real fallback: 0
    // What is read once, behind an (i) at the row's end.
    property string info: ""
    property alias minimum: slider.minimum
    property alias maximum: slider.maximum
    property alias step: slider.step
    property alias integer: slider.integer
    // The value as it is saved, from the slider's.
    function saved(value) { return slider.integer ? Math.round(value) : Math.round(value * 100) / 100 }

    Layout.fillWidth: true
    spacing: Style.spacing.lg

    Text {
      textFormat: Text.PlainText
      text: range.low
      color: Commons.Color.textSecondary
      font.family: Style.font.family
      font.pixelSize: Style.font.body
      // One width for the words, so every row's track starts and ends alike.
      Layout.minimumWidth: Style.space(36)
    }
    PageSlider {
      id: slider
      accessibleName: range.name + ", " + range.spoken(range.saved(slider.dragging ? slider.liveValue : slider.value))
      value: root.current(range.setting, range.fallback)
      onMoved: function(v) { root.setSoon(range.setting, range.saved(v)) }
      onReleased: function(v) { root.setSoon(range.setting, range.saved(v)) }
    }
    Text {
      textFormat: Text.PlainText
      text: range.high
      color: Commons.Color.textSecondary
      font.family: Style.font.family
      font.pixelSize: Style.font.body
      horizontalAlignment: Text.AlignRight
      Layout.minimumWidth: Style.space(32)
    }
    InfoTip {
      visible: range.info !== ""
      Layout.alignment: Qt.AlignVCenter
      subject: range.name
      text: range.info
    }
  }

  PageHeader {
    title: "Input"
    explanation: "A setting in input.lua wins over the one here."
    ConfigFileLink { closes: root.settings; file: ".config/hypr/input.lua" }
  }

  InlineMessage {
    kind: "error"
    text: root.error !== "" ? "Couldn't change the input setting." : ""
    details: root.error
    dismissible: true
    onDismissed: root.error = ""
  }

  SettingsHeader { text: "Keyboard" }

  GridLayout {
    Layout.fillWidth: true
    columns: root.wide ? 2 : 1
    columnSpacing: Style.spacing.xxl
    rowSpacing: Style.spacing.md

    SettingsLabel { text: "Compose key" }
    Dropdown {
      Layout.fillWidth: true
      showLabel: false
      value: root.values.compose || "shift-caps"
      options: [
        { value: "shift-caps", label: "Shift + Caps Lock" },
        { value: "caps", label: "Caps Lock" },
        { value: "ralt", label: "Right Alt" },
        { value: "menu", label: "Menu" },
        { value: "none", label: "None" }
      ]
      onChanged: function(value) { root.set("compose", value) }
    }

    SettingsLabel { text: "Key repeat rate" }
    RangeSlider {
      setting: "repeatRate"
      name: "Key repeat rate"
      low: "Slow"
      high: "Fast"
      spoken: function(value) { return value + " per second" }
      minimum: 10
      maximum: 100
      step: 5
      integer: true
      fallback: 40
    }

    SettingsLabel { text: "Delay before repeat" }
    RangeSlider {
      setting: "repeatDelay"
      name: "Delay before repeat"
      low: "Short"
      high: "Long"
      spoken: function(value) { return value + " milliseconds" }
      minimum: 100
      maximum: 1000
      step: 50
      integer: true
      fallback: 250
    }

    SettingsLabel { text: "Try it here" }
    TextField {
      Layout.fillWidth: true
      Accessible.name: "Try the key repeat here"
      placeholderText: "Hold down a key"
    }

    SettingRow {
      Layout.columnSpan: root.wide ? 2 : 1
      label: "Num Lock at startup"
      checked: root.values.numlock === true
      onToggled: root.set("numlock", !checked)
    }
  }

  SettingsHeader { text: "Mouse" }

  GridLayout {
    Layout.fillWidth: true
    columns: root.wide ? 2 : 1
    columnSpacing: Style.spacing.xxl
    rowSpacing: Style.spacing.md

    SettingsLabel { text: "Pointer speed" }
    RangeSlider {
      setting: "sensitivity"
      name: "Pointer speed"
      low: "Slow"
      high: "Fast"
      // Hyprland's -1 to 1, said as Windows' 1 to 20 would be: a place on the scale.
      spoken: function(value) { return Math.round((value + 1) * 50) + " percent" }
      info: root.touchpad ? "Sets the touchpad's pointer speed too." : ""
      minimum: -1
      maximum: 1
      step: 0.05
      fallback: 0
    }

    SettingRow {
      Layout.columnSpan: root.wide ? 2 : 1
      label: "Pointer acceleration"
      info: "Faster movements travel further. Off moves the pointer exactly with the mouse."
      checked: root.values.accelProfile !== "flat"
      onToggled: root.set("accelProfile", checked ? "flat" : "adaptive")
    }

    SettingRow {
      Layout.columnSpan: root.wide ? 2 : 1
      label: "Natural scrolling"
      info: "Content follows the wheel, like a touchscreen."
      checked: root.values.naturalScroll === true
      onToggled: root.set("naturalScroll", !checked)
    }
  }

  SettingsHeader { visible: root.touchpad; text: "Touchpad" }

  GridLayout {
    visible: root.touchpad
    Layout.fillWidth: true
    columns: root.wide ? 2 : 1
    columnSpacing: Style.spacing.xxl
    rowSpacing: Style.spacing.md

    SettingsLabel { text: "Scrolling speed" }
    RangeSlider {
      setting: "touchpadScrollFactor"
      name: "Touchpad scrolling speed"
      low: "Slow"
      high: "Fast"
      // Hyprland's factor, said as a place on the scale like the pointer's.
      spoken: function(value) { return Math.round((value - 0.1) / 1.4 * 100) + " percent" }
      minimum: 0.1
      maximum: 1.5
      step: 0.05
      fallback: 0.4
    }

    SettingRow {
      Layout.columnSpan: root.wide ? 2 : 1
      label: "Tap to click"
      checked: root.values.tapToClick === true
      onToggled: root.set("tapToClick", !checked)
    }
    SettingRow {
      Layout.columnSpan: root.wide ? 2 : 1
      label: "Click with fingers"
      info: "Two fingers right-click and three middle-click, anywhere on the pad."
      checked: root.values.clickfinger === true
      onToggled: root.set("clickfinger", !checked)
    }
    SettingRow {
      Layout.columnSpan: root.wide ? 2 : 1
      label: "Natural scrolling"
      checked: root.values.touchpadNaturalScroll === true
      onToggled: root.set("touchpadNaturalScroll", !checked)
    }
    SettingRow {
      Layout.columnSpan: root.wide ? 2 : 1
      label: "Off while typing"
      checked: root.values.disableWhileTyping === true
      onToggled: root.set("disableWhileTyping", !checked)
    }
  }

  Button {
    focusable: true
    visible: Object.keys(root.saved).length > 0
    Layout.topMargin: Style.spacing.lg
    text: "Back to karchy's defaults"
    bordered: true
    // Drops every input choice saved here, so it asks first.
    onClicked: if (root.settings) root.settings.ask("Go back to karchy's defaults? Every keyboard, mouse and touchpad choice made here is forgotten.",
      "Back to defaults", function() { root.resetAll() })
  }
}
