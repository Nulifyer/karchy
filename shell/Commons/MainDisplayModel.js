// Which display is the main one, for the parts of the shell that go there
// rather than where focus is (notifications, the volume OSD) and for every
// "which screen?" asked before Hyprland has said which one has focus.
//
// The main display holds workspaces 1-10: block 0 in the state file
// default/hypr/monitor-workspaces.lua writes ("<block>\t<connector>\t<identity>",
// the connector empty while that monitor is unplugged), which Settings ›
// Displays' "Make this my main display" moves. While it is unplugged or off,
// another stands in, as main_monitor() picks it there: a laptop's own panel,
// else the monitor Hyprland found first. It is main again when it comes back.

// "0\tDP-3\tLG ...\n1\tDP-1\tLG ...\n" -> [{ block: 0, connector: "DP-3" }, ...]
function parseBlocks(text) {
  var rows = []
  var lines = String(text || "").split("\n")
  for (var i = 0; i < lines.length; i++) {
    var fields = lines[i].split("\t")
    var block = parseInt(fields[0], 10)
    if (fields.length >= 3 && !isNaN(block)) rows.push({ block: block, connector: fields[1] })
  }
  return rows
}

function internal(name) {
  return /^(eDP|LVDS|DSI)-/.test(String(name || ""))
}

// rows: parseBlocks' result. monitors: the displays showing now, as
// [{ name: "DP-3", id: 1 }] (Hyprland's id). The main display's connector,
// "" with no display at all.
function mainName(rows, monitors) {
  var showing = {}
  for (var i = 0; i < monitors.length; i++) showing[monitors[i].name] = true
  for (var j = 0; j < rows.length; j++)
    if (rows[j].block === 0 && showing[rows[j].connector]) return rows[j].connector
  var best = null
  for (var k = 0; k < monitors.length; k++) {
    var m = monitors[k]
    if (!best) { best = m; continue }
    if (internal(m.name) !== internal(best.name)) {
      if (internal(m.name)) best = m
    } else if (Number(m.id) < Number(best.id)) {
      best = m
    }
  }
  return best ? best.name : ""
}

// Displays (objects with a `name`) in the order Settings › Displays numbers
// them: the main one first, then by their workspaces (11-20 before 21-30),
// then by connector.
function ordered(displays, rows, main) {
  var block = {}
  for (var i = 0; i < rows.length; i++) if (rows[i].connector) block[rows[i].connector] = rows[i].block
  function rank(d) {
    if (d.name === main) return -1
    return block[d.name] === undefined ? Infinity : block[d.name]
  }
  return displays.slice().sort(function(a, b) {
    var ra = rank(a), rb = rank(b)
    if (ra !== rb) return ra < rb ? -1 : 1
    return a.name < b.name ? -1 : a.name > b.name ? 1 : 0
  })
}

if (typeof module !== "undefined") {
  module.exports = { parseBlocks: parseBlocks, internal: internal, mainName: mainName, ordered: ordered }
}
