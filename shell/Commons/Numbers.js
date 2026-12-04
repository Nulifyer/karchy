// A number written with a language's decimal separator and digits from the
// registry, ungrouped: format(13.14, 1, ",", "0") is "13,1". Without
// decimals the value is written as it is. default/i18n/plural.jq's
// localize_number does the same for karchy-i18n. With `group` the whole
// part is grouped by thousands: format(50000, 0, ",", "0", ".") is "50.000".
function format(value, decimals, decimal, zeroDigit, group) {
  var number = Number(value)
  if (!isFinite(number)) return String(value)
  var text = decimals === undefined ? String(number) : number.toFixed(decimals)
  if (group && !/e/.test(text)) {
    var point = text.indexOf(".")
    var whole = point < 0 ? text : text.slice(0, point)
    text = whole.replace(/\B(?=(\d{3})+(?!\d))/g, "\u0001") + (point < 0 ? "" : text.slice(point))
  }
  if (decimal && decimal !== ".") text = text.replace(".", decimal)
  if (group) text = text.replace(/\u0001/g, group)
  if (zeroDigit && zeroDigit !== "0") {
    var zero = zeroDigit.charCodeAt(0)
    text = text.replace(/[0-9]/g, function(digit) { return String.fromCharCode(zero + digit.charCodeAt(0) - 48) })
  }
  return text
}

if (typeof module !== "undefined") {
  module.exports = { format: format }
}
