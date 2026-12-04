import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "../panels/clock" as ClockPanel

// Settings › Language & region (D-345), as Windows' page of that name:
// Language, with the display language, the installed languages (each but
// English and the one in use with Remove) and "Add a language", which lists
// the language packages the repositories have (karchy-lang-<code>, D-343);
// adding and removing run `karchy-language add|remove` in the floating
// terminal, as Quick install's features do. Then Region, with the person's
// regional format and first day of the week (D-287, D-288) through
// karchy-settings-datetime, and how the format writes a date, a time and a
// number. The region is ~/.config/karchy/region.conf, which I18n watches:
// what the page shows of it is I18n's.
ColumnLayout {
  id: root
  spacing: Style.spacing.xxl

  property var settings: null
  // A change of this page's still running: Settings keeps the page while it
  // does (D-192), so leaving the page or closing the window doesn't cut it off.
  readonly property bool actionRunning: changeProc.running || languageProc.running
  // Labels beside their controls where the page has room, above them where
  // it is narrow (the window is a tile).
  readonly property bool wide: width >= Style.spacing.formWide
  // Every regional format: { value: "en_GB.UTF-8", label: "English (United
  // Kingdom)" }, from `karchy-settings-datetime formats`.
  property var formats: []
  // The installed languages by their own names, { value: "fr", label:
  // "Français", description: "French" }, and the ones that can be added.
  property var languages: []
  property var available: []
  // Windows' "Set as my display language", for the language added next.
  property bool switchToAdded: true
  property string error: ""
  property string errorTitle: ""
  // Which change is running: "language", "format" or "firstDay".
  property string busy: ""
  property date now: new Date()

  function change(what, args, title) {
    if (changeProc.running) return
    root.error = ""
    root.errorTitle = title
    root.busy = what
    changeProc.command = ["karchy-settings-datetime"].concat(args)
    changeProc.running = true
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

  // "<its own name>\t<code>\t<English name>" lines, as karchy-language
  // prints them; the English name only where it says more than the name.
  function languageRows(text) {
    return text.split("\n").filter(function(line) { return line !== "" }).map(function(line) {
      var f = line.split("\t")
      return { value: f[1], label: f[0], description: f[2] && f[2] !== f[0] ? f[2] : "" }
    })
  }

  function refreshLanguages() {
    languagesProc.running = true
    availableProc.running = true
  }

  function addLanguage(code) {
    Quickshell.execDetached(["karchy-launch-floating-terminal-with-presentation", "karchy-language", "add", code]
      .concat(root.switchToAdded ? ["--switch"] : []))
  }

  function removeLanguage(language) {
    if (!root.settings) return
    root.settings.ask(Commons.I18n.t("language.removeAsk").replace("%1", language.label), Commons.I18n.t("language.remove"), function() {
      Quickshell.execDetached(["karchy-launch-floating-terminal-with-presentation", "karchy-language", "remove", language.value])
    })
  }

  Component.onCompleted: {
    formatsProc.running = true
    root.refreshLanguages()
  }

  // A language's package puts its folder beside English's and takes it away
  // again: the lists follow, whoever installed or removed it.
  FolderWatch {
    folders: [Commons.I18n.karchyPath + "/default/i18n"]
    onChanged: root.refreshLanguages()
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
      onStreamFinished: root.languages = root.languageRows(text)
    }
  }

  Process {
    id: availableProc
    command: ["karchy-language", "available"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.available = root.languageRows(text)
    }
  }

  Process {
    id: languageProc
    stderr: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        root.error = text.trim()
        if (root.error !== "") root.errorTitle = Commons.I18n.t("language.languageFailed")
      }
    }
    onExited: root.busy = ""
  }

  // A change says why it was refused on stderr; what it saved reaches the
  // page through I18n.
  Process {
    id: changeProc
    stdout: StdioCollector { waitForEnd: true }
    stderr: StdioCollector {
      waitForEnd: true
      // A dismissed password dialog is the person's own choice, not an error.
      onStreamFinished: root.error = text.trim() === "Canceled." ? "" : text.trim()
    }
    onExited: {
      root.busy = ""
      // A dropdown keeps the choice it was given; one that was refused or
      // canceled goes back to what is in effect.
      formatDropdown.value = root.regionFormat
      firstDayDropdown.value = root.firstDayName
    }
  }

  PageHeader {
    title: Commons.I18n.t("language.title")
  }

  InlineMessage {
    kind: "error"
    text: root.error !== "" ? root.errorTitle : ""
    details: root.error
    dismissible: true
    onDismissed: root.error = ""
  }

  Section {
    title: Commons.I18n.t("language.language")

    GridLayout {
      Layout.fillWidth: true
      columns: root.wide ? 2 : 1
      columnSpacing: Style.spacing.xxl
      rowSpacing: Style.spacing.md

      SettingsLabel { text: Commons.I18n.t("language.displayLanguage") }
      Dropdown {
        Layout.fillWidth: true
        showLabel: false
        accessibleName: Commons.I18n.t("language.displayLanguage")
        busy: root.busy === "language"
        enabled: root.busy === "" || busy
        value: Commons.I18n.language
        options: root.languages.length > 0 ? root.languages : [{ value: "en", label: "English" }]
        onChanged: function(value) {
          if (languageProc.running || value === Commons.I18n.language) return
          root.error = ""
          root.busy = "language"
          languageProc.command = ["karchy-language", value]
          languageProc.running = true
        }
      }

      // Windows' list of languages: the installed ones, and Add under them.
      SettingsLabel { Layout.alignment: Qt.AlignTop; text: Commons.I18n.t("language.installed") }
      ColumnLayout {
        Layout.fillWidth: true
        spacing: Style.spacing.sm

        Repeater {
          model: root.languages
          delegate: RowLayout {
            id: languageRow
            required property var modelData
            readonly property bool inUse: modelData.value === Commons.I18n.language
            Layout.fillWidth: true
            Layout.minimumHeight: Style.spacing.controlHeight
            spacing: Style.spacing.md

            Text {
              textFormat: Text.PlainText
              text: languageRow.modelData.label
              color: Commons.Color.foreground
              font.family: Style.font.family
              font.pixelSize: Style.font.body
              elide: Text.ElideRight
            }
            Text {
              Layout.fillWidth: true
              textFormat: Text.PlainText
              text: languageRow.modelData.description
              color: Commons.Color.textSecondary
              font.family: Style.font.family
              font.pixelSize: Style.font.body
              elide: Text.ElideRight
            }
            Text {
              visible: languageRow.inUse && root.languages.length > 1
              textFormat: Text.PlainText
              text: Commons.I18n.t("language.inUse")
              color: Commons.Color.textSecondary
              font.family: Style.font.family
              font.pixelSize: Style.font.body
            }
            // English is karchy's own, and the language in use is switched
            // away from first, as in Windows.
            PanelActionButton {
              visible: languageRow.modelData.value !== "en" && !languageRow.inUse
              focusable: true
              iconText: Icons.glyph("ui.delete")
              tooltipText: Commons.I18n.t("language.remove")
              hoverColor: Commons.Color.status.error
              Accessible.name: Commons.I18n.t("language.removeNamed").replace("%1", languageRow.modelData.label)
              onClicked: root.removeLanguage(languageRow.modelData)
            }
          }
        }

        SearchableDropdown {
          id: addPicker
          Layout.fillWidth: true
          showLabel: false
          accessibleName: Commons.I18n.t("language.add")
          triggerLabel: Commons.I18n.t("language.add")
          emptyText: root.available.length === 0 ? Commons.I18n.t("language.noneAvailable") : Commons.I18n.t("common.noMatches")
          value: ""
          options: root.available
          // A picker that adds: it goes back to "Add a language" at once.
          onChanged: function(value) {
            addPicker.value = ""
            if (value !== "") root.addLanguage(value)
          }
        }

        CheckBox {
          visible: root.available.length > 0
          text: Commons.I18n.t("language.setAsDisplay")
          checked: root.switchToAdded
          onToggled: root.switchToAdded = !root.switchToAdded
        }
      }
    }
  }

  Section {
    title: Commons.I18n.t("language.region")
    info: Commons.I18n.t("language.regionInfo")

    GridLayout {
      Layout.fillWidth: true
      columns: root.wide ? 2 : 1
      columnSpacing: Style.spacing.xxl
      rowSpacing: Style.spacing.md

      SettingsLabel { text: Commons.I18n.t("language.regionalFormat") }
      SearchableDropdown {
        id: formatDropdown
        Layout.fillWidth: true
        showLabel: false
        accessibleName: Commons.I18n.t("language.regionalFormat")
        busy: root.busy === "format"
        enabled: root.busy === "" || busy
        value: root.regionFormat
        options: root.formatOptions
        onChanged: function(value) { root.change("format", ["format", value], Commons.I18n.t("language.formatFailed")) }
      }

      SettingsLabel { text: Commons.I18n.t("language.firstDay") }
      Dropdown {
        id: firstDayDropdown
        Layout.fillWidth: true
        showLabel: false
        accessibleName: Commons.I18n.t("language.firstDay")
        busy: root.busy === "firstDay"
        enabled: root.busy === "" || busy
        value: root.firstDayName
        options: root.firstDayOptions
        onChanged: function(value) {
          root.change("firstDay", ["first-day", value === Commons.I18n.weekdayNames[Commons.I18n.formatFirstDayOfWeek] ? "default" : value],
            Commons.I18n.t("language.firstDayFailed"))
        }
      }

      // What the format writes, as Windows shows under it.
      SettingsLabel { text: Commons.I18n.t("language.date") }
      SettingValue { value: Commons.I18n.longDate(root.now) }

      SettingsLabel { text: Commons.I18n.t("language.time") }
      SettingValue { value: Commons.I18n.formatTime(root.now, Locale.ShortFormat) }

      SettingsLabel { text: Commons.I18n.t("language.numbers") }
      SettingValue { value: Number(1234567.89).toLocaleString(root.regionLocale, "f", 2) }
    }
  }
}
