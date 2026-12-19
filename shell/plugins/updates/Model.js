.pragma library
.import "../../Commons/Words.js" as Words

// The Updates window's reading of `karchy-update --plan` (bin/karchy-update):
// { checked, channel, release: { installed, available, notes }, size, error,
//   restart, news: [{ date, title }],
//   changes: [{ name, old, new, kind, label, source, restart }] }
// kind is "karchy", "app" or "system": every package is in one group, which
// karchy-update decides (classify_changes) and its terminal summary lists the
// same way. `label` is the name shown (an app's name, "Linux kernel"),
// `source` is "aur" for a package built on this computer, and the changes
// come in the order to show them.

function parse(text) {
  try {
    var plan = JSON.parse(text)
    if (!plan || typeof plan !== "object") throw new Error("not an object")
    plan.changes = (Array.isArray(plan.changes) ? plan.changes : []).map(normal)
    plan.news = Array.isArray(plan.news) ? plan.news : []
    plan.release = plan.release || {}
    return plan
  } catch (e) {
    return { error: Words.t("updates.unreadable", "The update check gave an answer the window can't read."), details: String(text || ""), changes: [], news: [], release: {} }
  }
}

// A change as the page reads it. A list kept from before AUR became a
// row's source (kind "aur") reads the same way.
function normal(c) {
  c = c || {}
  if (c.kind === "aur") { c.kind = c.app ? "app" : "system"; c.source = "aur" }
  if (c.kind !== "karchy" && c.kind !== "app") c.kind = "system"
  c.label = c.kind === "app" && c.app ? c.app : c.label || c.name || ""
  c.source = c.source === "aur" ? "aur" : ""
  return c
}

// A group's rows, in the plan's order.
function ofKind(plan, kind) {
  if (!plan) return []
  return plan.changes.filter(function(c) { return c.kind === kind })
}

// The package behind a row's name, where the name isn't the package's own
// ("Linux kernel", "Visual Studio Code"): what pacman calls it in the
// terminal.
function secondary(change) {
  var label = String(change.label || ""), name = String(change.name || "")
  return label.toLowerCase() === name.toLowerCase() ? "" : name
}

// A group's heading with how many it holds, "Apps (3)", as Windows Update's
// history counts its groups. The counts add up to the Install button's.
function groupTitle(title, count) {
  return Words.fill(Words.t("updates.groupCount", "%1 (%2)"), [title, Words.number(count)])
}

// karchy's own rows, their versions as the release is written everywhere
// else (the header, the notification): without the package release, "0.3.0"
// for the package's "0.3.0-1". The plan keeps the package's versions.
function release(version) {
  return String(version || "").replace(/-[0-9.]+$/, "")
}
function karchyRows(plan) {
  return ofKind(plan, "karchy").map(function(c) {
    var row = {}
    for (var k in c) row[k] = c[k]
    row.old = release(c.old)
    row.new = release(c.new)
    return row
  })
}

// System before "Show all": what needs a restart, the packages of one name
// at one new version as one row with their `count` (karchy-update's
// "collapsed"). A plan without it shows each restart row.
function collapsed(plan) {
  if (!plan) return []
  if (Array.isArray(plan.collapsed)) return plan.collapsed.map(function(c) {
    c.count = c.count > 1 ? c.count : 1
    c.restart = true
    return c
  })
  return ofKind(plan, "system").filter(function(c) { return c.restart === true })
}

// "15 packages": what a row of several stands for.
function packagesText(count) {
  return Words.fill(Words.tn("updates.packages", count, "%1 package", "%1 packages"), [Words.number(count)])
}

// The names more than one row of a group has ("NVIDIA driver" for the
// driver and its 32-bit libraries, an app's name for each of its packages):
// those rows keep their package's name where a narrow row would drop it.
function repeated(changes) {
  var seen = {}, twice = {}
  ;(changes || []).forEach(function(c) {
    if (seen[c.label]) twice[c.label] = true
    seen[c.label] = true
  })
  return twice
}

// "No longer part of karchy" with how many the update removes, which the
// Install button counts; what is kept is listed without a count.
function retiredTitle(title, plan) {
  var n = retired(plan, "remove").length
  return n > 0 ? groupTitle(title, n) : title
}

// Whether karchy's own package is among the rows: its versions are the
// release's, so the heading doesn't say them again.
function hasReleaseRow(changes) {
  return (changes || []).some(function(c) { return c.name === "karchy" })
}

// Core packages karchy retired (karchy-package-retire): ones the update
// removes, and ones kept because you installed them yourself.
function retired(plan, which) {
  var r = plan && plan.retired
  return r && Array.isArray(r[which]) ? r[which] : []
}

// Packages the update holds back while karchy's window titlebars don't
// support the repositories' newer Hyprland (D-227), and the line that says so.
// From 3 days on it also says for how long, and `long` makes it a warning
// (karchy-update-notices, D-232).
function held(plan) {
  var h = plan && plan.held
  return {
    packages: h && Array.isArray(h.packages) ? h.packages : [],
    message: h && typeof h.message === "string" ? h.message : "",
    long: !!(h && h.long === true)
  }
}

// The machine's channel has published nothing for 14 days (D-232): the line
// that says so, or "".
function quiet(plan) {
  var q = plan && plan.quiet
  return q && typeof q.message === "string" ? q.message : ""
}

// A removal is a change too: an update can consist of nothing else.
function count(plan) {
  return plan ? plan.changes.length + retired(plan, "remove").length : 0
}

// Whether two checks found the same update: each package at the same new
// version, and the same removals. What karchy-update --confirmed compares too.
function samePlan(a, b) {
  function lines(plan) {
    if (!plan) return ""
    return plan.changes.map(function(c) { return c.name + "\t" + c.new })
      .concat(retired(plan, "remove").map(function(n) { return n + "\tremoved" }))
      .sort().join("\n")
  }
  return lines(a) === lines(b)
}

function installLabel(plan) {
  var n = count(plan)
  return Words.fill(Words.tn("updates.installCount", n, "Install %1 update", "Install %1 updates"), [n])
}

// The header's line under the title: its parts with a dot between them. A
// part never breaks inside (no-break spaces), so where the line is too long
// for the header it wraps between parts.
function statusLine(parts) {
  return parts.map(function(part) { return String(part).replace(/ /g, "\u00a0") }).join("\u00a0· ")
}

// "just now", "5 min ago", "3 h ago", or the date as `shortDate` writes it
// (I18n.shortDate).
function ago(iso, now, shortDate) {
  var t = Date.parse(iso || "")
  if (isNaN(t)) return ""
  var minutes = Math.round((now - t) / 60000)
  if (minutes < 1) return Words.t("updates.justNow", "just now")
  if (minutes < 60) return Words.fill(Words.tn("updates.minAgo", minutes, "%1 min ago", "%1 min ago"), [Words.number(minutes)])
  var hours = Math.round(minutes / 60)
  if (minutes < 24 * 60) return Words.fill(Words.tn("updates.hAgo", hours, "%1 h ago", "%1 h ago"), [Words.number(hours)])
  return shortDate ? shortDate(new Date(t)) : new Date(t).toISOString().slice(0, 10)
}

function channelText() {
  return {
    stable: Words.t("updates.channelStable", "Releases, each change a week after nightly"),
    nightly: Words.t("updates.channelNightly", "Every change to karchy's main branch, for testing")
  }
}

// A channel's name on its button: "Stable", "Nightly", "RC".
function channelLabel(channel) {
  if (channel === "rc") return "RC"
  return channel ? channel.charAt(0).toUpperCase() + channel.slice(1) : ""
}

// The choices: the channels with a release, and the one in use when it
// isn't among them (one with no release, or a channel karchy no longer
// has), so the group always shows it.
// karchy's channels (bin/karchy-channel), offered while `karchy channel
// available` couldn't reach the repository to say which have a release.
var knownChannels = ["stable", "nightly"]
function channelOptions(channels, current) {
  if (!current) return []
  if (channels.length === 0) channels = knownChannels
  return current && channels.indexOf(current) < 0 ? channels.concat([current]) : channels
}

// The switch question: what it installs, and that it can go back in time.
function switchMessage(from, to) {
  return (from === "nightly"
    ? Words.t("updates.switchFromNightly", "Switch karchy to the %1 channel? Its packages are installed now, replacing newer nightly ones with older releases. The desktop reloads when it's done.")
    : Words.t("updates.switchAsk", "Switch karchy to the %1 channel? Its packages are installed now. The desktop reloads when it's done.")).replace("%1", to)
}

// A version as shown: a dev build's stamp (".l<unix time>", added by
// packaging/build so a rebuild of the same commit counts as newer) says
// nothing a reader needs and makes the version too long for its place.
function shortVersion(version) {
  return String(version || "").replace(/\.l\d{9,}(?=-|$)/, "")
}

// A pair of versions as shown, without the stamp. It stays when it is the
// only difference, so old and new never read the same; `tails` then says the
// difference is at the end, which is the end to keep.
function versionPair(oldVersion, newVersion) {
  var a = shortVersion(oldVersion), b = shortVersion(newVersion)
  if (a === b) return { old: String(oldVersion || ""), next: String(newVersion || ""), tails: true }
  return { old: a, next: b, tails: false }
}

// The version columns of one list, so its arrows and Restart notes line up
// from row to row: the width of its widest old version ("new" for a package
// that is new) and widest new one, by `measure` (the text's width in the
// row's font), and whether any row needs a restart. Rows are a plan's
// changes ({ old, new, restart }) or an update's packages ({ old, next,
// detail }); a row with a detail has no versions.
function versionColumns(rows, measure) {
  var columns = { old: 0, next: 0, restart: false }
  ;(rows || []).forEach(function(row) {
    if (!row || row.detail) return
    var pair = versionPair(row.old, row.new !== undefined ? row.new : row.next)
    columns.old = Math.max(columns.old, Math.ceil(measure(pair.old !== "" ? pair.old : "new")))
    columns.next = Math.max(columns.next, Math.ceil(measure(pair.next)))
    if (row.restart === true) columns.restart = true
  })
  return columns
}

// `karchy-update --status` and $XDG_RUNTIME_DIR/karchy/update.json: the
// update running now, or the last one's result (bin/karchy-update).
// { state: running|done|failed|cancelled|stopped|none, step, message,
//   terminal, started, finished, before, after, restart }
function parseRun(text) {
  try {
    var run = JSON.parse(text)
    if (run && typeof run === "object" && typeof run.state === "string") return run
  } catch (e) {}
  return { state: "none" }
}

// What the page says about the run: null for nothing to say, else
// { kind, text, action } with action "show" (bring the terminal forward) or
// "restart". A finished run is told for half an hour; one that needs a
// restart until the restart, which clears the file.
// The run's step by its id (karchy-update's stepId), or by its English name
// in a file written before stepId.
var STEP_IDS = {
  "Checking for updates": "check", "Waiting for another install to finish": "waitInstall",
  "Waiting for your answer": "answer", "Waiting for your password": "password",
  "Taking a restore point": "restorePoint", "Signing keys": "keys", "System packages": "packages",
  "AUR packages": "aur", "Config files": "configs", "Desktop": "desktop"
}
function stepId(run) {
  return run ? run.stepId || STEP_IDS[run.step] || "" : ""
}

function runMessage(run, now) {
  if (!run) return null
  if (run.state === "running") {
    var step = stepId(run)
    if (step === "password")
      return { kind: "info", text: Words.t("updates.waitingPassword", "Installing updates: the terminal is waiting for your password."), action: "show" }
    if (step === "answer")
      return { kind: "info", text: Words.t("updates.waitingAnswer", "Installing updates: the terminal is waiting for your answer."), action: "show" }
    if (step === "waitInstall")
      return { kind: "info", text: Words.t("updates.waitingOther", "Installing updates: waiting for another install to finish first."), action: "show" }
    // The step's name as it reads inside the sentence ("system packages").
    var name = step !== "" ? Words.t("updates.stepName." + step, String(run.step || "").toLowerCase()) : String(run.step || "").toLowerCase()
    return { kind: "info", text: name ? Words.t("updates.installingStep", "Installing updates: %1… Keep the computer on.").replace("%1", name)
      : Words.t("updates.installing", "Installing updates… Keep the computer on."), action: "show" }
  }
  var finished = Date.parse(run.finished || "")
  var recent = !isNaN(finished) && now - finished < 30 * 60000
  if (run.state === "done" && run.restart)
    return { kind: "warning", text: Words.t("updates.restartToFinish", "Restart to finish installing the updates."), action: "restart" }
  if (!recent) return null
  // Installed, but a migration failed or an AUR package wasn't updated: by
  // its id, or by its English words in a file written before messageId.
  if (run.state === "done" && run.message && (run.messageId !== undefined
      ? run.messageId === "migrationsFailed" || run.messageId === "aurNotUpdated" : run.message.indexOf("Installed, but") === 0))
    return { kind: "warning", text: run.message, action: "" }
  if (run.state === "done" && run.before && run.after && run.before !== run.after) {
    var pair = versionPair(run.before, run.after)
    return { kind: "info", text: Words.fill(Words.t("updates.installedRelease", "Updates installed %1: karchy %2 (was %3)."), [ago(run.finished, now), pair.next, pair.old]), action: "" }
  }
  if (run.state === "done" && run.message === "")
    return { kind: "info", text: Words.t("updates.installedAgo", "Updates installed %1.").replace("%1", ago(run.finished, now)), action: "" }
  if (run.state === "failed")
    return { kind: "error", text: run.message || Words.t("updates.stoppedWhy", "The update stopped before it finished. Its terminal says why."), action: "" }
  if (run.state === "stopped")
    return { kind: "warning", text: run.message || Words.t("updates.stopped", "The update stopped before it finished."), action: "" }
  return null
}

// ------------------------------------------------------------ update history

// `karchy-update-history`: the updates this computer installed, newest
// first (bin/karchy-update-history has the shape).
function parseHistory(text) {
  try {
    var history = JSON.parse(text)
    if (history && Array.isArray(history.updates))
      return history.updates.filter(function(u) { return u && typeof u.time === "number" && Array.isArray(u.packages) })
  } catch (e) {}
  return []
}

var months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
function two(n) { return (n < 10 ? "0" : "") + n }

// "Today, 23:33", "Yesterday, 23:33" or "25 Nov 2026, 23:33", for a time in
// seconds since 1970 and the time now in milliseconds. With `shortDate`
// (I18n.shortDate) an older one is the regional format's short date:
// "Nov 25, 2026, 23:33".
function historyDate(seconds, now, shortDate) {
  var then = new Date(Number(seconds) * 1000)
  var today = new Date(now)
  var day = function(d) { return new Date(d.getFullYear(), d.getMonth(), d.getDate()).getTime() }
  var days = Math.round((day(today) - day(then)) / 86400000)
  var clock = two(then.getHours()) + ":" + two(then.getMinutes())
  if (days === 0) return Words.t("updates.todayAt", "Today, %1").replace("%1", clock)
  if (days === 1) return Words.t("updates.yesterdayAt", "Yesterday, %1").replace("%1", clock)
  if (shortDate) return Words.fill(Words.t("updates.dateAt", "%1, %2"), [shortDate(then), clock])
  return then.getDate() + " " + months[then.getMonth()] + " " + then.getFullYear() + ", " + clock
}

// The karchy release an update changed, as shown ({ old, next }), or null
// when it stayed the same (or karchy wasn't installed before or after).
function historyRelease(update) {
  var k = update && update.karchy
  if (!k || !k.before || !k.after || k.before === k.after) return null
  // Two dev builds of one commit are the same release.
  var pair = versionPair(k.before, k.after)
  return pair.tails ? null : { old: pair.old, next: pair.next }
}

// The line beside an update's date: "karchy 0.1.0rc18 to 0.1.0rc19 · 43
// packages", the release only when it changed, and not at all where the
// row has no room for it (`brief`): the opened row's package list has it.
// "to" in words: an arrow in running text is drawn by the text font and
// changes with it (tools/icon-check).
function historySummary(update, brief) {
  var parts = []
  var release = historyRelease(update)
  // The system went back to before it (a snapshot restored).
  if (update.undone === true) parts.push(Words.t("updates.undone", "Undone"))
  if (release && !brief) parts.push(Words.fill(Words.t("updates.releaseTo", "karchy %1 to %2"), [release.old, release.next]))
  parts.push(Words.fill(Words.tn("updates.packages", update.packages.length, "%1 package", "%1 packages"), [update.packages.length]))
  return statusLine(parts)
}

// An update's packages as rows: { name, old, next, detail }. A row with a
// detail shows that in place of a pair of versions.
function historyPackages(update) {
  return (update.packages || []).map(function(p) {
    if (p.action === "removed") return { name: p.name, old: "", next: "", detail: Words.t("updates.removed", "Removed") }
    if (p.action === "reinstalled") return { name: p.name, old: "", next: "", detail: Words.t("updates.reinstalled", "Reinstalled %1").replace("%1", shortVersion(p.new)) }
    return { name: p.name, old: p.old || "", next: p.new || "", detail: "" }
  })
}

// What an update says about going back: "undone" when the system already
// went back to before it, "offer" when the snapshot from before it is still
// there, "gone" when snapper has removed it since, "" when there never was
// one or this session may not ask which exist.
function goBackState(update) {
  if (update && update.undone === true) return "undone"
  var snapshot = update && update.snapshot
  if (!snapshot || typeof snapshot.number !== "number") return ""
  return snapshot.exists === true ? "offer" : snapshot.exists === false ? "gone" : ""
}

// How the boot menu names a snapshot (limine-snapper-sync's format 8,
// D-223): its date and time, then its description. "" when the history
// didn't get its date.
function menuDate(snapshot) {
  if (!snapshot || typeof snapshot.date !== "number" || snapshot.date <= 0) return ""
  var d = new Date(snapshot.date * 1000)
  return d.getFullYear() + "-" + two(d.getMonth() + 1) + "-" + two(d.getDate())
    + " " + two(d.getHours()) + ":" + two(d.getMinutes())
}

// The line beside "Go back…" (goBackState): what holds the system from
// before the update while it is there, and why it is gone when it isn't
// (karchy-update-history's `gone`; snapper keeps 10 at most, D-223).
function goBackLine(update, now, shortDate) {
  var state = goBackState(update)
  if (state === "undone") return Words.t("updates.undoneLine", "Undone. Install updates to get it again.")
  if (state !== "offer" && state !== "gone") return ""
  var snapshot = update.snapshot
  var point = snapshot.kind === "restore point"
  if (state === "offer") {
    // "from today, 16:17".
    if (typeof snapshot.date === "number" && snapshot.date > 0) {
      var then = new Date(snapshot.date * 1000)
      var days = Math.round((new Date(new Date(now).toDateString()) - new Date(then.toDateString())) / 86400000)
      var clock = two(then.getHours()) + ":" + two(then.getMinutes())
      var when = days === 0 ? Words.t("updates.todayLower", "today, %1").replace("%1", clock)
        : days === 1 ? Words.t("updates.yesterdayLower", "yesterday, %1").replace("%1", clock) : historyDate(snapshot.date, now, shortDate)
      return (point ? Words.t("updates.pointFrom", "Restore point from %1") : Words.t("updates.snapshotFrom", "Snapshot from %1")).replace("%1", when)
    }
    return point ? Words.t("updates.pointBefore", "Restore point from before this update") : Words.t("updates.snapshotBefore", "Snapshot from before this update")
  }
  if (snapshot.gone === "limit") return point ? Words.t("updates.pointLimit", "Restore point removed (karchy keeps the 10 newest)") : Words.t("updates.snapshotLimit", "Snapshot removed (karchy keeps the 10 newest)")
  if (snapshot.gone === "space") return point ? Words.t("updates.pointSpace", "Restore point removed to free space") : Words.t("updates.snapshotSpace", "Snapshot removed to free space")
  if (snapshot.gone === "deleted") return point ? Words.t("updates.pointDeleted", "Restore point deleted") : Words.t("updates.snapshotDeleted", "Snapshot deleted")
  return point ? Words.t("updates.pointRemoved", "Restore point removed") : Words.t("updates.snapshotRemoved", "Snapshot removed")
}

// The question behind "Go back": nothing new is done here, the restart
// leads to karchy's own way back (docs/recovery.md): the restore point is
// started from the boot menu, and the desktop then offers to restore it.
// The menu lists it by date and description.
function goBackMessage(update, now, shortDate) {
  var snapshot = update.snapshot
  var date = menuDate(snapshot)
  var entry = date === "" ? Words.t("updates.entryBefore", "the entry from just before the update")
    : snapshot.description ? Words.fill(Words.t("updates.entryDescribed", "\"%1\" from %2"), [snapshot.description, date])
    : Words.t("updates.entryFrom", "the entry from %1").replace("%1", date)
  return Words.fill(Words.t("updates.goBackAsk", "Go back to before the update of %1?\n\nThe computer restarts. In the boot menu, open Snapshots and choose %2. The desktop starts as it was before the update, and a notification offers \"Restore this snapshot\": choose it to keep that system. Until you do, nothing is changed, and another restart brings today's system back.\n\nYour own files stay as they are. Apps and updates installed since then are gone after the restore."),
    [historyDate(update.time, now, shortDate), entry])
}
