import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// Settings › Input: keyboard, mouse and touchpad, through karchy-settings-input.
// Only what is changed here is saved; everything else follows karchy's defaults.
// The keyboard layouts are a list of their own (~/.config/karchy/keyboard-layouts),
// laid out as Windows' keyboard list: in order, the first the default, with
// Add, Move up, Move down and Remove, and the switch key under them.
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
  // Chinese, Japanese and Korean typing is installed (D-344): fcitx5's own
  // window chooses the input methods.
  property bool inputMethods: false
  // The keyboard layouts in order: { id, name, short, latin }.
  property var layouts: []
  // Every layout xkeyboard-config knows, for Add: { id, name, short }.
  property var catalog: []
  // The layout change running: "<action> <id>", for its button's spinner.
  property string layoutBusy: ""
  property string error: ""
  property string errorTitle: ""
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
      root.inputMethods = status.inputMethods === true
      root.layouts = status.layouts || []
      // Hyprland has what was handed over: the sliders show its values again.
      if (Object.keys(root.pending).length === 0 && !applySoon.running) root.chosen = ({})
    } catch (e) {}
  }

  function apply(args, title) {
    root.error = ""
    root.errorTitle = title || Commons.I18n.t("input.changeFailed")
    setProc.command = ["karchy-settings-input"].concat(args)
    setProc.running = true
  }

  function set(setting, value) { root.apply(["set", setting, String(value)]) }

  // A change to the layout list: add, remove or move (up or down).
  function changeLayout(action, id, direction) {
    if (setProc.running) return
    root.layoutBusy = action + " " + id + (direction ? " " + direction : "")
    root.apply(["layout", action, id].concat(direction ? [direction] : []), Commons.I18n.t("input.layoutsFailed"))
  }

  // Shortcuts are read in the first layout, so one that can't type Latin
  // letters never goes first (bin/karchy-settings-input refuses it too).
  function canMoveUp(index) {
    return index > 1 || (index === 1 && root.layouts[1].latin)
  }
  function canMoveDown(index) {
    return index < root.layouts.length - 1 && (index > 0 || root.layouts[1].latin)
  }
  function canRemove(index) {
    return root.layouts.length > 1 && (index > 0 || root.layouts[1].latin)
  }
  readonly property bool hasNonLatin: root.layouts.some(function(l) { return !l.latin })
  // The picker's choices: the layouts not in the list yet.
  readonly property var addOptions: {
    var have = {}
    root.layouts.forEach(function(l) { have[l.id] = true })
    return root.catalog.filter(function(c) { return !have[c.id] })
      .map(function(c) { return { value: c.id, label: c.name } })
  }

  function resetAll() {
    if (Object.keys(root.saved).length === 0) return
    applySoon.stop()
    root.pending = ({})
    root.chosen = ({})
    root.apply(["reset", "all"])
  }

  Component.onCompleted: { refresh(); catalogProc.running = true }

  Process {
    id: catalogProc
    command: ["karchy-settings-input", "catalog"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: { try { root.catalog = JSON.parse(text) } catch (e) {} }
    }
  }

  Process {
    id: statusProc
    command: ["karchy-settings-input", "status"]
    stdout: StdioCollector { waitForEnd: true; onStreamFinished: root.load(text) }
  }

  Process {
    id: setProc
    onRunningChanged: if (!running) { root.layoutBusy = ""; root.applyPending() }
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
      Layout.minimumWidth: Style.size(36)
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
      Layout.minimumWidth: Style.size(32)
    }
    InfoTip {
      visible: range.info !== ""
      Layout.alignment: Qt.AlignVCenter
      subject: range.name
      text: range.info
    }
  }

  PageHeader {
    title: Commons.I18n.t("input.title")
    explanation: Commons.I18n.t("input.explanation")
    ConfigFileLink { closes: root.settings; file: ".config/hypr/input.lua" }
  }

  InlineMessage {
    kind: "error"
    text: root.error !== "" ? root.errorTitle : ""
    details: root.error
    dismissible: true
    onDismissed: root.error = ""
  }

  Section {
    title: Commons.I18n.t("input.keyboard")

    GridLayout {
      Layout.fillWidth: true
      columns: root.wide ? 2 : 1
      columnSpacing: Style.spacing.xxl
      rowSpacing: Style.spacing.md

      // Windows' keyboard list: the layouts in order, the first one the
      // default, and Add under them.
      RowLayout {
        Layout.preferredWidth: Style.spacing.formLabelWidth
        Layout.maximumWidth: root.wide ? Style.spacing.formLabelWidth : -1
        Layout.alignment: Qt.AlignTop
        spacing: Style.spacing.sm
        SettingsLabel { Layout.preferredWidth: implicitWidth; text: Commons.I18n.t("input.layouts") }
        InfoTip {
          visible: root.hasNonLatin
          Layout.alignment: Qt.AlignVCenter
          subject: Commons.I18n.t("input.layouts")
          text: Commons.I18n.t("input.layoutsTip")
        }
        Item { Layout.fillWidth: true }
      }
      ColumnLayout {
        Layout.fillWidth: true
        spacing: Style.spacing.sm

        Repeater {
          model: root.layouts
          delegate: RowLayout {
            id: layoutRow
            required property var modelData
            required property int index
            Layout.fillWidth: true
            Layout.minimumHeight: Style.spacing.controlHeight
            spacing: Style.spacing.md

            Text {
              Layout.fillWidth: true
              textFormat: Text.PlainText
              text: layoutRow.modelData.name
              color: Commons.Color.foreground
              font.family: Style.font.family
              font.pixelSize: Style.font.body
              elide: Text.ElideRight
            }
            Text {
              visible: layoutRow.index === 0 && root.layouts.length > 1
              textFormat: Text.PlainText
              text: Commons.I18n.t("input.default")
              color: Commons.Color.textSecondary
              font.family: Style.font.family
              font.pixelSize: Style.font.body
            }
            PanelActionButton {
              visible: root.layouts.length > 1
              focusable: true
              enabled: !setProc.running && root.canMoveUp(layoutRow.index)
              busy: root.layoutBusy === "move " + layoutRow.modelData.id + " up"
              iconText: Icons.glyph("ui.arrow.up")
              tooltipText: Commons.I18n.t("input.moveUp")
              Accessible.name: Commons.I18n.t("input.moveLayoutUp").arg(layoutRow.modelData.name)
              onClicked: root.changeLayout("move", layoutRow.modelData.id, "up")
            }
            PanelActionButton {
              visible: root.layouts.length > 1
              focusable: true
              enabled: !setProc.running && root.canMoveDown(layoutRow.index)
              busy: root.layoutBusy === "move " + layoutRow.modelData.id + " down"
              iconText: Icons.glyph("ui.arrow.down")
              tooltipText: Commons.I18n.t("input.moveDown")
              Accessible.name: Commons.I18n.t("input.moveLayoutDown").arg(layoutRow.modelData.name)
              onClicked: root.changeLayout("move", layoutRow.modelData.id, "down")
            }
            PanelActionButton {
              visible: root.layouts.length > 1
              focusable: true
              enabled: !setProc.running && root.canRemove(layoutRow.index)
              busy: root.layoutBusy === "remove " + layoutRow.modelData.id
              iconText: Icons.glyph("ui.delete")
              tooltipText: Commons.I18n.t("input.remove")
              hoverColor: Commons.Color.status.error
              Accessible.name: Commons.I18n.t("input.removeLayout").arg(layoutRow.modelData.name)
              onClicked: root.changeLayout("remove", layoutRow.modelData.id)
            }
          }
        }

        SearchableDropdown {
          id: addPicker
          Layout.fillWidth: true
          showLabel: false
          accessibleName: Commons.I18n.t("input.addLayout")
          triggerLabel: Commons.I18n.t("input.addLayout")
          value: ""
          busy: root.layoutBusy.indexOf("add ") === 0
          enabled: !setProc.running && root.addOptions.length > 0
          options: root.addOptions
          popupRows: 8
          // A picker that adds: it goes back to "Add a layout" at once.
          onChanged: function(value) {
            addPicker.value = ""
            root.changeLayout("add", value)
          }
        }
      }

      SettingsLabel { visible: root.layouts.length > 1; text: Commons.I18n.t("input.switchLayouts") }
      Dropdown {
        visible: root.layouts.length > 1
        Layout.fillWidth: true
        showLabel: false
        accessibleName: Commons.I18n.t("input.switchLayouts")
        value: root.values.switchKey || "alt-shift"
        options: [
          { value: "alt-shift", label: Commons.I18n.t("input.leftAltLeftShift") },
          { value: "ctrl-shift", label: Commons.I18n.t("input.leftCtrlLeftShift") },
          { value: "alts", label: Commons.I18n.t("input.leftAltRightAlt") },
          { value: "none", label: Commons.I18n.t("input.none") }
        ]
        onChanged: function(value) { root.set("switchKey", value) }
      }

      RowLayout {
        visible: root.inputMethods
        Layout.preferredWidth: Style.spacing.formLabelWidth
        Layout.maximumWidth: root.wide ? Style.spacing.formLabelWidth : -1
        spacing: Style.spacing.sm
        SettingsLabel { Layout.preferredWidth: implicitWidth; text: Commons.I18n.t("input.inputMethods") }
        InfoTip {
          Layout.alignment: Qt.AlignVCenter
          subject: Commons.I18n.t("input.inputMethods")
          text: Commons.I18n.t("input.inputMethodsTip")
        }
        Item { Layout.fillWidth: true }
      }
      Button {
        visible: root.inputMethods
        focusable: true
        bordered: true
        text: Commons.I18n.t("input.inputMethodSettings")
        onClicked: Quickshell.execDetached(["fcitx5-config-qt"])
      }

      SettingsLabel { text: Commons.I18n.t("input.composeKey") }
      Dropdown {
        Layout.fillWidth: true
        showLabel: false
        value: root.values.compose || "shift-caps"
        options: [
          { value: "shift-caps", label: Commons.I18n.t("input.shiftCaps") },
          { value: "caps", label: Commons.I18n.t("input.capsLock") },
          { value: "ralt", label: Commons.I18n.t("input.rightAlt") },
          { value: "menu", label: Commons.I18n.t("input.menuKey") },
          { value: "none", label: Commons.I18n.t("input.none") }
        ]
        onChanged: function(value) { root.set("compose", value) }
      }

      SettingsLabel { text: Commons.I18n.t("input.keyRepeatRate") }
      RangeSlider {
        setting: "repeatRate"
        name: Commons.I18n.t("input.keyRepeatRate")
        low: Commons.I18n.t("input.slow")
        high: Commons.I18n.t("input.fast")
        spoken: function(value) { return Commons.I18n.t("input.perSecond").arg(Commons.I18n.formatNumber(value)) }
        minimum: 10
        maximum: 100
        step: 5
        integer: true
        fallback: 40
      }

      SettingsLabel { text: Commons.I18n.t("input.repeatDelay") }
      RangeSlider {
        setting: "repeatDelay"
        name: Commons.I18n.t("input.repeatDelay")
        low: Commons.I18n.t("input.short")
        high: Commons.I18n.t("input.long")
        spoken: function(value) { return value + " milliseconds" }
        minimum: 100
        maximum: 1000
        step: 50
        integer: true
        fallback: 250
      }

      SettingsLabel { text: Commons.I18n.t("input.tryHere") }
      TextField {
        Layout.fillWidth: true
        Accessible.name: Commons.I18n.t("input.tryHereName")
        placeholderText: Commons.I18n.t("input.tryPlaceholder")
      }

      SettingRow {
        Layout.columnSpan: root.wide ? 2 : 1
        label: Commons.I18n.t("input.numLock")
        checked: root.values.numlock === true
        onToggled: root.set("numlock", !checked)
      }
    }
  }

  Section {
    title: Commons.I18n.t("input.mouse")

    GridLayout {
      Layout.fillWidth: true
      columns: root.wide ? 2 : 1
      columnSpacing: Style.spacing.xxl
      rowSpacing: Style.spacing.md

      SettingsLabel { text: Commons.I18n.t("input.pointerSpeed") }
      RangeSlider {
        setting: "sensitivity"
        name: Commons.I18n.t("input.pointerSpeed")
        low: Commons.I18n.t("input.slow")
        high: Commons.I18n.t("input.fast")
        // Hyprland's -1 to 1, said as Windows' 1 to 20 would be: a place on the scale.
        spoken: function(value) { return Math.round((value + 1) * 50) + " percent" }
        minimum: -1
        maximum: 1
        step: 0.05
        fallback: 0
      }

      // How far a wheel's notch goes, in every app (Hyprland's
      // input.scroll_factor; the touchpad has its own below).
      SettingsLabel { text: Commons.I18n.t("input.scrollingSpeed") }
      RangeSlider {
        setting: "scrollFactor"
        name: Commons.I18n.t("input.mouseScrollingSpeed")
        low: Commons.I18n.t("input.slow")
        high: Commons.I18n.t("input.fast")
        spoken: function(value) { return Math.round((value - 0.25) / 2.75 * 100) + " percent" }
        minimum: 0.25
        maximum: 3
        step: 0.05
        fallback: 1
      }

      SettingRow {
        Layout.columnSpan: root.wide ? 2 : 1
        label: Commons.I18n.t("input.acceleration")
        info: Commons.I18n.t("input.accelerationInfo")
        checked: root.values.accelProfile !== "flat"
        onToggled: root.set("accelProfile", checked ? "flat" : "adaptive")
      }

      SettingRow {
        Layout.columnSpan: root.wide ? 2 : 1
        label: Commons.I18n.t("input.naturalScrolling")
        info: Commons.I18n.t("input.naturalScrollingInfo")
        checked: root.values.naturalScroll === true
        onToggled: root.set("naturalScroll", !checked)
      }
    }
  }

  Section {
    visible: root.touchpad
    title: Commons.I18n.t("input.touchpad")

    GridLayout {
      visible: root.touchpad
      Layout.fillWidth: true
      columns: root.wide ? 2 : 1
      columnSpacing: Style.spacing.xxl
      rowSpacing: Style.spacing.md

      // The touchpad's own, as Windows' Touchpad › Cursor speed; until it is
      // set it is the mouse's.
      SettingsLabel { text: Commons.I18n.t("input.pointerSpeed") }
      RangeSlider {
        setting: "touchpadSensitivity"
        name: Commons.I18n.t("input.touchpadPointerSpeed")
        low: Commons.I18n.t("input.slow")
        high: Commons.I18n.t("input.fast")
        spoken: function(value) { return Math.round((value + 1) * 50) + " percent" }
        minimum: -1
        maximum: 1
        step: 0.05
        fallback: root.current("sensitivity", 0)
      }

      SettingsLabel { text: Commons.I18n.t("input.scrollingSpeed") }
      RangeSlider {
        setting: "touchpadScrollFactor"
        name: Commons.I18n.t("input.touchpadScrollingSpeed")
        low: Commons.I18n.t("input.slow")
        high: Commons.I18n.t("input.fast")
        // Hyprland's factor, said as a place on the scale like the pointer's.
        spoken: function(value) { return Math.round((value - 0.1) / 1.4 * 100) + " percent" }
        minimum: 0.1
        maximum: 1.5
        step: 0.05
        fallback: 0.4
      }

      SettingRow {
        Layout.columnSpan: root.wide ? 2 : 1
        label: Commons.I18n.t("input.tapToClick")
        checked: root.values.tapToClick === true
        onToggled: root.set("tapToClick", !checked)
      }
      // Windows' "Tap twice and drag"; both need tapping on.
      SettingRow {
        Layout.columnSpan: root.wide ? 2 : 1
        label: Commons.I18n.t("input.tapDrag")
        info: Commons.I18n.t("input.tapDragInfo")
        enabled: root.values.tapToClick === true
        checked: root.values.tapAndDrag === true
        onToggled: root.set("tapAndDrag", !checked)
      }
      SettingRow {
        Layout.columnSpan: root.wide ? 2 : 1
        label: Commons.I18n.t("input.dragLock")
        info: Commons.I18n.t("input.dragLockInfo")
        enabled: root.values.tapToClick === true && root.values.tapAndDrag === true
        checked: root.values.dragLock === true
        onToggled: root.set("dragLock", !checked)
      }
      SettingRow {
        Layout.columnSpan: root.wide ? 2 : 1
        label: Commons.I18n.t("input.clickFingers")
        info: Commons.I18n.t("input.clickFingersInfo")
        checked: root.values.clickfinger === true
        onToggled: root.set("clickfinger", !checked)
      }
      SettingRow {
        Layout.columnSpan: root.wide ? 2 : 1
        label: Commons.I18n.t("input.naturalScrolling")
        checked: root.values.touchpadNaturalScroll === true
        onToggled: root.set("touchpadNaturalScroll", !checked)
      }
      SettingRow {
        Layout.columnSpan: root.wide ? 2 : 1
        label: Commons.I18n.t("input.offWhileTyping")
        checked: root.values.disableWhileTyping === true
        onToggled: root.set("disableWhileTyping", !checked)
      }
    }
  }

  Button {
    focusable: true
    visible: Object.keys(root.saved).length > 0
    Layout.topMargin: Style.spacing.lg
    text: Commons.I18n.t("common.backToKarchyDefaults")
    bordered: true
    // Drops every input choice saved here, so it asks first.
    onClicked: if (root.settings) root.settings.ask(Commons.I18n.t("input.resetAsk"),
      Commons.I18n.t("common.backToDefaults"), function() { root.resetAll() })
  }
}
