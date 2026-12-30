// The popup cards' sizes and places (shell/plugins/notifications/Layout.js):
// how wide a card is, where the cards of a stack go when they differ in
// width, what the pointer is over, and the strips that take it. Then the
// service's part, read from Service.qml: a card's width reaches the layout as
// its height does, and the two together make one move.
// Usage: bun tests/notification-popups.js "$PWD"
const assert = require("assert")
const fs = require("fs")
const vm = require("vm")
const root = process.argv[2]
const dir = root + "/shell/plugins/notifications/"
const L = new Function(fs.readFileSync(dir + "Layout.js", "utf8").replace(/^\.(pragma|import).*$/gm, "")
  + "\nreturn { cardWidth: cardWidth, cardAt: cardAt, compute: compute, PEEK: PEEK, VISIBLE: VISIBLE }")()

// ---- how wide a card is (Layout.cardWidth)
{
  // A card's own padding and mark, its title, the line above it and what ends
  // the first line, in pixels; never narrower than 160, never wider than 380.
  const card = (over) => Object.assign({ min: 160, max: 380, edges: 30, title: 120, meta: 50, end: 26, named: false }, over)
  // One line: as wide as its words. karchy's own has the close button after
  // its title; an app's has its name and the close button on the line above.
  assert.strictEqual(L.cardWidth(card()), 30 + 120 + 26, "karchy's own: the title, then the close button")
  assert.strictEqual(L.cardWidth(card({ named: true })), 160, "an app's short title: the least width")
  assert.strictEqual(L.cardWidth(card({ named: true, title: 200 })), 230, "an app's: its title is the longer line")
  assert.strictEqual(L.cardWidth(card({ named: true, title: 60, meta: 180 })), 30 + 180 + 26, "an app's: its name is the longer line")
  assert.strictEqual(L.cardWidth(card({ title: 120.2 })), 177, "a part of a pixel is rounded up, so the words fit")
  // The bounds.
  assert.strictEqual(L.cardWidth(card({ title: 40 })), 160, "never narrower than the least width")
  assert.strictEqual(L.cardWidth(card({ title: 900 })), 380, "a title too long for one line: the full width, where it wraps")
  assert.strictEqual(L.cardWidth(card({ title: 324 })), 380)
  assert.strictEqual(L.cardWidth(card({ title: 40, min: 500 })), 380, "a least width past the full one is the full one")
  assert.strictEqual(L.cardWidth(card({ title: 40, min: undefined })), 96, "no least width given")
  // Anything more than one line keeps the full width, however short.
  for (const more of ["body", "deeds", "picture"])
    assert.strictEqual(L.cardWidth(card({ title: 40, [more]: true })), 380, "with " + more + ": the full width")
  // People's own sizes: the full width is the deck's, whatever it is set to.
  assert.strictEqual(L.cardWidth(card({ max: 560, title: 400 })), 456)
  assert.strictEqual(L.cardWidth(card({ max: 560, body: true })), 560)
}

// ---- where the cards go (Layout.compute)
const row = (key, app, extra) => Object.assign({ key, groupKey: "app:" + app }, extra || {})
const sizes = { a1: [160, 56], a2: [380, 97], a3: [380, 80], t1: [196, 38], m1: [380, 80], m2: [160, 56] }
// Newest first: an app's three (a one-line one in front), a one-line card of
// karchy's own, an app's two (a one-line one behind).
const rows = [row("a1", "signal"), row("a2", "signal"), row("a3", "signal"),
              row("t1", "toast", { groupKey: "toast:t1" }), row("m1", "mail"), row("m2", "mail")]
const lay = (opts) => L.compute(rows, Object.assign({
  gap: 6, deckGap: 12, widthOf: (key) => sizes[key][0], heightOf: (key) => sizes[key][1]
}, opts))
const widths = (layout) => rows.map((r) => layout.placements[r.key].width)

{ // Shut: every card of a stack takes the front card's width, as it takes its
  // height, so a wider one behind does not hang out of the stack.
  const shut = lay({ expanded: false })
  assert.deepStrictEqual(widths(shut), [160, 160, 160, 196, 380, 380])
  assert.strictEqual(shut.placements.a2.height, 56)
  assert.strictEqual(shut.width, 380, "the widest card drawn")
  // The strips that take the pointer: each stack as wide as its front card,
  // and the gap between two as wide as the narrower.
  assert.deepStrictEqual(shut.reach, [
    { y: 0, width: 160, height: 56 + 2 * L.PEEK },
    { y: 76, width: 160, height: 12 },
    { y: 88, width: 196, height: 38 },
    { y: 126, width: 196, height: 12 },
    { y: 138, width: 380, height: 80 + L.PEEK },
  ])
  assert.strictEqual(shut.height, 228)
  // One narrow card alone: the deck reaches no further than it.
  const alone = L.compute([rows[3]], { widthOf: () => 196, heightOf: () => 38 })
  assert.strictEqual(alone.width, 196)
  assert.deepStrictEqual(alone.reach, [{ y: 0, width: 196, height: 38 }])
  assert.deepStrictEqual(L.compute([], {}).reach, [])
  assert.strictEqual(L.compute([], {}).width, 0)
}

{ // Open: each card of the open stack at its own width; the others stay shut.
  const open = lay({ expanded: true, openDeck: "app:signal" })
  assert.deepStrictEqual(widths(open), [160, 380, 380, 196, 380, 380])
  assert.deepStrictEqual(open.reach[0], { y: 0, width: 380, height: 56 + 6 + 97 + 6 + 80 }, "one strip, as wide as its widest card")
  assert.deepStrictEqual(open.reach[1], { y: 245, width: 196, height: 12 })
  const mail = lay({ expanded: true, openDeck: "app:mail" })
  assert.deepStrictEqual(widths(mail), [160, 160, 160, 196, 380, 160])
  assert.strictEqual(mail.placements.m2.y, 138 + 80 + 6)
  // Opening a stack never puts the pointer out: the open strip covers the
  // shut one, whichever stack opens, so the deck cannot close under a still
  // pointer and open again.
  const shut = lay({ expanded: false })
  for (const [key, front, at] of [["app:signal", "a1", 0], ["toast:t1", "t1", 2], ["app:mail", "m1", 4]]) {
    const opened = lay({ expanded: true, openDeck: key })
    const was = shut.reach[at]
    const now = opened.reach.find((strip) => strip.y === opened.placements[front].y)
    assert.ok(now && now.width >= was.width && now.height >= was.height, key + " open covers " + key + " shut")
  }
  // Strips touch from the first card's top to the last one's foot.
  for (const layout of [shut, open, mail]) {
    let foot = 0
    for (const strip of layout.reach) { assert.strictEqual(strip.y, foot); foot += strip.height }
    assert.strictEqual(foot, layout.height)
  }
}

{ // More cards than are drawn: the ones out of sight keep the front's width.
  const many = ["k1", "k2", "k3", "k4", "k5"].map((key) => row(key, "chat"))
  const layout = L.compute(many, { widthOf: (key) => key === "k1" ? 200 : 380, heightOf: () => 60 })
  assert.strictEqual(layout.placements.k5.hidden, true)
  assert.strictEqual(layout.placements.k5.width, 200)
  assert.deepStrictEqual(layout.reach, [{ y: 0, width: 200, height: 60 + (L.VISIBLE - 1) * L.PEEK }])
  // A layout asked for without widths is every card at one width.
  assert.strictEqual(L.compute(many, {}).placements.k2.width, L.compute(many, {}).placements.k1.width)
}

// ---- the card under the pointer (Layout.cardAt): x in from the side the
// deck hangs from, y from its corner
{
  const open = lay({ expanded: true, openDeck: "app:signal" }).placements
  assert.strictEqual(L.cardAt(open, 100, 20, 58), "a1")
  assert.strictEqual(L.cardAt(open, 300, 20, 58), "", "beside a one-line card there is no card")
  assert.strictEqual(L.cardAt(open, 300, 80, 58), "a2")
  assert.strictEqual(L.cardAt(open, 160, 20, 58), "a1", "its edge is still the card")
  assert.strictEqual(L.cardAt(open, -1, 20, 58), "", "past the screen's side")
  assert.strictEqual(L.cardAt(open, 100, 59, 58), "", "between two cards")
  assert.strictEqual(L.cardAt(open, 190, 270, 58), "t1")
  assert.strictEqual(L.cardAt(open, 200, 270, 58), "")
  // Shut, the front card is the one found; the cards behind are as wide.
  const shut = lay({ expanded: false }).placements
  assert.strictEqual(L.cardAt(shut, 100, 20, 58), "a1")
  assert.strictEqual(L.cardAt(shut, 100, 60, 58), "a2", "the edge of the card behind, under the front one")
  assert.strictEqual(L.cardAt(shut, 100, 70, 58), "a3")
  assert.strictEqual(L.cardAt(shut, 200, 60, 58), "", "and not past the front card's width")
  // A card out of sight or on its way out is not under the pointer; one
  // with no width or height (a layout from before it was measured) is.
  assert.strictEqual(L.cardAt({ k: { y: 0, height: 60, width: 200, hidden: true } }, 10, 10, 58), "")
  assert.strictEqual(L.cardAt({ k: { y: 0, height: 60, width: 200, leaving: true } }, 10, 10, 58), "")
  assert.strictEqual(L.cardAt({ k: { y: 0 } }, 900, 50, 58), "k")
  assert.strictEqual(L.cardAt({ k: { y: 0 } }, 900, 59, 58), "")
}

// ---- the service's part (Service.qml)
const serviceSrc = fs.readFileSync(dir + "Service.qml", "utf8")
// One function of the QML, as tests/notifications-panel.js takes it.
function qmlFunction(name) {
  const found = serviceSrc.match(new RegExp("^( *)function " + name + "\\(.*$", "m"))
  assert.ok(found, "a function " + name)
  let text = found[0]
  const opens = text.split("{").length - 1
  if (!opens || opens > text.split("}").length - 1) {
    const end = serviceSrc.indexOf("\n" + found[1] + "}", found.index)
    assert.ok(end >= 0, name + " closes")
    text = serviceSrc.slice(found.index, end + found[1].length + 2)
  }
  return text
}
function serviceWith(scope) {
  vm.createContext(scope)
  vm.runInContext(["noteHeight", "noteWidth", "noteSize", "applySizes", "setSize", "commitSize"].map(qmlFunction).join("\n"), scope)
  scope.service = scope
  return scope
}
{
  const moves = []
  let later = []
  const s = serviceWith({
    heights: {}, widths: {}, pendingHeights: {}, pendingWidths: {}, arriving: "", fresh: {}, expanded: false,
    keyboardKey: "", sceneRun: { running: false },
    Qt: { callLater: (fn) => { if (later.indexOf(fn) < 0) later.push(fn) } },
    rowIndexFor: (key) => key === "closed" ? -1 : 0,
    commit: (change) => { change(); moves.push("move") },
    land: () => moves.push("jump"),
    keepSelectionInReach: () => moves.push("reach"),
  })
  const settle = () => { const run = later; later = []; run.forEach((fn) => fn()) }
  // A card measured while it is put in: its sizes are known at once, and the
  // arrival's own move takes them.
  s.arriving = "n1"
  s.noteWidth("n1", 196)
  s.noteHeight("n1", 38)
  s.arriving = ""
  assert.deepStrictEqual([s.widths.n1, s.heights.n1, later.length, moves.length], [196, 38, 0, 0])
  // Later it grows both ways (its time appears, a second line): one move.
  s.noteWidth("n1", 240)
  s.noteHeight("n1", 56)
  assert.strictEqual(s.widths.n1, 196, "not from inside the measuring")
  settle()
  assert.deepStrictEqual([s.widths.n1, s.heights.n1, moves.join()], [240, 56, "move"])
  // Measured again as it is: nothing moves.
  s.noteWidth("n1", 240.2)
  settle()
  assert.strictEqual(moves.length, 1)
  // A card that just arrived and stands still settles at once.
  s.fresh = { n1: true }
  s.noteWidth("n1", 380)
  settle()
  assert.deepStrictEqual([s.widths.n1, moves.join()], [380, "move,jump"])
  // While the cards are moving, or the deck is open, it moves with them.
  s.sceneRun.running = true
  s.noteWidth("n1", 200)
  settle()
  assert.deepStrictEqual([s.widths.n1, moves.join()], [200, "move,jump,move"])
  // A card closed since it was measured is left alone; the keyboard's card is
  // kept in reach when it changes size.
  s.noteWidth("closed", 200)
  s.keyboardKey = "n1"
  s.noteHeight("n1", 90)
  settle()
  assert.deepStrictEqual([s.widths.closed, s.heights.n1, moves.join()], [undefined, 90, "move,jump,move,move,reach"])
}

// What the layout is fed, what moves with a card, and what the surface draws.
const has = (pattern, what) => assert.ok(pattern.test(serviceSrc), what)
has(/widthOf: function\(key\) \{ return service\.widths\[key\] \|\| service\.notificationWidth \}/, "a card not measured is as wide as the deck")
has(/height: at\(key, "height"\), width: at\(key, "width"\) \}/, "a move starts from the width a card has now")
has(/height: landing \? landing\.height : 0,\n\s+width: service\.widths\[key\] \|\| \(landing \? landing\.width : service\.notificationWidth\) \}/, "an arriving card comes at the width it measured")
has(/opacity: 0, height: from\.height,\n\s+width: from\.width, z: 0,/, "a leaving card keeps its width")
has(/delete heights\[key\]\n\s+delete widths\[key\]/, "a closed card's width is forgotten")
has(/x: clipper\.fromLeft \? 0 : deck\.width - width\n/, "a card keeps to the side the deck hangs from")
has(/hangsLeft: clipper\.fromLeft\n/, "and so do its words while its width moves")
has(/drawnWidth: service\.at\(model\.key, "width"\)\n/, "the scene says how wide a card is drawn")
has(/onTargetWidthChanged: if \(surface\.showingNotifications\) service\.noteWidth\(model\.key, targetWidth\)\n/, "a card's width reaches the layout, from the display that shows the cards")
has(/service\.hoverKey = Layout\.cardAt\(service\.placements, deck\.layoutX\(x\), deck\.layoutY\(y\), /, "the card under the pointer is found by x as by y")
has(/function layoutX\(x\) \{ return clipper\.fromLeft \? x : width - x \}/, "x runs in from the deck's side")
has(/mask: Region \{ id: reachMask \}/, "the pointer's region is the strips")
has(/var x = clipper\.fromLeft \? left : left \+ deck\.width - strip\.width\n/, "each strip at the deck's side")
has(/return \(layout\.width \|\| notificationWidth\) \+ marginsFor\(name\)\[deckSide\]/, "the bar's tooltips keep clear of the cards drawn, no further")
const card = fs.readFileSync(dir + "NotificationCard.qml", "utf8")
assert.ok(/readonly property real targetWidth: Layout\.cardWidth\(\{\n\s+body: hasBody, deeds: allDeeds\.length > 0, picture: picture\.sent !== "",\n\s+named: named, min: fitMinWidth, max: cardWidth,/.test(card), "the card asks Layout how wide it is")
assert.ok(/\n  width: drawnWidth\n/.test(card) && /property real drawnWidth: targetWidth\n/.test(card), "and is drawn as wide as the scene says")
assert.ok(/id: content\n\s+x: card\.hangsLeft \? 0 : parent\.width - width\n\s+width: card\.targetWidth\n/.test(card), "its words are laid out at its own width")
// Measured from what a mark is drawn for, never from an item's `visible`,
// which an inactive display turns off.
const rule = card.slice(card.indexOf("readonly property real targetWidth"), card.indexOf("property real drawnWidth"))
assert.ok(!/\.visible/.test(rule), "the width is not measured from `visible`")

console.log("notification-popups ok")
