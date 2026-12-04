// The Quick install window's words and lists, from the catalog
// (default/karchy/quick-install.json) and `karchy-quick-install status`.
// Plain JavaScript: names of icons, never glyphs (docs/architecture.md, Icons).

function parse(text, fallback) {
  try {
    var value = JSON.parse(text)
    return value === null || value === undefined ? fallback : value
  } catch (e) {
    return fallback
  }
}

// The sidebar: All and Installed, then the catalog's categories in its order.
// Each category's icon is named here, where tools/icon-check can see it.
var icons = {
  popular: { iconName: "app.popular" },
  all: { iconName: "menu.apps" },
  installed: { iconName: "app.installed" },
  karchy: { iconName: "plugin" },
  browsers: { iconName: "app.browser" },
  chat: { iconName: "app.chat" },
  office: { iconName: "app.office" },
  media: { iconName: "app.media" },
  gaming: { iconName: "app.game" },
  languages: { iconName: "dev.language" },
  editors: { iconName: "app.editor" },
  devtools: { iconName: "dev.tools" },
  databases: { iconName: "dev.database" },
  cloud: { iconName: "dev.cloud" },
  ai: { iconName: "app.ai" },
  security: { iconName: "security" },
  network: { iconName: "app.sync" },
  utilities: { iconName: "app.utility" },
  fonts: { iconName: "look.font" },
  "display-languages": { iconName: "language" },
  system: { iconName: "features" }
}

// The catalog with the display languages (D-345): `karchy-quick-install
// status` lists them from the package repositories, one entry per
// karchy-lang-<code> package, and they get a category of their own after
// Fonts ("Languages" is the programming languages). With none in the
// repositories there is no such category.
var languageCategory = { id: "display-languages", name: "Display languages" }
function withLanguages(catalog, languages) {
  var packs = (languages || []).filter(function(a) { return a && a.id && a.category === languageCategory.id })
  if (!catalog || packs.length === 0) return catalog
  var cats = []
  var placed = false
  var before = catalog.categories || []
  for (var i = 0; i < before.length; i++) {
    cats.push(before[i])
    if (before[i].id === "fonts") { cats.push(languageCategory); placed = true }
  }
  if (!placed) cats.push(languageCategory)
  var out = {}
  for (var key in catalog) out[key] = catalog[key]
  out.categories = cats
  out.apps = (catalog.apps || []).concat(packs)
  return out
}

function categoryIcon(id) {
  return (icons[id] || icons.all).iconName
}

function categories(catalog, installed) {
  var apps = (catalog && catalog.apps) || []
  var counts = {}
  var installedCount = 0
  for (var i = 0; i < apps.length; i++) {
    counts[apps[i].category] = (counts[apps[i].category] || 0) + 1
    if (installed[apps[i].id] !== undefined) installedCount++
  }
  var out = [
    { id: "popular", name: "Popular", count: popularRows(catalog, apps).filter(function(r) { return !r.app.link }).length,
      iconName: categoryIcon("popular") },
    { id: "all", name: "All", count: apps.length, iconName: categoryIcon("all") },
    { id: "installed", name: "Installed", count: installedCount, iconName: categoryIcon("installed") }
  ]
  var cats = (catalog && catalog.categories) || []
  for (var j = 0; j < cats.length; j++)
    out.push({ id: cats[j].id, name: cats[j].name, count: counts[cats[j].id] || 0, iconName: categoryIcon(cats[j].id) })
  return out
}

// The apps a category shows, in the catalog's order (by name within each
// category); `rows` puts them in their order.
function inCategory(apps, category, installed) {
  if (category === "all") return apps.slice()
  return apps.filter(function(a) {
    return category === "installed" ? installed[a.id] !== undefined : a.category === category
  })
}

// A category's groups (D-158): what its apps are for, in plain words and in
// the order the window shows them. None for a category that has none, nor
// for All, Installed and Picked.
function groups(catalog, id) {
  var cats = (catalog && catalog.categories) || []
  for (var i = 0; i < cats.length; i++) if (cats[i].id === id) return cats[i].groups || []
  return []
}

// How much an app's popularity counts in the order, as in Search.js: a
// terminal tool's at three tenths, since pkgstats counts every computer a
// tool came along to with a distribution or a dotfiles set (D-239).
function standing(app) {
  var p = Number(app.popularity) || 0
  return app.kind === "terminal" ? p * 0.3 : p
}

// Apps most popular first (`popularity`, tools/catalog-popularity, by their
// standing), as an app store lists them; apps equally popular keep the
// catalog's order, which is by category and then by name.
function byPopularity(apps) {
  var indexed = apps.map(function(a, i) { return { app: a, at: i } })
  indexed.sort(function(x, y) {
    var px = standing(x.app)
    var py = standing(y.app)
    return px !== py ? py - px : x.at - y.at
  })
  return indexed.map(function(x) { return x.app })
}

// How many apps of each category Popular shows.
var POPULAR = 5

// Popular, where the window opens (D-239): each category's most popular
// apps under its name, then a row that shows all of it. karchy's own
// category shows all of its few. A row's `total` is its category's size,
// which its heading says.
function popularRows(catalog, apps) {
  var cats = (catalog && catalog.categories) || []
  var out = []
  for (var c = 0; c < cats.length; c++) {
    var own = byPopularity(apps.filter(function(a) { return a.category === cats[c].id }))
    if (own.length === 0) continue
    var shown = cats[c].id === "karchy" ? own : own.slice(0, POPULAR)
    for (var i = 0; i < shown.length; i++)
      out.push({ app: shown[i], positions: [], section: cats[c].name, total: own.length })
    if (shown.length < own.length)
      out.push({ app: linkApp("more", cats[c].id, "", "Show all " + own.length,
        "", "", cats[c].id),
        positions: [], section: cats[c].name, total: own.length })
  }
  return out
}

// A row that isn't an app (D-239): `link` says what it does. "category" and
// "heading" go to that part of the list, "more" to a whole category from
// Popular, "builtin" opens what karchy already has (`open`, a command).
function linkApp(link, category, group, name, description, iconName, key) {
  return { id: "@" + link + ":" + (key || category + "/" + group), link: link, category: category, group: group,
    name: name, description: description, iconName: iconName || categoryIcon(category) }
}

// The list a category shows, as { app, positions, section }: `section` is
// the heading a row sits under. A category with groups lists its groups in
// their order and, in each, its apps most popular first. All, Installed and
// Picked (`picked`: the picked ids) list the categories in the catalog's
// order, under their names, each most popular first. Rows that share a
// heading are always next to each other, which is what the list's headings
// need.
function rows(catalog, apps, category, installed, picked) {
  if (category === "popular") return popularRows(catalog, apps)
  var list = category === "picked"
    ? apps.filter(function(a) { return !!picked && picked[a.id] === true })
    : inCategory(apps, category, installed)
  list = byPopularity(list)
  var row = function(app, section) { return { app: app, positions: [], section: section } }
  var own = groups(catalog, category)
  if (own.length > 0) {
    var out = [], known = {}
    for (var g = 0; g < own.length; g++) {
      known[own[g].id] = true
      for (var i = 0; i < list.length; i++) if (list[i].group === own[g].id) out.push(row(list[i], own[g].name))
    }
    // tools/catalog-check keeps every app of such a category in a group; one
    // that isn't still shows, last and under no heading of its own.
    for (var j = 0; j < list.length; j++) if (!known[list[j].group]) out.push(row(list[j], "Other"))
    return out
  }
  var byCategory = category === "all" || category === "installed" || category === "picked"
  if (!byCategory) return list.map(function(a) { return row(a, "") })
  var cats = ((catalog && catalog.categories) || []).map(function(c) { return c.id })
  var place = function(a) { var at = cats.indexOf(a.category); return at < 0 ? cats.length : at }
  var ordered = list.map(function(a, i) { return { app: a, at: i } })
  ordered.sort(function(x, y) { return place(x.app) - place(y.app) || x.at - y.at })
  return ordered.map(function(x) { return row(x.app, categoryName(catalog, x.app.category)) })
}

// How many apps each heading has: { "Coding agents": 14 }. In Popular, the
// whole category's (a row's `total`); a row that isn't an app isn't one.
function sectionCounts(rows) {
  var counts = {}
  for (var i = 0; i < rows.length; i++) {
    var s = rows[i].section || ""
    if (s === "") continue
    if (rows[i].total !== undefined) counts[s] = rows[i].total
    else if (!rows[i].app.link) counts[s] = (counts[s] || 0) + 1
  }
  return counts
}

// Whether a search result is in the part of the list it is narrowed to
// (D-239): All (or Popular) is every result, Installed the installed ones,
// a category its own.
function inSearchPart(app, part, installed) {
  if (part === "all" || part === "popular" || part === "") return true
  if (part === "installed") return installed[app.id] !== undefined
  return app.category === part
}

// The rows of a search (D-239): the categories and headings named by what
// was typed (`places`, from Search.places), then what karchy already has
// (`builtins`, from Search.search over the catalog's `builtIn`), then the
// apps (`found`), each kept to the part the search is narrowed to. A search
// narrowed to a category offers none of the first two.
function searchRows(catalog, found, places, builtins, part, installed) {
  var out = []
  var everywhere = part === "all" || part === "popular" || part === ""
  if (everywhere) {
    var apps = (catalog && catalog.apps) || []
    for (var p = 0; p < places.length; p++) {
      var pl = places[p]
      var count = apps.filter(function(a) { return a.category === pl.category && (pl.group === "" || a.group === pl.group) }).length
      out.push({ app: linkApp(pl.group === "" ? "category" : "heading", pl.category, pl.group, pl.name,
        (pl.group === "" ? "Category" : "In " + pl.parent) + " · " + plural(count, "app", "apps"), ""), positions: [], section: "" })
    }
    for (var b = 0; b < builtins.length; b++) {
      var bi = builtins[b].app
      out.push({ app: { id: "@builtin:" + bi.id, link: "builtin", name: bi.name, description: bi.description,
        icon: bi.icon || "", iconName: bi.iconName || "", open: bi.open || [], openLabel: bi.openLabel || "Open" },
        positions: builtins[b].positions, section: "" })
    }
  }
  for (var i = 0; i < found.length; i++)
    if (inSearchPart(found[i].app, part, installed)) out.push({ app: found[i].app, positions: found[i].positions, section: "" })
  return out
}

// How many results each part of the list holds, for the sidebar while
// searching: { all: 12, installed: 2, browsers: 9 }.
function searchCounts(found, installed) {
  var counts = { all: found.length, popular: found.length, installed: 0 }
  for (var i = 0; i < found.length; i++) {
    var a = found[i].app
    counts[a.category] = (counts[a.category] || 0) + 1
    if (installed[a.id] !== undefined) counts.installed++
  }
  return counts
}

function categoryName(catalog, id) {
  if (id === "popular") return "Popular"
  if (id === "all") return "All"
  if (id === "installed") return "Installed"
  if (id === "picked") return "Picked"
  var cats = (catalog && catalog.categories) || []
  for (var i = 0; i < cats.length; i++) if (cats[i].id === id) return cats[i].name
  return id
}

function find(apps, id) {
  for (var i = 0; i < apps.length; i++) if (apps[i].id === id) return apps[i]
  return null
}

// --------------------------------------------------------------- wording

function list(words) {
  if (words.length <= 1) return words.join("")
  return words.slice(0, -1).join(", ") + " and " + words[words.length - 1]
}

function capitalized(s) {
  return s.charAt(0).toUpperCase() + s.slice(1)
}

// A karchy entry is a feature (repository packages, set up by karchy's
// script) or one of karchy's add-on packages (D-106), released in [karchy].
// "arch" names the packages' origin, not where pacman takes them from: on
// karchy most come from CachyOS's rebuilds (cachyos-extra-v3 and the like),
// so the wording stays neutral until `info` names the repository.
function sourceText(source, feature) {
  switch (source) {
    case "arch": return "from the package repositories"
    case "cachyos": return "from CachyOS's repository"
    case "omarchy": return "from Omarchy's repository"
    case "aur": return "from the AUR: built on this computer from a community-maintained script"
    case "karchy": return feature ? "from the package repositories, set up by karchy" : "from karchy's repository"
    default: return ""
  }
}

// "firefox from the cachyos-extra-v3 repository", once `karchy-quick-install info` has named
// the repository pacman installs it from (`info.repo`); that is known for the
// first package only, so a list of several keeps the general wording.
function installsText(app, info) {
  var packages = app.packages || []
  // An AUR app that also brings repository packages: say which are which.
  if (app.source === "aur" && packages.length > 1) {
    var built = app.aur || packages.slice(0, 1)
    var rest = packages.filter(function(p) { return built.indexOf(p) < 0 })
    return built.join(", ") + " from the AUR (built on this computer from a community-maintained script)"
      + (rest.length > 0 ? ", with " + rest.join(", ") + " " + sourceText("arch", false) : "")
  }
  var pkgs = packages.join(", ")
  var repo = info && typeof info === "object" ? String(info.repo || "") : ""
  var from = repo !== "" && packages.length === 1 && app.source !== "aur" && !app.feature
    ? "from the " + repo + " repository"
    : sourceText(app.source, !!app.feature)
  return from === "" ? pkgs : pkgs + " " + from
}

// What else installing does, as sentences. `multilibOn`: Arch's 32-bit
// repository is already on, so turning it on isn't news. `held`: the groups
// that amount to root and that this person, a standard user, isn't in yet
// (D-204): the install gives them too, and an administrator approves that.
function setupLines(app, multilibOn, held) {
  var setup = app.setup || {}
  var lines = []
  if (app.multilib && !multilibOn)
    lines.push("Turns on Arch's 32-bit repository ([multilib]) and updates the system in the same step.")
  if (setup.gpu32) lines.push("Adds the 32-bit graphics driver for this computer's graphics card.")
  var clauses = []
  var services = setup.services || []
  if (services.length > 0) clauses.push("turns on " + list(services))
  var userServices = setup.userServices || []
  if (userServices.length > 0) clauses.push("turns on " + list(userServices) + " for you")
  var declared = setup.groups || []
  var full = declared.filter(function(g) { return (held || []).indexOf(g) >= 0 })
  var groups = declared
  if (groups.length > 0)
    clauses.push("adds you to the " + list(groups) + " group" + (groups.length > 1 ? "s" : "") + " (from your next sign-in)")
  var modules = setup.modules || []
  if (modules.length > 0)
    clauses.push("loads the " + list(modules) + " kernel module" + (modules.length > 1 ? "s" : ""))
  if (clauses.length > 0) lines.push(capitalized(list(clauses)) + ".")
  if (full.length > 0)
    lines.push("Being in the " + list(full) + " group" + (full.length > 1 ? "s" : "")
      + " gives you full control of this computer, so an administrator has to approve it.")
  var run = setup.run || []
  for (var i = 0; i < run.length; i++) lines.push("Runs " + run[i] + " as you.")
  return lines
}

// An installed app is everyone's, but its groups, Podman's ID ranges and its
// user services are each person's (D-204). `need` is the app's entry in
// `karchy-quick-install status`'s setup: what the person signed in lacks.
function needsSetup(need) {
  if (!need) return false
  return (need.groups || []).length > 0 || need.ranges === true || (need.userServices || []).length > 0
}

// The details' "For you" line: what is missing, or that a group waits for
// the next sign-in. Nothing when the app is set up.
function accessText(app, need) {
  if (!need) return ""
  if (needsSetup(need)) {
    var parts = []
    var groups = need.groups || []
    if (groups.length > 0) {
      parts.push(app.name + " needs you in the " + list(groups) + " group" + (groups.length > 1 ? "s" : "") + ".")
      if (need.fullControl) parts.push("That gives you full control of this computer, so an administrator has to approve it.")
    }
    if (need.ranges) parts.push(app.name + " needs ID ranges for your containers.")
    var units = need.userServices || []
    if (units.length > 0) parts.push(capitalized(list(units)) + (units.length > 1 ? " aren't" : " isn't") + " turned on for you.")
    return "Not set up for you. " + parts.join(" ")
  }
  return need.signIn ? "Sign out and back in to finish: your new group applies from your next sign-in." : ""
}

// Asked before the password prompt when a standard user wants a group that
// amounts to root (D-200 (11)). `you` is status's { name, fullName }.
function fullControlText(you, need) {
  var who = you ? String(you.fullName || you.name || "") : ""
  var groups = (need && need.groups) || []
  return "Adding " + (who || "this account") + " to " + list(groups) + " gives them full control of this computer. An administrator has to approve it."
}

// The groups that amount to root which installing these apps in the window
// would give a standard user (`held`: those they aren't in yet). Not empty:
// the install asks first, with fullControlText, and is approved in the prompt
// that says so. An app the terminal installs isn't counted: there sudo asks.
function fullControlGroups(apps, ids, held) {
  var out = []
  for (var i = 0; i < apps.length; i++) {
    var app = apps[i]
    if (ids.indexOf(app.id) < 0 || app.source === "aur" || app.feature) continue
    var groups = (app.setup && app.setup.groups) || []
    for (var j = 0; j < groups.length; j++)
      if ((held || []).indexOf(groups[j]) >= 0 && out.indexOf(groups[j]) < 0) out.push(groups[j])
  }
  return out
}

// The Size line, from `karchy-quick-install info`: for an app that isn't
// installed, everything pacman would add for it ("412 MB download, 1.9 GB
// installed, 37 packages with what it needs"); for an installed one, what its
// own packages take. An AUR app's figure covers only what comes from the
// repositories. `multilibPending`: the app needs Arch's 32-bit repository
// and it is still off.
// The app's version, licence and website for its details (D-239), as
// { label, value, link } rows: what `karchy-quick-install info` read from
// pacman or the AUR. A long list of licences (QEMU has 20) names three.
function aboutRows(info) {
  if (!info || typeof info !== "object") return []
  var out = []
  if (info.version) out.push({ label: "Version", value: String(info.version), link: "" })
  var licences = String(info.licence || "").split(/\s{2,}/).filter(function(l) { return l.trim() !== "" })
  if (licences.length > 3) out.push({ label: "Licence", value: licences.slice(0, 3).join(", ") + " and " + (licences.length - 3) + " more", link: "" })
  else if (licences.length > 0) out.push({ label: "Licence", value: licences.join(", "), link: "" })
  var site = String(info.website || "")
  if (/^https?:\/\//.test(site)) out.push({ label: "Website", value: site.replace(/^https?:\/\//, "").replace(/\/$/, ""), link: site })
  return out
}

function sizeText(info, aur, multilibPending) {
  if (!info) return ""
  var parts = []
  if (info.download) parts.push(info.download + " download")
  if (info.installed) parts.push(info.installed + " installed")
  // An app that needs Arch's 32-bit repository, while that is off: pacman
  // can't say yet what the install comes to.
  var later = "counted once Arch's 32-bit repository is on, which installing turns on"
  if (parts.length === 0) return multilibPending ? capitalized(later) + "." : ""
  if (info.alone)
    return parts.join(", ") + " for " + info.alone + " alone" + (multilibPending ? "; the 32-bit packages it needs are " + later : "")
  if (info.count > 1) parts.push(info.count + " packages with what it needs")
  var text = parts.join(", ")
  if (aur) text += " from the repositories; the AUR build comes on top"
  return text
}

// The theme colors a letter tile (an app without an icon) may take, by the
// names themes give them in colors.toml, then the terminal's numbers.
var tileHues = [["red", "color1"], ["yellow", "color3"], ["green", "color2"], ["cyan", "color6"], ["blue", "color4"], ["magenta", "color5"]]

// The same hue for the same name every time: its palette keys, best first.
function tileKeys(name) {
  var s = String(name || "")
  var h = 0
  for (var i = 0; i < s.length; i++) h = (h * 31 + s.charCodeAt(i)) % 9973
  return tileHues[h % tileHues.length]
}

if (typeof module !== "undefined") {
  module.exports = {
    withLanguages: withLanguages,
    categories: categories,
    groups: groups,
    inCategory: inCategory,
    rows: rows,
    aboutRows: aboutRows,
    popularRows: popularRows,
    standing: standing,
    sectionCounts: sectionCounts,
    searchRows: searchRows,
    searchCounts: searchCounts,
    inSearchPart: inSearchPart,
    installsText: installsText,
    needsSetup: needsSetup,
    accessText: accessText,
    fullControlText: fullControlText,
    fullControlGroups: fullControlGroups,
    progressText: progressText,
    runText: runText,
    selectionText: selectionText,
    setupLines: setupLines,
    sizeText: sizeText,
    tileKeys: tileKeys
  }
}

// "Firefox", "Firefox and mpv", "Firefox, mpv and GIMP".
function namesText(names) {
  var n = (names || []).length
  if (n === 0) return ""
  if (n === 1) return names[0]
  return names.slice(0, n - 1).join(", ") + " and " + names[n - 1]
}

function plural(n, one, many) {
  return n + " " + (n === 1 ? one : many)
}

// One app's line in the list while it installs or after (D-109).
function progressText(p, verb) {
  // "Set up for me" (D-204). A new group applies from the next sign-in.
  if (verb === "setup") {
    switch (p.state) {
      case "queued": return "Waiting…"
      case "working": return "Setting up…"
      case "done": return p.reason === "signin" ? "Set up for you. Sign out and back in to use it." : "Set up for you"
      case "cancelled": return "Not set up" + (p.reason ? ": " + p.reason : "")
      case "failed": return "Failed: " + (p.reason || "see the log")
    }
    return ""
  }
  switch (p.state) {
    case "queued": return "Waiting…"
    case "working": return verb === "remove" ? "Removing…" : "Installing…"
    case "done": return verb === "remove" ? "Removed" : "Installed"
    case "terminal": return "Continues in a terminal" + (verb === "remove" ? "" : ": it builds from the AUR or runs karchy's setup there")
    // Stopped by the person (the password prompt closed) or in the terminal,
    // which showed why: said plainly, not as an error.
    case "cancelled": return (verb === "remove" ? "Not removed" : "Not installed") + (p.reason ? ": " + p.reason : "")
    // karchy-quick-install found the computer offline before the password.
    case "failed": return p.reason === "offline" ? "Not installed: this computer is offline" : "Failed: " + (p.reason || "see the log")
  }
  return ""
}

// Updates' words for an offline computer (karchy update's check_message).
var OFFLINE = "Couldn't reach the package repositories: this computer is offline. Connect to a network and try again."

// The last install or removal in a sentence, for the bar under the list:
// `entries` are its apps as { name, state }. "Hyperfine installed.",
// "2 installed and 1 failed. The log has every step.", "Nothing was changed."
function runText(entries, verb) {
  var n = { done: 0, failed: 0, cancelled: 0, terminal: 0 }
  for (var i = 0; i < entries.length; i++) if (n[entries[i].state] !== undefined) n[entries[i].state]++
  var total = n.done + n.failed + n.cancelled + n.terminal
  if (total === 0) return ""
  var did = verb === "remove" ? "removed" : verb === "setup" ? "set up for you" : "installed"
  if (n.cancelled === total) return "Nothing was changed."
  if (entries.every(function(e) { return e.state === "failed" && e.reason === "offline" })) return OFFLINE
  var one = entries.length === 1 ? entries[0].name : ""
  var parts = []
  if (n.done > 0) parts.push((one || n.done) + " " + did)
  if (n.failed > 0) parts.push((one || n.failed) + " failed")
  if (n.terminal > 0) parts.push((one || n.terminal) + (one || n.terminal === 1 ? " continues" : " continue") + " in a terminal")
  if (n.cancelled > 0) parts.push(n.cancelled + " not " + did)
  return capitalized(list(parts)) + "." + (n.failed > 0 ? " The log has every step." : "")
}

// The selection bar's words. While a run is on: what it does to which apps
// (`names`), and that the password prompt comes first until it was answered
// (`awaitingPassword`).
function selectionText(count, inTerminal, applying, verb, lastRun, names, awaitingPassword) {
  if (applying) {
    var n = (names || []).length
    var what = n === 1 ? names[0] : n > 1 ? plural(n, "app", "apps") : ""
    var doing = (verb === "remove" ? "Removing" : verb === "setup" ? "Setting up" : "Installing") + (what ? " " + what : "")
      + (verb === "setup" ? " for you" : "") + "…"
    return awaitingPassword ? doing + " The password prompt comes first." : doing
  }
  if (count === 0) return lastRun || ""
  var text = plural(count, "app", "apps") + " picked."
  if (inTerminal > 0) text += " " + inTerminal + " " + (inTerminal === 1 ? "opens" : "open") + " in a terminal."
  return text
}

