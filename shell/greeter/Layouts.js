// The keyboard layouts of the sign-in screen (D-291): which a person types
// in, and the call that gives them to the screen's Hyprland. Pure functions;
// shell/greeter.qml reads the files and runs the call.

// The XKBLAYOUT and XKBVARIANT lines of a file (/etc/vconsole.conf, or
// /var/lib/karchy/sign-in/<name>.layouts), paired by position into ids:
// <layout> or <layout>:<variant>. Only names of xkeyboard-config's form are
// kept: they reach Hyprland's config as text.
function ids(raw) {
  var layout = "", variant = ""
  var lines = String(raw || "").split("\n")
  for (var i = 0; i < lines.length; i++) {
    var m = lines[i].match(/^\s*(XKBLAYOUT|XKBVARIANT)\s*=\s*"?([^"#]*?)"?\s*(#.*)?$/)
    if (!m) continue
    if (m[1] === "XKBLAYOUT") layout = m[2]
    else variant = m[2]
  }
  var names = layout.split(","), variants = variant.split(","), out = []
  for (var j = 0; j < names.length; j++) {
    var v = (variants[j] || "").trim()
    var id = names[j].trim() + (v !== "" ? ":" + v : "")
    if (/^[a-z0-9_-]+(:[A-Za-z0-9_-]+)?$/.test(id)) out.push(id)
  }
  return out
}

// "layouts|variants" as Hyprland's kb_layout and kb_variant take them; none
// is plain US.
function key(list) {
  var l = list && list.length > 0 ? list : ["us"]
  return l.map(function(id) { return id.split(":")[0] }).join(",") + "|"
    + l.map(function(id) { return id.split(":")[1] || "" }).join(",")
}

// The Lua for `hyprctl eval` that loads the layouts, with the compose key
// the sign-in screen always has (system/greetd/hyprland.lua) and, with two
// or more, the desktop's switch key, Left Alt + Left Shift. "" when an id is
// not of the form ids() keeps.
function hyprlandCall(list) {
  var l = list && list.length > 0 ? list : ["us"]
  for (var i = 0; i < l.length; i++)
    if (!/^[a-z0-9_-]+(:[A-Za-z0-9_-]+)?$/.test(String(l[i]))) return ""
  var parts = key(l).split("|")
  var options = "karchy:shift_caps_compose" + (l.length > 1 ? ",karchy:alt_shift_toggle" : "")
  return 'hl.config({ input = { kb_layout = "' + parts[0] + '", kb_variant = "' + parts[1]
    + '", kb_options = "' + options + '" } })'
}

// The layouts as the screen shows them: names from xkeyboard-config's
// catalog (karchy-settings-input catalog: id -> { name, short }), else the id.
function described(list, names) {
  var known = names || {}
  return (list || []).map(function(id) {
    var k = known[id] || {}
    return { id: id, name: k.name || id, short: k.short || id.split(":")[0] }
  })
}

if (typeof module !== "undefined" && module.exports) {
  module.exports = { ids: ids, key: key, hyprlandCall: hyprlandCall, described: described }
}
