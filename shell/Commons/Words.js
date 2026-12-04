.import qs.Commons as Commons

// The catalog for the shell's JavaScript models, which run outside any
// QML item: Words.t("files.trash", "Trash"), Words.tn(key, count, one,
// other), Words.fill(text, [args]). Each call reads I18n, so a model's text
// follows the language and a binding that calls the model updates when it
// changes. Where there is no I18n (Node and Bun in tests/) each call
// answers its English.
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

// TEXT with each %1, %2… replaced by ARGS[0], ARGS[1]… in one pass.
function fill(text, args) {
  return String(text).replace(/%(\d)/g, function(hole, n) {
    return args[n - 1] !== undefined ? String(args[n - 1]) : hole
  })
}

if (typeof module !== "undefined") module.exports = { t: t, tn: tn, fill: fill }
