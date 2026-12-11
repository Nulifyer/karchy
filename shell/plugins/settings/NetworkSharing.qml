import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// Settings › Network › Sharing & firewall, read-only: whether the firewall
// is on, where LocalSend may receive files, and what is open right now
// (karchy-localsend-firewall status). There is no rule editor.
Section {
  id: root
  Layout.fillWidth: true
  title: Commons.I18n.t("network.sharingFirewall")
  info: Commons.I18n.t("network.sharingInfo")

  property var page: null
  property var fw: ({ firewall: false, incoming: "", localsend_installed: false, port: 53317, open_on: [] })
  property bool loaded: false

  function refresh() { if (!query.running) query.running = true }
  function focusFirst() { root.focusInfo() }

  function load(text) {
    try { root.fw = JSON.parse(text); root.loaded = true } catch (e) {}
  }

  function deviceName(device) {
    var list = page ? page.connections : []
    for (var i = 0; i < list.length; i++) if (list[i].device === device) return list[i].ssid || list[i].name || device
    return device
  }

  readonly property int trusted: page ? page.trustedCount : 0
  readonly property var rows: [
    { label: Commons.I18n.t("network.firewall"), value: !loaded ? "" : fw.firewall
        ? (fw.incoming === "drop" || fw.incoming === "reject" ? Commons.I18n.t("network.firewallBlocking") : Commons.I18n.t("common.on"))
        : Commons.I18n.t("network.firewallOff"),
      color: loaded && !fw.firewall ? Commons.Color.status.warning : undefined },
    { label: "LocalSend", value: !loaded ? "" : !fw.localsend_installed ? Commons.I18n.t("network.notInstalled")
        : Commons.I18n.tn("network.localsendReceives", trusted).arg(Commons.I18n.formatNumber(trusted)) },
    { label: Commons.I18n.t("network.openPorts"), value: !loaded ? "" : (fw.open_on || []).length === 0 ? Commons.I18n.t("network.none")
        : Commons.I18n.t("network.localsendPort").arg(fw.port).arg(Commons.I18n.list(fw.open_on.map(deviceName))) }
  ]

  Process {
    id: query
    command: ["karchy-localsend-firewall", "status"]
    stdout: StdioCollector { waitForEnd: true; onStreamFinished: root.load(text) }
  }

  KeyValueGrid {
    Layout.fillWidth: true
    valueColumn: Style.spacing.formControlColumn
    // Sentences, read whole: a long one takes a second line.
    wrapValues: true
    rows: root.rows
  }
}
