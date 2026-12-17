import Quickshell
import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "../../Commons/BluetoothControlModel.js" as BluetoothModel

// Settings › Bluetooth: the adapter on or off, this computer's Bluetooth
// name and whether others can find it, the paired devices, and adding one.
//
// Everything is BluetoothControl's (qs.Commons), which the bar's Bluetooth
// panel shows too: the same devices, the same pairing in progress, one scan.
// Pairing asks what the device asks (D-95): a code to compare, a code to
// type on the device, or the device's own PIN.
//
// On or off is kept across restarts by itself (karchy-bluetooth-power moves
// the rfkill block, which systemd restores), so there is no separate "on at
// startup" setting. Connecting, disconnecting and forgetting go through
// karchy-bluetooth-device.
ColumnLayout {
  id: root
  spacing: Style.spacing.xxl

  property var settings: null
  property var target: ({})
  readonly property bool wide: width >= Style.spacing.formWide

  readonly property var adapter: BluetoothControl.adapter
  readonly property bool on: BluetoothControl.enabled
  // The devices this computer knows, the connected ones first (one being
  // paired is connected already); rows of primitives, as the panel's
  // (BluetoothModel.deviceRow says why).
  readonly property var pairedRows: BluetoothControl.connectedDevices.concat(BluetoothControl.knownDevices)
    .map(function(d) { return root.row(d) })
  // Nearby devices that give the same name are one row, which opens to each
  // of them by address (BluetoothModel.discoveryRows), as in the panel.
  property var openGroups: ({})
  readonly property var nearbyRows: BluetoothModel.discoveryRows(BluetoothControl.discoveredDevices, openGroups, "")
  // "Add device" is open: the scan runs and nearby devices are listed.
  property bool adding: false
  readonly property var question: BluetoothControl.pairingQuestion

  function row(device) {
    var r = BluetoothModel.deviceRow(device)
    r.label = BluetoothModel.deviceLabel(device)
    r.trusted = device.trusted === true
    return r
  }

  function deviceFor(row) {
    return row ? BluetoothControl.deviceForAddress(row.address) : null
  }

  function statusText(row) {
    var pending = BluetoothControl.pendingAction(row.address)
    if (pending === "connecting") return Commons.I18n.t("bluetooth.connecting")
    if (pending === "disconnecting") return Commons.I18n.t("bluetooth.disconnecting")
    if (pending === "forgetting") return Commons.I18n.t("bluetooth.forgetting")
    if (BluetoothControl.pairingAddress === row.address) return Commons.I18n.t("bluetooth.pairing")
    if (BluetoothControl.pairFailureAddress === row.address && BluetoothControl.pairFailureText !== "")
      return BluetoothControl.pairFailureText
    if (!row.connected) return Commons.I18n.t("bluetooth.notConnected")
    // BlueZ reports the battery as a share of 1.
    return row.batteryAvailable
      ? Commons.I18n.t("bluetooth.connectedBattery").arg(Commons.I18n.formatNumber(Math.round(row.battery * 100)))
      : Commons.I18n.t("bluetooth.connectedStatus")
  }

  function toggleGroup(row) {
    var next = BluetoothModel.cloneMap(openGroups)
    if (row.expanded) delete next[row.groupKey]
    else next[row.groupKey] = true
    openGroups = next
  }

  function setAdding(value) {
    root.adding = value
    if (!value) root.openGroups = ({})
    if (value) BluetoothControl.scan("settings-bluetooth")
    else BluetoothControl.stopScan("settings-bluetooth")
  }

  // Off, or the adapter gone: nothing to add to.
  onOnChanged: if (!on) setAdding(false)

  // The device asked for is paired: it is in the list above now, and the
  // search has done its work.
  Connections {
    target: BluetoothControl
    function onPairingPairedChanged() { if (BluetoothControl.pairingPaired) root.setAdding(false) }
  }

  Component.onCompleted: BluetoothControl.attend("settings-bluetooth")
  Component.onDestruction: {
    BluetoothControl.leave("settings-bluetooth")
    BluetoothControl.stopScan("settings-bluetooth")
  }

  PageHeader {
    title: Commons.I18n.t("bluetooth.title")
    explanation: Commons.I18n.t("bluetooth.explanation")
  }

  // No adapter: the page is not in the list, and says why if it is opened anyway.
  EmptyState {
    visible: !BluetoothControl.available
    Layout.fillWidth: true
    Layout.topMargin: Style.size(40)
    centered: true
    iconName: "bluetooth.off"
    title: Commons.I18n.t("bluetooth.noBluetoothAdapter")
    body: Commons.I18n.t("bluetooth.noAdapterHint")
  }

  // ----------------------------------------------------------- this computer

  // Bluetooth on or off opens the page; the computer's name and whether
  // others can find it follow while it is on.
  Section {
    visible: BluetoothControl.available
    title: Commons.I18n.t("bluetooth.thisComputer")

    SettingRow {
      label: Commons.I18n.t("bluetooth.title")
      checked: root.on
      onToggled: BluetoothControl.togglePower()
    }

    GridLayout {
      visible: root.on
      Layout.fillWidth: true
      columns: root.wide ? 2 : 1
      columnSpacing: Style.spacing.xxl
      rowSpacing: Style.spacing.md

      SettingsLabel { text: Commons.I18n.t("bluetooth.name") }
      TextField {
        id: nameField
        Layout.fillWidth: true
        Accessible.name: Commons.I18n.t("bluetooth.nameName")
        // What other devices see. Saved on Enter or when the field is left.
        text: root.adapter ? root.adapter.name : ""
        maximumLength: 64
        function save() {
          if (text.trim() !== "") BluetoothControl.rename(text)
          else if (root.adapter) text = root.adapter.name
        }
        onAccepted: save()
        onActiveFocusChanged: if (!activeFocus) save()
      }
    }

    SettingRow {
      visible: root.on
      label: Commons.I18n.t("bluetooth.visible")
      info: Commons.I18n.t("bluetooth.visibleInfo")
      checked: root.adapter !== null && root.adapter.discoverable === true
      note: checked ? root.visibleNote() : ""
      onToggled: if (root.adapter) root.adapter.discoverable = !root.adapter.discoverable
    }
  }

  function visibleNote() {
    var name = root.adapter ? root.adapter.name : ""
    var seconds = root.adapter ? Number(root.adapter.discoverableTimeout) : 0
    if (!(seconds > 0)) return Commons.I18n.t("bluetooth.visibleNote").arg(name)
    var after = seconds >= 120 ? Commons.I18n.tn("common.minutes", Math.round(seconds / 60)).arg(Commons.I18n.formatNumber(Math.round(seconds / 60)))
      : Commons.I18n.tn("common.seconds", seconds).arg(Commons.I18n.formatNumber(seconds))
    return Commons.I18n.t("bluetooth.visibleNoteTimeout").arg(name).arg(after)
  }

  // ---------------------------------------------------------------- pairing

  // The question of the pairing in progress, wherever it was started.
  Card {
    id: pairCard
    visible: root.question !== null
    selected: true
    readonly property string kind: root.question ? root.question.kind : ""
    readonly property bool typed: BluetoothModel.pairQuestionTyped(kind)
    title: BluetoothModel.pairQuestionText(kind, BluetoothControl.pairingName || Commons.I18n.t("bluetooth.device"), Commons.I18n.t)
    onVisibleChanged: if (visible) Qt.callLater(function() { (pairCard.typed ? pairAnswer : pairYes).forceActiveFocus() })

    // The code to compare or to type on the device.
    Text {
      visible: !pairCard.typed
      textFormat: Text.PlainText
      text: root.question ? root.question.code : ""
      color: Commons.Color.foreground
      font.family: Style.font.family
      font.pixelSize: Style.font.heading
      font.letterSpacing: Style.spacing.xs
      font.features: { "tnum": 1 }
      Accessible.name: Commons.I18n.t("bluetooth.codeName").arg(text)
    }

    TextField {
      id: pairAnswer
      visible: pairCard.typed
      Layout.fillWidth: true
      Layout.maximumWidth: Style.size(240)
      Accessible.name: pairCard.title
      inputMethodHints: pairCard.kind === "enter-passkey" ? Qt.ImhDigitsOnly : Qt.ImhNone
      text: BluetoothControl.pairingAnswerText
      onTextChanged: if (text !== BluetoothControl.pairingAnswerText) BluetoothControl.pairingAnswerText = text
      onAccepted: BluetoothControl.submitPairingText()
      Keys.onEscapePressed: BluetoothControl.declinePairingQuestion()
    }

    Note {
      visible: pairCard.kind === "enter-pin"
      text: Commons.I18n.t("bluetooth.pairEnterPinHint")
    }

    RowLayout {
      spacing: Style.spacing.controlGap
      Button {
        id: pairYes
        // A code typed on the device has nothing to accept here.
        visible: pairCard.kind === "confirm" || pairCard.typed
        focusable: true
        bordered: true
        variant: "primary"
        text: pairCard.kind === "confirm" ? Commons.I18n.t("bluetooth.pairConfirmYes") : Commons.I18n.t("bluetooth.pairSubmit")
        enabled: !pairCard.typed || BluetoothModel.pairTypedAnswer(pairCard.kind, BluetoothControl.pairingAnswerText) !== ""
        onClicked: BluetoothControl.acceptPairingQuestion()
      }
      Button {
        focusable: true
        bordered: true
        text: pairCard.kind === "confirm" ? Commons.I18n.t("bluetooth.pairConfirmNo") : Commons.I18n.t("bluetooth.pairCancel")
        onClicked: BluetoothControl.declinePairingQuestion()
      }
    }
  }

  // ----------------------------------------------------------------- devices

  Section {
    visible: root.on
    title: Commons.I18n.t("bluetooth.devices")
    // Opens the list of nearby devices below, and closes it again.
    trailing: Button {
      focusable: true
      bordered: true
      text: root.adding ? Commons.I18n.t("bluetooth.done") : Commons.I18n.t("bluetooth.addDevice")
      onClicked: root.setAdding(!root.adding)
    }

    Text {
      visible: root.pairedRows.length === 0
      Layout.fillWidth: true
      textFormat: Text.PlainText
      text: Commons.I18n.t("bluetooth.noPaired")
      color: Commons.Color.textSecondary
      font.family: Style.font.family
      font.pixelSize: Style.font.body
    }

    Repeater {
      model: root.pairedRows
      delegate: Card {
        id: deviceCard
        required property var modelData
        readonly property string pending: BluetoothControl.pendingAction(modelData.address)
        readonly property bool busy: pending !== ""
        // The change the first button asks for.
        readonly property bool connecting: pending === "connecting" || pending === "disconnecting"
        Layout.fillWidth: true
        iconName: modelData.connected ? "bluetooth.connected" : "bluetooth"
        title: modelData.label
        subtitle: root.statusText(modelData)
        trailing: [
          Button {
            focusable: true
            bordered: true
            busy: deviceCard.connecting
            text: deviceCard.modelData.connected ? Commons.I18n.t("bluetooth.disconnect") : Commons.I18n.t("bluetooth.connect")
            accessibleName: text + " " + deviceCard.modelData.label
            onClicked: {
              var device = root.deviceFor(deviceCard.modelData)
              if (deviceCard.modelData.connected) BluetoothControl.disconnectDevice(device)
              else BluetoothControl.connectDevice(device)
            }
          },
          Button {
            focusable: true
            bordered: true
            variant: "destructive"
            enabled: !deviceCard.busy
            text: Commons.I18n.t("bluetooth.forget")
            accessibleName: text + " " + deviceCard.modelData.label
            onClicked: {
              var address = deviceCard.modelData.address, label = deviceCard.modelData.label
              if (!root.settings) return
              root.settings.ask(Commons.I18n.t("bluetooth.forgetAsk").arg(label),
                Commons.I18n.t("bluetooth.forget"),
                function() { BluetoothControl.forgetDevice(BluetoothControl.deviceForAddress(address)) })
            }
          }
        ]

        SettingRow {
          label: Commons.I18n.t("bluetooth.connectAutomatically")
          labelWidth: 0
          checked: deviceCard.modelData.trusted
          onToggled: BluetoothControl.setTrusted(root.deviceFor(deviceCard.modelData), !deviceCard.modelData.trusted)
        }
      }
    }
  }

  // ------------------------------------------------------------- add a device

  Section {
    visible: root.on && root.adding
    title: Commons.I18n.t("bluetooth.nearby")
    subtitle: root.nearbyRows.length === 0
      ? Commons.I18n.t("bluetooth.searchingPairing")
      : Commons.I18n.t("bluetooth.searching")

    Repeater {
      model: root.nearbyRows
      delegate: ColumnLayout {
        id: nearbyRow
        required property var modelData
        readonly property bool isGroup: !!modelData.groupKey
        readonly property bool pairingThis: !isGroup && BluetoothControl.pairingAddress === modelData.address
        Layout.fillWidth: true
        // A group's devices sit a step in, under its name.
        Layout.leftMargin: modelData.showAddress ? Style.spacing.xxl : 0
        spacing: 0

        ExpanderRow {
          visible: nearbyRow.isGroup
          name: nearbyRow.isGroup ? nearbyRow.modelData.name : ""
          detail: nearbyRow.isGroup
            ? Commons.I18n.tn("bluetooth.deviceCount", nearbyRow.modelData.groupCount).arg(Commons.I18n.formatNumber(nearbyRow.modelData.groupCount))
            : ""
          open: nearbyRow.isGroup && nearbyRow.modelData.expanded
          onToggled: root.toggleGroup(nearbyRow.modelData)
          leading: Text {
            textFormat: Text.PlainText
            text: Icons.glyph("bluetooth")
            color: Commons.Color.textSecondary
            font.family: Icons.family
            font.pixelSize: Style.font.iconLarge
          }
        }

        Card {
          visible: !nearbyRow.isGroup
          Layout.fillWidth: true
          iconName: "bluetooth"
          // Under its group's name, the address is what tells a device apart.
          title: nearbyRow.isGroup ? "" : nearbyRow.modelData.showAddress ? nearbyRow.modelData.address
            : BluetoothModel.deviceLabel(nearbyRow.modelData)
          subtitle: nearbyRow.pairingThis ? Commons.I18n.t("bluetooth.pairing")
            : !nearbyRow.isGroup && BluetoothControl.pairFailureAddress === nearbyRow.modelData.address ? BluetoothControl.pairFailureText : ""
          trailing: Button {
            focusable: true
            bordered: true
            // One pairing at a time.
            enabled: BluetoothControl.pairingAddress === "" || busy
            busy: nearbyRow.pairingThis
            text: Commons.I18n.t("bluetooth.pair")
            // A grouped device is named in full for a screen reader.
            accessibleName: text + " " + BluetoothModel.deviceLabel(nearbyRow.modelData)
              + (nearbyRow.modelData.showAddress ? " " + nearbyRow.modelData.address : "")
            onClicked: BluetoothControl.connectDevice(root.deviceFor(nearbyRow.modelData))
          }
        }
      }
    }
  }
}
