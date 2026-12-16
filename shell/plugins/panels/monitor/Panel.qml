import QtQuick
import QtQuick.Controls
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Services.UPower
import qs.Ui
import qs.Commons
import qs.Commons as Commons
import "Model.js" as Model
import "../../settings/DisplaysModel.js" as DisplaysModel

Panel {
  id: root
  moduleName: "karchy.monitor"
  ipcTarget: "karchy.monitor"
  manageIpc: false
  settingsSection: "displays"

  // manageIpc: false so this panel can own the single IpcHandler the target
  // permits — needed for the brightness + state methods below.

  // The brightness of this bar's display, the same one Settings › Displays
  // shows (DisplayBrightness).
  readonly property string screenName: panel.screen ? String(panel.screen.name || "") : ""
  readonly property var brightness: DisplayBrightness.of(root.screenName)
  readonly property int brightnessPercent: brightness ? brightness.level : 0
  readonly property bool brightnessAvailable: brightness ? brightness.available : false
  // The display whose brightness the panel is reading while open.
  property var brightnessWatched: null
  // The keyboard's backlight, on a computer that has one: the slider meets
  // the same levels as the keys and Settings › Power (KeyboardBrightness).
  readonly property bool keyboardAvailable: KeyboardBrightness.available
  readonly property int keyboardPercent: KeyboardBrightness.level
  property string internalMonitor: ""
  property string externalMonitor: ""
  property string focusedMonitor: ""
  property bool internalEnabled: false
  property bool mirrorEnabled: false
  property string monitorScale: ""
  property var displays: []
  property int enabledDisplayCount: 0
  // The display this bar is on, whose brightness the panel sets, named as
  // Settings › Displays names it ("38GL950G"); its connector until the
  // state is read.
  readonly property string screenLabel: labelFor(screenName)
  function labelFor(name) {
    for (var i = 0; i < displays.length; i++)
      if (displays[i] && displays[i].name === name) return DisplaysModel.displayName(displays[i])
    return name
  }

  // Night light (hyprsunset, through karchy-settings-nightlight). The switch
  // turns the warm tint on or off now; hours and warmth are in Settings ›
  // Displays. With hours set, the switch holds until they next change it,
  // and `nightLightUntil` is that time.
  property bool nightLightInstalled: false
  property bool nightLightOn: false
  property string nightLightUntil: ""
  readonly property bool nightLightBusy: nightLightSetProc.running

  // Stay awake lives in the power panel, which a computer without a battery
  // doesn't have, so there it is offered here. It belongs to the idle service.
  readonly property var idle: bar && bar.shell ? bar.shell.serviceFor("karchy.idle") : null
  readonly property bool stayAwake: idle ? idle.stayAwake === true : false
  readonly property bool stayAwakeOffered: idle !== null && !(UPower.displayDevice && UPower.displayDevice.isPresent)

  function updateNightLight(text) {
    var status = Model.parseNightLight(text)
    if (!status) return
    root.nightLightInstalled = status.installed
    root.nightLightOn = status.on
    root.nightLightUntil = status.until
  }

  function toggleNightLight() {
    if (!root.nightLightInstalled || nightLightSetProc.running) return
    var on = !root.nightLightOn
    // Shown at once; the command's answer then says what really happened.
    root.nightLightOn = on
    nightLightSetProc.command = ["karchy-settings-nightlight", on ? "on" : "off"]
    nightLightSetProc.running = true
  }

  function toggleStayAwake() {
    if (root.idle) root.idle.setIdleEnabled(root.stayAwake)
  }

  // Carry sub-notch touchpad deltas between wheel events.
  property real wheelAccumulator: 0

  // Cursor model shared by keyboard and mouse. Sections:
  //   "brightness" - single slider row, selectedIndex = -1 sentinel
  //                  (mirrors Audio's slider rows). Only present if a
  //                  controllable backlight was detected.
  //   "keyboard"   - the keyboard backlight's slider, the same kind of row,
  //                  only where the keyboard has a backlight.
  //   "nightlight" - single switch row, same sentinel. Only present if
  //                  hyprsunset is installed.
  //   "stayawake"  - single switch row, right after night light. Only on
  //                  computers without a battery, which have no power panel.
  //   "scale"      - 6 Button scale presets; treated as a single
  //                  horizontal row from j/k's perspective. h/l moves
  //                  between presets, identical to bluetooth's header.
  //   "monitors"   - vertical display row list for enabling/disabling displays;
  //                  j/k walks each row.
  //   "settings"   - the "Display settings…" link at the foot, a lone stop.
  // Mouse hover on a target updates root state via the components' `hovered`
  // signal so keyboard cursor and pointer share one highlight.
  readonly property var scalePresets: Model.SCALE_PRESETS
  readonly property var scaleValues: {
    for (var i = 0; i < displays.length; i++) {
      var display = displays[i]
      if (display && display.focused)
        return Model.availableScales(scalePresets, display.width, display.height, display.scale)
    }
    return scalePresets
  }
  property string focusSection: "scale"
  property int selectedIndex: 0
  property bool cursorActive: false

  // Text size slider — curated macOS-style notches (px). The panel snaps to
  // these stops; the CLI (karchy-display-text-size) accepts any integer in range.
  readonly property var textSizeStops: [9, 10, 11, 12, 14, 16, 20]
  // While a change is in flight, the chosen stop index overrides the live
  // base-size so the knob doesn't snap back during the file round-trip. -1 =
  // no pending change; follow Style.font.baseSize.
  property int textSizePreviewIndex: -1

  // A text-size change reflows the whole panel (both font and spacing scale),
  // which slides rows under a stationary pointer and fires synthetic hover.
  // While true, hover is not allowed to hijack the keyboard focus section —
  // otherwise h/l on the text-size slider can jump focus to another row.
  property bool reflowingText: false
  function markReflowing() {
    root.reflowingText = true
    reflowSettle.restart()
  }

  readonly property var visibleSections: {
    var list = []
    if (brightnessAvailable) list.push("brightness")
    if (keyboardAvailable) list.push("keyboard")
    if (nightLightInstalled) list.push("nightlight")
    if (stayAwakeOffered) list.push("stayawake")
    list.push("textsize")
    list.push("scale")
    if (displays.length > 1) list.push("monitors")
    list.push("settings")
    return list
  }

  // A slider or a switch on its own: one stop, at the -1 sentinel.
  function sectionIsLoneControl(section) {
    return section === "brightness" || section === "keyboard" || section === "textsize" || section === "nightlight" || section === "stayawake"
      || section === "settings"
  }

  function sectionCount(section) {
    if (sectionIsLoneControl(section)) return 0  // only the sentinel at -1
    if (section === "scale") return scaleValues.length
    if (section === "monitors") return displays.length
    return 0
  }

  function sectionIsSingleRow(section) {
    // Sliders and switches are lone controls; scale presets sit horizontally.
    return sectionIsLoneControl(section) || section === "scale"
  }

  function sectionFirstIndex(section) {
    if (sectionIsLoneControl(section)) return -1
    return 0
  }

  function moveCursor(delta) {
    var sections = visibleSections
    if (!sections || sections.length === 0) return
    var sIdx = sections.indexOf(focusSection)
    if (sIdx < 0) {
      focusSection = sections[0]
      selectedIndex = sectionFirstIndex(focusSection)
      return
    }
    var inSingleRow = sectionIsSingleRow(focusSection)
    var max = inSingleRow ? 0 : sectionCount(focusSection) - 1

    if (delta > 0) {
      if (!inSingleRow && selectedIndex < max) { selectedIndex = selectedIndex + 1; return }
      if (sIdx < sections.length - 1) {
        focusSection = sections[sIdx + 1]
        selectedIndex = sectionFirstIndex(focusSection)
      }
    } else {
      if (!inSingleRow && selectedIndex > 0) { selectedIndex = selectedIndex - 1; return }
      if (sIdx > 0) {
        var prev = sections[sIdx - 1]
        focusSection = prev
        // Coming up from below — land on the last navigable row of the prev
        // section, or its sentinel for single-row sections.
        selectedIndex = sectionIsSingleRow(prev) ? sectionFirstIndex(prev) : sectionCount(prev) - 1
      }
    }
  }

  // h/l: in scale section, walks the preset row; everywhere else, no-op
  // because adjustBrightness handles horizontal motion on the brightness
  // slider.
  function moveCursorH(delta) {
    if (focusSection !== "scale") return
    var next = selectedIndex + delta
    if (next < 0) next = 0
    if (next > scaleValues.length - 1) next = scaleValues.length - 1
    selectedIndex = next
  }

  function adjustBrightness(delta) {
    if (focusSection !== "brightness") return
    if (!brightnessAvailable) return
    setBrightness(root.brightnessPercent + delta)
  }

  function activateCursor() {
    if (focusSection === "scale" && selectedIndex >= 0 && selectedIndex < scaleValues.length) {
      setScale(scaleValues[selectedIndex])
      return
    }
    if (focusSection === "monitors" && selectedIndex >= 0 && selectedIndex < displays.length) {
      var d = displays[selectedIndex]
      if (d) toggleDisplay(d.name, d.enabled)
      return
    }
    if (focusSection === "nightlight") toggleNightLight()
    else if (focusSection === "stayawake") toggleStayAwake()
    else if (focusSection === "settings") showSettings()
    // brightness: no separate action; the slider value is the action.
  }

  function clampCursor() {
    var sections = visibleSections
    if (!sections || !sections.length) return
    if (sections.indexOf(focusSection) < 0) {
      focusSection = sections[0]
      selectedIndex = sectionFirstIndex(focusSection)
      return
    }
    var count = sectionCount(focusSection)
    if (sectionIsSingleRow(focusSection)) {
      // Lone controls use the -1 sentinel; scale clamps into the presets.
      if (sectionIsLoneControl(focusSection)) selectedIndex = -1
      else if (selectedIndex < 0 || selectedIndex >= count) selectedIndex = 0
      return
    }
    if (count === 0) {
      var sIdx = sections.indexOf(focusSection)
      focusSection = sIdx > 0 ? sections[sIdx - 1] : sections[0]
      selectedIndex = sectionFirstIndex(focusSection)
      return
    }
    if (selectedIndex > count - 1) selectedIndex = count - 1
    if (selectedIndex < 0) selectedIndex = 0
  }

  // Keep the keyboard-focused row inside the viewport when the panel grows
  // taller than its allotted height (lots of displays). Mirrors audio's
  // ensureCursorVisible helper.
  function ensureCursorVisible(item) {
    var scrollArea = panel.loadedContent ? panel.loadedContent.scrollArea : null
    if (!item || !scrollArea) return
    var flick = scrollArea.contentItem
    if (!flick || flick.contentY === undefined) return
    var pt = item.mapToItem(flick.contentItem || flick, 0, 0)
    var top = pt.y
    var bottom = top + (item.height || 0)
    var viewTop = flick.contentY
    var viewBottom = viewTop + flick.height
    var margin = 6
    if (top < viewTop + margin) flick.contentY = Math.max(0, top - margin)
    else if (bottom > viewBottom - margin)
      flick.contentY = bottom + margin - flick.height
  }

  // The focused display's, as the brightness keys.
  function brightnessIpc(percent) {
    var focused = Hyprland.focusedMonitor
    var channel = DisplayBrightness.of(focused ? focused.name : root.screenName)
    if (!channel) return "got 0"
    channel.set(Number(percent))
    return "got " + channel.level
  }

  function stateIpc() {
    return JSON.stringify({
      brightness: root.brightnessPercent,
      brightnessAvailable: root.brightnessAvailable,
      focusedMonitor: root.focusedMonitor,
      scale: root.monitorScale,
      displays: root.displays
    })
  }

  ShellIpc {
    target: "karchy.monitor"

    function brightness(percent: string): string { return root.brightnessIpc(percent) }
    function state(): string { return root.stateIpc() }
    function open() { root.open() }
    function close() { root.close() }
    function toggle() { root.toggle() }
    function show() { root.open() }
    function hide() { root.close() }
  }

  function refresh() {
    if (!stateProc.running) stateProc.running = true
    if (!nightLightStatusProc.running && !nightLightSetProc.running) nightLightStatusProc.running = true
  }

  function setBrightness(value) {
    if (root.brightness) root.brightness.set(Model.clampBrightness(value))
  }

  // Reads the level while the panel is open, and again every few seconds for
  // a change made elsewhere.
  function watchBrightness() {
    var wanted = root.opened ? root.brightness : null
    if (wanted === root.brightnessWatched) return
    if (root.brightnessWatched) root.brightnessWatched.unwatch("monitor-panel")
    root.brightnessWatched = wanted
    if (wanted) wanted.watch("monitor-panel")
  }

  function showBrightnessOsd(percent) {
    if (!bar || !bar.shell) return
    bar.shell.summon("karchy.osd", JSON.stringify({
      icon: "brightness",
      value: percent
    }))
  }

  function normalizeScale(scale) {
    return Model.normalizeScale(scale)
  }

  function activeScaleIndex() {
    for (var i = 0; i < displays.length; i++) {
      var display = displays[i]
      if (display && display.focused)
        return Model.matchingScaleIndex(scaleValues, monitorScale, display.width, display.height)
    }
    return -1
  }

  function effectiveScale(scale) {
    for (var i = 0; i < displays.length; i++) {
      var display = displays[i]
      if (display && display.focused)
        return Model.cleanScale(scale, display.width, display.height)
    }
    return normalizeScale(scale)
  }

  function updateDisplays(displaysJson) {
    var parsed = Model.parseDisplays(displaysJson)
    root.displays = MainDisplay.ordered(parsed.displays)
    root.enabledDisplayCount = parsed.enabledDisplayCount
  }

  function toggleDisplay(name, enabled) {
    if (!name) return
    if (enabled && root.enabledDisplayCount <= 1) return

    // hyprctl keyword is rejected under the Lua config ("non-legacy parsers"),
    // so drive the monitor through the hl.monitor eval API instead.
    var output = '"' + name.replace(/[\\"]/g, "\\$&") + '"'
    // hl.monitor updates the existing rule. Keep its mode, position and scale
    // when bringing the display back.
    var expr = enabled
      ? 'hl.monitor({ output = ' + output + ', disabled = true })'
      : 'hl.monitor({ output = ' + output + ', disabled = false })'
    actionProc.command = ["hyprctl", "eval", expr]
    if (!actionProc.running) actionProc.running = true
  }

  // A new scale asks to be kept, as Settings › Displays asks; the question is
  // the command's, since this panel closes as the output changes scale.
  function setScale(scale) {
    actionProc.command = ["karchy-hyprland-monitor-scaling", "--ask", String(scale)]
    if (!actionProc.running) actionProc.running = true
  }

  // ---- Text size (shell base font + GTK text-scaling, via one CLI) ----
  function nearestTextStop(px) {
    var best = 0
    var bestDist = 1e9
    for (var i = 0; i < textSizeStops.length; i++) {
      var d = Math.abs(textSizeStops[i] - px)
      if (d < bestDist) { bestDist = d; best = i }
    }
    return best
  }

  // Effective stop index: the pending choice while a change is in flight,
  // otherwise whatever Style's live base-size rounds to.
  function currentTextIndex() {
    return textSizePreviewIndex >= 0 ? textSizePreviewIndex : nearestTextStop(Style.font.baseSize)
  }

  // px shown in the header: the pending stop if any, else the true base-size
  // (which may be an off-notch value set from the CLI).
  function displayedTextPx() {
    return textSizePreviewIndex >= 0 ? textSizeStops[textSizePreviewIndex] : Style.font.baseSize
  }

  // A size chosen while the command still runs waits here, the newest only,
  // and runs when it ends. -1 = none.
  property int pendingTextSize: -1

  function setTextSize(px) {
    if (textScaleProc.running) {
      pendingTextSize = px
      return
    }
    pendingTextSize = -1
    textScaleProc.command = ["karchy-display-text-size", String(px)]
    textScaleProc.running = true
  }

  function applyTextSizeStop(idx) {
    idx = Math.max(0, Math.min(textSizeStops.length - 1, Math.round(idx)))
    markReflowing()
    textSizePreviewIndex = idx
    setTextSize(textSizeStops[idx])
  }

  function adjustTextSize(deltaSteps) {
    applyTextSizeStop(currentTextIndex() + deltaSteps)
  }

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  Component.onCompleted: {
    refresh()
    // Known before the panel first opens, so it opens on the slider.
    if (root.brightness) root.brightness.read()
  }
  Component.onDestruction: {
    if (root.brightnessWatched) root.brightnessWatched.unwatch("monitor-panel")
    KeyboardBrightness.unwatch("monitor-panel")
  }
  onBrightnessChanged: watchBrightness()

  // KeyboardPanel primes focus at open-time, so SUPER-bound IPC summons land
  // with j/k ready to navigate. Keep a default landing point, but don't paint
  // the cursor until hover or the first navigation key.
  onOpenedChanged: {
    watchBrightness()
    if (opened) KeyboardBrightness.watch("monitor-panel")
    else KeyboardBrightness.unwatch("monitor-panel")
    if (opened) {
      refresh()
      if (brightnessAvailable) {
        focusSection = "brightness"
        selectedIndex = -1
      } else {
        focusSection = "scale"
        selectedIndex = 0
      }
      cursorActive = false
    } else if (!textScaleProc.running) {
      textSizePreviewIndex = -1
    }
  }

  onBrightnessAvailableChanged: clampCursor()
  onKeyboardAvailableChanged: clampCursor()
  onDisplaysChanged: clampCursor()
  onScaleValuesChanged: clampCursor()
  onVisibleSectionsChanged: clampCursor()

  // Only poll while the panel is open; the bar glyph tracks monitor count via
  // Quickshell.screens, and open-time refresh + Component.onCompleted cover the
  // rest. The brightness is DisplayBrightness's, read while the panel watches.
  Timer {
    interval: 5000
    running: root.opened
    repeat: true
    onTriggered: root.refresh()
  }

  Process {
    id: stateProc
    command: ["karchy-monitor-state"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var lines = String(text || "").split("\n")
        root.internalMonitor = String(lines[0] || "").trim()
        root.externalMonitor = String(lines[1] || "").trim()
        root.internalEnabled = String(lines[2] || "").trim() !== ""
        root.mirrorEnabled = String(lines[3] || "").trim() === root.externalMonitor && root.externalMonitor !== ""
        root.focusedMonitor = String(lines[4] || "").trim()
        root.monitorScale = root.normalizeScale(String(lines[5] || "").trim())
        root.updateDisplays(String(lines[6] || "[]").trim())
      }
    }
  }

  Process {
    id: nightLightStatusProc
    command: ["karchy-settings-nightlight", "status"]
    stdout: StdioCollector { waitForEnd: true; onStreamFinished: root.updateNightLight(text) }
  }

  // Answers with the status after the switch; if it failed, ask again so the
  // switch goes back to what is really showing.
  Process {
    id: nightLightSetProc
    stdout: StdioCollector { waitForEnd: true; onStreamFinished: root.updateNightLight(text) }
    onExited: function(exitCode) { if (exitCode !== 0) nightLightStatusProc.running = true }
  }

  Process {
    id: actionProc
    stdout: StdioCollector { waitForEnd: true }
    onRunningChanged: if (!running) root.refresh()
  }

  // Applies text size via the CLI, which rewrites the shell override file;
  // Style picks the new base-size up through its own file watch, so there's
  // nothing to refresh here.
  Process {
    id: textScaleProc
    stdout: StdioCollector { waitForEnd: true }
    // A size that wasn't applied leaves the slider at the size in effect.
    onExited: function(exitCode) {
      if (exitCode !== 0 && root.pendingTextSize < 0) root.textSizePreviewIndex = -1
    }
    onRunningChanged: {
      if (running) return
      var next = Model.textSizeAfterRun(root.pendingTextSize, root.textSizePreviewIndex,
                                        root.nearestTextStop(Style.font.baseSize))
      root.pendingTextSize = -1
      root.textSizePreviewIndex = next.preview
      if (next.run >= 0) root.setTextSize(next.run)
    }
  }

  // Clears the hover-suppression flag once the reflow triggered by a text-size
  // change has settled.
  Timer {
    id: reflowSettle
    interval: 300
    repeat: false
    onTriggered: root.reflowingText = false
  }

  // Once Style's base-size catches up to the pending choice, drop the preview
  // so the slider tracks the live value again. The change itself reflows the
  // panel, so suppress hover for a beat while it lands.
  Connections {
    target: Style
    function onFontBaseSizeChanged() {
      root.markReflowing()
      if (root.textSizePreviewIndex >= 0
          && root.nearestTextStop(Style.font.baseSize) === root.textSizePreviewIndex)
        root.textSizePreviewIndex = -1
    }
  }

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: Icons.glyph(Quickshell.screens.length > 1 ? "display.multiple" : "display")
    tooltipText: root.brightnessAvailable
      ? Commons.I18n.t("monitor.brightnessLevel").arg(Commons.I18n.formatNumber(Math.round(root.brightnessPercent)))
      : Commons.I18n.t("monitor.display")
    onPressed: function(b) { root.toggle() }
    onWheelMoved: function(delta) {
      if (!root.brightnessAvailable) return
      var wheel = Util.wheelSteps(root.wheelAccumulator, delta)
      root.wheelAccumulator = wheel.remainder
      if (wheel.steps === 0) return
      root.setBrightness(root.brightnessPercent + wheel.steps * 5)
      root.showBrightnessOsd(root.brightnessPercent)
    }
  }

  KeyboardPanel {
    id: panel
    anchorItem: button
    owner: root
    bar: root.bar
    open: root.opened
    focusTarget: panel.loadedContent
    contentWidth: panel.fittedContentWidth(Style.spacing.panelWidth)
    contentHeight: panel.fittedContentHeight(panel.loadedContentHeight, Style.spacing.panelMaxHeight)

    content: PanelKeyCatcher {
      id: keyCatcher
      property alias scrollArea: scrollArea
      implicitHeight: panelColumn.implicitHeight
      anchors.fill: parent
      onMoveRequested: function(dx, dy) {
        if (!root.cursorActive) { root.cursorActive = true; return }
        if (dy !== 0) root.moveCursor(dy)
        else if (dx !== 0) {
          if (root.focusSection === "brightness") root.adjustBrightness(dx * 5)
          // A step of the keyboard brightness keys.
          else if (root.focusSection === "keyboard") KeyboardBrightness.step(dx)
          else if (root.focusSection === "textsize") root.adjustTextSize(dx)
          else if (root.focusSection === "scale") root.moveCursorH(dx)
        }
      }
      onActivateRequested: if (root.cursorActive) root.activateCursor()
      onCloseRequested: root.close()
      onTabRequested: function(direction) { root.switchPanel(direction) }

      ScrollView {
        id: scrollArea
        anchors.fill: parent
        clip: true
        ScrollBar.horizontal.policy: ScrollBar.AlwaysOff
        // Room for the scrollbar beside the content while it shows.
        rightPadding: panelColumn.implicitHeight > height ? Style.spacing.xl : 0
        // A ScrollView places only its own scrollbar, so this one says where.
        ScrollBar.vertical: ListScrollBar {
          parent: scrollArea
          x: scrollArea.width - width
          y: scrollArea.topPadding
          height: scrollArea.availableHeight
        }
        WheelScroll { view: scrollArea.contentItem }
        Binding {
          target: scrollArea.contentItem
          property: "interactive"
          value: panelColumn.implicitHeight > scrollArea.height
        }

        Column {
          id: panelColumn
          width: scrollArea.availableWidth
          spacing: Style.spacing.panelGap

          // ---------- Hero: display icon · title/status ----------
          PanelHero {
            iconText: Icons.glyph(root.displays.length > 1 ? "display.multiple" : "display")
            title: Commons.I18n.t("monitor.display")
            // Which display the brightness below is for, as Sound's hero
            // names its output; the level is beside BRIGHTNESS.
            meta: root.brightnessAvailable ? root.screenLabel : Commons.I18n.t("monitor.fixedBrightness")
            fontFamily: root.bar.fontFamily
          }

          // ---------- Brightness ----------
          PanelSeparator {
            visible: root.brightnessAvailable
            foreground: root.panelText
          }

          Column {
            visible: root.brightnessAvailable
            width: parent.width
            spacing: Style.spacing.md

            Item {
              width: parent.width
              implicitHeight: Math.max(brightnessHeader.implicitHeight, brightnessPercent.implicitHeight)

              PanelSectionHeader {
                id: brightnessHeader
                text: Commons.I18n.t("monitor.brightness")
                foreground: root.panelText
                fontFamily: root.bar.fontFamily
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
              }

              Text {
                id: brightnessPercent
                textFormat: Text.PlainText
                text: Commons.I18n.formatNumber(Math.round(brightnessSlider.dragging ? brightnessSlider.liveValue : root.brightnessPercent)) + "%"
                color: Commons.Color.secondaryText(root.panelText, Commons.Color.popups.background)
                font.family: root.bar.fontFamily
                font.pixelSize: Style.font.caption
                font.bold: true
                anchors.right: parent.right
                anchors.rightMargin: 0
                anchors.verticalCenter: parent.verticalCenter
              }
            }

            CursorSurface {
              id: brightnessRow
              width: parent.width
              height: brightnessSlider.implicitHeight + Style.spacing.controlGap
              hasCursor: root.cursorActive && root.focusSection === "brightness" && root.selectedIndex === -1
              onHasCursorChanged: if (hasCursor) root.ensureCursorVisible(brightnessRow)
              foreground: root.panelText
              outline: true

              PanelSlider {
                id: brightnessSlider
                bar: root.bar
                anchors.fill: parent
                anchors.leftMargin: -knobSize / 2
                anchors.rightMargin: -knobSize / 2
                minimum: 1
                maximum: 100
                step: 1
                value: root.brightnessPercent
                integer: true
                accessibleName: Commons.I18n.t("monitor.brightness") + ", " + brightnessPercent.text
                // Applied while dragged, as the display takes it.
                onMoved: function(v) { root.setBrightness(v) }
                onReleased: function(v) { root.setBrightness(v) }
              }

              HoverHandler {
                onHoveredChanged: if (hovered && !root.reflowingText) {
                  root.cursorActive = true
                  root.focusSection = "brightness"
                  root.selectedIndex = -1
                }
              }
            }
          }

          // ---------- Keyboard brightness (a keyboard with a backlight) ----------
          // Under the screen's, as macOS's Control Center puts it beside the
          // display's. The percent beside the heading, as the screen's; Off
          // at the slider's start, which the keys reach too.
          PanelSeparator {
            visible: root.keyboardAvailable && !root.brightnessAvailable
            foreground: root.panelText
          }

          Column {
            visible: root.keyboardAvailable
            width: parent.width
            spacing: Style.spacing.md

            Item {
              width: parent.width
              implicitHeight: Math.max(keyboardHeader.implicitHeight, keyboardValue.implicitHeight)

              PanelSectionHeader {
                id: keyboardHeader
                text: Commons.I18n.t("monitor.keyboardBrightness")
                foreground: root.panelText
                fontFamily: root.bar.fontFamily
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
              }

              Text {
                id: keyboardValue
                readonly property int shown: Math.round(keyboardSlider.dragging ? keyboardSlider.liveValue : root.keyboardPercent)
                textFormat: Text.PlainText
                text: shown <= 0 ? Commons.I18n.t("monitor.keyboardOff") : Commons.I18n.formatNumber(shown) + "%"
                color: Commons.Color.secondaryText(root.panelText, Commons.Color.popups.background)
                font.family: root.bar.fontFamily
                font.pixelSize: Style.font.caption
                font.bold: true
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
              }
            }

            CursorSurface {
              id: keyboardRow
              width: parent.width
              height: keyboardSlider.implicitHeight + Style.spacing.controlGap
              hasCursor: root.cursorActive && root.focusSection === "keyboard"
              onHasCursorChanged: if (hasCursor) root.ensureCursorVisible(keyboardRow)
              foreground: root.panelText
              outline: true

              PanelSlider {
                id: keyboardSlider
                bar: root.bar
                anchors.fill: parent
                anchors.leftMargin: -knobSize / 2
                anchors.rightMargin: -knobSize / 2
                minimum: 0
                maximum: 100
                // A keyboard with a few levels stops at each of them.
                readonly property int levels: KeyboardBrightness.levels
                step: levels > 0 && levels <= 10 ? 100 / levels : 1
                tickCount: levels > 1 && levels <= 10 ? levels + 1 : 0
                value: root.keyboardPercent
                accessibleName: Commons.I18n.t("monitor.keyboardBrightness") + ", " + keyboardValue.text
                onMoved: function(v) { KeyboardBrightness.set(v) }
                onReleased: function(v) { KeyboardBrightness.set(v) }
              }

              HoverHandler {
                onHoveredChanged: if (hovered && !root.reflowingText) {
                  root.cursorActive = true
                  root.focusSection = "keyboard"
                  root.selectedIndex = -1
                }
              }
            }
          }

          // ---------- Night light ----------
          Toggle {
            flat: true
            id: nightLightRow
            visible: root.nightLightInstalled
            width: parent.width
            label: Commons.I18n.t("monitor.nightLight")
            description: Model.nightLightLabel(root.nightLightOn, root.nightLightUntil, Commons.I18n.t)
            checked: root.nightLightOn
            busy: root.nightLightBusy
            hasCursor: root.cursorActive && root.focusSection === "nightlight"
            onHasCursorChanged: if (hasCursor) root.ensureCursorVisible(nightLightRow)
            foreground: root.panelText
            fontFamily: root.bar.fontFamily
            onClicked: root.toggleNightLight()
            onHovered: function(isHovered) {
              if (!isHovered || root.reflowingText) return
              root.cursorActive = true
              root.focusSection = "nightlight"
              root.selectedIndex = -1
            }
          }

          // ---------- Stay awake (computers without a battery) ----------
          // Sits with night light: the two switches under brightness.
          Toggle {
            flat: true
            id: stayAwakeRow
            visible: root.stayAwakeOffered
            width: parent.width
            label: Commons.I18n.t("power.stayAwake")
            checked: root.stayAwake
            hasCursor: root.cursorActive && root.focusSection === "stayawake"
            onHasCursorChanged: if (hasCursor) root.ensureCursorVisible(stayAwakeRow)
            foreground: root.panelText
            fontFamily: root.bar.fontFamily
            onClicked: root.toggleStayAwake()
            onHovered: function(isHovered) {
              if (!isHovered || root.reflowingText) return
              root.cursorActive = true
              root.focusSection = "stayawake"
              root.selectedIndex = -1
            }
          }

          // ---------- Text size ----------
          PanelSeparator {
            foreground: root.panelText
          }

          Column {
            width: parent.width
            spacing: Style.spacing.md

            Item {
              width: parent.width
              implicitHeight: Math.max(textSizeHeader.implicitHeight, textSizePx.implicitHeight)

              PanelSectionHeader {
                id: textSizeHeader
                text: Commons.I18n.t("monitor.textSize")
                foreground: root.panelText
                fontFamily: root.bar.fontFamily
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
              }

              Text {
                id: textSizePx
                textFormat: Text.PlainText
                text: Commons.I18n.formatNumber(textSizeSlider.dragging
                       ? root.textSizeStops[Math.round(textSizeSlider.liveValue)]
                       : root.displayedTextPx()) + " px"
                color: Commons.Color.secondaryText(root.panelText, Commons.Color.popups.background)
                font.family: root.bar.fontFamily
                font.pixelSize: Style.font.caption
                font.bold: true
                anchors.right: parent.right
                anchors.rightMargin: 0
                anchors.verticalCenter: parent.verticalCenter
              }
            }

            CursorSurface {
              id: textSizeRow
              width: parent.width
              height: textSizeSlider.implicitHeight + Style.spacing.controlGap
              hasCursor: root.cursorActive && root.focusSection === "textsize" && root.selectedIndex === -1
              onHasCursorChanged: if (hasCursor) root.ensureCursorVisible(textSizeRow)
              foreground: root.panelText
              outline: true

              PanelSlider {
                id: textSizeSlider
                bar: root.bar
                anchors.fill: parent
                anchors.leftMargin: -knobSize / 2
                anchors.rightMargin: -knobSize / 2
                minimum: 0
                maximum: root.textSizeStops.length - 1
                step: 1
                integer: true
                tickCount: root.textSizeStops.length
                value: root.currentTextIndex()
                accessibleName: Commons.I18n.t("monitor.textSize") + ", " + textSizePx.text
                onReleased: function(v) { root.applyTextSizeStop(v) }
              }

              HoverHandler {
                onHoveredChanged: if (hovered && !root.reflowingText) {
                  root.cursorActive = true
                  root.focusSection = "textsize"
                  root.selectedIndex = -1
                }
              }
            }
          }

          // ---------- Scale ----------
          PanelSeparator {
            foreground: root.panelText
          }

          Column {
            width: parent.width
            spacing: Style.spacing.xl

            Item {
              width: parent.width
              implicitHeight: Math.max(scaleHeader.implicitHeight, scaleMonitor.implicitHeight)

              PanelSectionHeader {
                id: scaleHeader
                text: Commons.I18n.t("monitor.scale")
                foreground: root.panelText
                fontFamily: root.bar.fontFamily
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
              }

              // Name the monitor SCALE targets, since it only applies to the
              // focused one.
              Text {
                id: scaleMonitor
                textFormat: Text.PlainText
                text: root.labelFor(root.focusedMonitor)
                // Only worth naming when more than one display is in play.
                visible: root.focusedMonitor !== "" && root.enabledDisplayCount > 1
                color: Commons.Color.secondaryText(root.panelText, Commons.Color.popups.background)
                font.family: root.bar.fontFamily
                font.pixelSize: Style.font.caption
                font.bold: true
                anchors.right: parent.right
                anchors.rightMargin: 0
                anchors.verticalCenter: parent.verticalCenter
              }
            }

            Grid {
              id: scaleRow
              width: parent.width
              columns: root.scaleValues.length
              spacing: Style.spacing.xs

              readonly property real cellWidth: root.scaleValues.length > 0
                ? (width - spacing * (columns - 1)) / columns
                : 0

              Repeater {
                model: root.scaleValues

                ScalePill {
                  required property string modelData
                  required property int index

                  scaleValue: modelData
                  scaleIndex: index
                  width: scaleRow.cellWidth
                }
              }
            }
          }

          // ---------- Monitors ----------
          PanelSeparator {
            visible: root.displays.length > 1
            foreground: root.panelText
          }

          Column {
            width: parent.width
            spacing: Style.spacing.xl
            visible: root.displays.length > 1

            PanelSectionHeader {
              text: Commons.I18n.t("monitor.displays")
              foreground: root.panelText
              fontFamily: root.bar.fontFamily
            }

            Repeater {
              model: root.displays

              MonitorRow {
                required property var modelData
                required property int index

                width: panelColumn.width
                display: modelData
                rowIndex: index
              }
            }
          }

          PanelSettingsLink {
            id: settingsLink
            owner: root
            text: Commons.I18n.t("monitor.settings")
            hasCursor: root.cursorActive && root.focusSection === "settings"
            onHasCursorChanged: if (hasCursor) root.ensureCursorVisible(settingsLink)
            foreground: root.panelText
            surface: root.panelSurface
            fontFamily: root.bar.fontFamily
            onHovered: function(on) {
              if (!on || root.reflowingText) return
              root.cursorActive = true
              root.focusSection = "settings"
              root.selectedIndex = -1
            }
          }

          Item {
            width: parent.width
            height: Style.size(4)
          }
        }
      }
    }
  }

  component ScalePill: Button {
    id: pill
    required property string scaleValue
    required property int scaleIndex

    text: Commons.I18n.formatNumber(root.effectiveScale(scaleValue)) + "x"
    fontSize: Style.font.caption
    foreground: root.panelText
    fontFamily: root.bar.fontFamily
    horizontalPadding: Style.spacing.sm
    verticalPadding: Style.spacing.controlPaddingY
    bordered: true

    active: root.activeScaleIndex() === scaleIndex
    hasCursor: root.cursorActive && root.focusSection === "scale" && root.selectedIndex === scaleIndex

    onClicked: root.setScale(scaleValue)
    onHovered: function(isHovered) {
      if (!isHovered || root.reflowingText) return
      root.cursorActive = true
      root.focusSection = "scale"
      root.selectedIndex = pill.scaleIndex
    }
  }

  component MonitorRow: CursorSurface {
    id: monitorRow
    required property var display
    required property int rowIndex

    readonly property bool isFocused: display && display.focused
    readonly property bool isMain: display && display.name === MainDisplay.name
    readonly property bool canToggle: display && (!display.enabled || root.enabledDisplayCount > 1)

    hasCursor: root.cursorActive && root.focusSection === "monitors" && root.selectedIndex === rowIndex
    onHasCursorChanged: if (hasCursor) root.ensureCursorVisible(monitorRow)
    current: isFocused
    foreground: root.panelText
    fill: Style.hoverFillFor(root.panelText, Commons.Color.accent)
    currentFill: Style.selectedFillFor(root.panelText, Commons.Color.accent)
    implicitHeight: monitorInner.implicitHeight + Style.spacing.xl
    opacity: canToggle ? 1.0 : 0.45

    Row {
      id: monitorInner
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      anchors.leftMargin: Style.spacing.md
      anchors.rightMargin: Style.spacing.md
      spacing: Style.spacing.lg

      Text {
        text: Icons.glyph("display")
        color: root.panelText
        font.family: Icons.family
        font.pixelSize: Style.font.icon
        width: Style.spacing.iconColumn
        horizontalAlignment: Text.AlignHCenter
        anchors.verticalCenter: parent.verticalCenter
      }

      // Named as Settings › Displays names it ("38GL950G").
      Text {
        textFormat: Text.PlainText
        text: DisplaysModel.displayName(monitorRow.display)
        color: root.panelText
        font.family: root.bar.fontFamily
        font.pixelSize: Style.font.body
        elide: Text.ElideRight
        width: parent.width - Style.spacing.iconColumn - Style.spacing.xxxl - Style.size(16)
          - (mainLabel.visible ? mainLabel.width + monitorInner.spacing : 0)
        anchors.verticalCenter: parent.verticalCenter
      }

      Text {
        id: mainLabel
        visible: monitorRow.isMain && root.displays.length > 1
        textFormat: Text.PlainText
        text: Commons.I18n.t("monitor.main")
        color: Commons.Color.secondaryText(root.panelText, Commons.Color.popups.background)
        font.family: root.bar.fontFamily
        font.pixelSize: Style.font.caption
        anchors.verticalCenter: parent.verticalCenter
      }

      Text {
        textFormat: Text.PlainText
        text: monitorRow.display.enabled ? Icons.glyph("ui.check") : ""
        color: root.panelText
        font.family: Icons.family
        font.pixelSize: Style.font.icon
        width: Style.size(14)
        horizontalAlignment: Text.AlignRight
        anchors.verticalCenter: parent.verticalCenter
      }
    }

    MouseArea {
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: monitorRow.canToggle ? Qt.PointingHandCursor : Qt.ArrowCursor
      onContainsMouseChanged: if (containsMouse && !root.reflowingText) {
        root.cursorActive = true
        root.focusSection = "monitors"
        root.selectedIndex = monitorRow.rowIndex
      }
      onClicked: if (monitorRow.canToggle) root.toggleDisplay(monitorRow.display.name, monitorRow.display.enabled)
    }
  }
}
