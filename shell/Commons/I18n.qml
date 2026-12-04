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

  // The language saved in the file, and the one in use: the saved one while
  // its package (karchy-lang-<code>, D-343) is installed, which is when
  // locales.json lists it and its shell.json is there; else English, so a
  // removed language falls back without a trace of it in dates or numbers.
  readonly property string savedLanguage: languageCode(languageFile.text())
  readonly property var registry: parseCatalog(registryFile.text())
  property string languageCatalogText: languageCatalogFile.text()
  readonly property bool savedInstalled: root.savedLanguage === "en"
    || (root.languageCatalogText !== "" && root.registry[root.savedLanguage] !== undefined)
  readonly property string language: root.savedInstalled ? root.savedLanguage : "en"
  readonly property var localeSettings: root.registry[root.language] || ({})

  // The person's regional format and first day of the week (Settings ›
  // Language & region, D-287, D-288), from ~/.config/karchy/region.conf, which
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
  readonly property var languageStrings: root.language === "en" ? ({}) : parseCatalog(root.languageCatalogText)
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

  // ITEMS joined as a list in the language's way (", " in English).
  function list(items) {
    return items.join(t("common.listComma", ", "))
  }

  // The form of a plural entry for count, by the language's plural rules
  // (Plural.js). The English entry answers when the translation has none.
  function tn(key, count, fallback) {
    var value = Plural.pick(root.languageStrings[key], root.language, count)
    if (typeof value !== "string" || value.length === 0) value = Plural.pick(root.englishStrings[key], "en", count)
    if (typeof value === "string" && value.length > 0) return value
    return fallback !== undefined ? fallback : key
  }

  // TEXT with each %1, %2… replaced by ARGS[0], ARGS[1]… in one pass, as
  // karchy-i18n does. For a string whose forms may leave a %N out (a plural's
  // "one" without the count), where .arg() would fill the wrong hole and warn:
  // fill(tn("keybindings.resetAllAsk", n), [formatNumber(n)]).
  function fill(text, args) {
    return String(text).replace(/%(\d)/g, function(hole, n) {
      return args[n - 1] !== undefined ? String(args[n - 1]) : hole
    })
  }

  // A number with the language's decimal separator and digits, ungrouped:
  // formatNumber(13.14, 1) is "13,1" in Danish. Pass decimals to round;
  // without them the value is written as it is.
  function formatNumber(value, decimals) {
    return Numbers.format(value, decimals, root.decimal, root.zeroDigit)
  }

  // A count grouped by thousands with the regional format's separator:
  // formatCount(50000) is "50,000", "50.000" in German's format.
  readonly property string groupSeparator: Qt.locale(root.formatLocale).groupSeparator || ","
  function formatCount(value) {
    return Numbers.format(Math.round(Number(value) || 0), undefined, root.decimal, root.zeroDigit, root.groupSeparator)
  }

  // A size as Format.bytes and Format.memory write it, with the units the
  // language names them by (format.unit.<unit>).
  function units(names) {
    return names.map(function(name) { return root.t("format.unit." + name, name) })
  }
  function bytes(value) {
    return Format.bytes(value, undefined, root.units(Format.byteUnits))
  }
  function memory(value) {
    return Format.memory(value, undefined, root.units(Format.memoryUnits))
  }

  // Dates and times are written in the regional format's order, separators
  // and digits with the language's month and day names (D-287, D-339:
  // "Thursday, 3. December 2026" in German's format with English).
  // dateLocale is the format, namesLocale the language's names.
  readonly property var dateLocale: Qt.locale(root.formatLocale)
  readonly property var namesLocale: Qt.locale(localeSettings.formatLocale || "en-US")

  // A date or time by a pattern of Qt's letters, with the names of the
  // language and the digits of the format (`locale`, the regional format's
  // by default).
  function written(date, pattern, locale) {
    return Format.digits(date.toLocaleString(root.namesLocale, String(pattern)), (locale || root.dateLocale).zeroDigit)
  }
  // `format` is a pattern of Qt's letters ("HH:mm") or one of the format's
  // own (Locale.LongFormat, Locale.ShortFormat), which loses the words it
  // quotes in its language (Format.namesPattern).
  function formatDate(date, format, locale) {
    var l = locale || root.dateLocale
    return written(date, typeof format === "string" ? format : Format.namesPattern(l.dateFormat(format)), l)
  }
  function formatTime(date, format, locale) {
    var l = locale || root.dateLocale
    return written(date, typeof format === "string" ? format : Format.namesPattern(l.timeFormat(format)), l)
  }
  readonly property string longPattern: Format.namesPattern(root.dateLocale.dateFormat(Locale.LongFormat))

  // karchy's two dates (D-197), in the format's order: shortDate is "Nov 24,
  // 2026" (never all digits: "11/12/26" reads two ways), longDate "Tuesday,
  // November 24, 2026". dayDate is the long one without its year, for a
  // clock face; dayMonth today's day in the calendar's heading ("December 3",
  // "3. December"); monthYear a month's heading ("December 2026", "2026.
  // December", "2026年12月").
  function shortDate(date) {
    return written(date, Format.shortDateFormat(root.longPattern))
  }
  function longDate(date) {
    return written(date, root.longPattern)
  }
  function dayDate(date) {
    return written(date, Format.dayFormat(root.longPattern))
  }
  function dayMonth(date) {
    return written(date, Format.dayMonthFormat(root.longPattern))
  }
  function monthYear(date) {
    // A month by itself is its standalone form, where a language has two.
    var name = String(root.namesLocale.standaloneMonthName(date.getMonth(), Locale.LongFormat)).replace(/'/g, "''")
    return written(date, Format.monthYearFormat(root.longPattern).replace(/M{4}/, "'" + name + "'"))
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

  // The saved language's, whether or not it is installed: what decides it.
  property FileView languageCatalogFile: FileView {
    path: root.karchyPath + "/default/i18n/" + root.savedLanguage + "/shell.json"
    watchChanges: true
    printErrors: false
    blockLoading: true
    onFileChanged: reload()
    onLoaded: root.languageCatalogText = text()
    // Gone when the package is removed, whatever text() still holds.
    onLoadFailed: root.languageCatalogText = ""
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
