import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.UPower
import qs.Commons as Commons
import "Model.js" as Model

// What the battery is doing, for the bar's power panel and for the top of
// Settings › Power, so both say the same thing (D-286): the charge from
// UPower's display device, and from `karchy-battery-status --shell` the
// readings it works out (the time left or to full, from the draw now; the
// charge limit; the size and cycles). `refresh()` reads the script again;
// the panel does every few seconds while open (its draw is live), the page
// with `followChanges` when UPower's readings change.
Item {
  id: root
  visible: false

  property var info: ({})
  property bool followChanges: false

  readonly property var device: UPower.displayDevice
  readonly property bool present: !!(device && device.isPresent)

  function states() {
    return {
      Charging: UPowerDeviceState.Charging,
      Discharging: UPowerDeviceState.Discharging,
      FullyCharged: UPowerDeviceState.FullyCharged,
      PendingCharge: UPowerDeviceState.PendingCharge
    }
  }

  readonly property bool discharging: present && UPower.onBattery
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

  readonly property bool chargeThresholdActive: Model.chargeThresholdActive(device, discharging, states(), chargeRateFresh)
  readonly property bool fullyCharged: present && device.state === UPowerDeviceState.FullyCharged && !chargeThresholdActive
  // 0..1 charge level.
  readonly property real fraction: Model.batteryFraction(device)
  readonly property bool full: fullyCharged || (!discharging && fraction >= 1)
  readonly property bool flowIdle: full || chargeThresholdActive
  readonly property bool charging: present && !UPower.onBattery && !flowIdle

  // The script's time only while its reading flows the way the battery does
  // now: the last one, from before the charger went in or out, is the other way.
  readonly property string flowTime: (discharging ? info.state === "discharging" : info.state === "charging")
    ? (info.time || "") : ""
  // "Charging, 1h 20m until full", "45m left", "Fully charged" (Model.statusLine).
  readonly property string statusText: Model.statusLine(device, discharging, states(), chargeRateFresh, flowTime, Commons.I18n.t)

  function iconName() {
    return Model.batteryIcon(device, discharging, states(), chargeRateFresh)
  }

  // A reading of the script in the current language's digits ("13,1W").
  function reading(raw) {
    return Model.localizeReading(raw, Commons.I18n.formatNumber)
  }

  function refresh() {
    if (present && !proc.running) proc.running = true
  }

  Connections {
    target: root.followChanges ? root.device : null
    ignoreUnknownSignals: true
    function onPercentageChanged() { root.refresh() }
    function onStateChanged() { root.refresh() }
    function onChangeRateChanged() { root.refresh() }
  }

  Connections {
    target: root.followChanges ? UPower : null
    ignoreUnknownSignals: true
    function onOnBatteryChanged() { root.refresh() }
  }

  Component.onCompleted: if (followChanges) refresh()
  onPresentChanged: if (followChanges) refresh()
  onFollowChangesChanged: if (followChanges) refresh()

  Process {
    id: proc
    command: ["karchy-battery-status", "--shell"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var next = Model.parseKeyValue(text)
        // Keep the last good reading when a refresh briefly returns nothing,
        // as around a plug or unplug, so nothing collapses mid-change.
        if (Object.keys(next).length > 0) root.info = next
      }
    }
  }
}
