const assert = require("assert")
const root = process.argv[2]
const M = require(root + "/shell/plugins/notifications/PanelModel.js")

// Delivery.js is a QML library (.pragma, .import): load its functions with
// the one thing it imports stubbed.
const fs = require("fs")
const src = fs.readFileSync(root + "/shell/plugins/notifications/Delivery.js", "utf8").replace(/^\.(pragma|import).*$/gm, "")
const D = new Function("Security", src + "\nreturn { verdict: verdict, waits: waits, silent: silent, isSystem: isSystem, recorded: recorded, autoQuiet: autoQuiet, autoQuietHolds: autoQuietHolds, isGame: isGame, corner: corner, deckMargins: deckMargins }")({})
const storeSrc = fs.readFileSync(root + "/shell/plugins/notifications/Store.js", "utf8").replace(/^\.(pragma|import).*$/gm, "")
const St = new Function("Security", "Markup", storeSrc + "\nreturn { parseOptions: parseOptions, parseRules: parseRules }")({}, {})

// ---- what pops up (Delivery.verdict) and what waits in the panel (Delivery.waits)
const LOW = 0, NORMAL = 1, CRITICAL = 2
const n = (app, urgency, extra) => Object.assign({ app, urgency }, extra || {})
// Allow: a popup. Low urgency from an app goes silently; karchy's own low ones still show.
assert.strictEqual(D.verdict(n("Signal", NORMAL), false, undefined), "")
assert.strictEqual(D.verdict(n("Signal", LOW), false, undefined), "low")
assert.strictEqual(D.verdict(n("karchy-action", LOW), false, undefined), "")
assert.strictEqual(D.verdict(n("notify-send", LOW), false, undefined), "")
// Silent: no popup, except critical. Off: dropped, whatever it is.
assert.strictEqual(D.verdict(n("Signal", NORMAL), false, "silent"), "muted")
assert.strictEqual(D.verdict(n("Signal", CRITICAL), false, "silent"), "")
assert.strictEqual(D.verdict(n("Signal", CRITICAL), false, "off"), "blocked")
assert.strictEqual(D.verdict(n("Signal", NORMAL, { code: "123456" }), false, "off"), "blocked")
// Do not disturb: everything but sign-in codes, critical ones of karchy's and bare notify-send, and karchy's --priority ones.
assert.strictEqual(D.verdict(n("Signal", NORMAL), true, undefined), "silenced")
assert.strictEqual(D.verdict(n("Signal", CRITICAL), true, undefined), "silenced")
assert.strictEqual(D.verdict(n("Signal", NORMAL, { code: "123456" }), true, "silent"), "")
assert.strictEqual(D.verdict(n("karchy-action", NORMAL), true, undefined), "silenced")
assert.strictEqual(D.verdict(n("karchy-action", NORMAL, { priority: true }), true, undefined), "")
assert.strictEqual(D.verdict(n("Signal", NORMAL, { priority: true }), true, undefined), "silenced")
assert.strictEqual(D.verdict(n("notify-send", CRITICAL), true, undefined), "")
assert.strictEqual(D.verdict(n("notify-send", NORMAL), true, undefined), "silenced")
// The whole table: each sender × the app's mode × Do not disturb × urgency.
// Six results per line: Do not disturb off (low, normal, critical), then on.
// "." is a popup. Priority (Windows' priority notifications) is Allow that
// also gets through Do not disturb; an app's own critical still doesn't.
const VERDICTS = [
  ["Signal", undefined, "low . . | silenced silenced silenced"],
  ["Signal", "allow", "low . . | silenced silenced silenced"],
  ["Signal", "priority", "low . . | low . ."],
  ["Signal", "silent", "muted muted . | silenced silenced silenced"],
  ["Signal", "off", "blocked blocked blocked | blocked blocked blocked"],
  ["code", undefined, ". . . | . . ."],
  ["code", "silent", ". . . | . . ."],
  ["code", "priority", ". . . | . . ."],
  ["code", "off", "blocked blocked blocked | blocked blocked blocked"],
  ["karchy-action", undefined, ". . . | silenced silenced ."],
  ["notify-send", undefined, ". . . | silenced silenced ."],
]
for (const [sender, mode, expected] of VERDICTS) {
  const got = []
  for (const dnd of [false, true]) {
    for (const urgency of [LOW, NORMAL, CRITICAL]) {
      const row = sender === "code" ? n("Signal", urgency, { code: "123456" }) : n(sender, urgency)
      got.push(D.verdict(row, dnd, mode) || ".")
    }
    if (!dnd) got.push("|")
  }
  assert.strictEqual(got.join(" "), expected, sender + " " + mode)
}
// The rules file: Allow unless it says otherwise, and the low-disk warning
// (the Storage app) starts on Priority, so it gets through Do not disturb
// (D-334) until the person picks another choice for it.
assert.deepStrictEqual(St.parseRules(""), { "app:karchy-storage": "priority" })
assert.deepStrictEqual(St.parseRules("not json"), { "app:karchy-storage": "priority" })
assert.deepStrictEqual(St.parseRules('{"apps":{"app:signal":{"mode":"silent"},"app:discord":{"mode":"priority"},"app:mail":{"mode":"allow"},"app:x":{"mode":"loud"},"Bad Key":{"mode":"off"}}}'),
  { "app:karchy-storage": "priority", "app:signal": "silent", "app:discord": "priority" })
assert.deepStrictEqual(St.parseRules('{"apps":{"app:karchy-storage":{"mode":"allow","name":"Storage"}}}'), {})
assert.deepStrictEqual(St.parseRules('{"apps":{"app:karchy-storage":{"mode":"off"}}}'), { "app:karchy-storage": "off" })
// Per site: a browser's notification is the site's (Markup.regroup, from the
// origin link the browser opens its body with), so a web app such as Discord
// in Brave Origin can be set to Priority by itself, and the browser's other
// sites and its own notifications keep theirs.
const securitySrc = fs.readFileSync(root + "/shell/plugins/notifications/Security.js", "utf8").replace(/^\.(pragma|import).*$/gm, "")
const Sec = new Function(securitySrc + "\nreturn { canonicalHostname: canonicalHostname, hostOf: hostOf, bounded: bounded, safeHttpUrl: safeHttpUrl, MAX_BODY: MAX_BODY, localImagePath: localImagePath, localImageUrl: localImageUrl }")()
const Im = new Function("Security", "Markup", storeSrc + "\nreturn { sentImage: sentImage, imageUrl: imageUrl }")(Sec, {})
const markupSrc = fs.readFileSync(root + "/shell/plugins/notifications/Markup.js", "utf8").replace(/^\.(pragma|import).*$/gm, "")
const Mk = new Function("Security", markupSrc + "\nreturn { identify: identify, regroup: regroup }")(Sec)
const browser = (body, urgency) => {
  const row = Object.assign({ app: "Brave Origin", summary: "Ana", urgency: urgency === undefined ? NORMAL : urgency }, Mk.identify({ app: "Brave Origin", body, summary: "Ana" }))
  row.groupKey = Mk.regroup(row)
  return row
}
const siteRules = St.parseRules('{"apps":{"web:discord.com":{"mode":"priority","name":"discord.com"},"web:mail.example.com":{"mode":"silent","name":"mail.example.com"}}}')
const discord = browser('<a href="https://discord.com/">discord.com</a>\n\nare you on tonight?')
assert.strictEqual(discord.groupKey, "web:discord.com")
assert.strictEqual(discord.body, "are you on tonight?")
assert.strictEqual(D.verdict(discord, true, siteRules[discord.groupKey]), "")
assert.strictEqual(D.verdict(browser('<a href="https://discord.com/">discord.com</a>ping', CRITICAL), true, siteRules["web:discord.com"]), "")
// Another site in the same browser is still held by Do not disturb, and keeps its own Silent.
const mail = browser('<a href="https://mail.example.com/">mail.example.com</a>New mail')
assert.strictEqual(mail.groupKey, "web:mail.example.com")
assert.strictEqual(D.verdict(mail, true, siteRules[mail.groupKey]), "silenced")
assert.strictEqual(D.verdict(mail, false, siteRules[mail.groupKey]), "muted")
// Without the origin link it is the browser's own, under its app entry: not the site's Priority.
const bare = browser("are you on tonight?")
assert.strictEqual(bare.groupKey, "app:brave-origin")
assert.strictEqual(D.verdict(bare, true, siteRules[bare.groupKey]), "silenced")
// A link in the text that isn't an origin label doesn't make it the site's.
const linked = browser('<a href="https://discord.com/channels/1">see this</a> now')
assert.strictEqual(linked.groupKey, "app:brave-origin")
assert.strictEqual(D.verdict(linked, true, siteRules[linked.groupKey]), "silenced")
// The browser's own entry set to Priority covers only what isn't a site's.
assert.strictEqual(D.verdict(bare, true, "priority"), "")
assert.strictEqual(D.verdict(mail, true, St.parseRules('{"apps":{"app:brave-origin":{"mode":"priority"}}}')[mail.groupKey]), "silenced")
const storage = St.parseRules("")["app:karchy-storage"]
assert.strictEqual(D.verdict(n("karchy-storage", NORMAL), true, storage), "")
assert.strictEqual(D.verdict(n("karchy-storage", NORMAL), true, "allow"), "silenced")
// Unanswered ones wait; answered, transient and karchy's low-urgency feedback don't.
for (const reason of ["expired", "silenced", "muted", "low"]) assert.strictEqual(D.waits(n("Signal", NORMAL), reason), true)
for (const reason of ["dismissed", "activated", "closed", ""]) assert.strictEqual(D.waits(n("Signal", NORMAL), reason), false)
assert.strictEqual(D.waits(n("Signal", NORMAL, { transient: true }), "expired"), false)
assert.strictEqual(D.waits(n("karchy-action", LOW), "expired"), false)
assert.strictEqual(D.waits(n("karchy-action", NORMAL), "expired"), true)
assert.deepStrictEqual(["muted", "low", "silenced", "expired"].map(D.silent), [true, true, false, false])
// What got no popup is kept, karchy's own too, except bare notify-send. Held back by the
// screensaver, one of those that stays until dismissed is kept too.
assert.strictEqual(D.recorded(n("Signal", NORMAL), false, false), true)
assert.strictEqual(D.recorded(n("karchy-action", NORMAL), false, false), true)
assert.strictEqual(D.recorded(n("notify-send", NORMAL), true, false), false)
assert.strictEqual(D.recorded(n("karchy-action", NORMAL, { transient: true }), true, true), false)
assert.strictEqual(D.recorded(n("notify-send", NORMAL, { transient: true }), true, true), false)

// ---- Do not disturb turns on by itself (D-295), as Windows' automatic rules:
// a game with the keyboard, or an app in full screen where you work or where
// the cards show. Both rules are on unless turned off.
const on = { game: true, fullscreen: true }
assert.strictEqual(D.autoQuiet(on, {}), "")
assert.strictEqual(D.autoQuiet(undefined, { activeGame: true }), "game")
assert.strictEqual(D.autoQuiet(on, { activeGame: true, activeFullscreen: true }), "game")
assert.strictEqual(D.autoQuiet(on, { activeFullscreen: true }), "fullscreen")
assert.strictEqual(D.autoQuiet(on, { mainFullscreen: true }), "fullscreen")
assert.strictEqual(D.autoQuiet({ game: false }, { activeGame: true }), "")
assert.strictEqual(D.autoQuiet({ game: false }, { activeGame: true, activeFullscreen: true }), "fullscreen")
assert.strictEqual(D.autoQuiet({ fullscreen: false }, { activeFullscreen: true, mainFullscreen: true }), "")
assert.strictEqual(D.autoQuiet({ game: false, fullscreen: false }, { activeGame: true, activeFullscreen: true }), "")
// Turned off by hand, it stays off for that reason only.
assert.strictEqual(D.autoQuietHolds("game", ""), true)
assert.strictEqual(D.autoQuietHolds("game", "game"), false)
assert.strictEqual(D.autoQuietHolds("fullscreen", "game"), true)
assert.strictEqual(D.autoQuietHolds("game", "fullscreen"), true)
assert.strictEqual(D.autoQuietHolds("", "game"), false)
assert.strictEqual(D.autoQuietHolds("", ""), false)
// A game is a window with the `game` tag (games.lua), set by a rule or a dispatcher ("game*").
assert.strictEqual(D.isGame({ tags: ["game"] }), true)
assert.strictEqual(D.isGame({ tags: ["karchy-over-game", "game*"] }), true)
assert.strictEqual(D.isGame({ tags: ["karchy-game-floated"] }), false)
assert.strictEqual(D.isGame({}), false)
// While it holds, an app's notification waits like under the switch, and the exceptions still show.
assert.strictEqual(D.verdict(n("Steam", NORMAL), true, undefined), "silenced")
assert.strictEqual(D.verdict(n("notify-send", CRITICAL), true, undefined), "")
// The person is busy, not away: what stays until dismissed is kept for afterwards.
assert.strictEqual(D.recorded(n("notify-send", NORMAL), true, true), true)

// ---- where the cards pop up (D-296): a corner, top right unless chosen.
assert.strictEqual(D.corner("bottom-left"), "bottom-left")
assert.strictEqual(D.corner("middle"), "top-right")
assert.strictEqual(D.corner(undefined), "top-right")
// The deck clears the bar on the edge the bar is on.
assert.deepStrictEqual(D.deckMargins("bottom", 26, 10), { top: 10, bottom: 36, left: 10, right: 10 })
assert.deepStrictEqual(D.deckMargins("left", 28, 10), { top: 10, bottom: 10, left: 38, right: 10 })
// notifications.json: defaults unless the file says otherwise; anything unknown is ignored.
assert.deepStrictEqual(St.parseOptions(""), { automatic: { game: true, fullscreen: true }, position: "top-right" })
assert.deepStrictEqual(St.parseOptions('{"automatic":{"game":false},"position":"bottom-right","apps":{}}'),
  { automatic: { game: false, fullscreen: true }, position: "bottom-right" })
assert.deepStrictEqual(St.parseOptions('{"automatic":{"fullscreen":"no"},"position":"centre"}'),
  { automatic: { game: true, fullscreen: true }, position: "top-right" })

// ---- the panel's rows
const e = (key, app, ts, extra) => Object.assign({ key, app, ts, closed_ts: ts + 8, waiting: true, silent: false,
  groupKey: "app:" + app.toLowerCase() }, extra || {})
// A row as the tests read it: a notification by its key ("held*3" the top of a closed stack of
// three, "-c" one under its opened group's head), "[silent]" a section's header, "Signal:3" the
// head of an opened group of three.
const show = (rows) => rows.map((r) => r.kind === "entry" ? (r.grouped ? "-" : "") + r.entry.key + (r.stack ? "*" + r.stack : "")
  : r.kind === "header" ? "[" + r.section + "]" : r.label + ":" + r.count)
const gaps = (rows) => rows.map((r) => r.gap)

// One kind of notification: just a list. One from an app stands alone; two or more stack under the
// newest, which carries how many the stack holds.
const list = [e("a", "Signal", 100), e("b", "Mail", 300), e("c", "Signal", 200), e("held", "Signal", 400, { closed_ts: 400 })]
assert.deepStrictEqual(show(M.rows(list, {}, {})), ["held*3", "b"])
// Opened, the group is a head naming the app and its count, then every one of its notifications.
const opened = M.rows(list, {}, { "alerting/app:signal": true })
assert.deepStrictEqual(show(opened), ["Signal:3", "-held", "-c", "-a", "b"])
assert.strictEqual(opened[0].kind, "fold")
assert.strictEqual(opened[0].entry.key, "held")
// Cards stand a gap apart; an opened group's rows are joined into one block.
assert.deepStrictEqual(gaps(M.rows(list, {}, {})), ["", "card"])
assert.deepStrictEqual(gaps(opened), ["", "joined", "joined", "joined", "card"])
// A closed stack's × dismisses every notification it stands for, as a swiped group on Android;
// the other apps' are left. One under an opened group goes alone (PanelView.dismiss).
const closed = M.rows(list, {}, {})
assert.deepStrictEqual(M.groupEntries(list, {}, closed[0].group).map((x) => x.key), ["held", "c", "a"])
assert.deepStrictEqual(M.groupEntries(list, {}, closed[1].group).map((x) => x.key), ["b"])
assert.deepStrictEqual(M.groupEntries(list, {}, "alerting/app:nobody"), [])
// Closing a group puts the cursor on the notification that then stands for it.
assert.strictEqual(M.groupHead(opened, "alerting/app:signal"), M.entryId(list[3]))
assert.strictEqual(M.groupHead(opened, "alerting/app:none"), "")
// Only what waits is listed; the rest is history, newest first, one row each.
const done = e("done", "Mail", 500, { waiting: false })
assert.deepStrictEqual(show(M.rows(list.concat([done]), {}, {})), ["held*3", "b"])
assert.deepStrictEqual(show(M.historyRows(list.concat([done, e("old", "Mail", 50, { waiting: false })]))), ["done", "old"])
assert.deepStrictEqual(gaps(M.historyRows([done, e("old", "Mail", 50, { waiting: false })])), ["", "card"])
// Sections: ongoing, then alerting, then silent; headers only with more than one section,
// and none over the alerting section when it comes first.
const quiet = e("q", "Sync", 600, { silent: true })
const going = e("dl", "Transmission", 50)
const ongoing = {}; ongoing[M.entryId(going)] = true
assert.deepStrictEqual(show(M.rows([quiet], {}, {})), ["q"])
assert.deepStrictEqual(show(M.rows([going], ongoing, {})), ["dl"])
assert.deepStrictEqual(show(M.rows(list.concat([quiet]), {}, {})), ["held*3", "b", "[silent]", "q"])
assert.deepStrictEqual(show(M.rows(list.concat([quiet, going]), ongoing, {})),
  ["[ongoing]", "dl", "[alerting]", "held*3", "b", "[silent]", "q"])
assert.deepStrictEqual(gaps(M.rows(list.concat([quiet, going]), ongoing, {})),
  ["", "card", "section", "card", "card", "section", "card"])
// An app with one ongoing and one alerting notification has one row in each section, not a group.
assert.deepStrictEqual(show(M.rows([going, e("t2", "Transmission", 60)], ongoing, {})), ["[ongoing]", "dl", "[alerting]", "t2"])
// Karchy's own and bare notify-send have no app to name: one System group, with no rule key.
const sys = M.rows([e("x", "notify-send", 2), e("y", "karchy-action", 1, { groupKey: "toast:y" })], {}, {})
assert.deepStrictEqual(show(sys), ["x*2"])
assert.strictEqual(sys[0].system, true)
assert.strictEqual(sys[0].app, "system")
// A browser's notification is grouped, named and ruled by its site.
assert.deepStrictEqual(M.groupOf({ app: "Firefox", groupKey: "web:mail.example.org" }), { id: "web:mail.example.org", label: "mail.example.org", system: false })
assert.strictEqual(M.rows([e("s", "Signal", 1)], {}, {})[0].app, "app:signal")
// An app with an internal name is listed under the name karchy uses; its rule key is still its own.
assert.deepStrictEqual(M.groupOf({ app: "omasnap", groupKey: "app:omasnap" }), { id: "app:omasnap", label: "Screenshot", system: false })
assert.strictEqual(M.groupOf({ app: "udiskie", groupKey: "app:udiskie" }).label, "Drives")
assert.strictEqual(M.groupOf({ app: "karchy-drives", groupKey: "app:karchy-drives" }).label, "Drives")
assert.strictEqual(M.groupOf({ app: "karchy-storage", groupKey: "app:karchy-storage" }).label, "Storage")
assert.strictEqual(M.appLabel("Signal"), "Signal")
// The same key closed twice is two rows.
const twice = M.historyRows([e("k", "Chat", 1, { waiting: false }), e("k", "Chat", 1, { waiting: false, closed_ts: 50 })])
assert.notStrictEqual(twice[0].id, twice[1].id)
// When a row leaves, the cursor takes the next row, else the one before, never a header.
const rows = M.rows(list.concat([quiet]), {}, {})
assert.deepStrictEqual(show(rows), ["held*3", "b", "[silent]", "q"])
assert.strictEqual(M.neighbour(rows, 0), rows[1].id)
assert.strictEqual(M.neighbour(rows, 1), rows[3].id)
assert.strictEqual(M.neighbour(rows, 3), rows[1].id)
assert.strictEqual(M.neighbour([rows[0]], 0), "")
assert.strictEqual(M.indexOfId(rows, rows[3].id), 3)

// ---- what a notification shows (D-336)
// The first of an opened list starts with all its text and its buttons out, as the top one of
// Android's shade; the rest are closed until their chevron. A stack is opened to its group
// instead, so a list that starts with one has no such first.
const plain = M.rows([e("m1", "Mail", 300), e("s1", "Signal", 200)], {}, {})
assert.strictEqual(M.firstEntryId(plain), plain[0].id)
assert.strictEqual(M.firstEntryId(M.rows(list.concat([going]), ongoing, {})), M.entryId(going))
assert.strictEqual(M.firstEntryId(M.rows(list, {}, {})), "")
assert.strictEqual(M.firstEntryId(opened), M.entryId(list[3]))
assert.strictEqual(M.firstEntryId([]), "")
const first = plain[0].id, second = plain[1].id
assert.strictEqual(M.expanded(first, {}, first), true)
assert.strictEqual(M.expanded(second, {}, first), false)
// The person's own choice wins either way, and holds for that notification only.
assert.strictEqual(M.expanded(first, { [first]: false }, first), false)
assert.strictEqual(M.expanded(second, { [second]: true }, first), true)
assert.strictEqual(M.expanded(second, { [first]: false }, first), false)
// The history opens nothing by itself.
assert.strictEqual(M.expanded(first, {}, ""), false)
assert.strictEqual(M.expanded("", {}, ""), false)
// What Left and Right walk through on one notification. Its buttons show only while it is opened.
const walk = (o) => M.controls(Object.assign({ stack: 0, expandable: false, expanded: false, readOnly: false, system: false, deeds: 0 }, o))
assert.deepStrictEqual(walk({}), ["main", "settings", "dismiss"])
assert.deepStrictEqual(walk({ expandable: true, deeds: 2 }), ["main", "settings", "unfold", "dismiss"])
assert.deepStrictEqual(walk({ expandable: true, expanded: true, deeds: 2 }), ["main", "settings", "unfold", "dismiss", "deed:0", "deed:1"])
// The top of a stack opens its group; its own buttons wait for that.
assert.deepStrictEqual(walk({ stack: 3, expandable: true, expanded: true, deeds: 2 }), ["main", "settings", "group", "dismiss"])
// Karchy's own and bare notify-send have no app to open in Settings; the history is text only.
assert.deepStrictEqual(walk({ system: true }), ["main", "dismiss"])
assert.deepStrictEqual(walk({ readOnly: true, expandable: true, deeds: 1 }), ["main", "unfold"])
// What an app's notifications do (Priority, Allow, Silent, Off) is chosen in Settings ›
// Notifications, which "settings" opens at the app: the panel offers none of the four.
for (const o of [{}, { expandable: true, expanded: true, deeds: 3 }, { stack: 2 }, { system: true }, { readOnly: true }])
  assert.deepStrictEqual(walk(o).filter((c) => /^(mode|off|menu)/.test(c)), [])
const panelText = ["PanelView.qml", "NotificationRow.qml", "GroupHead.qml"].map((f) => fs.readFileSync(root + "/shell/plugins/notifications/" + f, "utf8")).join("\n")
assert.ok(!/setAppMode|karchy-settings-notifications|mode:/.test(panelText), "the panel sets no app's mode")
assert.ok(/service\.showAppSettings\(row\.app\)/.test(panelText), "the panel opens Settings at the app")

// ---- the sender's picture (Store.sentImage, Store.imageUrl): a picture is a file or the
// server's own pixels; `-i name` is an icon to look up, never a picture.
assert.deepStrictEqual(Im.sentImage({ image: "image://icon/dialog-information" }), { image: "", named: "dialog-information" })
assert.deepStrictEqual(Im.sentImage({ image: "/tmp/.org.chromium.Chromium.x1/icon" }), { image: "/tmp/.org.chromium.Chromium.x1/icon", named: "" })
assert.deepStrictEqual(Im.sentImage({ image: "image://qsimage/12/3" }), { image: "image://qsimage/12/3", named: "" })
assert.deepStrictEqual(Im.sentImage({ image: "https://example.org/a.png" }), { image: "", named: "" })
assert.deepStrictEqual(Im.sentImage({ image: "/proc/self/environ" }), { image: "", named: "" })
assert.strictEqual(Im.imageUrl("image://qsimage/12/3"), "image://qsimage/12/3")
assert.strictEqual(Im.imageUrl("/home/ana/My Pictures/a b.png"), "file:///home/ana/My%20Pictures/a%20b.png")
assert.strictEqual(Im.imageUrl("image://icon/x"), "")
assert.strictEqual(Im.imageUrl(""), "")
// Ages: now, minutes, the clock time today, yesterday, then the day.
const midnight = 1000 * 86400000, now = midnight + 10 * 3600000
const age = (secondsAgo) => M.age((now - secondsAgo * 1000) / 1000, now, midnight).kind
assert.strictEqual(age(30), "now")
assert.deepStrictEqual(M.age((now - 600000) / 1000, now, midnight), { kind: "minutes", value: 10 })
assert.strictEqual(age(2 * 3600), "time")
assert.strictEqual(age(11 * 3600), "yesterday")
assert.strictEqual(age(40 * 3600), "day")
assert.strictEqual(M.age(0, now, midnight).kind, "")

// ---- the names a badge's icon is looked up by (Icons.candidates)
const iconsSrc = fs.readFileSync(root + "/shell/plugins/notifications/Icons.js", "utf8").replace(/^\.(pragma|import).*$/gm, "")
const Ic = new Function("Security", iconsSrc + "\nreturn { candidates: candidates }")(Sec)
const sent = (row) => Object.assign({}, row, { source: Mk.identify(row).source, groupKey: Mk.regroup(Object.assign({ key: "n1" }, row, Mk.identify(row))) })
assert.deepStrictEqual(Ic.candidates(sent({ app: "Signal", appIcon: "signal-desktop" })), { themed: ["signal-desktop", "Signal", "signal"], entries: ["signal-desktop", "Signal"] })
// One with no app to name is no app to look up: its own name would find an
// icon called "karchy" (a theme falls back from "karchy-action"), over the
// glyph it asked for. The icon it asked for is still looked up.
assert.deepStrictEqual(Ic.candidates(sent({ app: "karchy-action", glyph: "x", summary: "Reminder" })), { themed: [], entries: [] })
assert.deepStrictEqual(Ic.candidates(sent({ app: "notify-send", summary: "Hi" })), { themed: [], entries: [] })
assert.deepStrictEqual(Ic.candidates(sent({ app: "notify-send", appIcon: "dialog-information", summary: "Hi" })), { themed: ["dialog-information"], entries: ["dialog-information"] })

// The icon of an app installed after the shell started: Qt keeps a lookup
// that missed, so the badge also asks the app library, whose list of icon
// files is read again when the apps change. The library's own resolver runs
// here (AppLibrary.iconSource), on a stand-in for its index.
{
  const badgeSrc = fs.readFileSync(root + "/shell/plugins/notifications/AppBadge.qml", "utf8")
  const librarySrc = fs.readFileSync(root + "/shell/services/AppLibrary.qml", "utf8")
  const take = (name, code) => {
    const found = code.match(new RegExp("^( *)function " + name + "\\(.*$", "m"))
    return code.slice(found.index, code.indexOf("\n" + found[1] + "}", found.index) + found[1].length + 2)
  }
  const library = { iconIndex: {} }
  const scope = { library, root: library,
    Quickshell: { iconPath: (name) => ["existing", "application-x-executable"].includes(name) ? "image://icon/" + name : "" },
    Util: { fileUrl: (name) => "file://" + name } }
  require("vm").createContext(scope)
  require("vm").runInContext(take("entryIcon", badgeSrc) + "\n" + take("iconSource", librarySrc), scope)
  library.iconSource = scope.iconSource
  assert.strictEqual(scope.entryIcon("late"), "")
  library.iconIndex = { late: "/icons/late.png", existing: "/icons/other.png" }
  assert.strictEqual(scope.entryIcon("late"), "file:///icons/late.png", "an app installed since has its icon")
  assert.strictEqual(scope.entryIcon("existing"), "image://icon/existing", "the icon theme still comes first")
  assert.strictEqual(scope.entryIcon("missing"), "", "no icon: the badge keeps its glyph or letter, not a generic icon")
  for (const name of ["constructor", "toString", "__proto__"]) assert.strictEqual(scope.entryIcon(name), "", name)
  assert.strictEqual(scope.entryIcon("/icons/absolute.png"), "file:///icons/absolute.png")
  assert.strictEqual(scope.entryIcon(""), "")
  scope.library = {}
  assert.strictEqual(scope.entryIcon("late"), "", "a shell object with no index")
  scope.library = null
  assert.strictEqual(scope.entryIcon("late"), "", "no app library (the render tool)")
  // An icon-theme name goes the same way as a desktop entry's icon, and each
  // place a badge is drawn hands it the library.
  assert.ok(/firstOf\(want\.themed, function\(name\) \{ return badge\.entryIcon\(name\) \}\)/.test(badgeSrc))
  const read = (f) => fs.readFileSync(root + "/shell/plugins/notifications/" + f, "utf8")
  assert.ok(/library: card\.scene && card\.scene\.shell \? card\.scene\.shell\.appLibrary \|\| null : null/.test(read("NotificationCard.qml")))
  assert.ok(/library: row\.library/.test(read("NotificationRow.qml")) && /library: head\.library/.test(read("GroupHead.qml")))
  assert.strictEqual(read("PanelView.qml").split("library: root.appLibrary").length - 1, 2, "the panel's rows and group heads")
}

// ---- the popups' own rules, which are functions of Service.qml: each is
// taken out of the file by name and run on stand-ins for what it reads.
const vm = require("vm")
const serviceSrc = fs.readFileSync(root + "/shell/plugins/notifications/Service.qml", "utf8")
// A function's text: its line when the braces balance there, else up to the
// closing brace at its indent. QML's types (n: int, and what it returns) are
// dropped.
function qmlFunction(name, code) {
  const found = code.match(new RegExp("^( *)function " + name + "\\(.*$", "m"))
  assert.ok(found, "a function " + name)
  let text = found[0]
  const opens = text.split("{").length - 1
  if (!opens || opens > text.split("}").length - 1) {
    const end = code.indexOf("\n" + found[1] + "}", found.index)
    assert.ok(end >= 0, name + " closes")
    text = code.slice(found.index, end + found[1].length + 2)
  }
  return text.replace(/^( *function \w+)\(([^)]*)\)(\s*:\s*\w+)?/, (all, head, args) => head + "(" + args.replace(/\s*:\s*\w+/g, "") + ")")
}
function serviceWith(scope, ...names) {
  vm.createContext(scope)
  vm.runInContext(names.map((name) => qmlFunction(name, serviceSrc)).join("\n"), scope)
  scope.service = scope
  return scope
}

{ // Which card has its buttons out. The deck stays open a moment after the
  // pointer leaves it: the front card has them for that moment too, so its
  // bottom edge doesn't go up and come down again.
  const s = serviceWith({ pointerIn: true, keyboardMode: false }, "showActions")
  // (front, deck open, under the pointer or the keyboard)
  assert.strictEqual(s.showActions(true, false, false), true, "closed: the front card")
  assert.strictEqual(s.showActions(false, false, true), false)
  assert.strictEqual(s.showActions(true, true, false), false, "open: the card under the pointer")
  assert.strictEqual(s.showActions(false, true, true), true)
  s.pointerIn = false
  assert.strictEqual(s.showActions(true, true, false), true, "the pointer just left: the front card already")
  assert.strictEqual(s.showActions(false, true, false), false)
  s.keyboardMode = true
  assert.strictEqual(s.showActions(true, true, false), false, "the keyboard's card, wherever the pointer is")
  assert.strictEqual(s.showActions(false, true, true), true)
  const card = fs.readFileSync(root + "/shell/plugins/notifications/NotificationCard.qml", "utf8")
  assert.ok(/readonly property bool shown: card\.allDeeds\.length > 0 && card\.showActions\n/.test(card), "the card draws them when the deck says")
  assert.ok(/showActions: service\.showActions\(place\.front, expanded, hovered\)/.test(serviceSrc), "and the deck says")
}

{ // `notifications invokeAction <n>` presses a button on the newest card still
  // on screen: one on its way out (just dismissed) keeps its place in the
  // list until it is out of sight, and is passed over.
  const rows = [{ key: "gone" }, { key: "newest" }, { key: "older" }]
  const pressed = []
  const s = serviceWith({
    cards: { get count() { return rows.length }, get: (i) => rows[i] },
    leaving: { gone: "dismissed" },
    runDeed: (key, index) => { pressed.push(key + ":" + index); return index === 0 },
  }, "newestLive")
  vm.runInContext(qmlFunction("invokeAction", serviceSrc.slice(serviceSrc.indexOf('target: "notifications"')))
    .replace("function invokeAction", "function ipcInvokeAction"), s)
  assert.strictEqual(s.ipcInvokeAction(1), "ok")
  assert.strictEqual(s.ipcInvokeAction(2), "none", "a button the card doesn't have")
  assert.deepStrictEqual(pressed, ["newest:0", "newest:1"])
  s.leaving = { gone: "dismissed", newest: "expired", older: "expired" }
  assert.strictEqual(s.ipcInvokeAction(1), "none", "every card is on its way out")
  assert.strictEqual(pressed.length, 2)
}

// A state file whose write failed is written again with the next save.
// Quickshell's FileView keeps the text it was last given, written or not,
// and does nothing when handed the same text again (the stand-in below does
// the same), so the file is read back first. The retry is finished by that
// read, or by a newer write that went through meanwhile.
for (const completion of ["onLoaded", "onSaved"]) {
  const storeAll = { Security: Sec, Markup: Mk }
  vm.createContext(storeAll)
  vm.runInContext(storeSrc, storeAll)
  const historyEntries = [{ key: "pending" }]
  const written = [], warnings = []
  let held = "[]\n", diskTakes = false, reloads = 0
  const view = serviceSrc.match(/^    id: historyFile\n[^]*?^  }/m)[0]
  const handler = (name) => { const found = view.match(new RegExp("^    " + name + ": (.*)$", "m")); assert.ok(found, "historyFile has " + name); return found[1] }
  const s = serviceWith({
    Store: storeAll, historyEntries, historyLoaded: true, unsaved: { history: true }, storeReloads: {},
    console: { warn: (message) => warnings.push(message) },
    text: () => held,
    saveTimer: { running: false, start() { this.running = true } },
    historyFile: {
      setText(text) {
        if (held === text) return
        held = text
        if (diskTakes) written.push(JSON.parse(text))
      },
      reload() { reloads++ },
    },
  }, "flushStore", "flushFile", "storeSaveFailed", "storeRead", "storeResumed", "saveSoon", "loadHistory")
  s.flushStore()
  vm.runInContext("(" + handler("onSaveFailed") + ")(1)", s)
  assert.deepStrictEqual([written.length, warnings.length, s.unsaved.history], [0, 1, true], "the failed write stays unsaved, and is logged")
  s.flushStore(true)
  assert.strictEqual(reloads, 0, "nothing is started as the shell closes")
  diskTakes = true
  s.flushStore()
  assert.deepStrictEqual([reloads, written.length], [1, 0], "the file is read back before it is written again")
  s.flushStore()
  assert.strictEqual(reloads, 1, "and only once")
  held = "[]\n"
  vm.runInContext(handler(completion), s)
  assert.strictEqual(s.saveTimer.running, true, completion + " schedules the write")
  assert.deepStrictEqual(s.historyEntries, historyEntries, "reading the file back loads nothing over what is newer")
  s.flushStore()
  s.flushStore()
  assert.deepStrictEqual(written, [historyEntries], "the lost write is made, once")
  assert.strictEqual(warnings.length, 1)
}
// Each of the four state files is watched the same way.
for (const file of ["live", "history", "quiet", "senders"]) {
  const view = serviceSrc.match(new RegExp("^    id: " + file + "File\\n[^]*?^  }", "m"))[0]
  assert.ok(view.includes('onSaveFailed: function(error) { service.storeSaveFailed("' + file + '", error) }'), file + ": a failed write is noted")
  assert.ok(view.includes('service.storeResumed("' + file + '")'), file + ": a write that went through ends the retry")
  assert.ok(new RegExp('onLoaded: service\\.storeRead\\("' + file + '", ').test(view), file + ": a read back is told from the first load")
  assert.ok(serviceSrc.includes('flushFile("' + file + '", ' + file + 'File, '), file + ": written through flushFile")
}

{ // The pointer over the popups: the hover region lies over the cards, so it
  // is the one that shows the pointing hand, over a card and nowhere else.
  const region = serviceSrc.match(/^ *id: hoverArea\n[^]*?^ *cursorShape: (.*)$/m)
  assert.ok(region, "the hover region sets the cursor")
  const cursor = (containsMouse, keyboardMode, hoverKey) =>
    vm.runInNewContext(region[1], { containsMouse, service: { keyboardMode, hoverKey }, Qt: { PointingHandCursor: "hand", ArrowCursor: "arrow" } })
  assert.strictEqual(cursor(true, false, "n1"), "hand")
  assert.strictEqual(cursor(true, false, ""), "arrow", "between two cards")
  assert.strictEqual(cursor(true, true, "n1"), "arrow", "the keyboard has the cards")
  assert.strictEqual(cursor(false, false, "n1"), "arrow")
}

console.log("notifications panel model ok")
