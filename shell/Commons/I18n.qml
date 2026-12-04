pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import "Plural.js" as Plural
import "Numbers.js" as Numbers
import "Format.js" as Format

// Display-language strings for the shell. The selected code lives in
// ~/.config/karchy/language (karchy-language owns it); a missing file
// means English. Strings come from default/i18n/<code>/shell.json layered
// over the English catalog, so a missing translation falls back to English
// per string. Use as I18n.t("common.search"), with .arg(...) for %1 holes,
// and I18n.tn(key, count).arg(I18n.formatNumber(count)) for an
// entry with plural forms.
// The language file is watched, so switching language under Setup
// re-renders the shell without a restart.
QtObject {
  id: root

  readonly property string karchyPath: Quickshell.env("KARCHY_PATH")
  readonly property string configHome: Quickshell.env("XDG_CONFIG_HOME") || (Quickshell.env("HOME") + "/.config")

  readonly property string language: languageCode(languageFile.text())
  readonly property var localeSettings: parseCatalog(registryFile.text())[root.language] || ({})

  // The person's regional format and first day of the week (Settings › Date
  // & time, D-287, D-288), from ~/.config/karchy/region.conf, which
  // karchy-settings-datetime writes: "en_GB.UTF-8" and "monday", or "" for
  // the defaults. Read at once (blockLoading), then at every change: dates
  // follow at once. A load that fails (the file removed) clears it.
  property string regionText: regionFile.text()
  readonly property var region: parseRegion(regionText)
  readonly property string regionFormat: region.format || ""
  // The format the language brings, used without one of the person's own.
  readonly property string languageFormat: localeSettings.locale || "en_US.UTF-8"

  // Dates, times and numbers in the regional format, else the language's.
  readonly property string formatLocale: regionFormat !== "" ? qtLocaleName(regionFormat) : (localeSettings.formatLocale || "en-US")
  // How numbers are written (the regional format's decimal sign, else the
  // registry's) and which way text runs.
  readonly property string decimal: regionFormat !== "" ? (Qt.locale(formatLocale).decimalPoint || ".") : (localeSettings.decimal || ".")
  readonly property string zeroDigit: localeSettings.zeroDigit || "0"
  readonly property bool rightToLeft: localeSettings.direction === "rtl"
  // 0 for Sunday to 6 for Saturday (QML's Locale.Sunday…): the person's
  // choice, else the regional format's own.
  readonly property int formatFirstDayOfWeek: Qt.locale(formatLocale).firstDayOfWeek
  readonly property int firstDayOfWeek: {
    var day = root.weekdayNames.indexOf(String(region.firstDay || ""))
    return day >= 0 ? day : formatFirstDayOfWeek
  }
  readonly property var weekdayNames: ["sunday", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday"]

  // glibc's name for a locale as Qt takes it: "en_GB.UTF-8" is "en_GB",
  // "sr_RS@latin" is "sr_Latn_RS" (a modifier naming a script), "ca_ES@valencia" "ca_ES".
  function qtLocaleName(name) {
    var m = /^([a-z]{2,3})(?:_([A-Z]{2}))?(?:\.[^@]*)?(?:@([a-z]+))?$/.exec(String(name || ""))
    if (!m) return "C"
    var script = { latin: "Latn", cyrillic: "Cyrl", devanagari: "Deva" }[m[3] || ""]
    return [m[1], script, m[2]].filter(function(part) { return !!part }).join("_")
  }

  function parseRegion(raw) {
    var out = ({})
    String(raw || "").split("\n").forEach(function(line) {
      var m = /^(format|firstDay)=([A-Za-z0-9_.@-]+)$/.exec(line.trim())
      if (m) out[m[1]] = m[2]
    })
    return out
  }

  // Reading text() makes blockLoading take effect on the first lookup.
  // These bindings also rebuild the maps when a watched catalog changes.
  readonly property var englishStrings: parseCatalog(englishCatalogFile.text())
  readonly property var languageStrings: parseCatalog(languageCatalogFile.text())
  readonly property var strings: {
    var merged = ({})
    for (var k in root.englishStrings) merged[k] = root.englishStrings[k]
    for (var k2 in root.languageStrings) merged[k2] = root.languageStrings[k2]
    return merged
  }

  // The optional fallback is what imperative callers (the JS models) pass
  // as their English text: for a key the catalogs do not carry, they keep
  // sensible English instead of a raw key.
  function t(key, fallback) {
    var value = root.strings[key]
    if (value && typeof value === "object") value = value.other
    if (typeof value === "string" && value.length > 0) return value
    return fallback !== undefined ? fallback : key
  }

  // The form of a plural entry for count, by the language's plural rules
  // (Plural.js). The English entry answers when the translation has none.
  function tn(key, count, fallback) {
    var value = Plural.pick(root.languageStrings[key], root.language, count)
    if (typeof value !== "string" || value.length === 0) value = Plural.pick(root.englishStrings[key], "en", count)
    if (typeof value === "string" && value.length > 0) return value
    return fallback !== undefined ? fallback : key
  }

  // A number with the language's decimal separator and digits, ungrouped:
  // formatNumber(13.14, 1) is "13,1" in Danish. Pass decimals to round;
  // without them the value is written as it is.
  function formatNumber(value, decimals) {
    return Numbers.format(value, decimals, root.decimal, root.zeroDigit)
  }

  // karchy's two dates (D-197), in the language's own order and words:
  // shortDate is "Nov 24, 2026" (never all digits: "11/12/26" reads two
  // ways), longDate "Tuesday, November 24, 2026". dayDate is the long one
  // without its year, for a clock face.
  readonly property var dateLocale: Qt.locale(root.formatLocale)
  function shortDate(date) {
    return date.toLocaleDateString(root.dateLocale, Format.shortDateFormat(root.dateLocale.dateFormat(Locale.LongFormat)))
  }
  function longDate(date) {
    return date.toLocaleDateString(root.dateLocale, Locale.LongFormat)
  }
  function dayDate(date) {
    return date.toLocaleDateString(root.dateLocale, Format.dayFormat(root.dateLocale.dateFormat(Locale.LongFormat)))
  }

  function parseCatalog(raw) {
    try {
      var parsed = JSON.parse(raw || "{}")
      return (parsed && typeof parsed === "object" && !Array.isArray(parsed)) ? parsed : ({})
    } catch (e) {
      return ({})
    }
  }

  function languageCode(raw) {
    var code = String(raw || "").trim()
    if (!/^[a-z]{2,3}(-[A-Za-z]{2})?$/.test(code)) code = "en"
    return code
  }

  // The catalogs are small local files, read synchronously so the first
  // binding to call t() already gets the string rather than the raw key.
  property FileView languageFile: FileView {
    // KARCHY_LANGUAGE_FILE overrides the location, as it does for
    // karchy-i18n, so tests can pin a language whatever the machine uses.
    path: Quickshell.env("KARCHY_LANGUAGE_FILE") || (root.configHome + "/karchy/language")
    watchChanges: true
    printErrors: false
    blockLoading: true
    onFileChanged: reload()
  }

  property FileView englishCatalogFile: FileView {
    path: root.karchyPath + "/default/i18n/en/shell.json"
    watchChanges: true
    printErrors: false
    blockLoading: true
    onFileChanged: reload()
  }

  property FileView languageCatalogFile: FileView {
    path: root.karchyPath + "/default/i18n/" + root.language + "/shell.json"
    watchChanges: true
    printErrors: false
    blockLoading: true
    onFileChanged: reload()
  }

  property FileView regionFile: FileView {
    path: root.configHome + "/karchy/region.conf"
    watchChanges: true
    printErrors: false
    blockLoading: true
    onFileChanged: reload()
    onLoaded: root.regionText = text()
    // Gone when the defaults come back, whatever text() still holds.
    onLoadFailed: root.regionText = ""
  }

  property FileView registryFile: FileView {
    path: root.karchyPath + "/default/i18n/locales.json"
    watchChanges: true
    printErrors: false
    blockLoading: true
    onFileChanged: reload()
  }
}
