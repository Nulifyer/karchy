.import qs.Commons as Commons
.import "Format.js" as Format

// The catalog for the shell's JavaScript models, which run outside any
// QML item: Words.t("files.trash", "Trash"), Words.tn(key, count, one,
// other), Words.fill(text, [args]), and numbers and sizes as I18n writes
// them (Words.number, count, bytes, memory). Each call reads I18n, so a
// model's text follows the language and a binding that calls the model
// updates when it changes. Where there is no I18n (Node and Bun in tests/)
// each call answers its English.
function i18n() {
  return typeof Commons !== "undefined" && Commons.I18n ? Commons.I18n : null
}

function t(key, english) {
  var source = i18n()
  return source ? source.t(key, english) : english
}

// The plural form of KEY for COUNT; ONE and OTHER are the English forms.
function tn(key, count, one, other) {
  var english = count === 1 ? one : other
  var source = i18n()
  return source ? source.tn(key, count, english) : english
}

// ITEMS joined as a list in the language's way (I18n.list).
function list(items) {
  var source = i18n()
  return source ? source.list(items) : items.join(", ")
}

// TEXT with each %1, %2… replaced by ARGS[0], ARGS[1]… in one pass.
function fill(text, args) {
  return String(text).replace(/%(\d)/g, function(hole, n) {
    return args[n - 1] !== undefined ? String(args[n - 1]) : hole
  })
}

// A number with the language's decimal sign and digits (I18n.formatNumber).
function number(value, decimals) {
  var source = i18n()
  if (source) return source.formatNumber(value, decimals)
  var n = Number(value)
  return decimals === undefined ? String(n) : n.toFixed(decimals)
}

// A whole count grouped by thousands (I18n.formatCount): "50,000".
function count(value) {
  var source = i18n()
  if (source) return source.formatCount(value)
  return String(Math.round(Number(value) || 0)).replace(/\B(?=(\d{3})+(?!\d))/g, ",")
}

// A unit's name in the language ("GB", "Go" in French).
function unit(name) {
  return t("format.unit." + name, name)
}

// A size as Format.bytes and Format.memory write it, its units translated.
function bytes(value) {
  var source = i18n()
  return source ? source.bytes(value) : Format.bytes(value)
}

function memory(value) {
  var source = i18n()
  return source ? source.memory(value) : Format.memory(value)
}

if (typeof module !== "undefined")
  module.exports = { t: t, tn: tn, list: list, fill: fill, number: number, count: count, unit: unit, bytes: bytes, memory: memory }
