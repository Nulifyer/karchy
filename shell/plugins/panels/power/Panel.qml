import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.UPower
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Model.js" as Model

Panel {
  id: root
  moduleName: "karchy.power"
  ipcTarget: "karchy.power"
  settingsSection: "power"
  // manageIpc: false so this panel can own the single IpcHandler the target
  // permits — needed for the togglePercentage method below.
  manageIpc: false
  property var batteryInfo: ({})
  property var systemInfo: ({})
  property var profiles: []
  property string activeProfile: ""
  property int profileIndex: 0
  property bool cursorActive: false
  // The keyboard cursor walks the profiles, the Stay awake switch, then the
  // "Power settings…" link.
  property bool stayAwakeCursor: false
  property bool settingsCursor: false
  readonly property bool showPercentage: setting("showPercentage", false) === true
  // With the percentage shown the button paints a text block wider than an
  // icon, so the open-panel mark takes the painted width instead of the
  // icon-sized fraction of the slot the fallback assumes.
  readonly property real openPanelIndicatorWidth: showPercentage && !button.vertical ? button.glyphPaintedWidth : 0
  readonly property bool batteryPresent: {
    var device = UPower.displayDevice
    return !!(device && device.isPresent)
  }

  function upowerStates() {
    return {
      Charging: UPowerDeviceState.Charging,
      Discharging: UPowerDeviceState.Discharging,
      FullyCharged: UPowerDeviceState.FullyCharged,
      PendingCharge: UPowerDeviceState.PendingCharge
    }
  }

  function selectProfileByDelta(delta) {
    profileIndex = Model.selectProfileIndex(profileIndex, delta, profiles)
  }

  // One line of stops: each profile, then Stay awake (when the idle service
  // is there to keep it), then the settings link.
  function moveCursor(delta) {
    if (settingsCursor) {
      if (delta < 0) {
        settingsCursor = false
        stayAwakeCursor = idle !== null
      }
    } else if (stayAwakeCursor) {
      stayAwakeCursor = false
      if (delta > 0) settingsCursor = true
    } else if (delta > 0 && profileIndex >= profiles.length - 1) {
      if (idle !== null) stayAwakeCursor = true
      else settingsCursor = true
    } else {
      selectProfileByDelta(delta)
    }
  }

  // Stay awake belongs to the idle service, which keeps it across restarts
  // (~/.local/state/karchy/indicators/stay-awake); the bar's indicator shows
  // while it is on.
  readonly property var idle: bar && bar.shell ? bar.shell.serviceFor("karchy.idle") : null
  readonly property bool stayAwake: idle ? idle.stayAwake === true : false

  function toggleStayAwake() {
    if (root.idle) root.idle.setIdleEnabled(root.stayAwake)
  }

  function activateSelectedProfile() {
    if (profileIndex < 0 || profileIndex >= profiles.length) return
    setProfile(profiles[profileIndex])
  }

  function batteryIcon() {
    var device = UPower.displayDevice
    return Icons.glyph(Model.batteryIcon(device, root.discharging, upowerStates(), root.chargeRateFresh))
  }

  function profileIcon(name) {
    return Icons.glyph(Model.profileIcon(name))
  }

  readonly property bool fullyCharged: {
    var device = UPower.displayDevice
    return device && device.isPresent && device.state === UPowerDeviceState.FullyCharged && !root.chargeThresholdActive
  }
  readonly property bool discharging: {
    var device = UPower.displayDevice
    return !!(device && device.isPresent && UPower.onBattery)
  }
  // False from the moment external power arrives until the battery has had
  // time to report a charge rate measured with it. Some batteries refresh
  // the rate only every half minute, and until then it reads 0 W.
  property bool chargeRateFresh: true
  onDischargingChanged: {
    chargeRateFresh = discharging
    if (discharging) chargeRateSettle.stop()
    else chargeRateSettle.restart()
  }
  Timer {
    id: chargeRateSettle
    interval: 90000
    onTriggered: root.chargeRateFresh = true
  }
  readonly property bool chargeThresholdActive: {
    var device = UPower.displayDevice
    return Model.chargeThresholdActive(device, root.discharging, upowerStates(), root.chargeRateFresh)
  }
  readonly property bool batteryFull: fullyCharged || (!root.discharging && batteryFraction >= 1)
  readonly property bool batteryFlowIdle: batteryFull || chargeThresholdActive

  // 0..1 charge level, used by the visual progress bar.
  readonly property real batteryFraction: {
    var d = UPower.displayDevice
    return Model.batteryFraction(d)
  }

  readonly property bool charging: {
    var d = UPower.displayDevice
    return d && d.isPresent && !UPower.onBattery && !root.batteryFlowIdle
  }

  readonly property color batteryFillColor: {
    return root.panelText
  }

  // The battery script's readings in the current language's digits; the
  // time field already comes translated, so it is shown as it arrives.
  function reading(raw) {
    return Model.localizeReading(raw, Commons.I18n.formatNumber)
  }

  // "Charging, 1h 20m until full", "45m left", "Fully charged" (Model.statusLine).
  // The script's time only while its reading flows the way the battery does
  // now: the last one, from before the charger went in or out, is the other way.
  readonly property string flowTime: (root.discharging ? root.batteryInfo.state === "discharging" : root.batteryInfo.state === "charging")
    ? (root.batteryInfo.time || "") : ""
  readonly property string heroStatusText: Model.statusLine(UPower.displayDevice, root.discharging, upowerStates(),
    root.chargeRateFresh, root.flowTime, Commons.I18n.t)

  function refresh() {
    if (!batteryPresent) return

    if (!batteryProc.running) batteryProc.running = true
    if (!profilesProc.running) profilesProc.running = true
    if (!systemProc.running) systemProc.running = true
  }

  function updateKeyValue(raw, targetName) {
    var next = Model.parseKeyValue(raw)
    // Keep last known good data if a refresh briefly returns nothing — happens
    // around AC plug/unplug events. Avoids the section collapsing mid-transition.
    if (Object.keys(next).length === 0) return
    if (targetName === "battery") batteryInfo = next
    else systemInfo = next
  }

  function updateProfiles(raw) {
    var parsed = Model.parseProfiles(raw, profileIndex)
    // Same guard as battery: preserve the last known profile list across
    // transient empty payloads so the buttons don't blink out.
    if (parsed.profiles.length === 0) return
    profiles = parsed.profiles
    activeProfile = parsed.activeProfile
    profileIndex = parsed.profileIndex
    if (opened && !cursorActive) {
      var idx = profiles.indexOf(activeProfile)
      if (idx >= 0) profileIndex = idx
    }
  }

  function setProfile(profile) {
    if (!profile || actionProc.running) return
    actionProc.command = ["karchy-powerprofiles-set", root.discharging ? "battery" : "ac", profile]
    actionProc.running = true
  }

  function togglePercentage() {
    root.settings = Object.assign({}, root.settings, { showPercentage: !root.showPercentage })
    if (root.bar && root.bar.shell) root.bar.shell.updateEntryInline(root.moduleName, root.settings)
  }

  ShellIpc {
    target: "karchy.power"

    function open() { root.open() }
    function close() { root.close() }
    function show() { root.open() }
    function hide() { root.close() }
    function toggle() { root.toggle() }
    function togglePercentage() { root.togglePercentage() }
  }

  onOpenedChanged: {
    if (opened) {
      if (!batteryPresent) {
        // Deferred: closing here writes the very property whose change
        // is being notified, which QML reports as a binding loop for
        // Panel.opened on every open attempt without a battery.
        Qt.callLater(function() { root.close() })
        return
      }

      refresh()
      var idx = profiles.indexOf(activeProfile)
      profileIndex = idx >= 0 ? idx : 0
      cursorActive = false
      stayAwakeCursor = false
      settingsCursor = false
    }
  }

  onBatteryPresentChanged: if (!batteryPresent) close()

  visible: batteryPresent
  implicitWidth: batteryPresent ? button.implicitWidth : 0
  implicitHeight: batteryPresent ? button.implicitHeight : 0

  Process {
    id: batteryProc
    command: ["karchy-battery-status", "--shell"]
    stdout: StdioCollector { waitForEnd: true; onStreamFinished: root.updateKeyValue(text, "battery") }
  }

  Process {
    id: profilesProc
    command: ["karchy-powerprofiles-list", "--active-state"]
    stdout: StdioCollector { waitForEnd: true; onStreamFinished: root.updateProfiles(text) }
  }

  Process {
    id: systemProc
    command: ["karchy-system-stats"]
    stdout: StdioCollector { waitForEnd: true; onStreamFinished: root.updateKeyValue(text, "system") }
  }

  Process {
    id: actionProc
    onExited: root.refresh()
  }

  Timer { interval: 5000; running: root.opened; repeat: true; onTriggered: root.refresh() }

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: root.batteryIcon()
    labelText: root.showPercentage && !vertical ? Commons.I18n.formatNumber(Math.round(root.batteryFraction * 100)) + "%" : ""
    slotSize: Style.bar.iconSlot * (root.showPercentage && !vertical ? 2 : 1)
    tooltipText: ""
    onPressed: function(b) {
      if (!root.batteryPresent) return
      if (b === Qt.RightButton) root.togglePercentage()
      else root.toggle()
    }
  }

  KeyboardPanel {
    id: panel
    anchorItem: button
    owner: root
    bar: root.bar
    open: root.opened && root.batteryPresent
    focusTarget: panel.loadedContent
    contentWidth: panel.fittedContentWidth(Style.space(380))
    contentHeight: panel.fittedContentHeight(panel.loadedContentHeight)

    content: PanelKeyCatcher {
      id: keyCatcher
      anchors.fill: parent
      implicitHeight: column.implicitHeight
      onMoveRequested: function(dx, dy) {
        if (!root.cursorActive) { root.cursorActive = true; return }
        if (dx !== 0) root.moveCursor(dx)
        else if (dy !== 0) root.moveCursor(dy)
      }
      onActivateRequested: {
        if (!root.cursorActive) return
        if (root.settingsCursor) root.showSettings()
        else if (root.stayAwakeCursor) root.toggleStayAwake()
        else root.activateSelectedProfile()
      }
      onCloseRequested: root.close()
      onTabRequested: function(direction) { root.switchPanel(direction) }

      Column {
        id: column
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        spacing: Style.spacing.panelGap

        // ---------- Hero: battery icon · title/status · percentage ----------
        PanelHero {
          iconText: root.batteryIcon()
          title: Commons.I18n.t("power.battery")
          meta: root.heroStatusText
          fontFamily: root.bar.fontFamily
          trailingControl: Component {
            Text {
              textFormat: Text.PlainText
              text: root.reading(root.batteryInfo.percentage) || "—"
              color: root.panelText
              font.family: root.bar.fontFamily
              font.pixelSize: Style.font.displayLarge
              font.bold: true
              font.features: { "tnum": 1 }
            }
          }
        }

        // ---------- Battery progress bar ----------
        Item {
          width: parent.width
          implicitHeight: Style.space(8)

          Rectangle {
            id: barTrack
            anchors.fill: parent
            radius: height / 2
            color: Qt.rgba(root.panelText.r, root.panelText.g, root.panelText.b, 0.12)
          }

          Rectangle {
            id: barFill
            anchors.left: barTrack.left
            anchors.verticalCenter: barTrack.verticalCenter
            height: barTrack.height
            radius: barTrack.radius
            color: root.batteryFillColor
            width: Math.max(barTrack.height, barTrack.width * root.batteryFraction)

            Behavior on width { NumberAnimation { duration: Style.duration(320); easing.type: Easing.OutCubic } }
            Behavior on color { ColorAnimation { duration: Style.duration(220) } }

            // Subtle pulse while charging — visible signal that energy is flowing in.
            SequentialAnimation on opacity {
              running: root.charging && !root.fullyCharged && root.opened && !Style.reduceMotion
              loops: Animation.Infinite
              alwaysRunToEnd: true
              NumberAnimation { from: 1.0; to: 0.55; duration: Style.duration(950); easing.type: Easing.InOutSine }
              NumberAnimation { from: 0.55; to: 1.0; duration: Style.duration(950); easing.type: Easing.InOutSine }
            }
          }
        }

        // ---------- Stats ----------
        // Visibility is intentionally only gated by "we've ever loaded data" so
        // the section never collapses mid-transition. fullyCharged is *not* part
        // of the condition: UPower briefly reports FullyCharged on plug-in when
        // the battery sits above the charge-control start threshold, and we
        // refuse to flicker the whole panel for that ~1s window.
        KeyValueGrid {
          visible: root.batteryInfo.percentage !== undefined
          width: parent.width
          columns: 2
          justify: true
          fontSize: Style.font.bodySmall
          foreground: root.panelText
          surface: root.panelSurface
          fontFamily: root.bar.fontFamily
          rows: [
            { label: Commons.I18n.t("power.batterySize"), value: root.reading(root.batteryInfo.size) },
            {
              label: root.chargeThresholdActive ? Commons.I18n.t("power.chargeLimit") : (root.discharging ? Commons.I18n.t("power.timeLeft") : Commons.I18n.t("power.timeToFull")),
              value: root.chargeThresholdActive ? (root.reading(root.batteryInfo.threshold) || "—") : (root.batteryFlowIdle ? "—" : (root.batteryInfo.time || "—"))
            },
            { label: Commons.I18n.t("power.chargeCycles"), value: root.reading(root.batteryInfo.cycles) || "—" },
            {
              label: root.chargeThresholdActive ? Commons.I18n.t("power.batteryState") : (root.discharging ? Commons.I18n.t("power.discharging") : Commons.I18n.t("power.charging")),
              value: root.chargeThresholdActive ? Commons.I18n.t("power.holding") : (root.batteryFull ? "—" : root.reading(root.batteryInfo.rate))
            }
          ]
        }

        // ---------- Power profile picker ----------
        PanelSeparator {
          foreground: root.panelText
        }

        Column {
          width: parent.width
          spacing: Style.space(10)

          PanelSectionHeader {
            text: Commons.I18n.t("power.powerProfile")
            foreground: root.panelText
            fontFamily: root.bar.fontFamily
          }

          Row {
            id: profileRow
            width: parent.width
            spacing: Style.space(6)

            readonly property real cellWidth: root.profiles.length > 0
              ? (width - spacing * (root.profiles.length - 1)) / root.profiles.length
              : 0

            Repeater {
              model: root.profiles
              Button {
                required property var modelData
                required property int index
                width: profileRow.cellWidth
                iconText: root.profileIcon(String(modelData))
                iconSize: Style.font.icon
                text: Model.profileLabel(modelData, Commons.I18n.t)
                fontSize: Style.font.bodySmall
                foreground: root.panelText
                fontFamily: root.bar.fontFamily
                horizontalPadding: Style.spacing.controlPaddingX
                verticalPadding: Style.spacing.controlPaddingY + Style.space(2)
                bordered: true
                active: root.activeProfile === modelData
                hasCursor: root.cursorActive && !root.stayAwakeCursor && !root.settingsCursor && root.profileIndex === index
                onClicked: root.setProfile(modelData)
                onHovered: function(h) {
                  if (h) {
                    root.cursorActive = true
                    root.stayAwakeCursor = false
                    root.settingsCursor = false
                    root.profileIndex = index
                  }
                }
              }
            }
          }
        }

        // ---------- Stay awake ----------
        PanelSeparator {
          visible: root.idle !== null
          foreground: root.panelText
        }

        Toggle {
          flat: true
          visible: root.idle !== null
          width: parent.width
          label: Commons.I18n.t("power.stayAwake")
          checked: root.stayAwake
          hasCursor: root.cursorActive && root.stayAwakeCursor
          foreground: root.panelText
          fontFamily: root.bar.fontFamily
          onClicked: root.toggleStayAwake()
          onHovered: function(h) {
            if (h) {
              root.cursorActive = true
              root.stayAwakeCursor = true
              root.settingsCursor = false
            }
          }
        }

        PanelSettingsLink {
          owner: root
          text: Commons.I18n.t("power.settings")
          hasCursor: root.cursorActive && root.settingsCursor
          foreground: root.panelText
          surface: root.panelSurface
          fontFamily: root.bar.fontFamily
          onHovered: function(on) {
            if (!on) return
            root.cursorActive = true
            root.stayAwakeCursor = false
            root.settingsCursor = true
          }
        }
      }
    }
  }
}
