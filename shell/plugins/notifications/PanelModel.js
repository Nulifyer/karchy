// What the notifications panel lists (D-112). The behaviour follows Android's
// notification shade: ongoing ones first, then the alerting ones, then a
// Silent section; several from one app stack into a group that shows the
// newest and opens to show them all. Pure functions over history entries
// (Store.closedEntry); Service.qml says which are waiting and ongoing.

// The name an app's notifications are listed under, where the name it gives
// itself is an internal one: the programs karchy runs for the desktop's own
// jobs. Omasnap is behind Print and Super+Shift+S, which karchy calls a
// screenshot everywhere else; Files' service (karchy-drives, D-208) says a
// plugged-in drive is open, as udiskie did before it; the low-disk warning
// (karchy-disk-space, its first level) is Storage's. Keyed by the app's
// name in lower case; the rule key (`app:<name>`) stays the app's own.
var APP_LABELS = { "omasnap": "Screenshot", "karchy-drives": "Drives", "udiskie": "Drives", "karchy-storage": "Storage" }

function appLabel(app) {
  var name = String(app || "")
  return APP_LABELS[name.toLowerCase()] || name
}

// Who it is from, as the toast decides it (Markup.regroup): the site for a
// browser's notification, otherwise the app. `id` is the key a per-app rule
// is kept under; Karchy's own toasts and bare notify-send have no app to
// name or set a rule for.
function groupOf(entry) {
  var key = String((entry && entry.groupKey) || "")
  var app = String((entry && entry.app) || "")
  if (key.indexOf("web:") === 0) return { id: key, label: key.slice(4), system: false }
  if (key.indexOf("app:") !== 0 || key === "app:" || app === "karchy-action" || app === "notify-send")
    return { id: "system", label: "", system: true }
  return { id: key, label: appLabel(app), system: false }
}

function entryId(entry) {
  return String(entry.key) + "@" + String(entry.closed_ts)
}

// Newest first by when it arrived. History is kept in the order things
// closed, and one that got no popup closed the moment it came, ahead of
// older ones that were still on screen.
function byArrival(entries) {
  return (entries || []).slice().sort(function(a, b) {
    return (Number(b && b.ts) || 0) - (Number(a && a.ts) || 0)
  })
}

var SECTIONS = ["ongoing", "alerting", "silent"]

// `ongoing` maps an entry id to true (Service.isOngoing).
function sectionOf(entry, ongoing) {
  if (ongoing && ongoing[entryId(entry)]) return "ongoing"
  return entry.silent === true ? "silent" : "alerting"
}

// The entries of one group (a `group` id of rows()), newest first: what a
// closed stack stands for.
function groupEntries(entries, ongoing, group) {
  var all = sections(entries, ongoing)
  for (var s = 0; s < all.length; s++)
    for (var g = 0; g < all[s].groups.length; g++)
      if (all[s].groups[g].id === group) return all[s].groups[g].entries
  return []
}

// The waiting entries as sections of groups: [{ section, groups: [{ id,
// app, label, system, entries }] }], empty sections left out. Groups come in
// the order of their newest entry; entries newest first.
function sections(entries, ongoing) {
  var bySection = {}
  var sorted = byArrival(entries)
  for (var i = 0; i < sorted.length; i++) {
    var entry = sorted[i]
    if (!entry || !entry.key || entry.waiting !== true) continue
    var name = sectionOf(entry, ongoing)
    var who = groupOf(entry)
    var section = bySection[name] || (bySection[name] = { section: name, groups: [], byId: {} })
    var group = section.byId[who.id]
    if (!group) {
      group = { id: name + "/" + who.id, app: who.id, label: who.label, system: who.system, entries: [] }
      section.byId[who.id] = group
      section.groups.push(group)
    }
    group.entries.push(entry)
  }
  var out = []
  for (var s = 0; s < SECTIONS.length; s++) {
    var found = bySection[SECTIONS[s]]
    if (found) out.push({ section: found.section, groups: found.groups })
  }
  return out
}

// The rows the panel draws, top to bottom:
//   header  a section's name; only when there is more than one section, and
//           not for the alerting section when it comes first
//   fold    the head of an opened group of two or more: the app and how many;
//           closes it
//   entry   one notification. `stack` is how many its group holds while it
//           stands for a closed group (the newest, drawn as a stack that
//           opens), else 0; `grouped` while it is listed under its group's
//           head
// `opened` maps a group id to true once it was opened. `gap` is what stands
// above the row: "" (the first), "section", "card", or "joined" for the rows
// of one opened group, which read as one block.
function rows(entries, ongoing, opened) {
  var out = []
  var list = sections(entries, ongoing)
  function push(row, gap) {
    row.gap = out.length === 0 ? "" : gap
    out.push(row)
  }
  for (var s = 0; s < list.length; s++) {
    var section = list[s]
    if (list.length > 1 && !(s === 0 && section.section === "alerting"))
      push({ kind: "header", id: "header:" + section.section, section: section.section }, "section")
    for (var g = 0; g < section.groups.length; g++) {
      var group = section.groups[g]
      var many = group.entries.length > 1
      var open = many && !!(opened && opened[group.id])
      if (open)
        push({ kind: "fold", id: "fold:" + group.id, group: group.id, app: group.app, label: group.label,
               system: group.system, open: true, count: group.entries.length, entry: group.entries[0],
               section: section.section }, "card")
      var shown = !many || open ? group.entries.length : 1
      for (var i = 0; i < shown; i++)
        push({ kind: "entry", id: entryId(group.entries[i]), group: group.id, app: group.app,
               label: group.label, system: group.system, entry: group.entries[i],
               section: section.section, stack: many && !open ? group.entries.length : 0, grouped: open },
             open ? "joined" : "card")
    }
  }
  return out
}

// The first notification of an opened list, which starts with its text and
// buttons out, as the top one of Android's shade does. A stack opens to its
// group instead, so it is not that one.
function firstEntryId(list) {
  for (var i = 0; i < list.length; i++)
    if (list[i].kind === "entry") return list[i].stack ? "" : list[i].id
  return ""
}

// Whether a notification shows all its text and its buttons: what the person
// chose for it (`chosen` maps an id to true or false), else only the one the
// list opened with (`first`).
function expanded(id, chosen, first) {
  if (chosen && chosen[id] !== undefined) return chosen[id] === true
  return id !== "" && id === first
}

// The row the cursor stands on once group `group` is closed: its newest
// notification, which then stands for the group.
function groupHead(list, group) {
  for (var i = 0; i < list.length; i++)
    if (list[i].kind === "entry" && list[i].group === group) return list[i].id
  return ""
}

// What Left and Right walk through on one notification, in the order they
// are drawn: the notification itself ("main"), its app's page in Settings,
// the chevron (a stack's opens its group), dismiss, and its own buttons
// while they show. What an app's notifications do is chosen in Settings ›
// Notifications, not here (D-336). `o`: { stack, expandable, expanded,
// readOnly, system, deeds }.
function controls(o) {
  var list = ["main"]
  if (!o.readOnly && !o.system) list.push("settings")
  if (o.stack > 0) list.push("group")
  else if (o.expandable) list.push("unfold")
  if (!o.readOnly) list.push("dismiss")
  if (o.expanded && !o.stack)
    for (var i = 0; i < (o.deeds || 0); i++) list.push("deed:" + i)
  return list
}

// The history view: everything of the last day that is no longer waiting,
// newest first, one row each.
function historyRows(entries) {
  var out = []
  var sorted = byArrival(entries)
  for (var i = 0; i < sorted.length; i++) {
    var entry = sorted[i]
    if (!entry || !entry.key || entry.waiting === true) continue
    var who = groupOf(entry)
    out.push({ kind: "entry", id: entryId(entry), group: "", app: who.id, label: who.label,
               system: who.system, entry: entry, section: "history", stack: 0, grouped: false,
               gap: out.length === 0 ? "" : "card" })
  }
  return out
}

function indexOfId(list, id) {
  for (var i = 0; i < list.length; i++) if (list[i].id === id) return i
  return -1
}

// The row the cursor goes to when row `index` leaves: the next one a cursor
// can stand on, else the one before, else "".
function neighbour(list, index) {
  for (var i = index + 1; i < list.length; i++) if (list[i].kind !== "header") return list[i].id
  for (var j = index - 1; j >= 0; j--) if (list[j].kind !== "header") return list[j].id
  return ""
}

// How long ago, as the panel says it: { kind: "now" }, { kind: "minutes",
// value }, { kind: "time" } (today, by the clock), { kind: "yesterday" } or
// { kind: "day" }. `ts` in seconds, `now` and `midnight` (today's) in ms.
function age(ts, now, midnight) {
  var t = Number(ts || 0) * 1000
  if (!t) return { kind: "" }
  var s = Math.max(0, (now - t) / 1000)
  if (s < 60) return { kind: "now" }
  if (s < 3600) return { kind: "minutes", value: Math.floor(s / 60) }
  if (t >= midnight) return { kind: "time" }
  if (t >= midnight - 86400000) return { kind: "yesterday" }
  return { kind: "day" }
}

if (typeof module !== "undefined") {
  module.exports = {
    appLabel: appLabel,
    groupOf: groupOf,
    entryId: entryId,
    byArrival: byArrival,
    sectionOf: sectionOf,
    sections: sections,
    groupEntries: groupEntries,
    rows: rows,
    firstEntryId: firstEntryId,
    expanded: expanded,
    groupHead: groupHead,
    controls: controls,
    historyRows: historyRows,
    indexOfId: indexOfId,
    neighbour: neighbour,
    age: age
  }
}
