import Quickshell
import Quickshell.Io
import Quickshell.Services.UPower
import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "../panels/power" as PowerPanel
import "../panels/power/Model.js" as BatteryModel

// Settings › Power: on a laptop the battery's charge and time first, then
// the power mode, the screen and sleep times, the lid and the power button,
// on battery and plugged in; and the battery levels and charge limit,
// through karchy-settings-power.
//
// The words and the grouping are the ones people know from Windows Settings ›
// System › Power & battery (D-177, D-248): "Power", "Screen & sleep" with
// "Turn my screen off after" and "Make my device sleep after", the lid and
// the power button together, "Critical battery level" and "Critical battery
// action"; macOS, GNOME and KDE for what Windows has no row for (the
// screensaver, dimming, a screen and a keyboard brightness for each power
// source). A new row takes its name from there first.
//
// Everything that can differ by power source is one table: a row a setting,
// "On battery" beside "Plugged in". The page shows what this machine has: a
// desktop gets one column and no lid, brightness, dimming or battery rows, a
// keyboard without a backlight no keyboard row,
// the power mode appears where power-profiles-daemon runs, and hibernation
// only where it works. Every control shows the value in effect, read back
// after each change. A line under a group is said only for what its rows
// don't show: a time that never comes, work that would be lost. The
// screensaver's time is the one value that follows the others when it isn't
// chosen: Never on a power source where the screen never turns off, the
// session never locks and the computer never sleeps (D-176).
ColumnLayout {
  id: root
  spacing: Style.spacing.xxl

  // The Settings window, for its confirm dialog (set by its Loader).
  property var settings: null
  // A change of this page's still running: Settings keeps the page while it
  // does (D-192), so leaving the page or closing the window doesn't cut it off.
  readonly property bool actionRunning: setProc.running || root.queue.length > 0
  // Labels beside their controls where the page has room, above them where
  // it is narrow (the window is a tile).
  readonly property bool wide: width >= Style.spacing.formWide
  property var values: ({})
  property var saved: ({})
  property var foreign: []
  // The power profile running now, and the ones this machine has.
  property string profile: ""
  property var profiles: []
  property bool battery: false
  // A built-in screen whose brightness can be set.
  property bool backlight: false
  // A keyboard backlight, and its highest level (2 for off and two steps).
  property bool keyboard: false
  property int keyboardLevels: 0
  property bool lid: false
  property bool hibernation: false
  // The battery can stop charging early (karchy-laptop's charge limit).
  property bool chargeLimit: false
  property bool ready: false
  // Why the last change didn't (fully) take, shown under the group it was in:
  // "mode", "idle", "buttons", "battery", or "" for the page.
  property string error: ""
  property string errorGroup: ""
  property string runningGroup: ""
  // Changes waiting for the one being applied.
  property var queue: []

  // After every status read, so a choice that didn't take snaps back.
  signal loaded()

  // Not "onBattery": beside the `battery` property QML reads that name as a
  // handler and the binding never takes, so the page saw mains on battery.
  readonly property bool runsOnBattery: UPower.onBattery
  // A battery that appears or goes (a dock, the kernel's test battery).
  readonly property bool systemBattery: !!UPower.displayDevice && UPower.displayDevice.isLaptopBattery
  onSystemBatteryChanged: refresh()

  // The shell's battery service follows power-profiles-daemon's signals, so
  // the profile running now is live where there is one (a laptop); elsewhere
  // it is the one read with the status. A change may be a profile picked in
  // the bar's panel, which is this page's setting too, so the page reads again.
  readonly property var batteryService: root.settings && root.settings.shell
    ? root.settings.shell.serviceFor("karchy.battery") : null
  readonly property string liveProfile: batteryService ? String(batteryService.activePowerProfile || "") : ""
  // The battery's last 24 hours, from the same service's hourly tallies, as
  // the bar's power panel draws them: read up to now when the page opens,
  // and drawn again whenever they change.
  property var usage: BatteryModel.usageChart(null, 0)
  function refreshUsage() {
    usage = BatteryModel.usageChart(batteryService ? batteryService.usage : null, Math.floor(Date.now() / 1000))
  }
  onBatteryServiceChanged: {
    if (batteryService) batteryService.recordUsage(false)
    refreshUsage()
  }
  Connections {
    target: root.batteryService
    ignoreUnknownSignals: true
    function onUsageChanged() { root.refreshUsage() }
  }
  onLiveProfileChanged: refresh()
  readonly property string runningProfile: liveProfile !== "" ? liveProfile : profile
  readonly property string sourceNow: root.battery && root.runsOnBattery ? "battery" : "ac"

  // On opening the page and when the machine changes. What went wrong with
  // an earlier change is no longer news by then.
  function refresh() {
    if (setProc.running) return
    root.error = ""
    statusProc.running = true
  }

  function load(text) {
    try {
      var status = JSON.parse(text)
      root.values = status.values || {}
      root.saved = status.saved || {}
      root.foreign = status.foreign || []
      root.overrides = status.overrides || {}
      root.profile = String(status.profile || "")
      root.profiles = status.profiles || []
      root.battery = status.battery === true
      root.backlight = status.backlight === true
      root.keyboard = status.keyboard === true
      root.keyboardLevels = Number(status.keyboardLevels) || 0
      root.lid = status.lid === true
      root.hibernation = status.hibernation === true
      root.chargeLimit = status.chargeLimit === true
      root.ready = true
    } catch (e) {}
    root.loaded()
  }

  function run(args) {
    if (setProc.running) { root.queue = root.queue.concat([args]); return }
    root.error = ""
    root.runningGroup = root.groupOf(args[1] || "")
    setProc.command = ["karchy-settings-power"].concat(args)
    setProc.running = true
  }

  // The dropdowns hold "0" for never and for a brightness left as it is; the
  // command calls those by name.
  function set(setting, value) {
    var timed = setting.indexOf("screensaver.") === 0 || setting.indexOf("screenOff.") === 0 || setting.indexOf("lock.") === 0
      || setting.indexOf("sleep.") === 0 || setting.indexOf("dim.") === 0 || setting === "hibernateAfter"
    var zero = timed ? "never" : setting.indexOf("brightness.") === 0 ? "keep" : "0"
    root.run(["set", setting, String(value) === "0" ? zero : String(value)])
  }

  function groupOf(setting) {
    var name = String(setting).split(".")[0]
    if (name === "profile" || name === "brightness" || name === "keyboard") return "mode"
    if (name === "lid" || name === "powerKey") return "buttons"
    if (name === "criticalBattery" || name === "chargeLimit") return "battery"
    if (name === "screensaver" || name === "screenOff" || name === "dim" || name === "dimBrightness" || name === "lock" || name === "sleep"
        || name === "hibernateAfter" || name === "hibernate") return "idle"
    return name
  }

  function isForeign(setting) { return root.foreign.indexOf(setting) !== -1 }

  // The drop-ins that load after karchy's and decide an area (status'
  // `overrides`), named in the warning about it.
  property var overrides: ({})
  function overrideFiles(area) { return (root.overrides || {})[area] || [] }
  // One sentence for each area, so a language words it whole: the files
  // ("a.conf and b.conf"), or a system configuration file when none is named.
  function overrideText(area) {
    var files = root.overrideFiles(area)
    if (files.length === 0)
      return { hibernation: Commons.I18n.t("power.overrideHibernationUnknown"), lid: Commons.I18n.t("power.overrideLidUnknown"),
               criticalBattery: Commons.I18n.t("power.overrideCriticalUnknown") }[area]
    var named = files.reduce(function(list, file) { return Commons.I18n.t("power.filesAnd").arg(list).arg(file) })
    var text = { hibernation: Commons.I18n.tn("power.overrideHibernation", files.length), lid: Commons.I18n.tn("power.overrideLid", files.length),
                 criticalBattery: Commons.I18n.tn("power.overrideCritical", files.length) }[area]
    return text.arg(named)
  }
  function overrideDetails(area, dir) {
    return root.overrideFiles(area).length > 0
      ? Commons.I18n.t("power.overrideLoadsAfter")
      : Commons.I18n.t("power.overrideFileIn").arg(dir)
  }

  function plural(n, unit) { return Commons.I18n.tn("common." + unit + "s", n).arg(Commons.I18n.formatNumber(n)) }

  // "5 minutes", "2.5 minutes", "1 hour 30 minutes", "45 seconds".
  function duration(seconds) {
    seconds = Number(seconds)
    if (seconds > 60 && seconds < 600 && seconds % 60 === 30) return Commons.I18n.tn("common.minutes", seconds / 60).arg(Commons.I18n.formatNumber(seconds / 60))
    if (seconds < 60 || (seconds < 600 && seconds % 60 !== 0)) return plural(seconds, "second")
    var minutes = Math.round(seconds / 60)
    if (minutes < 60) return plural(minutes, "minute")
    var hours = Math.floor(minutes / 60)
    return minutes % 60 ? Commons.I18n.t("common.hoursMinutes").arg(plural(hours, "hour")).arg(plural(minutes % 60, "minute")) : plural(hours, "hour")
  }

  function timeName(seconds) { return Number(seconds) === 0 ? Commons.I18n.t("common.never") : root.duration(seconds) }

  // The seconds a typed time stands for: "7" (in `unit` seconds: a minute
  // for most rows), "90 seconds", "2.5 min", "1 hour 30 minutes", "1h30m",
  // "never". NaN for anything else, which keeps the value.
  // The unit words a typed time may use: English's always, and the
  // language's own, as its catalog writes "%1 minutes" in each plural form
  // ("Minuten", "minutos"), so the shown text can be typed back.
  function timeUnits() {
    var units = { h: 3600, hr: 3600, hrs: 3600, hour: 3600, hours: 3600, m: 60, min: 60, mins: 60, minute: 60, minutes: 60,
                  s: 1, sec: 1, secs: 1, second: 1, seconds: 1 }
    var sizes = { "common.seconds": 1, "common.minutes": 60, "common.hours": 3600 }
    Object.keys(sizes).forEach(function(key) {
      var entry = Commons.I18n.strings[key]
      var forms = entry && typeof entry === "object" ? Object.keys(entry).map(function(form) { return entry[form] }) : [entry]
      forms.forEach(function(form) {
        var word = String(form || "").replace("%1", "").trim().toLowerCase()
        if (word !== "" && !/[\s\d]/.test(word)) units[word] = sizes[key]
      })
    })
    return units
  }

  function parseTime(text, unit) {
    var typed = String(text).trim().toLowerCase()
    if (/^(never|off)$/.test(typed) || typed === Commons.I18n.t("common.never").toLowerCase() || typed === Commons.I18n.t("common.off").toLowerCase()) return 0
    var units = root.timeUnits()
    var total = 0, found = false, bad = false
    var rest = typed.replace(/(\d+(?:[.,]\d+)?)\s*([^\s\d.,]*)/g, function(all, amount, name) {
      var size = name === "" ? unit : units[name]
      if (size === undefined) bad = true
      else total += Number(amount.replace(",", ".")) * size
      found = true
      return ""
    })
    return !found || bad || rest.replace(/[\s,]|and/g, "") !== "" ? NaN : Math.round(total)
  }

  // A typed percentage: "40", "40%"; `zero` is what the 0 of the row is
  // called ("Don't change"), typed as itself.
  function parsePercent(text, zero) {
    var typed = String(text).trim().toLowerCase()
    if (zero && typed === zero.toLowerCase()) return 0
    var match = /^(\d+)\s*%?$/.exec(typed)
    return match ? Number(match[1]) : NaN
  }

  function percentName(percent) { return Commons.I18n.t("common.percent").arg(Commons.I18n.formatNumber(percent)) }

  function profileName(profile) {
    var names = { "power-saver": Commons.I18n.t("power.profilePowerSaver"), "balanced": Commons.I18n.t("power.profileBalanced"), "performance": Commons.I18n.t("power.profilePerformance") }
    return names[profile] || String(profile)
  }

  readonly property var profileChoices: {
    var out = []
    for (var i = 0; i < root.profiles.length; i++) out.push({ value: root.profiles[i], label: root.profileName(root.profiles[i]) })
    return out
  }

  // Said only while it is so: another profile runs than the one chosen for
  // this power source.
  readonly property string profileNote: {
    var chosen = String(root.values["profile." + root.sourceNow] || "")
    if (!root.ready || chosen === "" || root.runningProfile === "" || root.runningProfile === chosen) return ""
    return Commons.I18n.t("power.profileHeld").arg(root.profileName(root.runningProfile))
  }

  function brightnessName(percent) { return Number(percent) === 0 ? Commons.I18n.t("power.dontChange") : root.percentName(percent) }

  function parseBrightness(text) { return root.parsePercent(text, root.brightnessName(0)) }

  // The keyboard's backlight for a power source: left as it is, off, or a
  // level. A keyboard with a few steps gets each of them, one with a fine
  // range the quarters.
  function keyboardName(level) {
    return level === "keep" ? Commons.I18n.t("power.dontChange") : level === "off" ? Commons.I18n.t("common.off") : root.percentName(level)
  }

  readonly property var keyboardChoices: {
    var out = [{ value: "off", label: root.keyboardName("off") }]
    var steps = root.keyboardLevels > 0 && root.keyboardLevels <= 10 ? root.keyboardLevels : 4
    for (var i = 1; i <= steps; i++) {
      var percent = Math.round(i * 100 / steps)
      out.push({ value: String(percent), label: root.percentName(percent) })
    }
    out.push({ value: "keep", label: root.keyboardName("keep") })
    return out
  }

  // The brightness a dimmed screen gets, one for both power sources. A level
  // written by hand in shell.json is a stop among the others.
  readonly property int dimLevel: Number(root.values.dimBrightness) || 0
  readonly property var dimLevelStops: {
    var stops = [5, 10, 15, 20, 25, 30, 40, 50]
    if (root.dimLevel > 0 && stops.indexOf(root.dimLevel) === -1) {
      stops.push(root.dimLevel)
      stops.sort(function(a, b) { return a - b })
    }
    return stops
  }
  // Dimming is chosen on a power source this machine has.
  readonly property bool dims: (root.battery && Number(root.values["dim.battery"] || 0) > 0) || Number(root.values["dim.ac"] || 0) > 0

  // How long before the screen turns off the built-in screen is dimmed.
  function dimName(seconds) { return Number(seconds) === 0 ? Commons.I18n.t("common.never") : Commons.I18n.t("power.dimBefore").arg(root.duration(seconds)) }

  // The words around the time ("%1 before") are taken out, the language's and English's.
  function parseDim(text) {
    var words = Commons.I18n.t("power.dimBefore").replace("%1", "").trim().toLowerCase()
    var typed = String(text).toLowerCase()
    if (words !== "") typed = typed.split(words).join("")
    return root.parseTime(typed.replace(/before/i, ""), 1)
  }

  // Whether the screen ever turns off by itself on a power source: at the
  // screen-off time, or the lock's where that comes first, or when the
  // computer sleeps. With the screen-off time at Never the lock stays lit.
  function screenTurnsOff(source) {
    return Number(root.values["screenOff." + source] || 0) > 0 || Number(root.values["sleep." + source] || 0) > 0
  }

  // An idle time typed as a bare number is in minutes.
  function parseIdle(text) { return root.parseTime(text, 60) }

  // What the times of one power source ("battery" or "ac") do that their
  // rows don't show, as sentences; none when each time simply comes.
  // - The screensaver starts only before the screen-off time and sleep:
  //   there is nothing to draw on a dark screen. The lock comes under it
  //   (D-184), so a lock before it stops nothing.
  // - Where there is no screensaver, the lock screen turns the screen off
  //   itself, 5 seconds after it appears, so a screen-off time after the
  //   lock's never comes. With one, the lock screen shows it until then.
  // A time at or after sleep's never comes either, and the rows say so by
  // themselves: the computer is asleep.
  function idleNotes(source) {
    var saver = Number(root.values["screensaver." + source] || 0)
    var off = Number(root.values["screenOff." + source] || 0)
    var lock = Number(root.values["lock." + source] || 0)
    var sleep = Number(root.values["sleep." + source] || 0)
    var notes = []
    var first = root.firstOf(off, 0, sleep)
    if (saver > 0 && first > 0 && saver >= first) {
      notes.push(first === sleep ? Commons.I18n.t("power.noteSaverAsleep") : Commons.I18n.t("power.noteSaverScreenOff"))
    }
    if (!(saver > 0) && lock > 0 && off > lock && !(sleep > 0 && lock >= sleep))
      notes.push(Commons.I18n.t("power.noteOffWhenLocked").arg(duration(lock)))
    return notes
  }

  // The soonest of the times that are set, 0 with none.
  function firstOf(off, lock, sleep) {
    var first = 0
    var times = [sleep, lock, off]
    for (var i = 0; i < times.length; i++)
      if (times[i] > 0 && (first === 0 || times[i] < first)) first = times[i]
    return first
  }

  // The notes of both power sources, a line each, named by its source on a
  // laptop.
  readonly property string idleNote: {
    if (!root.ready) return ""
    var lines = []
    var sources = root.battery ? [["battery", Commons.I18n.t("power.noteOnBattery")], ["ac", Commons.I18n.t("power.notePluggedIn")]] : [["ac", ""]]
    for (var i = 0; i < sources.length; i++) {
      var notes = root.idleNotes(sources[i][0])
      for (var j = 0; j < notes.length; j++)
        lines.push(sources[i][1] === "" ? Commons.I18n.t("power.noteAlone").arg(root.capitalized(notes[j])) : sources[i][1].arg(notes[j]))
    }
    return lines.join("\n")
  }

  function capitalized(text) { return text.charAt(0).toUpperCase() + text.slice(1) }

  readonly property var lidChoices: {
    var out = [{ value: "sleep", label: Commons.I18n.t("power.sleep") }, { value: "ignore", label: Commons.I18n.t("power.lockStayOn") }]
    if (root.hibernation) out.push({ value: "hibernate", label: Commons.I18n.t("power.hibernate") })
    out.push({ value: "poweroff", label: Commons.I18n.t("power.shutDown") })
    return out
  }

  readonly property var dockedChoices: {
    var out = [{ value: "ignore", label: Commons.I18n.t("power.keepRunning") }, { value: "sleep", label: Commons.I18n.t("power.sleep") }]
    if (root.hibernation) out.push({ value: "hibernate", label: Commons.I18n.t("power.hibernate") })
    out.push({ value: "poweroff", label: Commons.I18n.t("power.shutDown") })
    return out
  }

  readonly property var powerKeyChoices: {
    var out = [{ value: "menu", label: Commons.I18n.t("power.openPowerMenu") }, { value: "sleep", label: Commons.I18n.t("power.sleep") }]
    if (root.hibernation) out.push({ value: "hibernate", label: Commons.I18n.t("power.hibernate") })
    out.push({ value: "shutdown", label: Commons.I18n.t("power.shutDown") })
    out.push({ value: "nothing", label: Commons.I18n.t("power.doNothing") })
    return out
  }

  // logind's own names for the actions the page doesn't offer.
  function actionName(action) {
    var names = { lock: Commons.I18n.t("power.lock"), reboot: Commons.I18n.t("power.restart"), halt: Commons.I18n.t("power.halt"), kexec: Commons.I18n.t("power.restartKexec"),
                  hibernate: Commons.I18n.t("power.hibernate"), custom: Commons.I18n.t("power.setInHyprland") }
    return names[action] || String(action)
  }

  // The battery warnings that are on, as the shell counts them: a second
  // warning at or above the first leaves only the second.
  readonly property int warnLow: {
    var low = Number(root.values["battery.low"] || 0), again = Number(root.values["battery.critical"] || 0)
    return again >= low ? 0 : low
  }
  readonly property int warnAgain: Number(root.values["battery.critical"] || 0)
  // The later of them, 0 with both off: the critical battery level stays under it.
  readonly property int lastWarning: warnAgain > 0 ? warnAgain : warnLow
  readonly property int criticalLevel: Number(root.values["criticalBattery.level"] || 0)

  // What a laptop left running on its battery does at the critical level.
  // Hibernation is offered only where it works; told to hibernate elsewhere,
  // UPower shuts down, and that is then the value shown.
  readonly property var criticalChoices: {
    var out = []
    if (root.hibernation) out.push({ value: "hibernate", label: Commons.I18n.t("power.hibernate") })
    out.push({ value: "poweroff", label: Commons.I18n.t("power.shutDown") })
    return out
  }

  // UPower's own names for what the page doesn't offer (set in a file).
  function criticalName(action) {
    var names = { hibernate: Commons.I18n.t("power.hibernate"), poweroff: Commons.I18n.t("power.shutDown"), hybridsleep: Commons.I18n.t("power.hybridSleep"),
                  suspend: Commons.I18n.t("power.sleep"), sleep: Commons.I18n.t("power.sleep"), ignore: Commons.I18n.t("power.nothing") }
    return names[action] || String(action)
  }

  // What the critical battery action loses, where it loses something:
  // hibernation and a sleep saved to disk keep what is open.
  readonly property string criticalNote: {
    var action = String(root.values["criticalBattery.action"] || "")
    if (root.criticalLevel <= 0 || action === "" || action === "hibernate" || action === "hybridsleep") return ""
    return action === "poweroff" ? Commons.I18n.t("power.lostOnShutdown")
      : Commons.I18n.t("power.lostOnEmpty")
  }

  function hibernateName(minutes) {
    return Number(minutes) < 0 ? Commons.I18n.t("power.whenLow") : root.timeName(Number(minutes) * 60)
  }

  // In minutes, as the setting is.
  function parseHibernate(text) {
    var seconds = root.parseTime(text, 60)
    return isNaN(seconds) ? NaN : Math.round(seconds / 60)
  }

  // Plugged in, a sleeping laptop hibernates after the same time or not at
  // all: the time then counts from when the charger is pulled.
  readonly property var hibernateAcChoices: [
    { value: "same", label: root.hibernateName(root.values.hibernateAfter) },
    { value: "never", label: Number(root.values.hibernateAfter) === 0 ? Commons.I18n.t("common.never") : Commons.I18n.t("power.notPluggedIn") }
  ]

  Component.onCompleted: refresh()

  Process {
    id: statusProc
    command: ["karchy-settings-power", "status"]
    stdout: StdioCollector { waitForEnd: true; onStreamFinished: root.load(text) }
  }

  // A change prints the new status, and on stderr why it didn't (fully) take.
  Process {
    id: setProc
    stdout: StdioCollector { waitForEnd: true; onStreamFinished: if (text.trim() !== "") root.load(text) }
    stderr: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        root.errorGroup = root.runningGroup
        root.error = text.trim()
      }
    }
    onExited: function(exitCode) {
      if (root.queue.length > 0) {
        var next = root.queue[0]
        root.queue = root.queue.slice(1)
        root.run(next)
      } else if (exitCode !== 0) {
        statusProc.running = true
      }
    }
  }

  // What went wrong with a change, under the group it was made in, so it is
  // in view wherever the page is scrolled to.
  component GroupError: InlineMessage {
    property string group: ""
    kind: "error"
    text: root.errorGroup === group ? root.error : ""
    dismissible: true
    onDismissed: root.error = ""
  }

  // A group's heading inside the table: a rule across it, then the group's
  // name with "On battery" and "Plugged in" over the two columns (a desktop
  // has one column and needs no names). Headings name the columns only: what
  // the computer runs on now is the bar's to show.
  component GroupRule: PanelSeparator {
    Layout.columnSpan: table.columns
    Layout.fillWidth: true
    Layout.topMargin: Style.spacing.xxl + Style.spacing.lg - table.rowSpacing
    Layout.bottomMargin: Style.spacing.lg - table.rowSpacing
  }

  component GroupName: PanelSectionHeader {
    Layout.columnSpan: root.wide ? 1 : table.columns
    Layout.alignment: Qt.AlignVCenter
    Layout.bottomMargin: Style.spacing.xxl - table.rowSpacing
  }

  component SourceHeading: PanelSectionHeader {
    visible: root.battery
    Layout.fillWidth: true
    Layout.alignment: Qt.AlignVCenter
    Layout.bottomMargin: Style.spacing.xxl - table.rowSpacing
    elide: Text.ElideRight
  }

  // A setting's name in the table: the first column, or on a narrow page a
  // line across the table above the setting's choices.
  component RowLabel: SettingsLabel {
    Layout.columnSpan: root.wide ? 1 : table.columns
    Layout.fillWidth: !root.wide
  }

  // The second cell of a group's heading on a desktop (a narrow page has no
  // second cell).
  component NoHeading: Item {
    visible: !root.battery && root.wide
    implicitWidth: 1
    implicitHeight: 1
  }

  // A line under a group of the table for what its rows don't show: what a
  // choice will do.
  component TableOutcome: Note { Layout.columnSpan: table.columns }
  component TableError: GroupError { Layout.columnSpan: table.columns; Layout.fillWidth: true }
  component TableWarning: InlineMessage { Layout.columnSpan: table.columns; Layout.fillWidth: true; kind: "warning" }

  PageHeader {
    title: Commons.I18n.t("power.title")
    explanation: root.battery && root.keyboard ? Commons.I18n.t("power.explanationKeyboard") : Commons.I18n.t("power.explanation")
    ConfigFileLink { closes: root.settings; file: ".config/karchy/shell.json" }
  }

  // The battery now, as Windows' Power & battery opens with it (D-286): the
  // charge, then what it is doing and for how long, read as the bar's power
  // panel reads it.
  PowerPanel.BatteryReading {
    id: batteryNow
    followChanges: root.battery
  }

  ColumnLayout {
    id: batterySummary
    visible: root.battery && batteryNow.present
    Layout.fillWidth: true
    spacing: Style.spacing.sm
    readonly property string percent: root.percentName(Math.round(batteryNow.fraction * 100))

    Accessible.role: Accessible.StaticText
    Accessible.name: batteryNow.statusText !== "" ? Commons.I18n.t("power.batteryNowStatus").arg(percent).arg(batteryNow.statusText) : Commons.I18n.t("power.batteryNow").arg(percent)

    RowLayout {
      Layout.fillWidth: true
      spacing: Style.spacing.md

      Text {
        textFormat: Text.PlainText
        text: Icons.glyph(batteryNow.iconName())
        color: Commons.Color.foreground
        font.family: Icons.family
        font.pixelSize: Style.font.display
        Layout.alignment: Qt.AlignVCenter
      }

      Text {
        textFormat: Text.PlainText
        text: batterySummary.percent
        color: Commons.Color.foreground
        font.family: Style.font.family
        font.pixelSize: Style.font.display
        font.bold: true
        font.features: { "tnum": 1 }
        Layout.alignment: Qt.AlignVCenter
      }

      Text {
        Layout.fillWidth: true
        Layout.alignment: Qt.AlignVCenter
        textFormat: Text.PlainText
        text: batteryNow.statusText
        color: Commons.Color.textSecondary
        font.family: Style.font.family
        font.pixelSize: Style.font.body
        elide: Text.ElideRight
      }
    }

    StorageMeter { value: batteryNow.fraction }
  }

  GroupError { group: "" }

  // Everything that has a value for each power source: a row a setting, a
  // column a source. Hidden rows leave no gap, so a desktop reads as a plain
  // list with one column.
  GridLayout {
    id: table
    Layout.fillWidth: true
    // A narrow page has no label column: each setting's name is a line of
    // its own above its choices, which keep their two columns on a laptop.
    columns: root.wide ? (root.battery ? 3 : 2) : (root.battery ? 2 : 1)
    columnSpacing: Style.spacing.xxl
    rowSpacing: Style.spacing.md

    readonly property bool modeGroup: root.profiles.length > 0 || (root.battery && (root.backlight || root.keyboard))
    // Both columns of a laptop, for a setting with one value.
    readonly property int bothSources: root.wide ? (root.battery ? 2 : 1) : table.columns

    // ---------- Power: the power mode, and the brightness that goes with a source ----------
    // "Power", as Windows 11 heads the group of Power & battery that holds
    // the power mode (D-248).
    GroupRule { visible: table.modeGroup; Layout.topMargin: Style.spacing.lg }
    GroupName { visible: table.modeGroup; text: Commons.I18n.t("power.title") }
    SourceHeading { visible: table.modeGroup && root.battery; text: Commons.I18n.t("power.onBattery") }
    SourceHeading { visible: table.modeGroup && root.battery; text: Commons.I18n.t("power.pluggedIn") }
    NoHeading { visible: table.modeGroup && !root.battery && root.wide }

    RowLabel { visible: root.profiles.length > 0; text: Commons.I18n.t("power.powerProfile") }
    PowerChoice { visible: root.profiles.length > 0 && root.battery; page: root; setting: "profile.battery"; choices: root.profileChoices; nameFor: root.profileName }
    PowerChoice { visible: root.profiles.length > 0; page: root; setting: "profile.ac"; choices: root.profileChoices; nameFor: root.profileName }

    // Set once, when the charger goes in or out; the brightness keys work as
    // before afterwards.
    RowLabel { visible: root.battery && root.backlight; text: Commons.I18n.t("power.screenBrightness") }
    PowerAmount { visible: root.battery && root.backlight; page: root; setting: "brightness.battery"; to: 100; stepSize: 5; format: root.brightnessName; parse: root.parseBrightness }
    PowerAmount { visible: root.battery && root.backlight; page: root; setting: "brightness.ac"; to: 100; stepSize: 5; format: root.brightnessName; parse: root.parseBrightness }

    // The same, for the keyboard's backlight where there is one; "Off" is a
    // level here, so leaving it alone is "Don't change", as for the screen.
    RowLabel { visible: root.battery && root.keyboard; text: Commons.I18n.t("power.keyboardBrightness") }
    PowerChoice { visible: root.battery && root.keyboard; page: root; setting: "keyboard.battery"; choices: root.keyboardChoices; nameFor: root.keyboardName }
    PowerChoice { visible: root.battery && root.keyboard; page: root; setting: "keyboard.ac"; choices: root.keyboardChoices; nameFor: root.keyboardName }

    TableError { group: "mode" }

    TableOutcome {
      visible: root.profiles.length > 0 && root.profileNote !== ""
      text: root.profileNote
    }

    // ---------- Screen & sleep: screensaver, screen, lock, sleep, hibernation ----------
    GroupRule { Layout.topMargin: table.modeGroup ? Style.spacing.xxl + Style.spacing.lg - table.rowSpacing : Style.spacing.lg }
    GroupName { text: Commons.I18n.t("power.screenAndSleep") }
    SourceHeading { text: Commons.I18n.t("power.onBattery") }
    SourceHeading { text: Commons.I18n.t("power.pluggedIn") }
    NoHeading {}

    // First in the list as it is first in time. Where it isn't chosen it
    // follows the rows under it: Never where all three of them are.
    RowLabel { text: Commons.I18n.t("power.screensaverAfter") }
    PowerAmount { visible: root.battery; page: root; setting: "screensaver.battery"; to: 86400; stepSize: 60; least: 10; format: root.timeName; parse: root.parseIdle }
    PowerAmount { page: root; setting: "screensaver.ac"; to: 86400; stepSize: 60; least: 10; format: root.timeName; parse: root.parseIdle }

    RowLabel { text: Commons.I18n.t("power.screenOffAfter") }
    PowerAmount { visible: root.battery; page: root; setting: "screenOff.battery"; to: 86400; stepSize: 60; least: 10; format: root.timeName; parse: root.parseIdle }
    PowerAmount { page: root; setting: "screenOff.ac"; to: 86400; stepSize: 60; least: 10; format: root.timeName; parse: root.parseIdle }

    // The built-in screen only, and only where it ever turns off by itself.
    RowLabel { visible: root.backlight; text: Commons.I18n.t("power.dimScreen") }
    PowerAmount {
      visible: root.backlight && root.battery
      enabled: current !== "" && root.screenTurnsOff("battery")
      page: root; setting: "dim.battery"; to: 600; stepSize: 5; least: 5; format: root.dimName; parse: root.parseDim
    }
    PowerAmount {
      visible: root.backlight
      enabled: current !== "" && root.screenTurnsOff("ac")
      page: root; setting: "dim.ac"; to: 600; stepSize: 5; least: 5; format: root.dimName; parse: root.parseDim
    }

    // A degree, so a slider with its value (D-218), over the levels worth
    // telling apart; one level for both power sources. Windows' power plans
    // call it "Dimmed display brightness". Not shown while nothing dims.
    RowLabel { visible: root.backlight && root.dims; text: Commons.I18n.t("power.dimmedBrightness") }
    PageSlider {
      visible: root.backlight && root.dims
      Layout.columnSpan: table.bothSources
      id: dimSlider
      readonly property int percent: dimSlider.dragging
        ? root.dimLevelStops[Math.round(dimSlider.liveValue)] : root.dimLevel

      accessibleName: Commons.I18n.t("power.dimmedBrightnessNow").arg(root.percentName(dimSlider.percent))
      minimum: 0
      maximum: root.dimLevelStops.length - 1
      step: 1
      integer: true
      tickCount: root.dimLevelStops.length
      value: Math.max(0, root.dimLevelStops.indexOf(root.dimLevel))
      onReleased: function(v) { root.run(["set", "dimBrightness", String(root.dimLevelStops[Math.round(v)])]) }
      valueText: dimSlider.percent + "%"
    }

    RowLabel { text: Commons.I18n.t("power.lockAfter") }
    PowerAmount { visible: root.battery; page: root; setting: "lock.battery"; to: 86400; stepSize: 60; least: 10; format: root.timeName; parse: root.parseIdle }
    PowerAmount { page: root; setting: "lock.ac"; to: 86400; stepSize: 60; least: 10; format: root.timeName; parse: root.parseIdle }

    RowLabel { text: Commons.I18n.t("power.sleepAfter") }
    PowerAmount { visible: root.battery; page: root; setting: "sleep.battery"; to: 86400; stepSize: 60; least: 10; format: root.timeName; parse: root.parseIdle }
    PowerAmount { page: root; setting: "sleep.ac"; to: 86400; stepSize: 60; least: 10; format: root.timeName; parse: root.parseIdle }

    // After any sleep: idle, the lid, the power button or the menu. A
    // desktop has the one time; a laptop also says whether it counts while
    // plugged in. "Then": the time counts from when sleep begins, where
    // Windows' "hibernate after" counts from when the device was last used.
    RowLabel { visible: root.hibernation; text: Commons.I18n.t("power.hibernateAfter") }
    PowerAmount { visible: root.hibernation; page: root; setting: "hibernateAfter"; to: 1440; stepSize: 15; least: 5; format: root.hibernateName; parse: root.parseHibernate }
    PowerChoice {
      visible: root.hibernation && root.battery
      enabled: current !== "" && Number(root.values.hibernateAfter) !== 0
      page: root
      setting: "hibernate.ac"
      choices: root.hibernateAcChoices
    }

    TableError { group: "idle" }

    // A time that never comes, though its row shows it.
    TableOutcome {
      visible: root.idleNote !== ""
      text: root.idleNote
    }

    TableWarning {
      visible: root.hibernation && root.ready && (root.isForeign("hibernateAfter") || root.isForeign("hibernate.ac"))
      text: root.overrideText("hibernation")
      details: root.overrideDetails("hibernation", "/etc/systemd/sleep.conf.d")
    }

    // What "Never" costs a laptop.
    TableOutcome {
      visible: root.hibernation && root.battery && root.ready && !root.isForeign("hibernateAfter") && Number(root.values.hibernateAfter) === 0
      text: Commons.I18n.t("power.sleepDrains")
    }

    // ---------- Lid and power button ----------
    GroupRule {}
    GroupName { text: root.lid ? Commons.I18n.t("power.lidAndButton") : Commons.I18n.t("power.powerButton") }
    SourceHeading { visible: root.lid && root.battery; text: Commons.I18n.t("power.onBattery") }
    SourceHeading { visible: root.lid && root.battery; text: Commons.I18n.t("power.pluggedIn") }
    // No lid: nothing here differs by power source.
    Item { visible: root.wide && !(root.lid && root.battery); Layout.columnSpan: table.bothSources; implicitWidth: 1; implicitHeight: 1 }

    RowLabel { visible: root.lid; text: Commons.I18n.t("power.closingLid") }
    PowerChoice { visible: root.lid && root.battery; page: root; setting: "lid.battery"; choices: root.lidChoices; nameFor: root.actionName }
    PowerChoice { visible: root.lid; page: root; setting: "lid.ac"; choices: root.lidChoices; nameFor: root.actionName }

    RowLabel { visible: root.lid; text: Commons.I18n.t("power.externalDisplay") }
    PowerChoice {
      visible: root.lid
      Layout.columnSpan: table.bothSources
      page: root
      setting: "lid.docked"
      choices: root.dockedChoices
      nameFor: root.actionName
    }

    RowLabel { text: Commons.I18n.t("power.pressingButton") }
    PowerChoice {
      Layout.columnSpan: table.bothSources
      page: root
      setting: "powerKey"
      choices: root.powerKeyChoices
      nameFor: root.actionName
    }

    TableError { group: "buttons" }

    TableWarning {
      visible: root.error === "" && root.isForeign("powerKey") && root.values.powerKey === "custom"
      text: Commons.I18n.t("power.ownBinding")
      details: Commons.I18n.t("power.ownBindingDetails")
    }

    // Stays while the choice does: a consequence, not an explanation.
    TableWarning {
      visible: root.lid && (root.values["lid.battery"] === "ignore" || root.values["lid.ac"] === "ignore")
      text: Commons.I18n.t("power.lidOverheat")
    }

    // Why a choice may do nothing; which file, for whoever goes looking.
    TableWarning {
      visible: root.lid && (root.isForeign("lid.battery") || root.isForeign("lid.ac") || root.isForeign("lid.docked"))
      text: root.overrideText("lid")
      details: root.overrideDetails("lid", "/etc/systemd/logind.conf.d")
    }
  }

  Section {
    visible: root.battery
    title: Commons.I18n.t("power.battery")
    contentSpacing: Style.spacing.xxl

    GridLayout {
      visible: root.battery
      Layout.fillWidth: true
      columns: root.wide ? 2 : 1
      columnSpacing: Style.spacing.xxl
      rowSpacing: Style.spacing.md

      // Where a battery that can stops charging, a level of the computer's
      // (D-285): vendors' "battery health" setting, KDE's "Stop charging at".
      // 100% is a full charge.
      SettingsLabel { visible: root.chargeLimit; text: Commons.I18n.t("power.chargeLimit") }
      PowerAmount {
        visible: root.chargeLimit
        page: root
        setting: "chargeLimit"
        from: 25
        to: 100
        stepSize: 5
        least: 25
        format: root.percentName
        parse: function(text) { return root.parsePercent(text, "") }
      }

      SettingsLabel { text: Commons.I18n.t("power.lowWarning") }
      // Each warning between its neighbours: the first over the second, both
      // over the critical battery level.
      PowerAmount {
        page: root
        setting: "battery.low"
        from: Math.max(5, root.warnAgain + 1, root.criticalLevel + 1)
        to: 50
        least: from
        format: function(level) { return Number(level) === 0 ? Commons.I18n.t("common.off") : root.percentName(level) }
        parse: function(text) { return root.parsePercent(text, "") }
      }

      SettingsLabel { text: Commons.I18n.t("power.secondWarning") }
      PowerAmount {
        page: root
        setting: "battery.critical"
        from: Math.max(3, root.criticalLevel + 1)
        to: Number(root.values["battery.low"] || 0) > 0 ? Math.min(30, Number(root.values["battery.low"]) - 1) : 30
        least: from
        format: function(level) { return Number(level) === 0 ? Commons.I18n.t("common.off") : root.percentName(level) }
        parse: function(text) { return root.parsePercent(text, "") }
      }

      // UPower's last resort for a laptop nobody plugs in: always under the
      // last warning, so the warnings come first.
      SettingsLabel { text: Commons.I18n.t("power.criticalLevel") }
      PowerAmount {
        page: root
        setting: "criticalBattery.level"
        from: 2
        to: root.lastWarning > 0 ? Math.min(20, root.lastWarning - 1) : 20
        least: from
        format: root.percentName
        parse: function(text) { return root.parsePercent(text, "") }
      }

      SettingsLabel { text: Commons.I18n.t("power.criticalAction") }
      PowerChoice { page: root; setting: "criticalBattery.action"; choices: root.criticalChoices; nameFor: root.criticalName }

      // Power saver from the first warning until the charger goes in, or until
      // another mode is picked by hand: karchy's default.
      // On or off, so a switch, as GNOME's Automatic Power Saver is.
      SettingRow {
        visible: root.profiles.indexOf("power-saver") !== -1
        Layout.columnSpan: root.wide ? 2 : 1
        label: Commons.I18n.t("power.autoSaver")
        info: Commons.I18n.t("power.autoSaverInfo")
        enabled: root.values["battery.saver"] !== undefined
        checked: root.values["battery.saver"] === "on"
        busy: setProc.running && setProc.command.length > 2 && setProc.command[2] === "battery.saver"
        onToggled: root.set("battery.saver", checked ? "off" : "on")
      }
    }

    GroupError { group: "battery" }

    // Set by hand in shell.json: a warning the computer never gets to show.
    InlineMessage {
      visible: root.battery && root.ready && root.lastWarning > 0 && root.criticalLevel >= root.lastWarning
      kind: "warning"
      text: Commons.I18n.t("power.criticalOverWarning").arg(root.percentName(root.criticalLevel)).arg(root.percentName(root.lastWarning))
    }

    InlineMessage {
      visible: root.battery && root.ready && (root.isForeign("criticalBattery.level") || root.isForeign("criticalBattery.action"))
      kind: "warning"
      text: root.overrideText("criticalBattery")
      details: root.overrideFiles("criticalBattery").length > 0
        ? root.overrideDetails("criticalBattery", "")
        : Commons.I18n.t("power.overrideUpower")
    }

    Note {
      visible: root.battery && root.criticalNote !== ""
      text: root.criticalNote
    }
  }

  // What the battery did and how it is, as Windows' Power & battery has
  // "Battery usage": the level over the last 24 hours with the time on
  // external power under it, the screen-on time and the battery used, what
  // the last sleep on battery drew and how long the charge now would last
  // asleep at that (karchy-laptop's sleep hook measures it), and the
  // battery's health, cycles and size. The bar's power panel has the same
  // chart and figures; the cycles are here.
  Section {
    visible: root.battery && batteryNow.present
    title: Commons.I18n.t("power.batteryUsage")
    contentSpacing: Style.spacing.lg

    RowLayout {
      Layout.fillWidth: true
      spacing: Style.spacing.md

      Text {
        Layout.fillWidth: true
        textFormat: Text.PlainText
        text: Commons.I18n.t("power.last24Hours")
        color: Commons.Color.textSecondary
        font.family: Style.font.family
        font.pixelSize: Style.font.bodySmall
        elide: Text.ElideRight
      }

      // What the strip under the bars is.
      Rectangle {
        Layout.alignment: Qt.AlignVCenter
        implicitWidth: Style.size(12)
        implicitHeight: Style.size(3)
        color: Commons.Color.accentMark
      }
      Text {
        textFormat: Text.PlainText
        text: Commons.I18n.t("power.pluggedIn")
        color: Commons.Color.textSecondary
        font.family: Style.font.family
        font.pixelSize: Style.font.bodySmall
      }
    }

    PowerPanel.BatteryHistory {
      Layout.fillWidth: true
      usage: root.usage
      label: Commons.I18n.t("power.last24Hours")
      axis: true
      levelHeight: Style.size(64)
    }

    KeyValueGrid {
      Layout.fillWidth: true
      Layout.topMargin: Style.spacing.sm
      valueColumn: Style.spacing.formControlColumn
      rows: [
        { label: Commons.I18n.t("power.screenOn"), value: BatteryModel.duration(root.usage.screen, Commons.I18n.t, Commons.I18n.formatNumber) },
        { label: Commons.I18n.t("power.batteryUsed"), value: Commons.I18n.formatNumber(Math.round(root.usage.used)) + "%" },
        {
          label: Commons.I18n.t("power.sleepDrain"),
          value: BatteryModel.sleepDrain(batteryNow.info, Commons.I18n.t, Commons.I18n.formatNumber),
          tooltip: BatteryModel.sleepDetails(batteryNow.info, Commons.I18n.t, Commons.I18n.formatNumber)
        },
        { label: Commons.I18n.t("power.standbyTime"), value: batteryNow.info.sleep_standby || "" },
        { label: Commons.I18n.t("power.batteryHealth"), value: batteryNow.reading(batteryNow.info.health) },
        { label: Commons.I18n.t("power.chargeCycles"), value: batteryNow.reading(batteryNow.info.cycles) },
        { label: Commons.I18n.t("power.batterySize"), value: batteryNow.reading(batteryNow.info.size) }
      ]
    }

    // A sleep that stayed shallow used more than it had to.
    InlineMessage {
      visible: BatteryModel.sleepShallow(batteryNow.info)
      kind: "warning"
      text: Commons.I18n.t("power.sleepShallow").arg(batteryNow.reading(batteryNow.info.sleep_hardware))
    }
  }

  Button {
    focusable: true
    visible: Object.keys(root.saved).length > 0
    Layout.topMargin: Style.spacing.lg
    text: Commons.I18n.t("common.backToKarchyDefaults")
    bordered: true
    // Drops every power choice saved here, so it asks first.
    onClicked: if (root.settings) root.settings.ask(Commons.I18n.t("power.resetAsk"),
      Commons.I18n.t("common.backToDefaults"), function() { root.run(["reset"]) })
  }
}
