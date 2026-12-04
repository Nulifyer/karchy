import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// Settings › Network › Advanced: the Wi-Fi country (karchy-network-country,
// a password through polkit) and NetworkManager's connectivity check (on or
// off over D-Bus; local users may change it without a password).
Section {
  id: root
  Layout.fillWidth: true
  title: Commons.I18n.t("network.advanced")

  property var page: null
  // karchy-network-country status --json.
  property var country: ({ effective: null, override: null, timezone: null, countries: [] })
  property bool checkEnabled: true
  property string checkHost: ""
  readonly property bool wide: width >= Style.spacing.formWide

  function refresh() {
    if (!countryQuery.running) countryQuery.running = true
    if (!checkQuery.running) checkQuery.running = true
  }
  function focusFirst() { if (root.hasWifi) countryBox.takeFocus() }

  readonly property var countryOptions: {
    var auto = country.timezone ? Commons.I18n.t("network.countryAutoNamed").arg(country.timezone.name) : Commons.I18n.t("network.countryAuto")
    return [{ value: "auto", label: auto }].concat((country.countries || []).map(function(c) {
      return { value: c.code, label: c.name + " (" + c.code + ")" }
    }))
  }

  // No Wi-Fi radio, no country to choose (an unknown answer shows it).
  readonly property bool hasWifi: country.wifi !== false
  // Said only where it isn't what the dropdown names: no country in effect,
  // or one other than the choice (the kernel hasn't switched, or a device
  // keeps its own).
  readonly property string chosenCode: country.override || (country.timezone ? country.timezone.code : "")
  readonly property string inForce: !country.effective
    ? Commons.I18n.t("network.countryNone")
    : country.effective.code === chosenCode ? ""
    : Commons.I18n.t("network.countryInForce").arg(country.effective.name).arg(country.effective.code)

  Process {
    id: countryQuery
    command: ["karchy-network-country", "status", "--json"]
    stdout: StdioCollector { waitForEnd: true; onStreamFinished: { try { root.country = JSON.parse(text) } catch (e) {} } }
  }

  // ConnectivityCheckEnabled and the address NetworkManager checks.
  Process {
    id: checkQuery
    command: ["bash", "-c", "busctl get-property org.freedesktop.NetworkManager /org/freedesktop/NetworkManager org.freedesktop.NetworkManager ConnectivityCheckEnabled ConnectivityCheckUri"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var lines = text.trim().split("\n")
        root.checkEnabled = (lines[0] || "") !== "b false"
        var uri = /"(.*)"/.exec(lines[1] || "")
        var host = uri ? /^[a-z]+:\/\/([^\/:]+)/.exec(uri[1]) : null
        root.checkHost = host ? host[1] : ""
      }
    }
  }

  NetworkAction { id: countryAct; polkit: true }
  NetworkAction { id: checkAct }

  GridLayout {
    // Hidden whole with no Wi-Fi: an empty grid would still take a row.
    visible: root.hasWifi
    Layout.fillWidth: true
    columns: root.wide ? 2 : 1
    columnSpacing: Style.spacing.xxl
    rowSpacing: Style.spacing.md

    SettingsLabel { text: Commons.I18n.t("network.wifiCountry"); visible: root.hasWifi }
    SearchableDropdown {
      id: countryBox
      visible: root.hasWifi
      Layout.fillWidth: true
      showLabel: false
      busy: countryAct.running
      value: root.country.override || "auto"
      options: root.countryOptions
      onChanged: function(value) {
        if (value === (root.country.override || "auto")) return
        countryAct.start(["karchy-network-country", "set", value], function(ok, out) {
          if (ok) { try { root.country = JSON.parse(out) } catch (e) {} }
          // The kernel takes a moment to switch; read it again.
          countryLater.restart()
        })
      }
    }
  }
  Timer { id: countryLater; interval: 1500; onTriggered: root.refresh() }

  Note {
    visible: root.hasWifi && root.inForce !== ""
    text: root.inForce
  }

  InlineMessage {
    kind: "error"
    text: countryAct.error !== "" ? Commons.I18n.t("network.countryFailed") : ""
    details: countryAct.error
    dismissible: true
    onDismissed: countryAct.error = ""
  }

  // Where it connects stays beside the switch; how it works is behind (i).
  SettingRow {
    label: Commons.I18n.t("network.connectivityCheck")
    info: Commons.I18n.t("network.connectivityInfo")
    note: root.checkEnabled
      ? Commons.I18n.t("network.connectivityContacts").arg(root.checkHost || Commons.I18n.t("network.archServer"))
      : Commons.I18n.t("network.connectivityOff")
    checked: root.checkEnabled
    busy: checkAct.running
    onToggled: checkAct.start(["busctl", "set-property", "org.freedesktop.NetworkManager", "/org/freedesktop/NetworkManager",
      "org.freedesktop.NetworkManager", "ConnectivityCheckEnabled", "b", checked ? "false" : "true"], function() { root.refresh() })
  }
  InlineMessage {
    kind: "error"
    text: checkAct.error !== "" ? Commons.I18n.t("network.connectivityFailed") : ""
    details: checkAct.error
    dismissible: true
    onDismissed: checkAct.error = ""
  }
}
