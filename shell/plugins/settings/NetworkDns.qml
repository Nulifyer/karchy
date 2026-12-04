import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// Settings › Network › DNS: which servers answer name lookups on networks
// that aren't trusted, and whether they are encrypted (karchy-network-dns,
// D-68). Changes are written by its root helper (a password through polkit,
// remembered for a few minutes) and applied to the connections at once.
// Below the choices: what each connection uses right now, in words.
Section {
  id: root
  Layout.fillWidth: true
  title: "DNS"
  info: Commons.I18n.t("network.dnsInfo")

  property var page: null
  // karchy-network-dns status.
  property var dns: ({ provider: "quad9", servers: [], encrypted: true, trusted_too: false, fallback_allowed: true, links: [] })
  property bool loaded: false
  readonly property bool wide: width >= Style.spacing.formWide

  // Custom servers as typed, until saved.
  property bool customEdited: false
  property string pendingProvider: ""
  readonly property string provider: pendingProvider !== "" ? pendingProvider : dns.provider
  readonly property bool customHasName: tlsField.text.trim() !== ""
  // What is wrong with the custom servers as typed, found before the
  // password is asked for; "" until Save is tried.
  property string addressesError: ""
  property string nameError: ""
  readonly property bool canEncrypt: provider === "quad9" || provider === "cloudflare"
    || (provider === "custom" && (customEdited ? customHasName : root.serversHaveName()))

  function refresh() { if (!statusQuery.running) statusQuery.running = true }
  function focusFirst() { providerBox.takeFocus() }

  function load(text) {
    try { root.dns = JSON.parse(text) } catch (e) { return }
    root.loaded = true
    if (!root.customEdited) root.resetCustom()
  }

  function serversHaveName() {
    var list = dns.servers || []
    return list.length > 0 && list.every(function(s) { return String(s).indexOf("#") > 0 })
  }

  function resetCustom() {
    var list = (dns.provider === "custom" ? dns.servers : []) || []
    addressesField.text = list.map(function(s) { return String(s).split("#")[0] }).join(" ")
    var names = list.map(function(s) { return String(s).split("#")[1] || "" }).filter(function(n) { return n !== "" })
    tlsField.text = names.length > 0 ? names[0] : ""
    customEdited = false
    addressesError = ""
    nameError = ""
  }

  // Every setting at once, so root writes one consistent file. `what` names
  // the control that asked (`act.tag`), so only that one is busy meanwhile.
  function apply(changes, what) {
    if (act.running) return
    act.tag = what
    var next = {
      provider: dns.provider,
      encrypted: dns.encrypted ? "yes" : "no",
      trusted: dns.trusted_too ? "yes" : "no",
      fallback: dns.fallback_allowed ? "yes" : "no",
      servers: (dns.servers || []).join(" ")
    }
    for (var key in changes) next[key] = changes[key]
    if (next.provider !== "custom") delete next.servers
    var args = ["karchy-network-dns", "set"]
    for (var k in next) args.push(k + "=" + next[k])
    act.start(args, function(ok, out) {
      // Refused custom servers stay on screen as typed, to be corrected.
      if (ok || what !== "custom") root.pendingProvider = ""
      if (ok) {
        root.load(out)
        root.customEdited = false
        root.resetCustom()
      }
      if (root.page) Qt.callLater(root.page.refreshConnections)
    })
  }

  // An IPv4 address, or something IPv6-shaped (root checks it again).
  function isAddress(text) {
    var v4 = /^(\d{1,3})\.(\d{1,3})\.(\d{1,3})\.(\d{1,3})$/.exec(text)
    if (v4) return [1, 2, 3, 4].every(function(i) { return Number(v4[i]) <= 255 })
    return /^[0-9A-Fa-f:.]+$/.test(text) && text.indexOf(":") >= 0
  }

  function checkCustom() {
    var list = addressesField.text.trim().split(/[\s,]+/).filter(function(s) { return s !== "" })
    var wrong = list.filter(function(s) { return !root.isAddress(s) })
    root.addressesError = list.length === 0 ? Commons.I18n.t("network.dnsEnterAddress")
      : wrong.length > 0 ? Commons.I18n.t("network.dnsNotAddress").arg(wrong[0])
      : list.length > 8 ? Commons.I18n.tn("network.dnsTooMany", 8).arg(Commons.I18n.formatNumber(8)) : ""
    var name = tlsField.text.trim()
    root.nameError = name === "" || /^[A-Za-z0-9][A-Za-z0-9.-]{0,252}$/.test(name) ? "" : Commons.I18n.t("network.dnsHostName")
    return root.addressesError === "" && root.nameError === ""
  }

  function saveCustom() {
    if (!root.checkCustom()) return
    var name = tlsField.text.trim()
    var servers = addressesField.text.trim().split(/[\s,]+/).filter(function(s) { return s !== "" })
      .map(function(s) { return name !== "" ? s + "#" + name : s })
    apply({ provider: "custom", servers: servers.join(" "), encrypted: name !== "" && dns.encrypted ? "yes" : "no" }, "custom")
  }

  // What a link's state means, in words.
  function linkWords(state) {
    var name = dns.provider === "cloudflare" ? "Cloudflare" : dns.provider === "custom" ? Commons.I18n.t("network.dnsYourServers") : "Quad9"
    switch (state) {
    case "applied": return (dns.encrypted ? Commons.I18n.t("network.dnsEncrypted") : Commons.I18n.t("network.dnsNotEncrypted")).arg(name)
    case "network": return dns.provider === "network" ? Commons.I18n.t("network.dnsNetwork") : Commons.I18n.t("network.dnsNetworkTrusted")
    case "waiting": return Commons.I18n.t("network.dnsWaiting")
    case "portal": return Commons.I18n.t("network.dnsPortal")
    case "fallback": return Commons.I18n.t("network.dnsFallbackState")
    case "blocked": return Commons.I18n.t("network.dnsBlockedState")
    case "vpn": return Commons.I18n.t("network.dnsVpn")
    }
    return state
  }

  // The connection by the name people know it by; the device's own name
  // (enp0s2, wlp4s0) only when there is no other.
  function linkName(device) {
    var list = page ? page.connections : []
    for (var i = 0; i < list.length; i++) if (list[i].device === device) return list[i].ssid || list[i].name || device
    return device
  }

  readonly property var linkRows: {
    var rows = []
    var list = dns.links || []
    var active = page ? page.connections.map(function(c) { return c.device }) : []
    for (var i = 0; i < list.length; i++) {
      if (active.indexOf(list[i].device) < 0) continue
      rows.push({ label: linkName(list[i].device), value: linkWords(list[i].state),
        color: list[i].state === "blocked" ? Commons.Color.status.error
          : list[i].state === "fallback" ? Commons.Color.status.warning : undefined })
    }
    return rows
  }

  Process {
    id: statusQuery
    command: ["karchy-network-dns", "status"]
    stdout: StdioCollector { waitForEnd: true; onStreamFinished: root.load(text) }
  }

  NetworkAction { id: act; polkit: true }

  // Each link's state as karchy-network-dns writes it (/run/karchy/dns), read
  // again when it changes: the VPN and the network hooks change it after a
  // change made here or elsewhere has gone through, as after a VPN profile is
  // removed, when the page had already read the state from before.
  Variants {
    model: (root.dns.links || []).map(function(link) { return String(link.device) })
    FileView {
      required property string modelData
      path: "/run/karchy/dns/" + modelData
      watchChanges: true
      printErrors: false
      onFileChanged: { reload(); root.refresh() }
    }
  }

  InlineMessage {
    kind: "error"
    text: act.error !== "" ? Commons.I18n.t("network.dnsChangeFailed") : ""
    details: act.error
    dismissible: true
    onDismissed: act.error = ""
  }

  GridLayout {
    Layout.fillWidth: true
    columns: root.wide ? 2 : 1
    columnSpacing: Style.spacing.xxl
    rowSpacing: Style.spacing.md

    SettingsLabel { text: Commons.I18n.t("network.dnsServers") }
    Dropdown {
      id: providerBox
      Layout.fillWidth: true
      showLabel: false
      busy: act.running && act.tag === "provider"
      enabled: !act.running || busy
      value: root.provider
      options: [
        { value: "network", label: Commons.I18n.t("network.dnsAutomatic") },
        { value: "quad9", label: "Quad9" },
        { value: "cloudflare", label: "Cloudflare" },
        { value: "custom", label: Commons.I18n.t("network.dnsCustom") }
      ]
      onChanged: function(value) {
        if (value === root.dns.provider) { root.pendingProvider = ""; return }
        if (value === "custom") {
          // Nothing to save until there is an address.
          root.pendingProvider = "custom"
          root.customEdited = true
          Qt.callLater(function() { addressesField.forceActiveFocus() })
          return
        }
        root.pendingProvider = value
        root.apply({ provider: value }, "provider")
      }
    }

    SettingsLabel { visible: root.provider === "custom"; text: Commons.I18n.t("network.addresses"); Layout.alignment: Qt.AlignTop }
    ColumnLayout {
      visible: root.provider === "custom"
      Layout.fillWidth: true
      spacing: Style.spacing.xs
      TextField {
        id: addressesField
        font.family: Style.font.mono
        Layout.fillWidth: true
        placeholderText: "9.9.9.9 149.112.112.112"
        onTextEdited: { root.customEdited = true; if (root.addressesError !== "") root.checkCustom() }
        onAccepted: tlsField.forceActiveFocus()
      }
      FieldNote { hint: Commons.I18n.t("network.dnsAddressesHint"); error: root.addressesError }
    }

    SettingsLabel { visible: root.provider === "custom"; text: Commons.I18n.t("network.certificateName"); Layout.alignment: Qt.AlignTop }
    ColumnLayout {
      visible: root.provider === "custom"
      Layout.fillWidth: true
      spacing: Style.spacing.xs
      TextField {
        id: tlsField
        font.family: Style.font.mono
        Layout.fillWidth: true
        placeholderText: "dns.quad9.net"
        onTextEdited: { root.customEdited = true; if (root.nameError !== "") root.checkCustom() }
        onAccepted: root.saveCustom()
      }
      FieldNote { hint: Commons.I18n.t("network.certificateHint"); error: root.nameError }
    }
  }

  RowLayout {
    visible: root.provider === "custom" && root.customEdited
    spacing: Style.spacing.controlGap
    Button {
      focusable: true
      variant: "primary"
      text: Commons.I18n.t("network.saveDns")
      busy: act.running && act.tag === "custom"
      onClicked: root.saveCustom()
    }
    Button {
      focusable: true
      bordered: true
      text: Commons.I18n.t("network.undoChanges")
      onClicked: { root.pendingProvider = ""; root.resetCustom() }
    }
  }

  ColumnLayout {
    visible: root.provider !== "network"
    Layout.fillWidth: true
    spacing: Style.spacing.md

    SettingRow {
      enabled: root.canEncrypt && (!act.running || busy)
      label: Commons.I18n.t("network.encryptedDns")
      info: Commons.I18n.t("network.encryptedDnsInfo")
      // Why it can't be switched on.
      note: root.canEncrypt ? "" : Commons.I18n.t("network.needsCertificate")
      checked: root.dns.encrypted && root.canEncrypt
      busy: act.running && act.tag === "encrypted"
      onToggled: root.apply({ encrypted: checked ? "no" : "yes" }, "encrypted")
    }

    // What the choice costs sits beside its switch while it is on, never
    // behind (i).
    SettingRow {
      visible: root.dns.encrypted && root.canEncrypt
      label: Commons.I18n.t("network.encryptedOnly")
      note: root.dns.fallback_allowed ? "" : Commons.I18n.t("network.encryptedOnlyNote")
      warning: !root.dns.fallback_allowed
      checked: !root.dns.fallback_allowed
      busy: act.running && act.tag === "fallback"
      enabled: !act.running || busy
      onToggled: root.apply({ fallback: checked ? "yes" : "no" }, "fallback")
    }

    SettingRow {
      label: Commons.I18n.t("network.trustedToo")
      info: Commons.I18n.t("network.trustedTooInfo")
      note: root.dns.trusted_too ? Commons.I18n.t("network.trustedTooNote") : ""
      checked: root.dns.trusted_too
      busy: act.running && act.tag === "trusted"
      enabled: !act.running || busy
      onToggled: root.apply({ trusted: checked ? "no" : "yes" }, "trusted")
    }
  }

  // Each connection's DNS right now, as a row of the form: the label in the
  // label column, a line for each connection in the control column.
  GridLayout {
    visible: root.linkRows.length > 0
    Layout.fillWidth: true
    columns: root.wide ? 2 : 1
    columnSpacing: Style.spacing.xxl
    rowSpacing: Style.spacing.sm

    SettingsLabel { text: Commons.I18n.t("network.inUse"); Layout.alignment: Qt.AlignTop }
    ColumnLayout {
      Layout.fillWidth: true
      Layout.minimumHeight: Style.spacing.controlHeight
      spacing: Style.spacing.xs

      Repeater {
        model: root.linkRows
        Text {
          required property var modelData
          Layout.fillWidth: true
          Layout.minimumHeight: root.linkRows.length === 1 ? Style.spacing.controlHeight : 0
          verticalAlignment: Text.AlignVCenter
          textFormat: Text.PlainText
          text: Commons.I18n.t("network.dnsOnLink").arg(modelData.value).arg(modelData.label)
          color: modelData.color !== undefined ? modelData.color : Commons.Color.textSecondary
          font.family: Style.font.family
          font.pixelSize: Style.font.body
          wrapMode: Text.Wrap
        }
      }
    }
  }
}
