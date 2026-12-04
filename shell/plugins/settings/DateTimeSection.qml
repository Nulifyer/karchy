import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "../panels/clock" as ClockPanel
import "../panels/clock/Model.js" as ClockModel

// Settings › Date & time, as Windows' page of that name: the time, automatic
// time, the time zone with "Set time zone automatically" (D-219), and the
// bar clock's format, through karchy-settings-datetime. The system changes
// ask for the password in the shell's own dialog. The clock's format is the
// bar widget's setting in shell.json, the one a right-click on the clock
// walks through. The language and the regional format are the next page's,
// Language & region (D-345).
ColumnLayout {
  id: root
  spacing: Style.spacing.xxl

  property var settings: null
  // A change of this page's still running: Settings keeps the page while it
  // does (D-192), so leaving the page or closing the window doesn't cut it off.
  readonly property bool actionRunning: changeProc.running
  // Labels beside their controls where the page has room, above them where
  // it is narrow (the window is a tile).
  readonly property bool wide: width >= Style.spacing.formWide
  property bool loaded: false
  property string timezone: ""
  // "Set time zone automatically" is on, and its last lookup got no answer.
  property bool autoTimezone: false
  property bool autoTimezoneFailed: false
  property bool ntp: false
  property double lastSync: 0
  property string clockFormat: ""
  property bool clockVertical: false
  property var timezones: []
  property string error: ""
  property string errorTitle: ""
  // Which change is running: "timezone", "autoTimezone", "ntp", "sync" or
  // "clock".
  property string busy: ""
  property date now: new Date()

  function refresh() { if (!statusProc.running && !changeProc.running) statusProc.running = true }

  function load(text) {
    try {
      var status = JSON.parse(text)
      root.timezone = status.timezone || ""
      root.autoTimezone = status.autoTimezone === true
      root.autoTimezoneFailed = status.autoTimezoneFailed === true
      root.ntp = status.ntp === true
      root.lastSync = Number(status.lastSync || 0) * 1000
      root.clockFormat = status.clock ? String(status.clock.format || "") : ""
      root.clockVertical = !!(status.clock && status.clock.vertical)
      root.loaded = true
      root.now = new Date()
      // A dropdown keeps the choice it was given; one that was refused or
      // canceled goes back to what the system has.
      zoneDropdown.value = root.timezone
      clockDropdown.value = root.clockFormat
    } catch (e) {}
  }

  function change(what, args, title) {
    if (changeProc.running) return
    root.error = ""
    root.errorTitle = title
    root.busy = what
    changeProc.command = ["karchy-settings-datetime"].concat(args)
    changeProc.running = true
  }

  // A format as the clock would show this moment: "Thursday 14:32".
  function sample(format) {
    var week = ClockModel.isoWeekLiteral(root.now.getFullYear(), root.now.getMonth(), root.now.getDate())
    return Commons.I18n.written(root.now, String(format).replace(/ww/g, week)).replace(/\n/g, " ")
  }

  function agoText(then) {
    if (!(then > 0)) return Commons.I18n.t("datetime.notYet")
    var minutes = Math.round((root.now.getTime() - then) / 60000)
    if (minutes < 1) return Commons.I18n.t("datetime.justNow")
    if (minutes < 60) return Commons.I18n.fill(Commons.I18n.tn("datetime.ageMinutes", minutes), [Commons.I18n.formatNumber(minutes)])
    if (minutes < 24 * 60) return Commons.I18n.fill(Commons.I18n.tn("datetime.ageHours", Math.round(minutes / 60)), [Commons.I18n.formatNumber(Math.round(minutes / 60))])
    return Commons.I18n.shortDate(new Date(then))
  }

  // The presets a right-click on the clock walks through, and the format in
  // use when it is a hand-written one.
  readonly property var clockOptions: {
    var presets = ClockModel.clockFormats(root.clockVertical)
    var options = presets.map(function(format) { return { value: format, label: root.sample(format) } })
    if (root.clockFormat !== "" && presets.indexOf(root.clockFormat) < 0)
      options.push({ value: root.clockFormat, label: Commons.I18n.t("datetime.ownFormat").arg(root.sample(root.clockFormat)) })
    return options
  }

  Component.onCompleted: {
    refresh()
    zonesProc.running = true
  }

  ClockPanel.WallClock {
    step: 60000
    onDateChanged: root.now = date
  }

  Process {
    id: statusProc
    command: ["karchy-settings-datetime", "status"]
    stdout: StdioCollector { waitForEnd: true; onStreamFinished: root.load(text) }
  }

  Process {
    id: zonesProc
    command: ["karchy-settings-datetime", "timezones", "--details"]
    stdout: StdioCollector {
      waitForEnd: true
      // Each zone as Windows lists one, its offset first, and its country
      // beside it, so a search finds a city, a country or an offset.
      onStreamFinished: root.timezones = text.split("\n").filter(function(line) { return line !== "" }).map(function(line) {
        var f = line.split("\t")
        return { value: f[0], label: (f[1] ? "(UTC" + f[1] + ") " : "") + f[0].replace(/_/g, " "), description: f[2] || "" }
      })
    }
  }

  // A change prints the new status on success and its reason on stderr.
  Process {
    id: changeProc
    stdout: StdioCollector { waitForEnd: true; onStreamFinished: if (text.trim() !== "") root.load(text) }
    stderr: StdioCollector {
      waitForEnd: true
      // A dismissed password dialog is the person's own choice, not an error.
      onStreamFinished: root.error = text.trim() === "Canceled." ? "" : text.trim()
    }
    onExited: {
      root.busy = ""
      // A refused change leaves the controls on what the system has.
      root.refresh()
    }
  }

  PageHeader {
    title: Commons.I18n.t("datetime.title")
    explanation: Commons.I18n.t("datetime.explanation")
    ConfigFileLink { closes: root.settings; file: ".config/karchy/shell.json" }
  }

  InlineMessage {
    kind: "error"
    text: root.error !== "" ? root.errorTitle : ""
    details: root.error
    dismissible: true
    onDismissed: root.error = ""
  }

  Section {
    title: Commons.I18n.t("datetime.time")

    GridLayout {
      Layout.fillWidth: true
      columns: root.wide ? 2 : 1
      columnSpacing: Style.spacing.xxl
      rowSpacing: Style.spacing.md

      SettingsLabel { text: Commons.I18n.t("datetime.now") }
      SettingValue {
        // 12-hour when the bar's clock is, so the two never disagree.
        value: Commons.I18n.t("common.dateTime").arg(Commons.I18n.longDate(root.now)).arg(Commons.I18n.formatTime(root.now,
          /AP/i.test(root.clockFormat.replace(/'[^']*'?/g, "")) ? "h:mm AP" : "HH:mm"))
      }

      SettingRow {
        Layout.columnSpan: root.wide ? 2 : 1
        label: Commons.I18n.t("datetime.setTimeAuto")
        checked: root.ntp
        busy: root.busy === "ntp"
        enabled: root.busy === "" || busy
        warning: true
        note: root.loaded && !root.ntp ? Commons.I18n.t("datetime.drifts") : ""
        onToggled: root.change("ntp", ["ntp", checked ? "off" : "on"], Commons.I18n.t("datetime.ntpFailed"))
      }

      SettingsLabel { visible: root.ntp; text: Commons.I18n.t("datetime.lastSynced") }
      SettingValue {
        visible: root.ntp
        value: root.agoText(root.lastSync)
        Button {
          focusable: true
          bordered: true
          text: Commons.I18n.t("datetime.syncNow")
          busy: root.busy === "sync"
          enabled: root.busy === "" || root.busy === "sync"
          onClicked: root.change("sync", ["sync"], Commons.I18n.t("datetime.syncFailed"))
        }
      }
    }
  }

  Section {
    title: Commons.I18n.t("datetime.timeZone")

    GridLayout {
      Layout.fillWidth: true
      columns: root.wide ? 2 : 1
      columnSpacing: Style.spacing.xxl
      rowSpacing: Style.spacing.md

      SettingRow {
        Layout.columnSpan: root.wide ? 2 : 1
        label: Commons.I18n.t("datetime.setZoneAuto")
        info: Commons.I18n.t("datetime.setZoneAutoInfo")
        checked: root.autoTimezone
        busy: root.busy === "autoTimezone"
        enabled: root.busy === "" || busy
        warning: root.autoTimezoneFailed
        note: root.autoTimezoneFailed
          ? Commons.I18n.t("datetime.zoneLookupFailed").arg(root.timezone)
          : Commons.I18n.t("datetime.zoneLookupNote")
        onToggled: root.change("autoTimezone", ["auto-timezone", checked ? "off" : "on"], Commons.I18n.t("datetime.autoZoneFailed"))
      }

      SettingsLabel { text: Commons.I18n.t("datetime.timeZone") }
      SearchableDropdown {
        id: zoneDropdown
        Layout.fillWidth: true
        showLabel: false
        busy: root.busy === "timezone"
        // Not a choice while the network sets it, as in Windows.
        enabled: !root.autoTimezone && (root.busy === "" || busy)
        value: root.timezone
        options: root.timezones.length > 0 ? root.timezones : (root.timezone !== "" ? [root.timezone] : [])
        onChanged: function(value) { root.change("timezone", ["timezone", value], Commons.I18n.t("datetime.zoneFailed")) }
      }
    }
  }

  Section {
    title: Commons.I18n.t("datetime.barClock")
    info: Commons.I18n.t("datetime.barClockInfo")

    GridLayout {
      Layout.fillWidth: true
      columns: root.wide ? 2 : 1
      columnSpacing: Style.spacing.xxl
      rowSpacing: Style.spacing.md

      SettingsLabel { text: Commons.I18n.t("datetime.shows") }
      Dropdown {
        id: clockDropdown
        Layout.fillWidth: true
        showLabel: false
        value: root.clockFormat
        options: root.clockOptions
        onChanged: function(value) { root.change("clock", ["clock", value], Commons.I18n.t("datetime.clockFailed")) }
      }
    }
  }
}
