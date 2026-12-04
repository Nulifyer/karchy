import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "../panels/network/Model.js" as NetModel

// One saved network in Settings › Network. Closed it is one line: the name,
// what it is and how it stands. Open, everything that can be set for it, in
// the order people look for it, with Forget last and apart. Every change
// goes through karchy-network-profile (nmcli) and shows its result here; a
// refused value keeps what was typed and says why.
ColumnLayout {
  id: root
  spacing: Style.spacing.md

  property var page: null
  readonly property bool wide: width >= Style.spacing.formWide
  property var profile: ({})
  // This network's entry in karchy-trusted-networks status --json.
  property var trust: null
  property bool open: false
  signal toggleRequested()
  // Forgotten: the row goes away, so the list puts the keyboard elsewhere.
  signal forgotten()

  readonly property bool wifi: profile.type === "wifi"
  readonly property bool trusted: !!(trust && trust.trusted)
  readonly property string trustReason: trust ? String(trust.reason || "") : ""
  readonly property bool enterprise: profile.security === "wpa-eap"
  // The QR code shows the password of the network in use.
  readonly property bool canShare: wifi && profile.active && !enterprise && profile.security !== "open"

  function focusHeader() { header.forceActiveFocus() }

  function summary() {
    var parts = [wifi ? Commons.I18n.t("network.wifi") : Commons.I18n.t("network.ethernet")]
    if (profile.active) parts.push(Commons.I18n.t("network.profileConnected"))
    if (trustReason === "trusted" || (trusted && !profile.active)) parts.push(Commons.I18n.t("network.savedTrusted"))
    else if (trustReason === "different router") parts.push(Commons.I18n.t("network.savedDifferentRouter"))
    else if (trustReason === "router unknown") parts.push(Commons.I18n.t("network.savedRouterUnknown"))
    else if (trustReason === "needs re-trust") parts.push(Commons.I18n.t("network.savedNeedsRetrust"))
    if (profile.metered) parts.push(Commons.I18n.t("network.savedMetered"))
    if (!profile.autoconnect) parts.push(Commons.I18n.t("network.savedNoAuto"))
    return Commons.I18n.list(parts)
  }

  readonly property bool trustWarning: ["different router", "router unknown", "needs re-trust"].indexOf(trustReason) >= 0

  function set(args, done) {
    act.start(["karchy-network-profile", "set", profile.uuid].concat(args), function(ok, out, cancelled) {
      if (typeof done === "function") done(ok)
      if (root.page) root.page.refreshConnections()
    })
  }

  // ---- trust (karchy-trusted-networks, a password through polkit) ----
  property string connectFirst: ""
  function toggleTrust() {
    connectFirst = ""
    if (!trusted && !profile.active) {
      connectFirst = Commons.I18n.t("network.connectFirst").arg(profile.name)
      return
    }
    trustAct.start(["karchy-trusted-networks", "set", profile.uuid, trusted ? "false" : "true"], function() {
      if (root.page) root.page.refreshConnections()
    })
  }

  // ---- band: the choices the network in use answers on ----
  property var bands: ["2.4", "5", "6"]
  function readBands() { if (open && wifi && profile.active && !bandQuery.running) bandQuery.running = true }
  onOpenChanged: readBands()
  onWifiChanged: readBands()
  Process {
    id: bandQuery
    command: ["karchy-network-band"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var status = NetModel.parseBandStatus(text)
        root.bands = status.available.length > 0 ? status.available : ["2.4", "5", "6"]
      }
    }
  }

  // ---- IP settings: what is typed stays until it is saved or reset ----
  property string ipMode: profile.ip ? profile.ip.method : "auto"
  property bool ipEdited: false
  function resetIp() {
    if (act.tag === "ip") act.error = ""
    ipEdited = false
    ipMode = profile.ip ? profile.ip.method : "auto"
    addressField.text = profile.ip && profile.ip.addresses.length > 0 ? profile.ip.addresses[0] : ""
    gatewayField.text = profile.ip ? profile.ip.gateway : ""
    dnsField.text = profile.ip ? profile.ip.dns.join(" ") : ""
  }
  onProfileChanged: {
    if (!ipEdited) resetIp()
    readBands()
  }
  Component.onCompleted: { resetIp(); readBands() }

  // A refused IP setting's reason, under the field it is about.
  readonly property string ipError: act.error !== "" && act.tag === "ip" ? act.error.split("\n")[0] : ""
  readonly property string ipErrorField: root.ipError === "" ? ""
    : /DNS server/.test(root.ipError) ? "dns"
    : /gateway/i.test(root.ipError) ? "gateway" : "address"

  function saveIp() {
    act.tag = "ip"
    var dns = dnsField.text.trim().split(/[\s,]+/).filter(function(s) { return s !== "" })
    var args = ipMode === "manual" ? ["ip", "manual", addressField.text.trim(), gatewayField.text.trim()].concat(dns) : ["ip", "auto"]
    set(args, function(ok) { if (ok) root.ipEdited = false })
  }

  NetworkAction { id: act }
  NetworkAction { id: trustAct; polkit: true }

  // ---- the row itself ----
  ExpanderRow {
    id: header
    name: root.profile.name
    detail: root.summary()
    warning: root.trustWarning
    open: root.open
    onToggled: root.toggleRequested()
    leading: Text {
      textFormat: Text.PlainText
      text: Icons.glyph(root.wifi ? "net.wifi.4" : "net.ethernet")
      color: root.profile.active ? Commons.Color.foreground : Commons.Color.textSecondary
      font.family: Icons.family
      font.pixelSize: Style.font.iconLarge
    }
  }

  // ---- open: everything about this network ----
  // In the page's label and control columns, so its rows line up with the
  // rest of the page; set off from the next network by a gap.
  ColumnLayout {
    visible: root.open
    Layout.fillWidth: true
    Layout.topMargin: Style.spacing.sm
    Layout.bottomMargin: Style.spacing.lg
    spacing: Style.spacing.md

    // A change that failed says why here; IP settings say it beside their
    // fields (below).
    InlineMessage {
      kind: "error"
      text: act.error !== "" && act.tag !== "ip" ? act.error.split("\n")[0] : ""
      details: act.error.indexOf("\n") >= 0 ? act.error : ""
      dismissible: true
      onDismissed: act.error = ""
    }

    // Trusting opens LocalSend's port and keeps the network's own DNS, so it
    // asks for a password; it records this network's router.
    SettingRow {
      label: Commons.I18n.t("network.statusTrusted")
      info: Commons.I18n.t("network.trustedInfo")
      // Why a trusted network isn't treated as one right now.
      note: root.trustReason === "different router" ? Commons.I18n.t("network.notTrustedRouter") // i18n: ignore (the reason's id)
        : root.trustReason === "router unknown" ? Commons.I18n.t("network.notTrustedUnknown")
        : root.trustReason === "needs re-trust" ? Commons.I18n.t("network.notTrustedRetrust")
        : ""
      warning: root.trustWarning
      checked: root.trusted
      busy: trustAct.running
      onToggled: root.toggleTrust()
    }
    InlineMessage {
      kind: "info"
      text: root.connectFirst
      dismissible: true
      onDismissed: root.connectFirst = ""
    }
    InlineMessage {
      kind: "error"
      text: trustAct.error !== "" ? (/Connect to this network|router address/.test(trustAct.error) ? trustAct.error : Commons.I18n.t("network.trustFailed").arg(root.profile.name)) : ""
      details: /Connect to this network|router address/.test(trustAct.error) ? "" : trustAct.error
      dismissible: true
      onDismissed: trustAct.error = ""
    }

    SettingRow {
      label: Commons.I18n.t("network.connectAutomatically")
      checked: !!root.profile.autoconnect
      busy: act.running && act.tag === "autoconnect"
      onToggled: { act.tag = "autoconnect"; root.set(["autoconnect", checked ? "no" : "yes"]) }
    }

    SettingRow {
      label: Commons.I18n.t("network.metered")
      info: Commons.I18n.t("network.meteredInfo")
      checked: !!root.profile.metered
      busy: act.running && act.tag === "metered"
      onToggled: { act.tag = "metered"; root.set(["metered", checked ? "no" : "yes"]) }
    }

    GridLayout {
      Layout.fillWidth: true
      columns: root.wide ? 2 : 1
      columnSpacing: Style.spacing.xxl
      rowSpacing: Style.spacing.md

      SettingsLabel { visible: root.wifi; text: Commons.I18n.t("network.wifiBand") }
      ButtonGroup {
        visible: root.wifi
        options: [{ value: "auto", label: Commons.I18n.t("network.automatic"), tooltip: Commons.I18n.t("network.bandAuto") }].concat(root.bands.map(function(b) {
          return { value: b, label: Commons.I18n.t("network.ghz").arg(b), tooltip: Commons.I18n.t("network.stayOnBand").arg(b) }
        }))
        value: root.profile.band || "auto"
        onChanged: function(value) { act.tag = "band"; root.set(["band", value]) }
      }

      SettingsLabel { visible: root.wifi; text: Commons.I18n.t("network.privateAddress") }
      Dropdown {
        visible: root.wifi
        Layout.fillWidth: true
        showLabel: false
        value: root.profile.private_address || "off"
        options: [
          { value: "off", label: Commons.I18n.t("network.privateOff") },
          { value: "stable", label: Commons.I18n.t("network.privateStable") }
        ].concat(root.profile.private_address && ["off", "stable"].indexOf(root.profile.private_address) < 0
          ? [{ value: root.profile.private_address, label: Commons.I18n.t("network.setElsewhere").arg(root.profile.private_address) }] : [])
        onChanged: function(value) {
          if (value === root.profile.private_address || (value !== "off" && value !== "stable")) return
          act.tag = "private-address"
          root.set(["private-address", value])
        }
      }

      SettingsLabel { text: Commons.I18n.t("network.ipSettings") }
      ButtonGroup {
        options: [{ value: "auto", label: Commons.I18n.t("network.automatic") }, { value: "manual", label: Commons.I18n.t("network.manual") }]
        value: root.ipMode
        onChanged: function(value) {
          root.ipMode = value
          root.ipEdited = true
          if (value === "auto" && root.profile.ip && root.profile.ip.method === "manual") root.saveIp()
          else if (value === "manual") Qt.callLater(function() { addressField.forceActiveFocus() })
        }
      }

      // Each field with the line under it: its format, or why it was refused.
      SettingsLabel { visible: root.ipMode === "manual"; text: Commons.I18n.t("network.address"); Layout.alignment: Qt.AlignTop }
      ColumnLayout {
        visible: root.ipMode === "manual"
        Layout.fillWidth: true
        spacing: Style.spacing.xs
        TextField {
          id: addressField
          Layout.fillWidth: true
          placeholderText: "192.168.1.20/24"
          onTextEdited: root.ipEdited = true
          onAccepted: gatewayField.forceActiveFocus()
        }
        FieldNote { hint: Commons.I18n.t("network.addressHint"); error: root.ipErrorField === "address" ? root.ipError : "" }
      }

      SettingsLabel { visible: root.ipMode === "manual"; text: Commons.I18n.t("network.gateway"); Layout.alignment: Qt.AlignTop }
      ColumnLayout {
        visible: root.ipMode === "manual"
        Layout.fillWidth: true
        spacing: Style.spacing.xs
        TextField {
          id: gatewayField
          Layout.fillWidth: true
          placeholderText: "192.168.1.1"
          onTextEdited: root.ipEdited = true
          onAccepted: dnsField.forceActiveFocus()
        }
        FieldNote { hint: Commons.I18n.t("network.gatewayHint"); error: root.ipErrorField === "gateway" ? root.ipError : "" }
      }

      SettingsLabel { visible: root.ipMode === "manual"; text: Commons.I18n.t("network.dnsServers"); Layout.alignment: Qt.AlignTop }
      ColumnLayout {
        visible: root.ipMode === "manual"
        Layout.fillWidth: true
        spacing: Style.spacing.xs
        TextField {
          id: dnsField
          Layout.fillWidth: true
          placeholderText: "192.168.1.1"
          onTextEdited: root.ipEdited = true
          onAccepted: root.saveIp()
        }
        FieldNote { hint: Commons.I18n.t("network.dnsServersHint"); error: root.ipErrorField === "dns" ? root.ipError : "" }
      }
    }

    // What the command printed beyond its one sentence.
    InlineMessage {
      kind: "error"
      text: act.error.indexOf("\n") >= 0 && act.tag === "ip" ? Commons.I18n.t("network.ipSaveFailed") : ""
      details: act.error.indexOf("\n") >= 0 ? act.error : ""
    }

    RowLayout {
      visible: root.ipMode === "manual" && root.ipEdited
      spacing: Style.spacing.controlGap
      Button {
        focusable: true
        variant: "primary"
        text: root.profile.active ? Commons.I18n.t("network.saveReconnect") : Commons.I18n.t("network.saveIp")
        busy: act.running && act.tag === "ip"
        onClicked: { act.tag = "ip"; root.saveIp() }
      }
      Button {
        focusable: true
        bordered: true
        text: Commons.I18n.t("network.undoChanges")
        onClicked: root.resetIp()
      }
    }

    RowLayout {
      Layout.topMargin: Style.spacing.md
      spacing: Style.spacing.controlGap

      Button {
        visible: root.canShare
        focusable: true
        bordered: true
        iconText: Icons.glyph("net.qr")
        text: Commons.I18n.t("network.share")
        tooltipText: Commons.I18n.t("network.shareTip")
        onClicked: if (root.page && root.page.settings && root.page.settings.shell)
          root.page.settings.shell.summon("karchy.wifiqr", JSON.stringify({ iface: root.profile.device, ssid: root.profile.ssid }))
      }

      Item { Layout.fillWidth: true; implicitHeight: 1 }

      // Apart from the rest, and asked about with Cancel selected.
      Button {
        focusable: true
        variant: "destructive"
        bordered: true
        text: Commons.I18n.t("network.forget")
        busy: act.running && act.tag === "forget"
        onClicked: if (root.page && root.page.settings) root.page.settings.ask(
          (root.trusted ? Commons.I18n.t("network.forgetTrustedAsk") : Commons.I18n.t("network.forgetAsk")).arg(root.profile.name),
          Commons.I18n.t("network.forget"), function() {
            act.tag = "forget"
            act.start(["karchy-network-profile", "forget", root.profile.uuid], function(ok) {
              if (ok) root.forgotten()
              if (root.page) root.page.refreshConnections()
            })
          })
      }
    }
  }
}
