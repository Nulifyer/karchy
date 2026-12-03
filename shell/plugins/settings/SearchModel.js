// Settings' search (D-254): the settings people can find, from
// SearchIndex.json, and how words find them. The Settings window's search,
// the menu's search (Super+Space) and `karchy-settings-search` read the same
// index, so a word finds the same setting everywhere.
//
// An entry of the index is one row of a page, by the words on screen:
//   page   the section id (karchy-settings --sections)
//   label  the row's name exactly as the page shows it; Settings finds the
//          row on the page by it
//   under  the heading it sits under, where the page shows the label twice
//   id     what `karchy settings <page> <id>` opens it by; the label made
//          into a slug when not given
//   words  what people also call it: Windows' name, older names, the word
//          for what it does ("brightness", "hostname", "snapshot")
//   when   what the computer needs for the page to show the row ("battery",
//          ["battery", "backlight"]); the row is found only where it shows
//
// tests/settings-search.js checks that every label is on its page and that
// every row heading and switch of the pages is in the index.

function slug(value) {
  return String(value || "").toLowerCase().replace(/&/g, " and ").replace(/[^a-z0-9]+/g, "-").replace(/^-+|-+$/g, "")
}

// The index as entries with their ids, or [] when it can't be read.
function parse(raw) {
  var list
  try { list = JSON.parse(String(raw || "")) } catch (e) { return [] }
  if (!Array.isArray(list)) return []
  var out = []
  for (var i = 0; i < list.length; i++) {
    var e = list[i]
    if (!e || typeof e.page !== "string" || typeof e.label !== "string" || e.label === "") continue
    out.push({
      page: e.page,
      label: e.label,
      under: typeof e.under === "string" && e.under !== e.label ? e.under : "",
      id: typeof e.id === "string" && e.id !== "" ? e.id : slug(e.label),
      words: Array.isArray(e.words) ? e.words.map(String) : [],
      when: Array.isArray(e.when) ? e.when.map(String) : (typeof e.when === "string" && e.when !== "" ? [e.when] : []),
      order: out.length
    })
  }
  return out
}

// Whether the row shows on this computer. `hardware` is what
// `karchy-settings-search --hardware` printed, with what the shell knows
// added; a need it doesn't answer yet counts as not there.
function shows(entry, hardware) {
  for (var i = 0; i < entry.when.length; i++)
    if (!hardware || hardware[entry.when[i]] !== true) return false
  return true
}

function isWordCharacter(c) {
  return c.toLowerCase() !== c.toUpperCase() || (c >= "0" && c <= "9")
}

// Where `needle` begins a word of `text`, both lower case; -1 when no word
// starts with it. The menu's rule (MenuModel.wordStartIndex, D-136).
function wordStart(text, needle) {
  if (!needle) return -1
  for (var i = text.indexOf(needle); i >= 0; i = text.indexOf(needle, i + 1))
    if (i === 0 || !isWordCharacter(text.charAt(i - 1))) return i
  return -1
}

function terms(query) {
  return String(query || "").toLowerCase().replace(/[._-]+/g, " ").trim().split(/\s+/).filter(function(t) { return t !== "" })
}

function wordsText(entry) {
  return entry.words.join(" | ").toLowerCase().replace(/[._-]+/g, " ")
}

// A row matches when every word typed is found in it, as the menu finds a
// row: at the start of a word of its name, its heading or its page; from two
// letters on at the start of a word people also call it by; from three
// letters on inside a word of its name. `pageLabel` is the page's name
// ("Power").
function matches(entry, query, pageLabel) {
  var list = terms(query)
  if (list.length === 0) return false
  var label = entry.label.toLowerCase()
  var place = (String(pageLabel || "") + " " + entry.under).toLowerCase()
  var words = wordsText(entry)
  for (var i = 0; i < list.length; i++) {
    var t = list[i]
    if (wordStart(label, t) >= 0 || wordStart(place, t) >= 0) continue
    if (t.length >= 2 && wordStart(words, t) >= 0) continue
    if (t.length >= 3 && label.indexOf(t) >= 0) continue
    return false
  }
  return true
}

// Lower is better: the name is what was typed, then a word it is also
// called, then a name that starts with it, a later word of the name, a word
// it is also called that starts with it, then the page or heading, last the
// inside of a word of the name.
function score(entry, query, pageLabel) {
  var needle = terms(query).join(" ")
  var label = entry.label.toLowerCase().replace(/[…]/g, "")
  var words = entry.words.map(function(w) { return w.toLowerCase().replace(/[._-]+/g, " ") })
  var s = 80
  if (label === needle) s = 0
  else if (words.indexOf(needle) >= 0) s = 5
  else if (label.indexOf(needle) === 0) s = 10
  else if (wordStart(label, needle) >= 0) s = 12
  else if (words.some(function(w) { return w.indexOf(needle) === 0 })) s = 20
  else if (wordStart(words.join(" | "), needle) >= 0) s = 22
  else if (wordStart((String(pageLabel || "") + " " + entry.under).toLowerCase(), needle) >= 0) s = 30
  else if (label.indexOf(needle) >= 0) s = 40
  return s * 1000 + entry.order
}

// The settings the words find, best first. `pages` is the window's list of
// the pages this computer shows ({ id, label }): a row of a page that isn't
// there (Bluetooth without an adapter) isn't found.
function search(entries, query, pages, hardware) {
  var labels = {}
  for (var p = 0; p < pages.length; p++) labels[pages[p].id] = pages[p].label
  var found = []
  for (var i = 0; i < entries.length; i++) {
    var e = entries[i]
    if (labels[e.page] === undefined || !shows(e, hardware)) continue
    if (!matches(e, query, labels[e.page])) continue
    found.push({ entry: e, pageLabel: labels[e.page], score: score(e, query, labels[e.page]) })
  }
  found.sort(function(a, b) { return a.score - b.score })
  return found
}

// Nothing matches: the closest the words come, by dropping letters from the
// end of the last word until something is found, down to three letters
// ("brightnes", "resolutoin" finds Resolution). [] when even that finds
// nothing.
function nearest(entries, query, pages, hardware) {
  var list = terms(query)
  if (list.length === 0) return []
  var last = list[list.length - 1]
  for (var n = last.length - 1; n >= 3; n--) {
    var found = search(entries, list.slice(0, -1).concat([last.slice(0, n)]).join(" "), pages, hardware)
    if (found.length > 0) return found
  }
  // A word too many: the rest on their own.
  if (list.length > 1) return search(entries, list.slice(0, -1).join(" "), pages, hardware)
  return []
}

// The entry `karchy settings <page> <id>` names, or null.
function byId(entries, page, id) {
  for (var i = 0; i < entries.length; i++)
    if (entries[i].page === page && entries[i].id === id) return entries[i]
  return null
}

// What the menu adds to a page's search row: the names and words of the
// rows this computer shows on that page.
function pageWords(entries, page, hardware) {
  var out = []
  for (var i = 0; i < entries.length; i++) {
    var e = entries[i]
    if (e.page !== page || !shows(e, hardware)) continue
    out.push(e.label.replace(/…$/, ""))
    for (var j = 0; j < e.words.length; j++) out.push(e.words[j])
  }
  return out
}

// The row of `page` the words found best, for the menu's result (its second
// line, and the row Settings opens at), or null.
function bestOnPage(entries, page, pageLabel, query, hardware) {
  var found = search(entries.filter(function(e) { return e.page === page }), query, [{ id: page, label: pageLabel }], hardware)
  // A row found only by the page's own name is no better than the page.
  if (found.length === 0 || found[0].score >= 30000) return null
  return found[0].entry
}

if (typeof module !== "undefined" && module.exports) {
  module.exports = {
    slug: slug, parse: parse, shows: shows, matches: matches, score: score, search: search,
    nearest: nearest, byId: byId, pageWords: pageWords, bestOnPage: bestOnPage, terms: terms
  }
}
