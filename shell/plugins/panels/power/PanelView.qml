import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Model.js" as Model

// What the bar's power panel shows: the battery now (its charge, what it is
// doing, its size and health), its last 24 hours (BatteryHistory.qml, with
// the screen-on time, the battery used, and what the last sleep drew), the
// power modes, Stay awake and the way to Settings › Power.
//
// Panel.qml holds this in its popup; it is its own component so that
// tools/shell-render can draw it without a bar (PowerPanelGallery.qml).
// `batteryReading` is the Panel's BatteryReading, which its bar button reads
// too; `host` is the Panel (close, showSettings, switchPanel), or null where
// nothing hosts it; `bar` gives the font and the shell's services (the
// battery service's tallies, the idle service's Stay awake).
//
// Keyboard: the arrows (h/j/k/l) walk the power modes, Stay awake and the
// settings link; Enter uses the one the cursor is on; Tab goes to the next
// panel; Escape closes.
PanelKeyCatcher {
  id: root

  property var host: null
  property QtObject bar: null
  property var batteryReading: null
  property bool opened: false
  property color panelText: Commons.Color.popups.text
  property color panelSurface: Commons.Color.popups.background

  property var systemInfo: ({})
  property var profiles: []
  property string activeProfile: ""
  property int profileIndex: 0
  property bool cursorActive: false
  // The keyboard cursor walks the profiles, the Stay awake switch, then the
  // "Power settings…" link.
  property bool stayAwakeCursor: false
  property bool settingsCursor: false
  readonly property var batteryInfo: batteryReading ? batteryReading.info : ({})
  readonly property bool batteryPresent: batteryReading ? batteryReading.present : false
  // The battery's last 24 hours, from the battery service's hourly tallies;
  // drawn again while the panel is open, when they change and as time passes.
  readonly property var batteryService: bar && bar.shell ? bar.shell.serviceFor("karchy.battery") : null
  property var usage: Model.usageChart(null, 0)

  function refreshUsage() {
    usage = Model.usageChart(batteryService ? batteryService.usage : null, Math.floor(Date.now() / 1000))
  }

  Connections {
    target: root.opened ? root.batteryService : null
    ignoreUnknownSignals: true
    function onUsageChanged() { root.refreshUsage() }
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
    return Icons.glyph(batteryReading.iconName())
  }

  function profileIcon(name) {
    return Icons.glyph(Model.profileIcon(name))
  }

  readonly property bool fullyCharged: batteryReading.fullyCharged
  readonly property bool discharging: batteryReading.discharging
  readonly property bool chargeThresholdActive: batteryReading.chargeThresholdActive
  readonly property bool batteryFull: batteryReading.full
  readonly property bool batteryFlowIdle: batteryReading.flowIdle
  // 0..1 charge level, used by the visual progress bar.
  readonly property real batteryFraction: batteryReading.fraction
  readonly property bool charging: batteryReading.charging

  readonly property color batteryFillColor: {
    return root.panelText
  }

  function reading(raw) {
    return batteryReading.reading(raw)
  }

  readonly property string heroStatusText: batteryReading.statusText

  function refresh() {
    if (!batteryPresent) return

    batteryReading.refresh()
    refreshUsage()
    if (!profilesProc.running) profilesProc.running = true
    if (!systemProc.running) systemProc.running = true
  }

  function updateKeyValue(raw, targetName) {
    var next = Model.parseKeyValue(raw)
    // Keep last known good data if a refresh briefly returns nothing — happens
    // around AC plug/unplug events. Avoids the section collapsing mid-transition.
    if (Object.keys(next).length === 0) return
    systemInfo = next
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

  // Each opening: the tallies up to now, so the last stretch is in the
  // picture, fresh readings, and the cursor back at the mode in use.
  property bool wasOpen: false
  function syncOpened() {
    if (opened === wasOpen) return
    wasOpen = opened
    if (!opened || !batteryPresent) return
    if (batteryService) batteryService.recordUsage(false)
    refresh()
    var idx = profiles.indexOf(activeProfile)
    profileIndex = idx >= 0 ? idx : 0
    cursorActive = false
    stayAwakeCursor = false
    settingsCursor = false
  }
  onOpenedChanged: syncOpened()
  Component.onCompleted: syncOpened()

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

  implicitHeight: column.implicitHeight
  onMoveRequested: function(dx, dy) {
    if (!root.cursorActive) { root.cursorActive = true; return }
    if (dx !== 0) root.moveCursor(dx)
    else if (dy !== 0) root.moveCursor(dy)
  }
  onActivateRequested: {
    if (!root.cursorActive) return
    if (root.settingsCursor) { if (root.host) root.host.showSettings() }
    else if (root.stayAwakeCursor) root.toggleStayAwake()
    else root.activateSelectedProfile()
  }
  onCloseRequested: if (root.host) root.host.close()
  onTabRequested: function(direction) { if (root.host) root.host.switchPanel(direction) }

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
      implicitHeight: Style.size(8)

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
      uniformColumns: true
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
        { label: Commons.I18n.t("power.batteryHealth"), value: root.reading(root.batteryInfo.health) || "—" },
        {
          label: root.chargeThresholdActive ? Commons.I18n.t("power.batteryState") : (root.discharging ? Commons.I18n.t("power.discharging") : Commons.I18n.t("power.charging")),
          value: root.chargeThresholdActive ? Commons.I18n.t("power.holding") : (root.batteryFull ? "—" : root.reading(root.batteryInfo.rate))
        }
      ]
    }

    // ---------- Last 24 hours: level, external power, use, sleep ----------
    PanelSeparator {
      foreground: root.panelText
    }

    Column {
      width: parent.width
      spacing: Style.spacing.xl

      PanelSectionHeader {
        text: Commons.I18n.t("power.last24Hours")
        foreground: root.panelText
        fontFamily: root.bar.fontFamily
      }

      BatteryHistory {
        width: parent.width
        usage: root.usage
        label: Commons.I18n.t("power.last24Hours")
        foreground: root.panelText
        surface: root.panelSurface
        fontFamily: root.bar.fontFamily
      }

      // The last sleep on battery is karchy-laptop's sleep hook's
      // measure: what it drew, and how long the charge now would last
      // asleep at that. The pointer on the draw says the rest.
      KeyValueGrid {
        width: parent.width
        columns: 2
        justify: true
        uniformColumns: true
        fontSize: Style.font.bodySmall
        foreground: root.panelText
        surface: root.panelSurface
        fontFamily: root.bar.fontFamily
        rows: [
          { label: Commons.I18n.t("power.screenOn"), value: Model.duration(root.usage.screen, Commons.I18n.t, Commons.I18n.formatNumber) },
          { label: Commons.I18n.t("power.batteryUsed"), value: Commons.I18n.formatNumber(Math.round(root.usage.used)) + "%" },
          {
            label: Commons.I18n.t("power.sleepDrain"),
            value: Model.sleepDrain(root.batteryInfo, Commons.I18n.t, Commons.I18n.formatNumber),
            tooltip: Model.sleepDetails(root.batteryInfo, Commons.I18n.t, Commons.I18n.formatNumber),
            color: Model.sleepShallow(root.batteryInfo) ? Commons.Color.status.warning : root.panelText
          },
          { label: Commons.I18n.t("power.standbyTime"), value: root.batteryInfo.sleep_standby || "" }
        ]
      }
    }

    // ---------- Power profile picker ----------
    PanelSeparator {
      foreground: root.panelText
    }

    Column {
      width: parent.width
      spacing: Style.spacing.xl

      PanelSectionHeader {
        text: Commons.I18n.t("power.powerProfile")
        foreground: root.panelText
        fontFamily: root.bar.fontFamily
      }

      Row {
        id: profileRow
        width: parent.width
        spacing: Style.spacing.md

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
            verticalPadding: Style.spacing.controlPaddingY + Style.spacing.xxs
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
      owner: root.host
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
