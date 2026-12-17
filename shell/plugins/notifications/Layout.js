// Where every card sits: rows in, placements out. Cards are placed absolutely,
// so a card keeps its identity (and its animation) when the one above leaves.
.pragma library

// Collapsed geometry.
var PEEK = 10          // px each card behind the front one drops
var SHRINK = 0.035     // and the scale it loses
var VISIBLE = 3        // cards drawn before the rest just fade out
var FADE = 0.55        // opacity of the last drawn card in a collapsed deck

function groupKeyFor(row) {
  return String(row.groupKey || row.source || row.app || "?")
}

// How wide a card is. One that is a single line (a title with no text under
// it, no buttons and no picture) is as wide as its words: "Screenshot copied"
// needs no card the width of a paragraph. Never narrower than `min`, never
// wider than `max`, the width of every other card; a title too long for that
// wraps as it always did.
//   body, deeds, picture   what makes a card more than one line
//   named                  an app's card: its name, when it came and the close
//                          button are a line of their own above the title
//   edges                  the card's border, padding and mark
//   title, meta, end       the title with its marks, the line above it, and
//                          what ends the first line (the time, the close button)
function cardWidth(card) {
  var max = Number(card.max) || 0
  if (card.body || card.deeds || card.picture) return max
  var line = card.named ? Math.max(card.title, card.meta + card.end) : card.title + card.end
  var min = Math.min(Number(card.min) || 0, max)
  return Math.min(max, Math.max(min, Math.ceil(card.edges + line)))
}

// The card at a point of the deck: x runs in from the side the deck hangs
// from, y from its corner, as placements do. Beside a card narrower than the
// deck there is no card.
function cardAt(placements, x, y, heightOr) {
  for (var key in placements) {
    var place = placements[key]
    if (place.hidden || place.leaving) continue
    if (y < place.y || y > place.y + (place.height || heightOr)) continue
    if (x < 0 || (place.width !== undefined && x > place.width)) continue
    return key
  }
  return ""
}

// Rows are newest-first. Returns:
//   decks:      [{ key, rows: [row...] }] in display order, newest deck first
//   placements: { rowKey: { y, width, height, scale, opacity, z, front, hidden } }
//   height:     total height the deck area occupies
//   width:      the widest card drawn
//   reach:      [{ y, width, height }] where the deck takes the pointer, each
//               in from the side the deck hangs from: a deck's own strip, as
//               wide as its widest card drawn, and the gap to the next deck
//               as wide as the narrower of the two, so the pointer crossing
//               from one to the other stays in. An open deck's strip covers
//               its shut one, so opening a deck never puts the pointer out.
function compute(rows, opts) {
  var expanded = !!opts.expanded
  var gap = opts.gap || 6
  var deckGap = opts.deckGap || 12
  var heightOf = opts.heightOf || function() { return 76 }
  var widthOf = opts.widthOf || function() { return 380 }
  var order = [], byKey = {}
  for (var i = 0; i < rows.length; i++) {
    var key = groupKeyFor(rows[i])
    if (!byKey[key]) { byKey[key] = { key: key, rows: [] }; order.push(key) }
    byKey[key].rows.push(rows[i])
  }

  var decks = order.map(function(key) { return byKey[key] })

  var placements = {}
  var reach = []
  var y = 0

  for (var k = 0; k < decks.length; k++) {
    var items = decks[k].rows
    var open = expanded && (opts.openDeck === undefined || opts.openDeck === decks[k].key)
    var deckTop = y
    // Shut, every card takes the front card's height and width, so a taller
    // or wider one behind does not hang out of the stack.
    var frontHeight = heightOf(items[0].key)
    var frontWidth = widthOf(items[0].key)
    var deckWidth = frontWidth

    for (var r = 0; r < items.length; r++) {
      var item = items[r]
      if (open) {
        var height = heightOf(item.key)
        var width = widthOf(item.key)
        placements[item.key] = {
          y: y, scale: 1, opacity: 1, z: 1000 - r, front: r === 0,
          hidden: false, height: height, width: width
        }
        deckWidth = Math.max(deckWidth, width)
        y += height + gap
      } else {
        var drawn = r < VISIBLE
        placements[item.key] = {
          height: frontHeight,
          width: frontWidth,
          y: deckTop + r * PEEK,
          scale: Math.max(0.7, 1 - r * SHRINK),
          opacity: r === 0 ? 1 : (drawn ? (r === VISIBLE - 1 ? FADE : 0.85) : 0),
          z: 1000 - r,
          front: r === 0,
          hidden: !drawn
        }
      }
    }

    if (!open) y = deckTop + frontHeight + Math.min(items.length - 1, VISIBLE - 1) * PEEK
    else y -= gap

    if (reach.length) {
      var above = reach[reach.length - 1]
      var foot = above.y + above.height
      if (deckTop > foot) reach.push({ y: foot, width: Math.min(above.width, deckWidth), height: deckTop - foot })
    }
    reach.push({ y: deckTop, width: deckWidth, height: y - deckTop })

    if (k < decks.length - 1) y += deckGap
  }

  var widest = 0
  for (var s = 0; s < reach.length; s++) widest = Math.max(widest, reach[s].width)

  return { decks: decks, placements: placements, height: Math.max(0, y), width: widest, reach: reach }
}
