import Quickshell
import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "../panels/network/Model.js" as NetModel

// Settings › Network › Status: one card per active connection (Wi-Fi,
// Ethernet, VPN), with the facts the panel has no room for. Names and icons
// are the panel's.
Section {
  id: root
  Layout.fillWidth: true
  title: Commons.I18n.t("network.status")
  contentSpacing: Style.spacing.lg

  property var page: null
  readonly property var connections: page ? page.connections : []

  // Nothing to change here: the keyboard starts on the section list.
  function focusFirst() { if (page && page.settings) page.settings.focusSection(page.settings.currentSectionIndex()) }

  function iconFor(c) {
    if (c.type === "vpn") return "net.vpn"
    if (c.type === "ethernet") return "net.ethernet"
    return NetModel.wifiIconFor(c.signal || 0)
  }

  function kindLabel(c) {
    return c.type === "wifi" ? Commons.I18n.t("network.wifi") : c.type === "ethernet" ? Commons.I18n.t("network.ethernet") : Commons.I18n.t("network.vpn")
  }

  // "9.9.9.9 (dns.quad9.net)": the address, and the name its certificate is
  // checked against.
  function dnsText(c) {
    if (c.type !== "vpn" && root.page && root.page.vpnFull)
      return Commons.I18n.t("network.dnsUnusedVpn")
    // One certificate name for all of them (a provider's servers) is said once.
    var servers = (c.dns || []).map(function(server) { return String(server).split("#") })
    var names = servers.map(function(parts) { return parts[1] || "" })
    var shared = names.length > 0 && names.every(function(n) { return n !== "" && n === names[0] })
    var list = servers.map(function(parts) { return !shared && parts[1] ? parts[0] + " (" + parts[1] + ")" : parts[0] })
    return Commons.I18n.list(list) + (shared ? " (" + names[0] + ")" : "")
  }

  function linkText(c) {
    if (c.type === "ethernet") return c.speed_mbps ? (c.speed_mbps >= 1000 ? Commons.I18n.t("network.gbits").arg(Commons.I18n.formatNumber(c.speed_mbps / 1000)) : Commons.I18n.t("network.mbits").arg(Commons.I18n.formatNumber(c.speed_mbps))) : ""
    if (c.type !== "wifi") return ""
    var parts = []
    var band = NetModel.formatHeaderFreq(c.freq_mhz || 0, Commons.I18n.formatNumber)
    if (band !== "") parts.push(band)
    if (c.bitrate_mbps) parts.push(Commons.I18n.t("network.mbits").arg(Commons.I18n.formatNumber(Math.round(c.bitrate_mbps))))
    if (c.signal) parts.push(Commons.I18n.t("network.signalPercent").arg(Commons.I18n.formatNumber(c.signal)))
    return Commons.I18n.list(parts)
  }

  function rowsFor(c) {
    var rows = []
    if ((c.ipv4 || []).length > 0) rows.push({ label: Commons.I18n.t("network.ipv4Address"), value: c.ipv4.join(", "), copyable: true, mono: true, tooltip: Commons.I18n.t("network.copy") })
    if ((c.ipv6 || []).length > 0) rows.push({ label: Commons.I18n.t("network.ipv6Address"), value: c.ipv6.join(", "), copyable: true, mono: true, tooltip: Commons.I18n.t("network.copy") })
    if (c.gateway4 || c.gateway6) rows.push({ label: Commons.I18n.t("network.gateway"), value: [c.gateway4, c.gateway6].filter(function(g) { return !!g }).join(", "), copyable: true, mono: true, tooltip: Commons.I18n.t("network.copy") })
    rows.push({ label: Commons.I18n.t("network.dnsServers"), value: dnsText(c), mono: true })
    if (!(c.type !== "vpn" && root.page && root.page.vpnFull) && (c.dns || []).length > 0)
      rows.push({ label: Commons.I18n.t("network.encryptedDns"), value: c.dns_encrypted ? Commons.I18n.t("network.encryptedYes") : Commons.I18n.t("network.encryptedNo"),
        color: c.dns_encrypted ? undefined : Commons.Color.textSecondary })
    if (c.type === "vpn") rows.push({ label: Commons.I18n.t("network.carries"), value: c.vpn_full ? Commons.I18n.t("network.carriesAll") : Commons.I18n.t("network.carriesOwn") })
    var link = linkText(c)
    if (link !== "") rows.push({ label: c.type === "wifi" ? Commons.I18n.t("network.bandSpeed") : Commons.I18n.t("network.linkSpeed"), value: link })
    if (c.mac && c.type !== "vpn") rows.push({ label: Commons.I18n.t("network.hardwareAddress"), value: c.mac, copyable: true, mono: true, tooltip: Commons.I18n.t("network.copy") })
    return rows
  }

  function copy(value) {
    Quickshell.execDetached(["bash", "-c", "printf %s \"$1\" | wl-copy", "copy", value])
  }

  EmptyState {
    visible: root.connections.length === 0
    Layout.fillWidth: true
    iconName: "net.wifi.off"
    title: Commons.I18n.t("network.notConnectedTitle")
    body: Commons.I18n.t("network.notConnectedBody")
  }

  Repeater {
    model: root.connections

    Card {
      required property var modelData
      Layout.fillWidth: true
      iconName: root.iconFor(modelData)
      title: modelData.type === "wifi" && modelData.ssid ? modelData.ssid : modelData.name
      subtitle: (root.page && root.page.trust[modelData.uuid] && root.page.trust[modelData.uuid].trusted ? Commons.I18n.t("network.cardTrusted") : Commons.I18n.t("network.card"))
        .arg(root.kindLabel(modelData)).arg(modelData.device)

      KeyValueGrid {
        Layout.fillWidth: true
        // Inside the card's padding, still at the page's control column.
        valueColumn: Style.spacing.formControlColumn - Style.spacing.panelPadding
        wrapValues: true
        rows: root.rowsFor(modelData)
        onCopyRequested: function(value) { root.copy(value) }
      }
    }
  }
}
