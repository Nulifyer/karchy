// How karchy writes a size and a date, everywhere (D-197). Sizes here; dates
// through `I18n.shortDate`, `I18n.longDate` and the rest, which take the
// regional format's patterns below with the language's month and day names
// (D-287).
//
// A size has a space before its unit and one decimal at most: "25.5 GB",
// "4 GB", "819 GB", "277 MB", "6 kB".
//
//   bytes()   files, disks, downloads: decimal units (1 GB is 1 000 000 000
//             bytes), as disks are sold and as a file manager counts
//   memory()  RAM, and a virtual machine's disk, which is sized the same
//             way: binary units (1 GB is 1024 MB), written GB as memory is
//             sold and as every system's own page names it, so a 16 GB
//             machine reads "16 GB" and never "17.2 GB"
// Neither writes GiB: one unit name on screen, and the base follows what is
// measured. The decimal sign is the person's regional format's ("25,5 GB" in
// German, D-287): the session's LC_NUMERIC, which Qt's default locale reads at
// sign-in, as karchy-format-size reads it. Pass one to override.

function decimalSign() {
  return typeof Qt !== "undefined" && Qt.locale ? (Qt.locale().decimalPoint || ".") : "."
}

function scaled(value, base, units, decimal) {
  var n = Number(value)
  if (!isFinite(n) || n < 0) return ""
  var unit = 0
  // 999.6 would be written "1000": it is the next unit's 1.
  while (unit < units.length - 1 && n >= base - 0.5) { n /= base; unit++ }
  // Bytes and kilobytes are whole; above that one decimal, none from 100 up.
  var text = unit < 2 || n >= 99.95 ? String(Math.round(n)) : n.toFixed(1).replace(/\.0$/, "")
  return text.replace(".", decimal === undefined ? decimalSign() : decimal) + " " + units[unit]
}

// The units' names, which a language may write its own way ("Go" in
// French): I18n.bytes and I18n.memory pass them translated.
var byteUnits = ["B", "kB", "MB", "GB", "TB", "PB"]
var memoryUnits = ["B", "KB", "MB", "GB", "TB"]

function bytes(value, decimal, units) {
  return scaled(value, 1000, units || byteUnits, decimal)
}

function memory(value, decimal, units) {
  return scaled(value, 1024, units || memoryUnits, decimal)
}

// The short date, from a locale's long one (Qt's format letters): without the
// weekday and with the month's short name. "dddd, MMMM d, yyyy" gives
// "MMM d, yyyy" ("Nov 24, 2026"), "dddd d MMMM yyyy" gives "d MMM yyyy". A
// locale's own short format is all digits, and "11/12/26" reads two ways.
// A date format without one of its fields (Qt's letters) and without the
// punctuation and quoted words that joined it to its neighbor.
function without(format, field) {
  var join = "(?:[^A-Za-z']|'[^']*')*"
  var leading = new RegExp("^" + field + join)
  if (leading.test(format)) return format.replace(leading, "")
  return format.replace(new RegExp(join + field), "")
}

function shortDateFormat(longFormat) {
  return without(String(longFormat || ""), "d{3,4}").replace(/M{4,}/, "MMM").trim() || "d MMM yyyy"
}

// The long date without its year, for a clock face: "dddd, MMMM d".
function dayFormat(longFormat) {
  return without(String(longFormat || ""), "y+").trim() || "dddd d MMMM"
}

// A format's pattern for the language's names (D-287, D-339): karchy writes
// months and days with the language's names in the regional format's order,
// separators and digits. The words a format quotes in its own language go
// with its names: "dddd, d 'de' MMMM 'de' yyyy" is "dddd, d MMMM yyyy",
// "d MMMM yyyy 'г'." is "d MMMM yyyy". Quoted punctuation stays.
function namesPattern(pattern) {
  var word = "\u0001"
  return String(pattern || "")
    .replace(/'([^']*)'\.?/g, function(all, inner) { return /[^\s\d.,:;\/()\-]/.test(inner) ? word : all })
    .replace(/\(\u0001\)/g, word)
    .replace(/\s*\u0001+\s*/g, " ")
    .replace(/\s+([,.;])/g, "$1")
    .replace(/\s{2,}/g, " ")
    .replace(/^[\s,]+|[\s,]+$/g, "")
}

// The stretch of a pattern from the first of two fields to the last, with
// what writes the last one's unit after it ("月", "일", an ordinal's "."),
// and without the other fields inside it and what joined them on. The heading
// of a month ("MMMM yyyy", "yyyy年M月", "yyyy. MMMM") and a day of a month
// ("MMMM d", "d. MMMM", "M月d日") come from a format's long date this way.
function stretch(longFormat, first, second, others) {
  var f = String(longFormat || "")
  var a = new RegExp(first).exec(f), b = new RegExp(second).exec(f)
  if (!a || !b) return ""
  var start = Math.min(a.index, b.index)
  var end = Math.max(a.index + a[0].length, b.index + b[0].length)
  var tail = /^(?:[\u3000-\u9fff\uac00-\ud7af]+|\.)/.exec(f.slice(end))
  if (tail) end += tail[0].length
  return f.slice(start, end).replace(new RegExp(others + "(?:[^A-Za-z']|'[^']*')*", "g"), "").trim()
}

// The heading of a month: "MMMM yyyy", "yyyy. MMMM", "yyyy年M月".
function monthYearFormat(longFormat) {
  return stretch(longFormat, "M+", "y+", "d+") || "MMMM yyyy"
}

// A day of a month: "MMMM d", "d. MMMM", "M月d日".
function dayMonthFormat(longFormat) {
  return stretch(longFormat, "M+", "(^|[^d])d{1,2}(?!d)", "y+|d{3,}").replace(/^[^A-Za-z]+/, "") || "d MMMM"
}

// Western digits written with a format's own zero ("۰" for Persian).
function digits(text, zero) {
  var z = String(zero || "0")
  if (z === "0" || z.length !== 1) return String(text)
  var base = z.charCodeAt(0)
  return String(text).replace(/[0-9]/g, function(d) { return String.fromCharCode(base + Number(d)) })
}

if (typeof module !== "undefined") {
  module.exports = { bytes: bytes, memory: memory, shortDateFormat: shortDateFormat, dayFormat: dayFormat,
    namesPattern: namesPattern, monthYearFormat: monthYearFormat, dayMonthFormat: dayMonthFormat, digits: digits }
}
