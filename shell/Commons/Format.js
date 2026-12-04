// How karchy writes a size and a date, everywhere (D-197). Sizes here; dates
// through `I18n.shortDate` and `I18n.longDate`, which use the formats below
// with the language's locale.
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

function bytes(value, decimal) {
  return scaled(value, 1000, ["B", "kB", "MB", "GB", "TB", "PB"], decimal)
}

function memory(value, decimal) {
  return scaled(value, 1024, ["B", "KB", "MB", "GB", "TB"], decimal)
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

if (typeof module !== "undefined") {
  module.exports = { bytes: bytes, memory: memory, shortDateFormat: shortDateFormat, dayFormat: dayFormat }
}
