import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "../panels/network/Model.js" as NetModel

// Settings › Network › VPN (docs/vpn.md): once set up with a WireGuard
// profile, the VPN's mode, what it is doing and since when, and "Local
// devices on trusted networks". Then NetworkManager's VPN and WireGuard
// profiles, a card each: while a WireGuard tunnel is connected its health
// (the last handshake, the server, the data); "Use for the VPN" on another
// WireGuard profile; a switch on other kinds of VPN (OpenVPN and the like,
// which the VPN doesn't run); Remove on every one. A WireGuard file from a
// VPN provider is imported here. The status is the VPN's own file, read the
// way the network panel reads it (Model.js).
Section {
  id: root
  Layout.fillWidth: true
  title: "VPN"
  info: Commons.I18n.t("network.importInfo")
  trailing: Button {
    id: importButton
    focusable: true
    bordered: true
    text: Commons.I18n.t("network.importWireguard")
    // Not while the file is being chosen: that waits for the person.
    busy: importAct.running
    onClicked: root.importFile()
  }

  property var page: null
  readonly property bool wide: width >= Style.spacing.formWide
  // karchy-network-vpn status.
  property var setup: ({ package: false, configured: false, home_lan: true, connection: "", connect_timeout: 30, profiles: [] })
  property var vpn: NetModel.parseVpnStatus("")
  property string imported: ""
  // Setting the package up with a profile ("Set up VPN"): the profile chosen,
  // and what the last try came to.
  property string setupUuid: ""
  property string setupDone: ""
  property string setupError: ""
  readonly property var wireguardProfiles: (setup.profiles || []).filter(function(p) { return p.type === "wireguard" })
  readonly property var setupProfile: {
    for (var i = 0; i < wireguardProfiles.length; i++)
      if (wireguardProfiles[i].uuid === setupUuid) return wireguardProfiles[i]
    return wireguardProfiles.length > 0 ? wireguardProfiles[0] : null
  }
  // A profile's name for what the VPN's configuration and status call it:
  // its UUID, or its name in a configuration written before (D-195).
  function profileName(ref) {
    var profiles = setup.profiles || []
    for (var i = 0; i < profiles.length; i++)
      if (profiles[i].uuid === ref) return profiles[i].name
    return String(ref || "")
  }
  // A profile that names no DNS server needs one typed in.
  readonly property bool setupNeedsDns: !!setupProfile && setupProfile.has_dns !== true

  // karchy-network-vpn prepares the profile and hands the configuration to
  // the VPN's root helper, which checks it and asks for an
  // administrator's password. Its last line says why when it refuses.
  function setUp(profile) {
    if (!profile || setupAct.running) return
    root.setupDone = ""
    root.setupError = ""
    var command = ["karchy-network-vpn", "setup", profile.uuid]
    if (root.setupNeedsDns && dnsField.text.trim() !== "") command.push(dnsField.text.trim())
    setupAct.start(command, function(ok, out, cancelled) {
      if (ok) {
        root.setupDone = Commons.I18n.t("network.vpnSetUpWith").arg(profile.name)
        root.imported = ""
      } else if (!cancelled) {
        var lines = setupAct.error.trim().split("\n")
        root.setupError = lines[lines.length - 1].replace(/^Setup failed: /, "")
      }
      root.refresh()
      if (root.page) root.page.refreshConnections()
    })
  }
  readonly property bool packaged: setup.package === true
  readonly property string home: Quickshell.env("HOME")

  function refresh() { if (!infoQuery.running) infoQuery.running = true }
  function focusFirst() {
    (packaged && setup.configured ? modeGroup : setupButton.visible ? setupButton : importButton).forceActiveFocus()
  }

  // Profile rows keyed by UUID, rebuilt only when the set changes, so a
  // switch keeps the keyboard after it is flipped.
  property var profileIds: []
  property var profileMap: ({})

  function load(text) {
    var next
    try { next = JSON.parse(text) } catch (e) { return }
    var map = {}
    var list = next.profiles || []
    for (var i = 0; i < list.length; i++) map[list[i].uuid] = list[i]
    var ids = list.map(function(p) { return p.uuid })
    root.setup = next
    root.profileMap = map
    if (ids.join(" ") !== root.profileIds.join(" ")) root.profileIds = ids
  }

  function formatTime(epoch) {
    return Qt.formatTime(new Date(epoch * 1000), Qt.locale().timeFormat(Locale.ShortFormat))
  }

  function since(epoch) {
    if (!epoch) return ""
    var date = new Date(epoch * 1000)
    var today = new Date()
    return date.toDateString() === today.toDateString() ? formatTime(epoch)
      : Commons.I18n.shortDate(date) + ", " + formatTime(epoch)
  }

  readonly property var facts: {
    var rows = []
    if (!vpn.present) return rows
    rows.push({ label: Commons.I18n.t("network.factNow"), value: NetModel.vpnStatusLine(vpn, Commons.I18n.t, formatTime),
      color: NetModel.vpnTone(vpn) === "error" ? Commons.Color.status.error
        : NetModel.vpnTone(vpn) === "warning" ? Commons.Color.status.warning : undefined })
    if (vpn.since) rows.push({ label: Commons.I18n.t("network.factSince"), value: since(vpn.since) })
    if (vpn.network) rows.push({ label: Commons.I18n.t("network.factNetwork"),
      value: (vpn.network.trusted ? Commons.I18n.t("network.factTrusted") : Commons.I18n.t("network.factNotTrusted")).arg(vpn.network.name || vpn.network.device) })
    if (vpn.tunnel) rows.push({ label: Commons.I18n.t("network.factTunnel"), value: vpn.tunnel.interface ? Commons.I18n.t("network.tunnelInterface").arg(profileName(vpn.tunnel.name)).arg(vpn.tunnel.interface) : profileName(vpn.tunnel.name) })
    return rows
  }

  // ---- each profile: health and Remove ----
  // The WireGuard tunnels' health, read as root (pkexec; the active session
  // needs no password) while the page shows a connected tunnel: when it
  // comes up and every 10 seconds, since WireGuard sends no event for a
  // handshake. Between reads the ages count on from the clock.
  readonly property bool tunnelUp: wireguardProfiles.some(function(p) { return p.active })
  property var health: null
  property bool healthFailed: false
  property real healthAt: 0
  property real clock: Date.now() / 1000
  readonly property real healthNow: health ? Math.max(health.now, health.now + clock - healthAt) : 0

  function profileSubtitle(p) {
    var parts = [p.type === "wireguard" ? "WireGuard" : Commons.I18n.t("network.vpn")]
    if (root.setup.configured && p.in_use) parts.push(Commons.I18n.t("network.profileInUse"))
    if (p.active) parts.push(Commons.I18n.t("network.profileConnected"))
    return parts.join(", ")
  }

  // Rows under a connected WireGuard profile. Its addresses and DNS are in
  // the Status cards above.
  function healthRows(p) {
    if (!p || !p.active || p.type !== "wireguard") return []
    if (root.healthFailed) return [{ label: Commons.I18n.t("network.health"), value: Commons.I18n.t("network.healthUnreadable"), color: Commons.Color.textSecondary }]
    if (!root.health) return [{ label: Commons.I18n.t("network.health"), value: Commons.I18n.t("network.healthChecking"), color: Commons.Color.textSecondary }]
    var peer = NetModel.wireguardPeer(root.health, p.device)
    if (!peer) return [{ label: Commons.I18n.t("network.health"), value: Commons.I18n.t("network.healthNoServer"), color: Commons.Color.status.error }]
    var state = NetModel.wireguardHealth(peer, root.healthNow)
    var rows = [{ label: Commons.I18n.t("network.health"), value: NetModel.wireguardHealthText(state, Commons.I18n.t),
      color: state.tone === "error" ? Commons.Color.status.error : undefined }]
    if (peer.endpoint) rows.push({ label: Commons.I18n.t("network.vpnServer"), value: peer.endpoint, copyable: true, mono: true, tooltip: Commons.I18n.t("network.copy") })
    rows.push({ label: Commons.I18n.t("network.vpnReceived"), value: NetModel.formatBytes(peer.rx_bytes) })
    rows.push({ label: Commons.I18n.t("network.vpnSent"), value: NetModel.formatBytes(peer.tx_bytes) })
    return rows
  }

  function copy(value) {
    Quickshell.execDetached(["bash", "-c", "printf %s \"$1\" | wl-copy", "copy", value])
  }

  function askRemove(p) {
    if (!p || !p.uuid || removeAct.running || !root.page || !root.page.settings) return
    var used = root.setup.configured && p.in_use
    root.page.settings.ask((used ? Commons.I18n.t("network.removeUsedAsk") : Commons.I18n.t("network.removeAsk")).arg(p.name),
      Commons.I18n.t("network.remove"), function() {
        removeAct.tag = p.uuid
        removeAct.start(["karchy-network-vpn", "remove", p.uuid], function() {
          if (root.setupUuid === p.uuid) root.setupUuid = ""
          root.refresh()
          if (root.page) root.page.refreshConnections()
        })
      })
  }

  Process {
    id: healthQuery
    command: ["pkexec", "/usr/lib/karchy/wireguard-status"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        try {
          root.health = JSON.parse(text)
          root.healthAt = Date.now() / 1000
          root.clock = root.healthAt
          root.healthFailed = false
        } catch (e) {}
      }
    }
    // pkexec refused (a remote or inactive session), or the reader is gone.
    onExited: function(code) { if (code !== 0) { root.health = null; root.healthFailed = true } }
  }
  Timer {
    interval: 10000
    repeat: true
    triggeredOnStart: true
    running: root.visible && root.tunnelUp
    onTriggered: if (!healthQuery.running) healthQuery.running = true
  }
  Timer {
    interval: 1000
    repeat: true
    running: root.visible && root.tunnelUp && root.health !== null
    onTriggered: root.clock = Date.now() / 1000
  }

  function importFile() {
    if (chooser.running || importAct.running) return
    root.imported = ""
    chooser.start(["karchy-file-choose", "--title", Commons.I18n.t("network.importTitle"), "--folder", root.home + "/Downloads",
      "--filter", Commons.I18n.t("network.importFilter") + "|*.conf"], function(ok, out) {
        var path = String(out || "").trim()
        if (!ok || path === "") return
        importAct.start(["karchy-network-vpn", "import", path], function(done, result) {
          if (!done) return
          try {
            var made = JSON.parse(result)
            root.imported = made.name
            root.setupUuid = made.uuid
          } catch (e) { root.imported = Commons.I18n.t("network.importedFile") }
          root.refresh()
        })
      })
  }

  Process {
    id: infoQuery
    command: ["karchy-network-vpn", "status"]
    stdout: StdioCollector { waitForEnd: true; onStreamFinished: root.load(text) }
  }

  // The package's status: rewritten on every change, watched, never polled.
  FileView {
    path: "/run/karchy-vpn/status"
    watchChanges: true
    printErrors: false
    onLoaded: {
      var raw = text()
      var next = NetModel.parseVpnStatus(raw)
      // parseVpnStatus keeps what the panel needs; since and the tunnel are
      // extra here.
      try {
        var full = JSON.parse(raw)
        next.tunnel = full.tunnel || null
        next.since = Number(full.since) || 0
      } catch (e) {}
      root.vpn = next
    }
    onLoadFailed: root.vpn = NetModel.parseVpnStatus("")
    onFileChanged: reload()
  }

  NetworkAction { id: modeAct; polkit: true }
  NetworkAction { id: homeAct; polkit: true }
  NetworkAction { id: switchAct }
  NetworkAction { id: removeAct }
  NetworkAction { id: chooser }
  NetworkAction { id: importAct }
  NetworkAction { id: setupAct; polkit: true }

  // Import at the end of the heading, as a list's "add" is everywhere.

  // ---- with the VPN package ----
  GridLayout {
    // A mode means nothing until the VPN has a profile to use.
    visible: root.packaged && root.setup.configured
    Layout.fillWidth: true
    columns: root.wide ? 2 : 1
    columnSpacing: Style.spacing.xxl
    rowSpacing: Style.spacing.md

    SettingsLabel { text: Commons.I18n.t("network.mode") }
    ButtonGroup {
      id: modeGroup
      options: [
        { value: "off", label: Commons.I18n.t("network.vpnModeOff"), tooltip: Commons.I18n.t("network.vpnModeOffTooltip") },
        { value: "auto", label: Commons.I18n.t("network.vpnModeAuto"), tooltip: Commons.I18n.t("network.vpnModeAutoTooltip") },
        { value: "on", label: Commons.I18n.t("network.vpnModeOn"), tooltip: Commons.I18n.t("network.vpnModeOnTooltip") }
      ]
      value: root.vpn.present ? root.vpn.mode : ""
      onChanged: function(value) { modeAct.start(["karchy-vpn", "mode", value]) }
    }
  }

  InlineMessage {
    kind: "error"
    text: modeAct.error !== "" ? Commons.I18n.t("network.vpnChangeFailed") : ""
    details: modeAct.error
    dismissible: true
    onDismissed: modeAct.error = ""
  }

  // Not set up: with a profile to use, one action sets it up; with none, the
  // next step is the import in the heading.
  Note {
    visible: root.packaged && !root.setup.configured && root.wireguardProfiles.length === 0
    text: Commons.I18n.t("network.noVpn")
  }

  GridLayout {
    visible: root.packaged && !root.setup.configured && root.wireguardProfiles.length > 0
    Layout.fillWidth: true
    columns: root.wide ? 2 : 1
    columnSpacing: Style.spacing.xxl
    rowSpacing: Style.spacing.md

    SettingsLabel { text: Commons.I18n.t("network.profile") }
    Dropdown {
      Layout.fillWidth: true
      showLabel: false
      enabled: !setupAct.running
      value: root.setupProfile ? root.setupProfile.uuid : ""
      options: root.wireguardProfiles.map(function(p) { return { value: p.uuid, label: p.name } })
      onChanged: function(value) { root.setupUuid = value }
    }

    SettingsLabel { visible: root.setupNeedsDns; text: Commons.I18n.t("network.dnsServer") }
    TextField {
      id: dnsField
      visible: root.setupNeedsDns
      Layout.fillWidth: true
      enabled: !setupAct.running
      placeholderText: Commons.I18n.t("network.dnsInsidePlaceholder")
      Accessible.name: Commons.I18n.t("network.dnsInsideName")
      onAccepted: root.setUp(root.setupProfile)
    }
  }

  Button {
    id: setupButton
    visible: root.packaged && !root.setup.configured && root.wireguardProfiles.length > 0
    focusable: true
    variant: "primary"
    text: Commons.I18n.t("network.setUpVpn")
    busy: setupAct.running
    enabled: !root.setupNeedsDns || dnsField.text.trim() !== ""
    onClicked: root.setUp(root.setupProfile)
  }

  // What setting it up does to this network, before it is done.
  Note {
    visible: setupButton.visible
    text: Commons.I18n.t("network.startsOnAuto")
  }

  InlineMessage {
    kind: "error"
    text: root.setupError !== "" ? Commons.I18n.t("network.setupFailed").arg(root.setupError) : ""
    details: setupAct.error.trim().indexOf("\n") >= 0 ? setupAct.error : ""
    dismissible: true
    onDismissed: root.setupError = ""
  }
  InlineMessage {
    kind: "info"
    text: root.setupDone
    dismissible: true
    onDismissed: root.setupDone = ""
  }

  // What it is doing now: rows under the VPN heading, not a section of
  // their own (a rule inside a section reads as a new one).
  KeyValueGrid {
    visible: root.packaged && root.setup.configured && root.facts.length > 0
    Layout.fillWidth: true
    valueColumn: Style.spacing.formControlColumn
    rows: root.facts
  }
  Note {
    visible: root.packaged && root.setup.configured && root.facts.length > 0 && root.vpn.mode !== "off"
    text: Commons.I18n.t("network.blockedWhileConnecting")
  }

  SettingRow {
    visible: root.packaged && root.setup.configured
    label: Commons.I18n.t("network.localDevices")
    info: Commons.I18n.t("network.localDevicesInfo")
    checked: root.setup.home_lan
    busy: homeAct.running
    onToggled: homeAct.start(["karchy-network-vpn", "home-lan", checked ? "no" : "yes"], function() { root.refresh() })
  }
  InlineMessage {
    kind: "error"
    text: homeAct.error !== "" ? Commons.I18n.t("network.vpnSettingsFailed") : ""
    details: homeAct.error
    dismissible: true
    onDismissed: homeAct.error = ""
  }

  // ---- every profile ----
  // Keyed by UUID and rebuilt only when the set changes, so a switch keeps
  // the keyboard after it is flipped. The VPN starts and stops the WireGuard
  // profile it uses itself; other kinds of VPN have a switch.
  Repeater {
    model: root.profileIds
    Card {
      id: card
      required property var modelData
      readonly property var profile: root.profileMap[modelData] || ({})
      Layout.fillWidth: true
      iconName: "net.vpn"
      iconColor: card.profile.active ? Commons.Color.status.success : Commons.Color.foreground
      title: card.profile.name || ""
      subtitle: root.profileSubtitle(card.profile)
      trailing: [
        Button {
          visible: card.profile.type === "wireguard" && root.setup.configured && !card.profile.in_use
          focusable: true
          bordered: true
          text: Commons.I18n.t("network.useForVpn")
          busy: setupAct.running && root.setupUuid === card.modelData
          onClicked: { root.setupUuid = card.modelData; root.setUp(card.profile) }
        },
        ToggleSwitch {
          visible: card.profile.type !== "wireguard"
          flush: true
          checked: !!card.profile.active
          busy: switchAct.running && switchAct.tag === card.modelData
          accessibleName: card.profile.name || "VPN"
          onToggled: {
            switchAct.tag = card.modelData
            switchAct.start(["karchy-network-vpn", "switch", card.modelData, card.profile.active ? "off" : "on"], function() {
              root.refresh()
              if (root.page) root.page.refreshConnections()
            })
          }
        },
        Button {
          focusable: true
          variant: "destructive"
          bordered: true
          text: Commons.I18n.t("network.remove")
          accessibleName: Commons.I18n.t("network.removeProfile").arg(card.profile.name || Commons.I18n.t("network.vpn"))
          busy: removeAct.running && removeAct.tag === card.modelData
          onClicked: root.askRemove(card.profile)
        }
      ]

      KeyValueGrid {
        readonly property var healthRows: root.healthRows(card.profile)
        visible: healthRows.length > 0
        Layout.fillWidth: true
        // Inside the card's padding, still at the page's control column.
        valueColumn: Style.spacing.formControlColumn - Style.spacing.panelPadding
        wrapValues: true
        rows: healthRows
        onCopyRequested: function(value) { root.copy(value) }
      }
    }
  }
  InlineMessage {
    kind: "error"
    text: switchAct.error !== "" ? Commons.I18n.t("network.switchFailed") : ""
    details: switchAct.error
    dismissible: true
    onDismissed: switchAct.error = ""
  }
  InlineMessage {
    kind: "error"
    text: removeAct.error !== "" ? Commons.I18n.t("network.removeFailed") : ""
    details: removeAct.error
    dismissible: true
    onDismissed: removeAct.error = ""
  }

  InlineMessage {
    kind: "error"
    text: importAct.error
    dismissible: true
    onDismissed: importAct.error = ""
  }
  // A profile imported while the VPN uses another: one action switches it.
  InlineMessage {
    readonly property bool other: root.packaged && root.setup.configured
    kind: "info"
    text: root.imported === "" ? ""
      : other ? Commons.I18n.t("network.importedOther").arg(root.imported).arg(root.profileName(root.setup.connection) || Commons.I18n.t("network.anotherProfile"))
      : root.packaged ? Commons.I18n.t("network.importedSetUp").arg(root.imported)
      : Commons.I18n.t("network.importedSwitch").arg(root.imported)
    actionText: other && root.setupProfile ? Commons.I18n.t("network.useInstead").arg(root.imported) : ""
    onAction: root.setUp(root.setupProfile)
    dismissible: true
    onDismissed: root.imported = ""
  }
}
