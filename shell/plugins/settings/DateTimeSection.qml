import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "../panels/clock" as ClockPanel
import "../panels/clock/Model.js" as ClockModel

// Settings › Date & time: the time zone, "Set time zone automatically"
// (D-219), automatic time, the bar clock's format, and the person's regional
// format and first day of the week (D-287, D-288), through
// karchy-settings-datetime. The system changes ask for the password in the
// shell's own dialog. The clock's format is the bar widget's
// setting in shell.json, the one a right-click on the clock walks through.
// The region is ~/.config/karchy/region.conf, which I18n watches: what the
// page shows of it is I18n's. The display language (karchy-language) is a
// row of the Region section while a language besides English is installed
// (D-343), as Windows has its display language beside the regional format.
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
  // Every regional format: { value: "en_GB.UTF-8", label: "English (United
  // Kingdom)" }, from `karchy-settings-datetime formats`.
  property var formats: []
  // The installed languages by their own names, { value: "fr", label:
  // "Français" }; English alone hides the row.
  property var languages: []
  property string error: ""
  property string errorTitle: ""
  // Which change is running: "timezone", "autoTimezone", "ntp", "sync",
  // "clock", "format" or "firstDay".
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
      formatDropdown.value = root.regionFormat
      firstDayDropdown.value = root.firstDayName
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
    if (!(then > 0)) return "Not yet"
    var minutes = Math.round((root.now.getTime() - then) / 60000)
    if (minutes < 1) return "Just now"
    if (minutes < 60) return minutes + " min ago"
    if (minutes < 24 * 60) return Math.round(minutes / 60) + " h ago"
    return Commons.I18n.shortDate(new Date(then))
  }

  // The presets a right-click on the clock walks through, and the format in
  // use when it is a hand-written one.
  readonly property var clockOptions: {
    var presets = ClockModel.clockFormats(root.clockVertical)
    var options = presets.map(function(format) { return { value: format, label: root.sample(format) } })
    if (root.clockFormat !== "" && presets.indexOf(root.clockFormat) < 0)
      options.push({ value: root.clockFormat, label: root.sample(root.clockFormat) + " (your own format)" })
    return options
  }

  // The regional format in effect, as `formats` names it, and the first day.
  readonly property string regionFormat: Commons.I18n.regionFormat || Commons.I18n.languageFormat
  readonly property string firstDayName: Commons.I18n.weekdayNames[Commons.I18n.firstDayOfWeek] || "monday"
  readonly property var regionLocale: Qt.locale(Commons.I18n.formatLocale)
  // The page's own words are English (D-49), whatever the format.
  readonly property var englishLocale: Qt.locale("en_US")

  // Each format with how it writes this moment, as Windows lists them, so
  // two Englishes tell apart: "03/12/2026 14:05" (its order and digits, the
  // language's names, D-287).
  readonly property var formatOptions: {
    var now = root.now
    var list = root.formats.length > 0 ? root.formats : [{ value: root.regionFormat, label: root.regionFormat }]
    return list.map(function(format) {
      var locale = Qt.locale(Commons.I18n.qtLocaleName(format.value))
      return {
        value: format.value,
        label: format.label,
        description: Commons.I18n.formatDate(now, Locale.ShortFormat, locale) + " " + Commons.I18n.formatTime(now, Locale.ShortFormat, locale)
      }
    })
  }

  readonly property var firstDayOptions: Commons.I18n.weekdayNames.map(function(name, day) {
    return { value: name, label: root.englishLocale.dayName(day, Locale.LongFormat) }
  })

  Component.onCompleted: {
    refresh()
    zonesProc.running = true
    formatsProc.running = true
    languagesProc.running = true
  }

  // The format's own first day is no choice of the person's, so a new
  // format brings its own.
  onFirstDayNameChanged: firstDayDropdown.value = root.firstDayName
  onRegionFormatChanged: formatDropdown.value = root.regionFormat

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

  Process {
    id: formatsProc
    command: ["karchy-settings-datetime", "formats"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.formats = text.split("\n").filter(function(line) { return line !== "" }).map(function(line) {
        var f = line.split("\t")
        return { value: f[0], label: f[1] || f[0] }
      })
    }
  }

  Process {
    id: languagesProc
    command: ["karchy-language", "list"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.languages = text.split("\n").filter(function(line) { return line !== "" }).map(function(line) {
        var f = line.split("\t")
        return { value: f[1], label: f[0] }
      })
    }
  }

  Process {
    id: languageProc
    stderr: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        root.error = text.trim()
        if (root.error !== "") root.errorTitle = Commons.I18n.t("datetime.languageFailed")
      }
    }
    onExited: root.busy = ""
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
    title: "Date & time"
    explanation: "Changing the time zone or automatic time asks for your password. A clock format of your own goes in shell.json, as the format of karchy.clock."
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
    title: "Time"

    GridLayout {
      Layout.fillWidth: true
      columns: root.wide ? 2 : 1
      columnSpacing: Style.spacing.xxl
      rowSpacing: Style.spacing.md

      SettingsLabel { text: "Now" }
      SettingValue {
        // 12-hour when the bar's clock is, so the two never disagree.
        value: Commons.I18n.longDate(root.now) + ", " + Commons.I18n.formatTime(root.now,
          /AP/i.test(root.clockFormat.replace(/'[^']*'?/g, "")) ? "h:mm AP" : "HH:mm")
      }

      SettingRow {
        Layout.columnSpan: root.wide ? 2 : 1
        label: "Set time automatically"
        checked: root.ntp
        busy: root.busy === "ntp"
        enabled: root.busy === "" || busy
        warning: true
        note: root.loaded && !root.ntp ? "The clock drifts while this is off." : ""
        onToggled: root.change("ntp", ["ntp", checked ? "off" : "on"], "Couldn't change automatic time.")
      }

      SettingsLabel { visible: root.ntp; text: "Last synced" }
      SettingValue {
        visible: root.ntp
        value: root.agoText(root.lastSync)
        Button {
          focusable: true
          bordered: true
          text: "Sync now"
          busy: root.busy === "sync"
          enabled: root.busy === "" || root.busy === "sync"
          onClicked: root.change("sync", ["sync"], "Couldn't set the clock from the network.")
        }
      }
    }
  }

  Section {
    title: "Time zone"

    GridLayout {
      Layout.fillWidth: true
      columns: root.wide ? 2 : 1
      columnSpacing: Style.spacing.xxl
      rowSpacing: Style.spacing.md

      SettingRow {
        Layout.columnSpan: root.wide ? 2 : 1
        label: "Set time zone automatically"
        info: "The time zone is looked up when you turn this on and each time the network changes. With a VPN connected, the location is the VPN server's. The Wi-Fi country follows the time zone, except one found through a VPN: Wi-Fi follows the rules of where you are."
        checked: root.autoTimezone
        busy: root.busy === "autoTimezone"
        enabled: root.busy === "" || busy
        warning: root.autoTimezoneFailed
        note: root.autoTimezoneFailed
          ? "Couldn't look up the time zone on this network. It stays " + root.timezone + "."
          : "Sends this computer's public IP address to a location service."
        onToggled: root.change("autoTimezone", ["auto-timezone", checked ? "off" : "on"], "Couldn't change setting the time zone automatically.")
      }

      SettingsLabel { text: "Time zone" }
      SearchableDropdown {
        id: zoneDropdown
        Layout.fillWidth: true
        showLabel: false
        busy: root.busy === "timezone"
        // Not a choice while the network sets it, as in Windows.
        enabled: !root.autoTimezone && (root.busy === "" || busy)
        value: root.timezone
        options: root.timezones.length > 0 ? root.timezones : (root.timezone !== "" ? [root.timezone] : [])
        onChanged: function(value) { root.change("timezone", ["timezone", value], "Couldn't change the time zone.") }
      }
    }
  }

  Section {
    title: "Region"
    info: "How dates, times and numbers are written for you, with month and day names in your language. Apps opened from now on use a new format."

    GridLayout {
      Layout.fillWidth: true
      columns: root.wide ? 2 : 1
      columnSpacing: Style.spacing.xxl
      rowSpacing: Style.spacing.md

      SettingsLabel { visible: root.languages.length > 1; text: Commons.I18n.t("datetime.displayLanguage") }
      Dropdown {
        visible: root.languages.length > 1
        Layout.fillWidth: true
        showLabel: false
        accessibleName: Commons.I18n.t("datetime.displayLanguage")
        busy: root.busy === "language"
        enabled: root.busy === "" || busy
        value: Commons.I18n.language
        options: root.languages
        onChanged: function(value) {
          if (languageProc.running || value === Commons.I18n.language) return
          root.error = ""
          root.busy = "language"
          languageProc.command = ["karchy-language", value]
          languageProc.running = true
        }
      }

      SettingsLabel { text: "Regional format" }
      SearchableDropdown {
        id: formatDropdown
        Layout.fillWidth: true
        showLabel: false
        accessibleName: "Regional format"
        busy: root.busy === "format"
        enabled: root.busy === "" || busy
        value: root.regionFormat
        options: root.formatOptions
        onChanged: function(value) { root.change("format", ["format", value], "Couldn't change the regional format.") }
      }

      SettingsLabel { text: "First day of week" }
      Dropdown {
        id: firstDayDropdown
        Layout.fillWidth: true
        showLabel: false
        accessibleName: "First day of week"
        busy: root.busy === "firstDay"
        enabled: root.busy === "" || busy
        value: root.firstDayName
        options: root.firstDayOptions
        onChanged: function(value) {
          root.change("firstDay", ["first-day", value === Commons.I18n.weekdayNames[Commons.I18n.formatFirstDayOfWeek] ? "default" : value],
            "Couldn't change the first day of the week.")
        }
      }

      // What the format writes, as Windows shows under it.
      SettingsLabel { text: "Date" }
      SettingValue { value: Commons.I18n.longDate(root.now) }

      SettingsLabel { text: "Time" }
      SettingValue { value: Commons.I18n.formatTime(root.now, Locale.ShortFormat) }

      SettingsLabel { text: "Numbers" }
      SettingValue { value: Number(1234567.89).toLocaleString(root.regionLocale, "f", 2) }
    }
  }

  Section {
    title: "Bar clock"
    info: "A right-click on the clock walks through the same formats."

    GridLayout {
      Layout.fillWidth: true
      columns: root.wide ? 2 : 1
      columnSpacing: Style.spacing.xxl
      rowSpacing: Style.spacing.md

      SettingsLabel { text: "Shows" }
      Dropdown {
        id: clockDropdown
        Layout.fillWidth: true
        showLabel: false
        value: root.clockFormat
        options: root.clockOptions
        onChanged: function(value) { root.change("clock", ["clock", value], "Couldn't change the clock's format.") }
      }
    }
  }
}
