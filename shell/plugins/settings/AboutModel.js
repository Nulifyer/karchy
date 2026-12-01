.pragma library

// Settings › About's list, read from `karchy-about rows`: karchy's fastfetch
// config printed as text (D-212), so the page and a terminal's fastfetch say
// the same thing (tests/about-model.js). The first line is the computer's
// name; a line without a tab is a group's heading; the others are
// "icon label<TAB>value".

// { name, groups: [{ title, rows: [{ icon, label, value }] }] }
function parse(text) {
  var out = { name: "", groups: [] }
  var lines = String(text || "").split("\n")
  var named = false
  for (var i = 0; i < lines.length; i++) {
    var line = lines[i].replace(/[ \r]+$/, "")
    if (line.trim() === "") continue
    var tab = line.indexOf("\t")
    if (tab < 0) {
      if (!named) { out.name = line.trim(); named = true }
      else out.groups.push({ title: line.trim(), rows: [] })
      continue
    }
    named = true
    var value = line.slice(tab + 1).trim()
    if (value === "") continue
    var key = splitKey(line.slice(0, tab))
    if (out.groups.length === 0) out.groups.push({ title: "", rows: [] })
    out.groups[out.groups.length - 1].rows.push({ icon: key.icon, label: key.label, value: value })
  }
  out.groups = out.groups.filter(function(group) { return group.rows.length > 0 })
  return out
}

// A key is its icon, then its label. The icon is one glyph with no letter or
// digit in it; a key without one is all label.
function splitKey(key) {
  var text = String(key || "").trim()
  var m = text.match(/^(\S+)\s+(.+)$/)
  if (m && !/[A-Za-z0-9]/.test(m[1])) return { icon: m[1], label: m[2].trim() }
  return { icon: "", label: text }
}

// The first row with this label, or null.
function row(model, label) {
  var groups = model && model.groups ? model.groups : []
  for (var g = 0; g < groups.length; g++)
    for (var r = 0; r < groups[g].rows.length; r++)
      if (groups[g].rows[r].label === label) return groups[g].rows[r]
  return null
}

// What Copy puts on the clipboard: the list as plain text, no icons.
function copyText(model) {
  var lines = []
  if (model && model.name) lines.push("Device name: " + model.name)
  var groups = model && model.groups ? model.groups : []
  for (var g = 0; g < groups.length; g++) {
    if (lines.length > 0) lines.push("")
    if (groups[g].title) lines.push(groups[g].title)
    for (var r = 0; r < groups[g].rows.length; r++)
      lines.push(groups[g].rows[r].label + ": " + groups[g].rows[r].value)
  }
  return lines.join("\n")
}

if (typeof module !== "undefined") {
  module.exports = { parse: parse, splitKey: splitKey, row: row, copyText: copyText }
}
