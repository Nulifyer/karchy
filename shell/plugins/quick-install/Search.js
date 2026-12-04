// Search for the Quick install window. Plain JavaScript so
// tools/quick-install-search-check can run it under node or bun; the window
// imports it as a QML JS resource.
//
// A search answers "which app is the thing I typed", as an app store's does
// (D-239), so what an app is counts as much as how its name is spelled, and
// of two apps that match as well the one more people chose comes first.
// Each app that matches gets a band and, inside it, a score:
//
//   exact   the name is what was typed ("zoom", "steam", "go")
//   strong  the name starts with it, or a word of the name, a keyword, the
//           heading the app is under ("Watch video"), a package or the id
//           is it (a package most: "npm" is Node.js's); or every word typed is a word of those or of the
//           description ("video editor", "watch movies"). Scored by how
//           good the match is plus the app's standing (below), so "video"
//           is VLC before Video Trimmer and "ide" the IDEs before Identity
//   weak    only the letters in order ("kdn" Kdenlive), letters scattered
//           through the text, or a word one typo away ("chorme" Chrome).
//           Shown only when nothing matches better, since among real
//           matches they are almost always chance ("rar" in RetroArch)
//
// A display language (an entry with `language`, D-345) is listed after
// every app that matches, whatever its band.
//
// Words are compared without case and a plural's s ("browsers", "fonts"). An
// app's standing is its `popularity` (tools/catalog-popularity), with a
// terminal tool's (`kind`: "terminal") counted at three tenths: pkgstats
// counts every computer a tool came along to with a distribution or a
// dotfiles set, so Lynx would rank among the browsers people choose.

function lower(value) {
  return String(value || "").toLowerCase()
}

// For each letter of a name, whether a word starts there: after a space or
// punctuation, at a digit after a letter, at a capital after a lower-case
// letter (KeePassXC: K, P, X) and at the last capital of a run before
// lower-case letters (VSCodium: V, C).
function wordStarts(name) {
  var out = []
  for (var i = 0; i < name.length; i++) {
    var c = name.charAt(i)
    var p = i > 0 ? name.charAt(i - 1) : ""
    var nx = name.charAt(i + 1)
    out.push(/[A-Za-z0-9]/.test(c) && (i === 0
      || !/[A-Za-z0-9]/.test(p)
      || (/[a-z]/.test(p) && /[A-Z]/.test(c))
      || (/[A-Z]/.test(p) && /[A-Z]/.test(c) && /[a-z]/.test(nx))
      || (/[A-Za-z]/.test(p) && /[0-9]/.test(c))))
  }
  return out
}

function range(from, count) {
  var out = []
  for (var i = 0; i < count; i++) out.push(from + i)
  return out
}

// The best placement of `q`'s letters in `name`, in order, as
// { score, positions } or null. Letters on a word start score 8, a letter
// right after the previous one 5, any letter 1; each skipped letter costs a
// little. A small dynamic program: names and queries are short.
function subsequence(name, q) {
  var text = lower(name)
  var n = text.length
  var m = q.length
  if (m === 0 || m > n) return null
  var starts = wordStarts(name)
  var NONE = -1e9
  // best[i][j]: the best score with q[0..i] placed and q[i] at j.
  var best = []
  var from = []
  for (var i = 0; i < m; i++) {
    best.push([])
    from.push([])
    for (var j = 0; j < n; j++) {
      best[i].push(NONE)
      from[i].push(-1)
      if (text.charAt(j) !== q.charAt(i)) continue
      var own = 1 + (starts[j] ? 8 : 0)
      if (i === 0) {
        best[i][j] = own - j * 0.1
        continue
      }
      for (var k = i - 1; k < j; k++) {
        if (best[i - 1][k] === NONE) continue
        var s = best[i - 1][k] + own + (k === j - 1 ? 5 : -(j - k - 1) * 0.2)
        if (s > best[i][j]) { best[i][j] = s; from[i][j] = k }
      }
    }
  }
  var end = -1
  var top = NONE
  for (var e = 0; e < n; e++) if (best[m - 1][e] > top) { top = best[m - 1][e]; end = e }
  if (end < 0) return null
  var positions = []
  for (var r = m - 1, at = end; r >= 0; r--) {
    positions.unshift(at)
    at = from[r][at]
  }
  return { score: top, positions: positions }
}

// A word as it is compared: a plural's s goes, so "browsers" is "browser"
// and "movies" "movie". Words of three letters or fewer stay ("gps", "css"),
// and so do words that end in ss or us ("chess", "status").
function stem(word) {
  if (word.length > 3 && /[^su]s$/.test(word)) return word.slice(0, -1)
  return word
}

// The words of a text: letters and digits, with "+" and "#" kept (c++, c#).
function words(text) {
  return lower(text).split(/[^a-z0-9+#]+/).filter(function(w) { return w !== "" }).map(stem)
}

// Whether `word` is one of `list` (2), starts one (1, from three letters on,
// so "rec" finds "recorder" and "r" finds only R), or neither (0).
function wordIn(list, word) {
  var best = 0
  for (var i = 0; i < list.length; i++) {
    if (list[i] === word) return 2
    if (word.length >= 3 && list[i].indexOf(word) === 0) best = 1
  }
  return best
}

// Whether two words are one typo apart: a letter added, dropped, changed,
// or two next to each other swapped. Only for words of four letters or more.
function oneTypo(a, b) {
  if (a.length < 4 || b.length < 4 || Math.abs(a.length - b.length) > 1 || a === b) return false
  var i = 0
  while (i < a.length && i < b.length && a.charAt(i) === b.charAt(i)) i++
  if (a.length === b.length) {
    if (a.slice(i + 1) === b.slice(i + 1)) return true
    return a.charAt(i) === b.charAt(i + 1) && a.charAt(i + 1) === b.charAt(i) && a.slice(i + 2) === b.slice(i + 2)
  }
  return a.length > b.length ? a.slice(i + 1) === b.slice(i) : a.slice(i) === b.slice(i + 1)
}

// The category's and heading's names of each app ("Media & creative",
// "Watch video"), by category id and heading id, from the catalog.
function placeNames(catalog) {
  var out = {}
  var cats = (catalog && catalog.categories) || []
  for (var i = 0; i < cats.length; i++) {
    out[cats[i].id] = { name: cats[i].name, groups: {} }
    var groups = cats[i].groups || []
    for (var g = 0; g < groups.length; g++) out[cats[i].id].groups[groups[g].id] = groups[g].name
  }
  return out
}

// How much an app's popularity counts in the order (see the top).
function standing(app) {
  var p = Number(app.popularity) || 0
  return app.kind === "terminal" ? p * 0.3 : p
}

function popularityScore(app) {
  return 1.5 * Math.log(1 + standing(app)) / Math.LN10
}

// How well one word of the query matches the app's words: 3 a word of its
// name or a keyword, 2 its heading, 1.5 a word of the rest
// (description, packages, id) or the start of a name word or keyword, 0.7
// the start of a word of the rest; 0 not at all.
function wordQuality(fields, word) {
  var k = wordIn(fields.keywords, word), n = wordIn(fields.name, word)
  var p = wordIn(fields.place, word), r = wordIn(fields.rest, word)
  return Math.max(k === 2 || n === 2 ? 3 : 0, p === 2 ? 2 : 0, r === 2 || k === 1 || n === 1 ? 1.5 : 0, r === 1 || p === 1 ? 0.7 : 0)
}

function fieldsOf(app, places) {
  var place = places && places[app.category]
  return {
    name: words(app.name),
    keywords: words((app.keywords || []).join(" ")),
    // The heading only: a category's name is broad ("Office & notes"), and
    // the window offers the category itself above the apps (`places`).
    place: place ? words(place.groups[app.group] || "") : [],
    rest: words([app.description, (app.packages || []).join(" "), app.id].join(" "))
  }
}

// How well `app` matches `query`: { band, score, positions } (positions are
// the letters of the name that match, to underline), or null. Bands: 3
// exact, 2 strong, 1 weak. `catalog` gives the category and heading names.
function match(app, query, catalog, places) {
  var q = lower(query).trim().replace(/\s+/g, " ")
  if (q === "") return { band: 2, score: popularityScore(app), positions: [] }
  places = places || placeNames(catalog)
  var name = String(app.name || "")
  var text = lower(name)
  var bare = function(s) { return s.replace(/[^a-z0-9+#]/g, "") }
  // The whole name is what was typed: nothing to underline.
  if (text === q || bare(text) === bare(q)) return { band: 3, score: popularityScore(app), positions: [] }

  var starts = wordStarts(name)
  var quality = 0, positions = []
  var take = function(value, marks) { if (value > quality) { quality = value; positions = marks || [] } }

  // The name: its first words ("obs" OBS Studio), its start ("fire"),
  // a later word start ("studio"), letters inside it ("fox").
  if (text.indexOf(q) === 0) {
    var whole = !/[a-z0-9]/.test(text.charAt(q.length))
    take(whole ? 4 : q.length >= 3 ? 2.5 : 1, range(0, q.length))
  }
  var at = text.indexOf(q, 1)
  while (at > 0) {
    if (starts[at]) { take(/[a-z0-9]/.test(text.charAt(at + q.length)) ? 2 : 2.5, range(at, q.length)); break }
    at = text.indexOf(q, at + 1)
  }
  if (q.length >= 3 && text.indexOf(q) > 0) take(1.5, range(text.indexOf(q), q.length))

  // A keyword that is what was typed ("adb", "ff"), or a package or the
  // id, which is more: it is what gets installed ("npm" is Node.js's).
  var asTyped = words(q).join(" ")
  var keywords = app.keywords || []
  for (var k = 0; k < keywords.length; k++)
    if (lower(keywords[k]) === q || words(keywords[k]).join(" ") === asTyped) take(3.5, [])
  var own = (app.packages || []).concat([app.id])
  for (var o = 0; o < own.length; o++) if (lower(own[o]) === q) take(4.5, [])

  // An abbreviation of the name's words ("kpx" KeePassXC, "vsc").
  var letters = q.replace(/ /g, "")
  var sub = subsequence(name, letters)
  var acronym = !!sub && letters.length >= 2
  if (sub) for (var p = 0; p < sub.positions.length; p++) if (!starts[sub.positions[p]]) acronym = false
  if (acronym) take(2.5, sub.positions)

  // Every word typed, as a word of the app ("video editor", "watch movies").
  var queryWords = words(q)
  if (queryWords.length > 0) {
    var fields = fieldsOf(app, places)
    var sum = 0, all = true
    for (var w = 0; w < queryWords.length && all; w++) {
      var one = wordQuality(fields, queryWords[w])
      if (one === 0) all = false
      sum += one
    }
    if (all) take(sum / queryWords.length, [])
  }

  if (quality > 0) return { band: 2, score: quality + popularityScore(app), positions: positions }

  // Weak: letters in order, held by word starts and runs or short.
  if (sub) {
    var tight = true
    for (var t = 0; t < sub.positions.length; t++)
      if (!starts[sub.positions[t]] && !(t > 0 && sub.positions[t] === sub.positions[t - 1] + 1)) tight = false
    if (letters.length <= 3 || tight) return { band: 1, score: 2 + sub.score / 100, positions: sub.positions }
  }
  // A word one typo away from a word of the name or a keyword.
  if (queryWords.length > 0) {
    var spelled = words(name).concat(words((app.keywords || []).join(" ")))
    var near = true
    for (var y = 0; y < queryWords.length && near; y++) {
      var hit = spelled.indexOf(queryWords[y]) >= 0
      for (var z = 0; z < spelled.length && !hit; z++) hit = oneTypo(queryWords[y], spelled[z])
      near = hit
    }
    if (near) return { band: 1, score: 1.5 + popularityScore(app) / 10, positions: [] }
  }
  // Every word somewhere in the text, or letters scattered through the name.
  var all2 = text + " " + lower([(app.keywords || []).join(" "), app.description, (app.packages || []).join(" "), app.id].join(" "))
  var parts = q.split(" ")
  var everywhere = true
  for (var e = 0; e < parts.length; e++) if (all2.indexOf(parts[e]) < 0) { everywhere = false; break }
  if (everywhere) return { band: 1, score: 1, positions: [] }
  if (sub) return { band: 1, score: 0.5, positions: sub.positions }
  return null
}

// The apps that match, best first, each as { app, positions }. Weak matches
// only when there is nothing better. `strongOnly` (for what karchy already
// has, which goes above the apps) keeps only its name, the start of it or a
// keyword that is what was typed: "video" isn't Screen recording.
function search(apps, query, catalog, strongOnly) {
  var places = placeNames(catalog)
  var found = [], top = 0
  for (var i = 0; i < apps.length; i++) {
    var m = match(apps[i], query, catalog, places)
    if (!m) continue
    found.push({ app: apps[i], band: m.band, score: m.score, positions: m.positions })
    if (m.band > top) top = m.band
  }
  if (strongOnly) found = found.filter(function(f) { return f.band === 3 || (f.band === 2 && f.score >= 3.5) })
  else if (top >= 2) found = found.filter(function(f) { return f.band >= 2 })
  found.sort(function(a, b) {
    // A display language comes after the apps, however well it matches:
    // "french" is a dictionary or a keyboard before it is karchy's language.
    if (!!a.app.language !== !!b.app.language) return a.app.language ? 1 : -1
    if (a.band !== b.band) return b.band - a.band
    if (a.score !== b.score) return b.score - a.score
    var la = String(a.app.name).length
    var lb = String(b.app.name).length
    if (la !== lb) return la - lb
    return lower(a.app.name) < lower(b.app.name) ? -1 : 1
  })
  return found.map(function(f) { return { app: f.app, positions: f.positions } })
}

// The categories and headings whose name is what was typed ("browsers",
// "watch video", "brow"), as { category, group, name, parent }: the window
// offers to go there above the apps. Categories first, then headings.
function places(catalog, query) {
  var q = lower(query).trim()
  if (q.length < 2) return []
  var queryWords = words(q)
  var named = function(name) {
    var own = words(name)
    for (var i = 0; i < queryWords.length; i++) if (own.indexOf(queryWords[i]) < 0) return false
    return queryWords.length > 0
  }
  var starts = function(name) { return q.length >= 3 && lower(name).indexOf(q) === 0 }
  var cats = (catalog && catalog.categories) || []
  var out = [], heads = []
  for (var c = 0; c < cats.length; c++) {
    if (named(cats[c].name) || starts(cats[c].name)) out.push({ category: cats[c].id, group: "", name: cats[c].name, parent: "" })
    var groups = cats[c].groups || []
    for (var g = 0; g < groups.length; g++)
      if ((queryWords.length > 1 && named(groups[g].name)) || starts(groups[g].name))
        heads.push({ category: cats[c].id, group: groups[g].id, name: groups[g].name, parent: cats[c].name })
  }
  return out.concat(heads).slice(0, 3)
}

function escapeHtml(s) {
  return String(s).replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;").replace(/"/g, "&quot;")
}

// The name as StyledText with the matched letters in bold, as a search box's
// suggestions show them (an underline in the accent read as a link).
function highlighted(name, positions) {
  var text = String(name || "")
  if (!positions || positions.length === 0) return escapeHtml(text)
  var marked = {}
  for (var i = 0; i < positions.length; i++) marked[positions[i]] = true
  var out = ""
  var open = false
  for (var j = 0; j < text.length; j++) {
    if (marked[j] && !open) { out += "<b>"; open = true }
    if (!marked[j] && open) { out += "</b>"; open = false }
    out += escapeHtml(text.charAt(j))
  }
  if (open) out += "</b>"
  return out
}

if (typeof module !== "undefined") {
  module.exports = {
    wordStarts: wordStarts,
    subsequence: subsequence,
    stem: stem,
    oneTypo: oneTypo,
    standing: standing,
    match: match,
    search: search,
    places: places,
    highlighted: highlighted
  }
}
