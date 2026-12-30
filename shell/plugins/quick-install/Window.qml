import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import QtQuick
import QtQuick.Controls
import QtQuick.Effects
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Model.js" as Model
import "Search.js" as Search

// The Quick install window (D-70): common apps and karchy's optional
// features from default/karchy/quick-install.json, by category or searched
// like fzf, each installed, opened or removed in one step. A normal
// application window like Settings and Containers.
//
// Open it with `karchy quick-install [search]`, `karchy quick-install
// window @<category>` or Packages › Quick install in the menu; the summon
// payload takes optional `query` and `category`. Install and remove run
// `karchy-quick-install` in a floating terminal, so pacman's questions,
// paru's build and the password prompt are visible; the command asks this
// window to read the status again when it is done (`karchy-shell -q
// karchy.quick-install refresh`), and so does the terminal closing.
//
// Layout: a sidebar of categories with counts, Popular, All and Installed
// first; then the search field, the list and the keys. The window opens on
// Popular (D-239): each category's most popular apps and a row that shows
// all of it. A category lists its apps under headings that say what they
// are for (D-158: "Coding agents", "Chat apps"), most popular first under
// each (D-237); All and Installed use the categories' names; search results
// are ranked and have none. While searching, the sidebar counts the results
// in each part and a click narrows them to it (D-239). The heading of the rows in view
// stays at the top of the list. The focused row opens in place to say what
// it installs and from where, its size, what else it sets up, and Remove for
// an installed app, confirmed with Cancel focused.
//
// An installed app that isn't set up for the person signed in (its group,
// Podman's ID ranges or its user service is the installer's alone) has "Set
// up for me" where Open would be, and a "For you" line in its details
// (D-204). A group that amounts to root is said plainly to a standard user
// before the password prompt, which says it again; the same when a standard
// user installs such an app, where the one approval covers the app and the
// group.
//
// Keyboard: typing goes to the search, which spans every category; Up/Down
// (and j/k outside the search field) move through the list, from row to row
// across the headings; Enter installs
// or opens the focused app, or installs the picked apps when some are
// picked (D-151); Space picks it, except in the middle of typing
// a search, where it is a space, and on a button, which it presses as
// everywhere (`spacePicks`, D-178); Ctrl+Space picks from anywhere; Tab
// walks the search, the category list (one stop, j/k or the arrows to
// choose), the focused row's buttons and the bar under the list (Install N
// apps for what was picked); Escape clears the search, then closes.
//
// The right button on an app opens a menu of what its row offers (Model.js,
// appMenu), as do the menu key and Shift+F10: on the row's button, and in the
// search once Up/Down have moved the highlight.
//
// Narrow (a tile beside other windows, under Style.spacing.windowNarrow): the
// categories go behind the menu button of a SidebarSwitcher, with the
// window's name beside it (the list's heading names the category and its
// count), at the same place in the Tab order;
// the button opens them as a pane over the list, and while that is open the
// window's own keys (typing to search, Space, Ctrl+F) wait. Enter there
// chooses a category and goes on to the focused row's buttons, as Enter in
// the sidebar does. A row says an app with an Open button is
// installed with the check alone, and the focused row shows its whole name;
// the bar's buttons go under its sentence.
Item {
  id: root

  property var shell: null
  property var manifest: null
  property bool opened: false
  property string karchyPath: Quickshell.env("KARCHY_PATH")

  // The catalog file, and with the display languages `status` lists (D-345).
  property var baseCatalog: ({ categories: [], apps: [] })
  property var languages: []
  readonly property var catalog: Model.withLanguages(baseCatalog, languages)
  property bool catalogFailed: false
  // id -> desktop file ("" when it has no window), for what is installed.
  property var installed: ({})
  // What installed apps still need for the person signed in (D-204): id ->
  // { groups, fullControl, ranges, userServices, signIn }, and who that is.
  property var needs: ({})
  property var you: ({})
  // The groups that amount to root which this person, a standard user,
  // isn't in: installing an app that gives one asks first.
  property var heldGroups: []
  property bool statusLoaded: false
  // `karchy-quick-install status` gave no answer: nothing is shown as
  // installed, and the header says so.
  property bool statusFailed: false
  property string category: "popular"
  property string query: ""
  // While searching, the part of the list the results are narrowed to: all
  // of it, Installed or a category (D-239). Each new search starts at all.
  property string searchIn: "all"
  property string currentId: ""
  // id -> `karchy-quick-install info` answer, or "loading".
  property var infos: ({})
  // The app whose install or removal runs in the terminal. One at a time:
  // pacman holds one lock, so the other Install and Remove buttons wait.
  // Picked apps (D-109): id -> true. Install or remove them in one go; a
  // failed one stays picked, so trying again is one click.
  property var selected: ({})
  // What `karchy-quick-install apply` reported: id -> { state, reason }, with
  // state queued, working, done, failed, cancelled (the password prompt was
  // closed) or terminal (AUR apps and karchy's features, which continue in a
  // terminal).
  property var progress: ({})
  // The ids of the last install or removal, for the bar's sentence about it.
  property var lastRun: []
  readonly property string lastRunText: Model.runText(root.lastRun.map(function(id) {
    var app = Model.find(root.apps, id)
    var p = root.progress[id]
    return { name: app ? app.name : id, state: p ? p.state : "", reason: p ? p.reason : "" }
  }), root.applyVerb)
  property bool applying: false
  property string applyVerb: ""
  // The run's password was given: the root helper's first line came. Until
  // then the bar says the prompt comes first.
  property bool applyAuthorized: false
  // The shell keeps the plugin loaded while a run is on (D-192): closing the
  // window leaves `apply` running with this window's state, its user-level
  // setup and its refresh still to come, and opening it again shows the run.
  readonly property bool actionRunning: applying
  readonly property var lastRunNames: root.lastRun.map(function(id) {
    var app = Model.find(root.apps, id)
    return app ? app.name : id
  })
  // Apps of the run wait for the password prompt: queued, and the helper
  // hasn't spoken yet (the terminal's apps and refusals are never queued).
  readonly property bool awaitingPassword: root.applying && !root.applyAuthorized
    && root.lastRun.some(function(id) { return !!root.progress[id] && root.progress[id].state === "queued" })
  // The running install is the picked apps' (the bar's button spins for it),
  // not one row's.
  property bool applyingPicked: false
  // How many apps the bar's Install button is for: the picked ones, and
  // through its own run the number it started with (they leave the selection
  // as they finish, and a busy button keeps its size).
  readonly property int pickedToInstall: applyingPicked ? lastRun.length : selectedToInstall.length
  property string logPath: ""
  property bool multilibOn: false
  property var pendingRemove: null
  // The app whose "Set up for me" waits for the warning to be answered.
  property var pendingSetup: null
  // The install that waits for the same warning: { ids, picked, text }.
  property var pendingInstall: null

  readonly property var apps: catalog.apps || []
  readonly property bool searching: query.trim() !== ""
  // Space picks the highlighted app (D-109) wherever it can't be part of a
  // search: outside the search field, in an empty one, and once the arrows
  // have moved the highlight (`browsing`, until the text is edited again).
  // So "visual studio" types as it reads, and Down, Space, Down, Space picks
  // two results.
  //
  // A button that has the keyboard is pressed by Space, as by Enter, on
  // every desktop, and so here (D-178): the menu button of a narrow window,
  // the buttons of the bar under the list, a row's Remove. The one button
  // Space doesn't press is the highlighted row's Install or Open
  // (`standsForRow`): the keyboard rests on it while Up and Down move
  // through the list, so it is the row there. Space ticks the row's box, as
  // in any list with checkboxes, and Enter runs the button. Ctrl+Space picks
  // from anywhere.
  property bool browsing: false
  property bool searchFocused: true
  readonly property bool spaceOnButton: frame.focusedItem instanceof Button && frame.focusedItem.visible
    && frame.focusedItem.standsForRow !== true
  readonly property bool spacePicks: searchFocused ? !searching || browsing : !spaceOnButton
  readonly property var categoryRows: Model.categories(catalog, installed)
  // The part of the list in view: the category, or what a search is
  // narrowed to.
  readonly property string part: searching ? searchIn : category
  readonly property var found: searching ? Search.search(apps, query, catalog) : []
  readonly property var searchCounts: Model.searchCounts(found, installed)
  // Each row is { app, positions, section }. A category lists its apps under
  // headings that say what they are for (D-158); All, Installed and Picked
  // under the categories' names; search results are ranked, so they have
  // none, and start with the categories and headings named by the search
  // and what karchy already has (D-239). A row that isn't an app has
  // `app.link` (Model.linkApp).
  readonly property var results: searching
    ? Model.searchRows(catalog, found, Search.places(catalog, query), Search.search(catalog.builtIn || [], query, catalog, true),
        searchIn, installed)
    : Model.rows(catalog, apps, category, installed, category === "picked" ? root.selected : null)
  readonly property var sectionCounts: Model.sectionCounts(results)
  readonly property int currentIndex: {
    for (var i = 0; i < results.length; i++) if (results[i].app.id === currentId) return i
    return -1
  }
  readonly property var current: currentIndex >= 0 ? results[currentIndex].app : null
  readonly property int installedCount: Object.keys(installed).length
  // Under the window's name, in the sidebar and at the top of its pane.
  readonly property string countsText: Commons.I18n.tn("quickInstall.appsCount", root.apps.length).arg(Commons.I18n.formatNumber(root.apps.length)) + " · "
    + (root.statusFailed ? Commons.I18n.t("quickInstall.installedUnknown") : root.statusLoaded
      ? Commons.I18n.tn("quickInstall.installedCount", root.installedCount).arg(Commons.I18n.formatNumber(root.installedCount)) : Commons.I18n.t("quickInstall.readingLower"))

  // The window is too narrow for the categories beside the list.
  readonly property bool narrow: window.width < Style.spacing.windowNarrow
  // The categories change form with the keyboard in them (the window was
  // tiled, or floated again): the keyboard goes to the form that is there.
  onNarrowChanged: {
    if (!root.opened) return
    var focused = frame.Window.activeFocusItem
    if (switcher.hasKeyboard) { Qt.callLater(function() { root.focusCategories(Qt.OtherFocusReason) }); return }
    for (var p = focused; p; p = p.parent)
      if (p === categoryList || p === switcher) { Qt.callLater(function() { root.focusCategories(Qt.OtherFocusReason) }); return }
  }

  // The keyboard on the categories: the sidebar's list, or the menu button
  // that stands for it in a narrow window.
  function focusCategories(reason) {
    if (root.narrow) switcher.takeFocus()
    else categoryList.forceActiveFocus(reason)
  }

  function open(payloadJson) {
    var payload = Model.parse(payloadJson || "{}", {})
    if (payload.category) {
      // The first summon can come before the catalog has loaded, when no
      // category is known yet; the catalog's onLoaded checks it then.
      var catalogLoaded = (root.catalog.categories || []).length > 0
      root.category = !catalogLoaded || root.knownCategory(String(payload.category)) ? String(payload.category) : "all"
      searchField.text = ""
    }
    if (payload.query !== undefined && String(payload.query) !== "") {
      searchField.text = String(payload.query)
      root.searchIn = "all"
    }
    root.currentId = ""
    root.pickFirst()
    root.opened = true
    root.refresh()
    if (window.visible) Qt.callLater(function() { searchField.forceActiveFocus() })
  }

  function close() {
    // shell.hide() calls back into close(); stop the second time round.
    if (!root.opened) return
    root.opened = false
    root.pendingRemove = null
    root.pendingSetup = null
    root.pendingInstall = null
    if (root.shell && root.manifest) root.shell.hide(root.manifest.id)
  }

  function refresh() {
    statusProc.request()
    pacmanConf.reload()
  }

  function knownCategory(id) {
    if (id === "popular" || id === "all" || id === "installed" || id === "picked") return true
    // The display languages come with the status (D-345): known until it says.
    if (id === Model.languageCategory.id && !root.statusLoaded) return true
    var cats = root.catalog.categories || []
    for (var i = 0; i < cats.length; i++) if (cats[i].id === id) return true
    return false
  }

  // `karchy-quick-install` calls this when its install or removal is done,
  // before the terminal waits for a key, so the row and the other buttons
  // don't wait for the terminal to close.
  // The terminal that took the AUR apps and features says "terminal" when it
  // is through with them all: a status read after that is the last word.
  function finished(what) {
    if (String(what || "") === "terminal") settleProc.request()
    else root.refresh()
  }

  // Whether the window is up to show a result (karchy-quick-install's window_open).
  function isOpen() { return root.opened }

  function takeStatus(text, terminalEnded) {
    var data = Model.parse(text, null)
    root.statusFailed = !data
    var before = Object.keys(root.installed).sort().join(" ")
    root.installed = data ? (data.installed || {}) : {}
    root.languages = data ? (data.languages || []) : []
    root.needs = data ? (data.setup || {}) : {}
    root.you = data ? (data.you || {}) : {}
    root.heldGroups = data && data.you
      ? (data.fullControl || []).filter(function(g) { return (data.you.groups || []).indexOf(g) < 0 }) : []
    // Sizes say what installing would add, or what is installed: read again
    // once something was installed or removed.
    if (before !== Object.keys(root.installed).sort().join(" ")) {
      root.infos = ({})
      infoTimer.restart()
    }
    root.statusLoaded = true
    // Opened at the display languages and the repositories have none.
    if (!root.knownCategory(root.category)) root.category = "all"
    if (data) root.settleTerminal(terminalEnded)
  }

  // An app handed to the terminal is done once the status shows it; what the
  // status doesn't show once the terminal is through didn't happen.
  function settleTerminal(terminalEnded) {
    var next = Object.assign({}, root.progress), changed = false
    for (var id in next) {
      var p = next[id]
      if (p.state !== "terminal") continue
      var there = root.installed[id] !== undefined
      if (there === (p.verb === "install")) next[id] = { state: "done", reason: "", verb: p.verb }
      else if (terminalEnded) next[id] = { state: "cancelled", reason: Commons.I18n.t("quickInstall.terminalShowedWhy"), verb: p.verb }
      else continue
      changed = true
    }
    if (changed) root.progress = next
  }

  function isBusy(id) {
    var p = root.progress[id]
    return !!p && (p.state === "queued" || p.state === "working")
  }

  function isSelected(id) {
    return root.selected[id] === true
  }

  function toggleSelected(app) {
    if (!app || app.link || root.applying || app.required) return
    var next = Object.assign({}, root.selected)
    if (next[app.id]) delete next[app.id]
    else next[app.id] = true
    root.selected = next
  }

  function clearSelected() {
    root.selected = ({})
  }

  readonly property var selectedApps: root.apps.filter(function(a) { return root.selected[a.id] === true })
  readonly property var selectedToInstall: root.selectedApps.filter(function(a) { return !root.isInstalled(a) })
  readonly property var selectedToRemove: root.selectedApps.filter(function(a) { return root.isInstalled(a) && !a.required })
  readonly property int selectedInTerminal: root.selectedToInstall.filter(function(a) { return a.source === "aur" || !!a.feature }).length

  // Installs or removes the apps in one run of `karchy-quick-install apply`,
  // which reports each one's progress here, line by line.
  function applyIds(verb, ids) {
    if (root.applying || ids.length === 0) return
    var next = Object.assign({}, root.progress)
    ids.forEach(function(id) { next[id] = { state: "queued", reason: "", verb: verb } })
    root.progress = next
    root.lastRun = ids.slice()
    root.applying = true
    root.applyVerb = verb
    root.applyAuthorized = false
    applyComponent.createObject(root, {
      command: ["karchy-quick-install", "apply", verb].concat(ids)
    }).running = true
  }

  function applyLine(line) {
    var m = String(line).match(/^(\S+)(?: (\S+))?(?: (.*))?$/)
    if (!m) return
    if (m[1] === "log") { root.logPath = m[2] || ""; return }
    if (m[1] === "finished") return
    if (["queued", "working", "done", "failed", "cancelled", "terminal"].indexOf(m[1]) < 0 || !m[2]) return
    // Only the root helper says queued or working, so the password was given.
    if (m[1] === "queued" || m[1] === "working") root.applyAuthorized = true
    var next = Object.assign({}, root.progress)
    next[m[2]] = { state: m[1], reason: m[3] || "", verb: root.applyVerb }
    root.progress = next
    // Done (or handed to the terminal) leaves the selection; a failure stays.
    if ((m[1] === "done" || m[1] === "terminal") && root.selected[m[2]]) {
      var sel = Object.assign({}, root.selected)
      delete sel[m[2]]
      root.selected = sel
    }
  }

  function installSelected() {
    if (root.applying || root.selectedToInstall.length === 0) return
    root.install(root.selectedToInstall.map(function(a) { return a.id }), true)
  }

  // Installs these apps. When that gives anyone, administrator or not, a
  // group that amounts to root (Docker, a virtual-machine app), it is said plainly
  // first, as for "Set up for me"; the administrator's one approval then
  // covers the app and the group, in the prompt that says it again (D-204).
  function install(ids, picked) {
    if (root.applying || ids.length === 0) return
    var groups = Model.fullControlGroups(root.apps, ids, root.heldGroups)
    if (groups.length > 0) {
      root.pendingInstall = { ids: ids, picked: picked, text: Model.fullControlText(root.you, { groups: groups }) }
      return
    }
    root.applyIds("install", ids)
    if (picked) root.applyingPicked = true
  }

  function showLog() {
    if (root.logPath !== "") Quickshell.execDetached(["xdg-terminal-exec", "--app-id=org.karchy.terminal", "less", "+G", root.logPath])
  }

  // The first row becomes the focused one when the list changes under it.
  function pickFirst() {
    if (root.currentIndex >= 0) return
    root.currentId = root.results.length > 0 ? root.results[0].app.id : ""
  }

  function select(id) {
    root.currentId = id
  }

  function step(dy) {
    var list = root.results
    if (list.length === 0) return
    var i = root.currentIndex
    i = i < 0 ? 0 : Math.max(0, Math.min(list.length - 1, i + dy))
    root.currentId = list[i].app.id
  }

  // A category from the sidebar. While searching it narrows the results to
  // that part (D-239), and Popular, which a search has no part of, ends the
  // search; otherwise it is the list.
  function setCategory(id) {
    root.browsing = false
    root.currentId = ""
    if (root.searching && id !== "popular" && id !== "picked") {
      root.searchIn = id
    } else {
      root.category = id
      searchField.text = ""
    }
    root.pickFirst()
  }

  function stepCategory(dy) {
    var rows = root.categoryRows
    var i = 0
    for (var j = 0; j < rows.length; j++) if (rows[j].id === root.part) i = j
    i = Math.max(0, Math.min(rows.length - 1, i + dy))
    // A search skips Popular, which would end it.
    if (root.searching && rows[i].id === "popular") i = Math.min(rows.length - 1, i + 1)
    root.setCategory(rows[i].id)
  }

  // A row that isn't an app (D-239): a category or heading goes there, the
  // last row of a category in Popular shows all of it, and what karchy
  // already has opens.
  function follow(app) {
    if (!app || !app.link) return
    if (app.link === "builtin") {
      if ((app.open || []).length > 0) Quickshell.execDetached(app.open)
      return
    }
    root.setCategory(app.category)
    if (app.link === "heading") {
      var rows = root.results
      for (var i = 0; i < rows.length; i++)
        if (rows[i].app.group === app.group) { root.currentId = rows[i].app.id; break }
    }
  }

  function isInstalled(app) {
    return !!app && root.installed[app.id] !== undefined
  }

  // Enter in the search or the list: with apps picked to install, install
  // those (D-151); otherwise open the focused app, or install it.
  function activate(app) {
    if (app && app.link) { root.follow(app); return }
    if (root.selectedToInstall.length > 0) {
      if (!root.applying && root.statusLoaded) root.installSelected()
      return
    }
    // Until status answers, an installed app would look installable.
    if (!app || root.isBusy(app.id) || !root.statusLoaded) return
    if (root.isInstalled(app)) {
      if (root.needsSetup(app)) root.setUp(app)
      else if (root.installed[app.id] !== "") root.openApp(app)
    } else if (!root.applying) {
      root.run(app, "install")
    }
  }

  // Installed, but not set up for the person signed in: its group, Podman's
  // ranges or its user service is missing for them.
  function needsSetup(app) {
    return root.isInstalled(app) && Model.needsSetup(root.needs[app.id])
  }

  // "Set up for me". A group that amounts to root is said plainly first; the password prompt says it again to whoever approves.
  function setUp(app) {
    if (!app || root.applying) return
    var need = root.needs[app.id]
    if (need && need.fullControl) root.pendingSetup = { id: app.id, text: Model.fullControlText(root.you, need) }
    else root.applyIds("setup", [app.id])
  }

  function openApp(app) {
    Quickshell.execDetached(["karchy-quick-install", "open", app.id])
  }

  function run(app, action) {
    if (action === "install") root.install([app.id], false)
    else root.applyIds(action, [app.id])
  }

  function askRemove(app) {
    if (!app || root.applying) return
    root.pendingRemove = { ids: [app.id], names: [app.name] }
  }

  function askRemoveSelected() {
    var apps = root.selectedToRemove
    if (apps.length === 0 || root.applying) return
    root.pendingRemove = { ids: apps.map(function(a) { return a.id }), names: apps.map(function(a) { return a.name }) }
  }

  // What an app row's button does.
  function act(app) {
    if (app.link) root.follow(app)
    else if (root.needsSetup(app)) root.setUp(app)
    else if (root.isInstalled(app)) root.openApp(app)
    else root.run(app, "install")
  }

  // An app's menu, at a point of `item`. The row is marked while it is open
  // (`menuApp`), not highlighted: that opens it in place, and the list would
  // move under the menu.
  property string menuApp: ""
  function openAppMenu(app, item, x, y) {
    if (app.link) return
    root.menuApp = app.id
    var row = { installed: root.isInstalled(app), hasWindow: root.installed[app.id] !== undefined && root.installed[app.id] !== "",
      needsSetup: root.needsSetup(app), picked: root.isSelected(app.id), busy: root.isBusy(app.id), applying: root.applying, loaded: root.statusLoaded }
    // The keys are the highlighted row's, and Enter installs the picked apps
    // when there are some (`activate`).
    var here = root.currentId === app.id
    var enter = here && root.selectedToInstall.length === 0 ? "Enter" : ""
    menu.openAt(item, x, y, Util.menuEntries(Model.appMenu(app, row), function(entry) {
      switch (entry.id) {
        case "install": return { label: Commons.I18n.t("quickInstall.install"), icon: "ui.download", keys: enter, run: function() { if (!root.applying) root.act(app) } }
        case "open": return { label: Commons.I18n.t("common.open"), icon: "ui.open-external", keys: enter, run: function() { root.openApp(app) } }
        case "setup": return { label: Commons.I18n.t("quickInstall.setUpForMe"), icon: "settings", keys: enter, run: function() { root.setUp(app) } }
        case "pick": return { label: Commons.I18n.t("quickInstall.select"), checked: entry.checked, keys: here ? "Space" : "", run: function() { root.toggleSelected(app) } }
        case "remove": return { label: Commons.I18n.t("quickInstall.uninstallMore"), icon: "ui.delete", destructive: true, run: function() { root.askRemove(app) } }
      }
    }))
  }
  // The highlighted app's, for the keyboard.
  function openCurrentMenu() {
    InputMode.keyPressed()
    var row = appList.itemAtIndex(root.currentIndex)
    if (row) root.openAppMenu(row.app, row, Style.size(40), Math.min(row.height, Style.size(56)))
  }

  onResultsChanged: root.pickFirst()
  onCurrentIdChanged: infoTimer.restart()

  // ---------------------------------------------------------------- data

  FileView {
    id: catalogFile
    path: root.karchyPath + "/default/karchy/quick-install.json"
    watchChanges: true
    onFileChanged: reload()
    onLoadFailed: root.catalogFailed = true
    onLoaded: {
      root.baseCatalog = Model.parse(text(), { categories: [], apps: [] })
      root.catalogFailed = (root.baseCatalog.apps || []).length === 0
      if (!root.knownCategory(root.category)) root.category = "all"
      root.pickFirst()
    }
  }

  // Whether Arch's 32-bit repository is on already, for the setup text.
  FileView {
    id: pacmanConf
    path: "/etc/pacman.conf"
    onLoaded: root.multilibOn = /^\[multilib\]/m.test(text())
  }

  Query {
    id: statusProc
    command: ["karchy-quick-install", "status"]
    onResult: function(text) { root.takeStatus(text, false) }
  }

  // Asked for only when the terminal is through, so its answer is from after.
  Query {
    id: settleProc
    command: ["karchy-quick-install", "status"]
    onResult: function(text) { root.takeStatus(text, true) }
  }

  // One per install or removal. A terminal it opens for AUR apps and
  // features runs on its own (setsid), so this ends when the window's part
  // is done. Closing the window leaves it running: the plugin stays loaded
  // until it ends (`actionRunning`).
  Component {
    id: applyComponent
    Process {
      id: applyProc
      stdout: SplitParser { onRead: function(line) { root.applyLine(line) } }
      onExited: {
        root.applying = false
        root.applyingPicked = false
        // A run that ended without a word for an app leaves nothing hanging.
        var next = Object.assign({}, root.progress), changed = false
        for (var id in next) {
          if (next[id].state === "queued" || next[id].state === "working") {
            next[id] = { state: "failed", reason: Commons.I18n.t("quickInstall.stoppedBefore"), verb: next[id].verb }
            changed = true
          }
        }
        if (changed) root.progress = next
        // Closed before the run ended: its result goes where the person is,
        // with the way back to the window. A closed password prompt changed
        // nothing and needs no word.
        var said = root.lastRunText
        if (!root.opened && said !== "" && said !== Model.nothingChanged())
          Quickshell.execDetached(["karchy-notification-send", "-g", "quick-install", Commons.I18n.t("quickInstall.title"), said,
            "--action", Commons.I18n.t("quickInstall.openQuickInstall"), "karchy-quick-install", "window"])
        root.refresh()
        applyProc.destroy()
      }
    }
  }

  // Sizes for the focused row, read once it has stayed focused a moment.
  Timer {
    id: infoTimer
    interval: 150
    onTriggered: {
      var app = root.current
      if (!app || app.link || root.infos[app.id] !== undefined) return
      // Not for a feature's script. An AUR app gets its version, licence
      // and website, and sizes when part of it comes from the repositories.
      if (app.feature) return
      var next = Object.assign({}, root.infos)
      next[app.id] = "loading"
      root.infos = next
      infoComponent.createObject(root, { appId: app.id }).running = true
    }
  }

  Component {
    id: infoComponent
    Process {
      id: infoProc
      property string appId: ""
      command: ["karchy-quick-install", "info", appId]
      stdout: StdioCollector { id: infoOut; waitForEnd: true }
      onExited: {
        var next = Object.assign({}, root.infos)
        next[infoProc.appId] = Model.parse(infoOut.text, {})
        root.infos = next
        infoProc.destroy()
      }
    }
  }

  ShellIpc {
    target: "karchy.quick-install"
    function refresh(): void { root.refresh() }
  }

  // --------------------------------------------------------------- window

  // The shell brings the window to the front by this title when it is asked
  // for while open (shell.qml, summon), and Hyprland's rules match it.
  readonly property string windowTitle: "Quick install" // i18n: ignore (Hyprland's rules match it)

  // On a floating workspace the window opens at its own size (D-175).
  OwnSize {
    title: root.windowTitle
    active: root.opened
    width: window.implicitWidth
    height: window.implicitHeight
  }

  FloatingWindow {
    id: window
    visible: root.opened
    title: root.windowTitle
    color: Commons.Color.background
    // Fit the screen it opens on: 1000×740 where there is room, less where not.
    readonly property var fitScreen: Hyprland.focusedMonitor && Hyprland.focusedMonitor.lastIpcObject
      ? Hyprland.focusedMonitor.lastIpcObject : null
    readonly property real screenWidth: fitScreen ? fitScreen.width / fitScreen.scale : 1280
    readonly property real screenHeight: fitScreen ? fitScreen.height / fitScreen.scale : 800
    implicitWidth: Math.round(Math.min(Style.size(1000), screenWidth * 0.85))
    // 740 shows every category without scrolling the sidebar.
    implicitHeight: Math.round(Math.min(Style.size(740), screenHeight * 0.85))

    onVisibleChanged: {
      if (!visible && root.opened) root.close()
      if (visible) Qt.callLater(function() { searchField.forceActiveFocus() })
    }

    // None of these while the categories' pane is open over the list: its
    // keys are its own, and Space there chooses a category.
    Shortcut {
      sequence: "Ctrl+F"
      enabled: root.opened && !confirmDialog.opened && !switcher.popupOpen
      onActivated: searchField.forceActiveFocus(Qt.ShortcutFocusReason)
    }
    // Picking (`spacePicks`). Ctrl+Space from anywhere. The search field
    // handles its own Space, as a text field keeps plain keys from
    // shortcuts; on the highlighted row's Install or Open and on the
    // category list the shortcut takes it. On any other button it is off,
    // and the button gets its Space.
    Shortcut {
      sequence: "Ctrl+Space"
      enabled: root.opened && !confirmDialog.opened && !switcher.popupOpen
      onActivated: root.toggleSelected(root.current)
    }
    Shortcut {
      sequence: "Space"
      enabled: root.opened && !confirmDialog.opened && !root.searchFocused && root.spacePicks && !switcher.popupOpen
      onActivated: root.toggleSelected(root.current)
    }
    // The search field's own menu key is its text menu (Ui/TextMenu), until
    // Up/Down have moved the highlight: then the key is for the app.
    Shortcut {
      sequences: ["Menu", "Shift+F10"]
      enabled: root.opened && !confirmDialog.opened && root.searchFocused && root.browsing && !switcher.popupOpen
      onActivated: root.openCurrentMenu()
    }
    Shortcut {
      sequence: "F5"
      enabled: root.opened
      onActivated: root.refresh()
    }

    GridLayout {
      id: frame
      anchors.fill: parent
      // The categories beside the list, or over it in a narrow window.
      columns: root.narrow ? 1 : 2
      columnSpacing: 0
      rowSpacing: 0

      // A focused button that goes away (Remove after a removal, a row that
      // leaves the list) would leave the keyboard nowhere: back to the search.
      // So would one that is hidden while it has the keyboard (Clear, once
      // nothing is picked): the keyboard doesn't leave a hidden item by
      // itself, and its Space and Enter would go on pressing it unseen.
      readonly property Item focusedItem: frame.Window.activeFocusItem
      readonly property bool focusedItemHidden: focusedItem !== null && !focusedItem.visible
      function keepKeyboard() {
        if (!root.opened || confirmDialog.opened) return
        var item = frame.Window.activeFocusItem
        if (!item || item === frame.Window.contentItem || !item.visible) searchField.forceActiveFocus()
      }
      onFocusedItemChanged: Qt.callLater(keepKeyboard)
      onFocusedItemHiddenChanged: if (focusedItemHidden) Qt.callLater(keepKeyboard)

      // Keys the focused control leaves unhandled end up here: Escape
      // clears the search, then closes; typing goes to the search.
      Keys.onPressed: function(event) {
        if (event.key === Qt.Key_Escape) {
          if (searchField.text !== "") {
            searchField.text = ""
            searchField.forceActiveFocus()
          } else {
            root.close()
          }
          event.accepted = true
          return
        }
        if (event.text.length === 1 && event.text >= " " && event.text !== "\x7f"
            && !(event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier))) {
          searchField.forceActiveFocus(Qt.ShortcutFocusReason)
          searchField.insert(searchField.cursorPosition, event.text)
          event.accepted = true
        }
      }

      // ---------- Sidebar ----------
      Rectangle {
        visible: !root.narrow
        Layout.fillHeight: true
        Layout.preferredWidth: Style.size(250)
        color: Util.alpha(Commons.Color.foreground, Style.opacity.faint)

        ColumnLayout {
          anchors.fill: parent
          anchors.margins: Style.spacing.panelPadding
          spacing: Style.spacing.lg

          // The window's name, quieter than the list beside it.
          ColumnLayout {
            Layout.fillWidth: true
            Layout.minimumHeight: searchField.implicitHeight
            spacing: Style.spacing.xxs
            Text {
              text: Commons.I18n.t("quickInstall.title")
              color: Commons.Color.textSecondary
              font.family: Style.font.family
              font.pixelSize: Style.font.title
              font.bold: true
            }
            Text {
              Layout.fillWidth: true
              visible: root.statusFailed
              text: Commons.I18n.t("quickInstall.statusUnread")
              color: Commons.Color.textSecondary
              font.family: Style.font.family
              font.pixelSize: Style.font.bodySmall
              elide: Text.ElideRight
            }
          }

          // One Tab stop; j/k or the arrows choose a category.
          Item {
            id: categoryList
            Layout.fillWidth: true
            Layout.fillHeight: true
            activeFocusOnTab: true
            Accessible.role: Accessible.List
            Accessible.name: Commons.I18n.t("quickInstall.categories")

            Keys.onPressed: function(event) {
              if (event.key === Qt.Key_Down || event.text === "j") { root.stepCategory(1); event.accepted = true }
              else if (event.key === Qt.Key_Up || event.text === "k") { root.stepCategory(-1); event.accepted = true }
              else if (event.key === Qt.Key_Home) { root.stepCategory(-1000); event.accepted = true }
              else if (event.key === Qt.Key_End) { root.stepCategory(1000); event.accepted = true }
              else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) { root.focusActions(true); event.accepted = true }
              else if (event.key === Qt.Key_Tab) { root.focusActions(true); event.accepted = true }
              else if (event.key === Qt.Key_Backtab) { searchField.forceActiveFocus(Qt.BacktabFocusReason); event.accepted = true }
            }

            Flickable {
              id: categoryFlick
              WheelScroll {}
              anchors.fill: parent
              clip: true
              contentHeight: categoryColumn.implicitHeight
              boundsBehavior: Flickable.StopAtBounds
              // On a low screen the list is longer than the window: the bar
              // says there is more, with room beside the counts.
              readonly property bool scrolls: contentHeight > height
              ScrollBar.vertical: ListScrollBar {}

              // The chosen category in view: after a click or a key, and
              // when the window opens at one (`window @system`), which is
              // before the rows exist.
              function reveal() {
                var rows = root.categoryRows
                for (var i = 0; i < rows.length; i++) {
                  if (rows[i].id !== root.part) continue
                  var item = categoryRepeater.itemAt(i)
                  if (!item) return
                  if (item.y < contentY) contentY = item.y
                  else if (item.y + item.height > contentY + height)
                    contentY = Math.min(item.y + item.height, contentHeight) - height
                  return
                }
              }
              onHeightChanged: Qt.callLater(reveal)
              onContentHeightChanged: Qt.callLater(reveal)
              Connections {
                target: root
                function onPartChanged() { Qt.callLater(categoryFlick.reveal) }
              }

              Column {
                id: categoryColumn
                width: categoryFlick.width - (categoryFlick.scrolls ? Style.spacing.md : 0)
                spacing: Style.spacing.xxs

                Repeater {
                  id: categoryRepeater
                  model: root.categoryRows
                  delegate: Item {
                    id: categoryRow
                    required property var modelData
                    required property int index
                    readonly property bool chosen: root.part === modelData.id
                    // While searching, how many results each part holds;
                    // Popular has none, and choosing it ends the search.
                    readonly property string countText: root.searching
                      ? (modelData.id === "popular" ? "" : String(root.searchCounts[modelData.id] || 0))
                      : modelData.id === "installed" && !root.statusLoaded ? "…" : String(modelData.count)
                    width: categoryColumn.width
                    height: categoryButton.implicitHeight + (index === 2 ? Style.spacing.lg * 2 + Style.spacing.hairline : 0)

                    Button {
                      id: categoryButton
                      width: parent.width
                      leftAlign: true
                      iconText: Icons.glyph(categoryRow.modelData.iconName)
                      text: categoryRow.modelData.name
                      selected: categoryRow.chosen
                      hasCursor: categoryList.activeFocus && root.part === categoryRow.modelData.id
                      onClicked: {
                        root.setCategory(categoryRow.modelData.id)
                        categoryList.forceActiveFocus(Qt.MouseFocusReason)
                      }

                      Text {
                        id: count
                        anchors.right: parent.right
                        anchors.rightMargin: Style.spacing.controlPaddingX
                        anchors.verticalCenter: parent.verticalCenter
                        text: categoryRow.countText
                        color: categoryRow.chosen ? Commons.Color.focus : Commons.Color.textSecondary
                        font.family: Style.font.family
                        font.pixelSize: Style.font.bodySmall
                        font.features: { "tnum": 1 }
                      }
                    }

                    // Popular, All and Installed apart from the categories.
                    PanelSeparator {
                      visible: categoryRow.index === 2
                      anchors.left: parent.left
                      anchors.right: parent.right
                      anchors.bottom: parent.bottom
                      anchors.bottomMargin: Style.spacing.lg
                    }
                  }
                }
              }
            }
          }
        }
      }

      // The same categories for a narrow window, behind its menu button.
      // Tab goes on to the focused row's buttons and Shift+Tab back to the
      // search, as from the list.
      SidebarSwitcher {
        id: switcher
        visible: root.narrow
        Layout.fillWidth: true
        title: Commons.I18n.t("quickInstall.title")
        status: root.countsText
        value: root.part
        // The sidebar says this under the window's name.
        note: root.statusFailed ? Commons.I18n.t("quickInstall.statusUnread") : ""
        options: root.categoryRows.map(function(row, i) {
          return {
            value: row.id,
            label: row.name,
            icon: Icons.glyph(row.iconName),
            detail: root.searching ? (row.id === "popular" ? "" : String(root.searchCounts[row.id] || 0))
              : row.id === "installed" && !root.statusLoaded ? "…" : String(row.count),
            // Popular, All and Installed apart from the categories.
            separator: i === 3
          }
        })
        onChanged: function(value) { root.setCategory(value) }
        // A category chosen with Enter goes on to its first app's buttons,
        // as Enter in the sidebar's list does; one chosen with the pointer
        // leaves the keyboard where the window keeps it, in the search.
        focusPage: function(reason) {
          if (reason === Qt.MouseFocusReason) searchField.forceActiveFocus(reason)
          else root.focusActions(true)
        }
        onTabbed: function(event) {
          if (event.key === Qt.Key_Tab) root.focusActions(true)
          else searchField.forceActiveFocus(Qt.BacktabFocusReason)
          event.accepted = true
        }
      }

      // ---------- Page ----------
      ColumnLayout {
        Layout.fillWidth: true
        Layout.fillHeight: true
        Layout.margins: Style.spacing.panelPadding
        Layout.leftMargin: root.narrow ? Style.spacing.panelPadding : Style.spacing.panelPadding * 1.5
        spacing: Style.spacing.lg

        RowLayout {
          Layout.fillWidth: true
          spacing: Style.spacing.lg

          TextField {
            id: searchField
            Layout.fillWidth: true
            placeholderText: Commons.I18n.tn("quickInstall.searchApps", root.apps.length).arg(Commons.I18n.formatNumber(root.apps.length))
            onTextChanged: {
              if (root.query.trim() === "" && text.trim() !== "") root.searchIn = "all"
              root.query = text
              root.browsing = false
              root.currentId = ""
              root.pickFirst()
            }
            onActiveFocusChanged: root.searchFocused = activeFocus
            // Moving the text cursor is editing again.
            onCursorPositionChanged: root.browsing = false
            function browse(dy) {
              root.step(dy)
              root.browsing = true
            }
            Keys.onUpPressed: browse(-1)
            Keys.onDownPressed: browse(1)
            Keys.onPressed: function(event) {
              if (event.key === Qt.Key_PageDown) { browse(8); event.accepted = true }
              else if (event.key === Qt.Key_PageUp) { browse(-8); event.accepted = true }
              else if (event.key === Qt.Key_Tab) { root.focusCategories(Qt.TabFocusReason); event.accepted = true }
              else if (event.key === Qt.Key_Backtab) { if (!root.focusBar(false)) root.focusActions(false); event.accepted = true }
              else if (event.key === Qt.Key_Space && root.spacePicks
                       && !(event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier))) {
                root.toggleSelected(root.current)
                event.accepted = true
              }
            }
            onAccepted: root.activate(root.current)
          }
        }

        PanelSectionHeader {
          Layout.fillWidth: true
          Layout.topMargin: Style.spacing.sm
          text: (root.searching ? (root.searchIn === "all" ? Commons.I18n.t("quickInstall.allResults") : Commons.I18n.t("quickInstall.resultsIn").arg(Model.categoryName(root.catalog, root.searchIn)))
            : Model.categoryName(root.catalog, root.category))
            + " · " + (root.searching ? Commons.I18n.formatNumber(root.results.length)
              : root.category === "popular" ? Model.appsText(root.results.filter(function(r) { return !r.app.link }).length)
              : Commons.I18n.formatNumber(root.results.length))
        }

        ListView {
          id: appList
          WheelScroll {}
          Layout.fillWidth: true
          Layout.fillHeight: true
          clip: true
          spacing: Style.spacing.md
          boundsBehavior: Flickable.StopAtBounds
          model: root.results
          cacheBuffer: Style.size(400)
          ScrollBar.vertical: ListScrollBar {}

          // Row buttons hand Up/Down and j/k to the list; the keyboard stays
          // on the focused row's first button, where Space is the window's
          // shortcut above and picks the row (`standsForRow`).
          Keys.onPressed: function(event) {
            if (Util.opensMenu(event)) {
              root.openCurrentMenu()
              event.accepted = true
              return
            }
            var dy = event.key === Qt.Key_Down || event.text === "j" ? 1
              : event.key === Qt.Key_Up || event.text === "k" ? -1
              : event.key === Qt.Key_PageDown ? 8 : event.key === Qt.Key_PageUp ? -8 : 0
            if (dy === 0) return
            root.step(dy)
            Qt.callLater(function() { root.focusActions(true) })
            event.accepted = true
          }

          delegate: AppRow {}

          // The headings are the list's sections, not rows: Up and Down step
          // over them, and the row numbers stay those of `results`. The
          // heading of the rows in view stays at the top of the list.
          section.property: "section"
          section.criteria: ViewSection.FullString
          section.labelPositioning: ViewSection.InlineLabels | ViewSection.CurrentLabelAtStart
          section.delegate: GroupHeading {}

          // The focused row in view, clear of the heading that stays at the
          // top: a row moved to from below would otherwise stop under it.
          function reveal(i) {
            positionViewAtIndex(i, ListView.Contain)
            var rows = root.results
            if (i < 0 || i >= rows.length || rows[i].section === "") return
            var item = itemAtIndex(i)
            if (!item) return
            var top = item.y - headingHeight(rows[i].section === rows[0].section)
            if (contentY > top) contentY = top
          }

          // A heading's height: room above it (less at the top of the list),
          // its line, and a little below.
          readonly property real headingLine: headingMetrics.height
          function headingHeight(first) {
            return (first ? 0 : Style.spacing.lg) + headingLine + Style.spacing.md
          }
          FontMetrics {
            id: headingMetrics
            font.family: Style.font.family
            font.pixelSize: Style.font.subtitle
            font.bold: true
          }

          Connections {
            target: root
            function onCurrentIndexChanged() {
              var i = root.currentIndex
              if (i >= 0) Qt.callLater(function() { appList.reveal(i) })
            }
          }

          // The focused row opens in place and gets taller: at once for what
          // it installs, again when its size has been read. While it is on
          // screen, all of it stays there, up to the heading at the top.
          function follow(item) {
            if (item.y < contentY || item.y >= contentY + height) return
            var over = item.y + item.height - (contentY + height)
            var room = item.y - contentY - (root.results.length > 0 && root.results[0].section !== "" ? headingHeight(false) : 0)
            if (over > 0 && room > 0) contentY += Math.min(over, room)
          }

          EmptyState {
            visible: root.apps.length === 0 && root.catalogFailed
            anchors.centerIn: parent
            width: parent.width
            centered: true
            iconName: "quick-install"
            title: Commons.I18n.t("quickInstall.listUnread")
            body: Commons.I18n.t("quickInstall.listShouldBe").arg(catalogFile.path)
          }

          EmptyState {
            visible: root.results.length === 0 && catalogFile.loaded && !root.catalogFailed
            anchors.centerIn: parent
            width: parent.width
            centered: true
            // The Installed list is empty until what is installed has been
            // read, and stays so when that couldn't be.
            busy: !root.searching && root.category === "installed" && !root.statusLoaded
            iconName: root.searching ? "quick-install" : Model.categoryIcon(root.category)
            title: root.searching ? Commons.I18n.t("quickInstall.noMatch").arg(root.query.trim())
              : root.category === "installed" ? (!root.statusLoaded ? Commons.I18n.t("quickInstall.readingInstalled")
                : root.statusFailed ? Commons.I18n.t("quickInstall.statusUnreadTitle") : Commons.I18n.t("quickInstall.noneInstalled"))
              : Commons.I18n.t("quickInstall.categoryEmpty")
            body: root.searching ? (root.searchIn !== "all" ? Commons.I18n.t("quickInstall.chooseAll")
              : Commons.I18n.t("quickInstall.anyPackage")) : ""
            actionText: root.searching && root.searchIn === "all" ? Commons.I18n.t("quickInstall.installPackage") : ""
            onAction: Quickshell.execDetached(["xdg-terminal-exec", "--app-id=org.karchy.terminal", "karchy-pkg-install", root.query.trim()])
          }
        }

        // The picked apps and what to do with them (D-109).
        BorderSurface {
          Layout.fillWidth: true
          visible: root.selectedApps.length > 0 || root.logPath !== ""
          implicitHeight: selectionRow.implicitHeight + Style.spacing.md * 2
          radius: Style.radius.surface
          color: Style.selectedFill
          borderSpec: Border.flat(Style.normalBorderColor, Style.border.control)

          // The sentence, then its buttons: beside it, or under it in a
          // narrow window, on as many lines as they need.
          GridLayout {
            id: selectionRow
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: Style.spacing.md
            anchors.leftMargin: Style.spacing.rowPaddingX
            columns: root.narrow ? 1 : 2
            columnSpacing: Style.spacing.lg
            rowSpacing: Style.spacing.md

            Text {
              Layout.fillWidth: true
              textFormat: Text.PlainText
              text: Model.selectionText(root.selectedApps.length, root.selectedInTerminal, root.applying, root.applyVerb, root.lastRunText,
                root.lastRunNames, root.awaitingPassword)
              color: Commons.Color.foreground
              font.family: Style.font.family
              font.pixelSize: Style.font.body
              wrapMode: Text.Wrap
            }
            // Tab stops after the focused row's buttons, so what was picked
            // with Space can be installed without the mouse. Beside the
            // sentence the buttons keep to one line, as wide as they are; a
            // Flow can't say that width itself.
            Flow {
              id: barButtonsFlow
              Layout.fillWidth: root.narrow
              Layout.preferredWidth: root.narrow ? -1 : oneLine
              readonly property real oneLine: {
                var w = 0, n = 0
                for (var i = 0; i < children.length; i++)
                  if (children[i].visible) { w += children[i].implicitWidth; n++ }
                return w + Math.max(0, n - 1) * spacing
              }
              spacing: Style.spacing.lg
              Button {
                id: logButton
                visible: root.logPath !== ""
                focusable: true
                bordered: true
                text: Commons.I18n.t("quickInstall.showLog")
                Keys.onTabPressed: function(event) { root.tabFromBar(logButton, event) }
                Keys.onBacktabPressed: function(event) { root.tabFromBar(logButton, event) }
                onClicked: root.showLog()
              }
              Button {
                id: reviewButton
                visible: root.selectedApps.length > 0 && root.category !== "picked"
                focusable: true
                bordered: true
                text: Commons.I18n.t("quickInstall.review")
                Keys.onTabPressed: function(event) { root.tabFromBar(reviewButton, event) }
                Keys.onBacktabPressed: function(event) { root.tabFromBar(reviewButton, event) }
                onClicked: root.setCategory("picked")
              }
              Button {
                id: clearButton
                visible: root.selectedApps.length > 0
                enabled: !root.applying
                focusable: true
                bordered: true
                text: Commons.I18n.t("quickInstall.clear")
                Keys.onTabPressed: function(event) { root.tabFromBar(clearButton, event) }
                Keys.onBacktabPressed: function(event) { root.tabFromBar(clearButton, event) }
                onClicked: root.clearSelected()
              }
              Button {
                id: removePickedButton
                visible: root.selectedToRemove.length > 0
                enabled: !root.applying
                focusable: true
                bordered: true
                variant: "destructive"
                text: Commons.I18n.t("quickInstall.removeCount").arg(Commons.I18n.formatNumber(root.selectedToRemove.length))
                Keys.onTabPressed: function(event) { root.tabFromBar(removePickedButton, event) }
                Keys.onBacktabPressed: function(event) { root.tabFromBar(removePickedButton, event) }
                onClicked: root.askRemoveSelected()
              }
              Button {
                id: installPickedButton
                // Kept while its run goes on, though the apps leave the
                // selection as they finish.
                visible: root.selectedToInstall.length > 0 || busy
                enabled: !root.applying || busy
                focusable: true
                busy: root.applyingPicked
                bordered: true
                variant: "primary"
                text: Commons.I18n.t("quickInstall.installApps").arg(Model.appsText(root.pickedToInstall))
                Keys.onTabPressed: function(event) { root.tabFromBar(installPickedButton, event) }
                Keys.onBacktabPressed: function(event) { root.tabFromBar(installPickedButton, event) }
                onClicked: root.installSelected()
              }
            }
          }
        }
      }
    }

    ContextMenu { id: menu; parent: window.contentItem }

    ConfirmDialog {
      id: confirmDialog
      anchors.fill: parent
      ownsKeys: true
      property Item returnFocus: null
      readonly property var warning: root.pendingSetup || root.pendingInstall
      opened: root.pendingRemove !== null || warning !== null
      onOpenedChanged: if (opened) returnFocus = frame.Window.activeFocusItem
      // Full control of the computer is no routine step: it opens on Cancel
      // too, without the red of an action that deletes.
      destructive: warning === null
      defaultIndex: 0
      message: warning ? warning.text
        : root.pendingRemove
        ? Commons.I18n.tn("quickInstall.removeAsk", root.pendingRemove.names.length).arg(Model.namesText(root.pendingRemove.names))
        : ""
      confirmText: warning ? Commons.I18n.t("quickInstall.continue") : Commons.I18n.t("quickInstall.uninstall")
      onCanceled: {
        root.pendingRemove = null
        root.pendingSetup = null
        root.pendingInstall = null
        if (returnFocus) returnFocus.forceActiveFocus()
      }
      onConfirmed: {
        var pending = root.pendingRemove, setup = root.pendingSetup, install = root.pendingInstall
        root.pendingRemove = null
        root.pendingSetup = null
        root.pendingInstall = null
        if (returnFocus) returnFocus.forceActiveFocus()
        if (setup) root.applyIds("setup", [setup.id])
        else if (install) {
          root.applyIds("install", install.ids)
          if (install.picked && root.applying) root.applyingPicked = true
        } else if (pending) root.applyIds("remove", pending.ids)
      }
    }
  }

  // The focused row's buttons, in Tab order: its action, then Remove. Then
  // the bar under the list, then the search again.
  function focusActions(first) {
    var row = appList.itemAtIndex(root.currentIndex)
    var buttons = row ? row.actionButtons() : []
    if (buttons.length === 0) {
      if (!first) root.focusCategories(Qt.BacktabFocusReason)
      else if (!root.focusBar(true)) searchField.forceActiveFocus(Qt.TabFocusReason)
      return
    }
    buttons[first ? 0 : buttons.length - 1].forceActiveFocus(first ? Qt.TabFocusReason : Qt.BacktabFocusReason)
  }

  // The bar's buttons that can be pressed now, left to right.
  function barButtons() {
    return [logButton, reviewButton, clearButton, removePickedButton, installPickedButton].filter(function(b) {
      return b.visible && b.enabled && !b.busy
    })
  }

  function focusBar(first) {
    var buttons = root.barButtons()
    if (buttons.length === 0) return false
    buttons[first ? 0 : buttons.length - 1].forceActiveFocus(first ? Qt.TabFocusReason : Qt.BacktabFocusReason)
    return true
  }

  function tabFromBar(button, event) {
    var buttons = root.barButtons()
    var i = buttons.indexOf(button)
    if (event.key === Qt.Key_Tab) {
      if (i >= 0 && i < buttons.length - 1) buttons[i + 1].forceActiveFocus(Qt.TabFocusReason)
      else searchField.forceActiveFocus(Qt.TabFocusReason)
    } else {
      if (i > 0) buttons[i - 1].forceActiveFocus(Qt.BacktabFocusReason)
      else root.focusActions(false)
    }
    event.accepted = true
  }

  // ------------------------------------------------------------ components

  component AppRow: BorderSurface {
    id: row
    required property var modelData
    required property int index
    readonly property var app: modelData.app
    // A category, heading, "Show all" or karchy's own thing (D-239).
    readonly property bool isLink: !!app.link
    readonly property bool current: root.currentId === app.id
    readonly property bool installedHere: root.installed[app.id] !== undefined
    readonly property bool hasWindow: installedHere && root.installed[app.id] !== ""
    // Installed, but not for the person signed in yet (D-204).
    readonly property bool needsSetup: root.needsSetup(app)
    readonly property bool running: root.isBusy(app.id)
    readonly property bool otherRunning: root.applying && !running
    readonly property var progressState: root.progress[app.id]
    readonly property bool picked: root.isSelected(app.id)
    readonly property var info: root.infos[app.id]

    function actionButtons() {
      var out = []
      if (actionButton.visible && actionButton.enabled && !actionButton.busy) out.push(actionButton)
      if (details.item && details.item.removeButton.visible && details.item.removeButton.enabled) out.push(details.item.removeButton)
      return out
    }

    // Tab from the last button goes on to the bar under the list, or back
    // to the search; Shift+Tab from the first to the categories.
    function tabFrom(button, event) {
      var buttons = row.actionButtons()
      var i = buttons.indexOf(button)
      if (event.key === Qt.Key_Tab) {
        if (i >= 0 && i < buttons.length - 1) buttons[i + 1].forceActiveFocus(Qt.TabFocusReason)
        else if (!root.focusBar(true)) searchField.forceActiveFocus(Qt.TabFocusReason)
      } else {
        if (i > 0) buttons[i - 1].forceActiveFocus(Qt.BacktabFocusReason)
        else root.focusCategories(Qt.BacktabFocusReason)
      }
      event.accepted = true
    }

    width: ListView.view ? ListView.view.width - Style.spacing.md : 0
    implicitHeight: body.implicitHeight + Style.spacing.lg * 2
    radius: Style.radius.surface
    color: current ? Style.selectedFill : hover.hovered || (menu.opened && root.menuApp === app.id) ? Style.hoverFill : "transparent"
    borderSpec: Border.flat(current ? Commons.Color.focus : Style.normalBorderColor, Style.border.control)

    HoverHandler { id: hover; onPointChanged: if (hovered) InputMode.pointerAt(point.scenePosition) }
    TapHandler { onTapped: root.select(row.app.id) }
    TapHandler {
      acceptedButtons: Qt.RightButton
      gesturePolicy: TapHandler.ReleaseWithinBounds
      onTapped: function(p) { root.openAppMenu(row.app, row, p.position.x, p.position.y) }
    }
    onHeightChanged: if (current && ListView.view) ListView.view.follow(row)

    ColumnLayout {
      id: body
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.top: parent.top
      anchors.margins: Style.spacing.lg
      anchors.leftMargin: Style.spacing.rowPaddingX
      spacing: Style.spacing.lg

      RowLayout {
        Layout.fillWidth: true
        spacing: root.narrow ? Style.spacing.lg : Style.spacing.xxl

        // Pick it for "Install N apps" (or Remove); Space does the same. A
        // row that isn't an app keeps its place, so the icons line up.
        PickBox {
          opacity: row.isLink ? 0 : 1
          picked: row.picked
          enabled: !row.isLink && !root.applying && !row.app.required
          onToggled: {
            root.select(row.app.id)
            root.toggleSelected(row.app)
          }
        }

        AppIcon { app: row.app }

        ColumnLayout {
          Layout.fillWidth: true
          spacing: Style.spacing.xxs

          // The name, then its tags right after it: Terminal for a tool
          // used in a terminal (D-239), AUR.
          Item {
            Layout.fillWidth: true
            implicitHeight: Math.max(nameText.implicitHeight, tags.implicitHeight)
            Text {
              id: nameText
              anchors.verticalCenter: parent.verticalCenter
              width: Math.min(implicitWidth, parent.width - (tags.visible ? tags.width + Style.spacing.md : 0))
              textFormat: Text.StyledText
              text: Search.highlighted(row.app.name, row.modelData.positions)
              color: Commons.Color.foreground
              font.family: Style.font.family
              font.pixelSize: Style.font.subtitle
              // A search result's name is plain with its matched letters in
              // bold, as search suggestions show them.
              font.bold: !root.searching
              elide: Text.ElideRight
              // In a narrow window the focused row shows all of a long name.
              wrapMode: root.narrow && row.current ? Text.Wrap : Text.NoWrap
              maximumLineCount: root.narrow && row.current ? 2 : 1
            }
            Row {
              id: tags
              x: nameText.width + Style.spacing.md
              anchors.verticalCenter: parent.verticalCenter
              spacing: Style.spacing.sm
              visible: terminalTag.visible || aurTag.visible
              Tag {
                id: terminalTag
                visible: row.app.kind === "terminal"
                text: Commons.I18n.t("quickInstall.terminal")
              }
              Tag {
                id: aurTag
                visible: row.app.source === "aur"
                text: "AUR"
              }
            }
          }

          // A font shows itself (D-239): the picture Settings › Fonts shows
          // too (tools/font-specimens), in the text color.
          FontSample {
            id: fontSample
            Layout.fillWidth: true
            app: row.app
          }

          Text {
            Layout.fillWidth: true
            visible: !fontSample.shown && text !== ""
            textFormat: Text.PlainText
            text: row.app.description || ""
            color: Commons.Color.textSecondary
            font.family: Style.font.family
            font.pixelSize: Style.font.bodySmall
            elide: Text.ElideRight
            // The focused row shows all of it.
            wrapMode: row.current ? Text.Wrap : Text.NoWrap
            maximumLineCount: row.current ? 4 : 1
          }

          // This app's part of the last install or removal.
          Text {
            Layout.fillWidth: true
            visible: !!row.progressState
            textFormat: Text.PlainText
            text: row.progressState ? Model.progressText(row.progressState, row.progressState.verb) : ""
            color: !row.progressState ? Commons.Color.textSecondary
              : row.progressState.state === "failed" ? Commons.Color.status.error
              : row.progressState.state === "done" ? Commons.Color.status.success
              : Commons.Color.textSecondary
            font.family: Style.font.family
            font.pixelSize: Style.font.bodySmall
            wrapMode: Text.Wrap
            maximumLineCount: 2
            elide: Text.ElideRight
          }
        }

        // Every installed app says so, before its Open button when it has a
        // window: Open alone reads like Install at a glance.
        RowLayout {
          visible: row.installedHere && !row.running
          spacing: Style.spacing.sm
          Text {
            text: Icons.glyph("ui.check")
            color: Commons.Color.status.success
            font.family: Icons.family
            font.pixelSize: Style.font.icon
          }
          Text {
            // Beside an Open button in a narrow window, the check says it.
            visible: !(root.narrow && (row.hasWindow || row.needsSetup))
            text: Commons.I18n.t("quickInstall.installed")
            color: Commons.Color.status.success
            font.family: Style.font.family
            font.pixelSize: Style.font.body
          }
        }

        Button {
          id: actionButton
          // The keyboard rests here while the list is walked: Space picks
          // the row and Enter presses this (see `spacePicks`).
          readonly property bool standsForRow: true
          Layout.minimumWidth: Style.spacing.rowButtonWidth
          visible: row.isLink || !row.installedHere || row.hasWindow || row.running || row.needsSetup
          focusable: row.current
          bordered: true
          // With apps picked, the bar's Install N apps is the main action.
          variant: row.current && root.selectedToInstall.length === 0 ? "primary" : "neutral"
          busy: row.running
          text: row.isLink ? (row.app.link === "builtin" ? (row.app.openLabel || Commons.I18n.t("common.open")) : Commons.I18n.t("quickInstall.show"))
            : row.needsSetup ? Commons.I18n.t("quickInstall.setUpForMe") : row.installedHere ? Commons.I18n.t("common.open") : Commons.I18n.t("quickInstall.install")
          tooltipText: ""
          enabled: row.isLink || (row.installedHere && !row.needsSetup) || !row.otherRunning
          Keys.onTabPressed: function(event) { row.tabFrom(actionButton, event) }
          Keys.onBacktabPressed: function(event) { row.tabFrom(actionButton, event) }
          onClicked: {
            root.select(row.app.id)
            root.act(row.app)
          }
        }
      }

      Loader {
        id: details
        Layout.fillWidth: true
        // Line up with the name, past the icon; a narrow row has no room to.
        Layout.leftMargin: root.narrow ? 0 : Style.size(34) + Style.spacing.xxl
        active: row.current && !row.isLink
        visible: active
        sourceComponent: AppDetails {
          app: row.app
          info: row.info
          installedHere: row.installedHere
          need: row.installedHere ? root.needs[row.app.id] : undefined
          removeEnabled: !root.applying
          onRemove: root.askRemove(row.app)
          onTabOut: function(button, event) { row.tabFrom(button, event) }
        }
      }
    }
  }

  // What the rows under it are for ("Coding agents"), or their category in
  // All and Installed, with how many there are.
  component GroupHeading: Item {
    id: heading
    required property string section
    readonly property bool first: root.results.length > 0 && root.results[0].section === section
    width: ListView.view ? ListView.view.width - Style.spacing.md : 0
    height: ListView.view ? ListView.view.headingHeight(first) : 0
    Accessible.role: Accessible.Heading
    Accessible.name: section

    // Rows scroll under the heading that stays at the top of the list.
    Rectangle {
      anchors.fill: parent
      color: Commons.Color.background
    }

    Row {
      anchors.left: parent.left
      anchors.bottom: parent.bottom
      anchors.bottomMargin: Style.spacing.md
      spacing: Style.spacing.md
      Text {
        id: headingName
        textFormat: Text.PlainText
        text: heading.section
        color: Commons.Color.foreground
        font.family: Style.font.family
        font.pixelSize: Style.font.subtitle
        font.bold: true
      }
      Text {
        anchors.baseline: headingName.baseline
        textFormat: Text.PlainText
        text: String(root.sectionCounts[heading.section] || "")
        color: Commons.Color.textSecondary
        font.family: Style.font.family
        font.pixelSize: Style.font.bodySmall
        font.features: { "tnum": 1 }
      }
    }
  }

  // What the focused row installs, from where, how big, and what else.
  component AppDetails: ColumnLayout {
    id: detailsView
    property var app: ({})
    property var info: undefined
    property bool installedHere: false
    // What the person signed in still lacks for it, from the status.
    property var need: undefined
    property bool removeEnabled: true
    property alias removeButton: removeButton
    signal remove()
    signal tabOut(Item button, var event)

    // What full control means is said where it is still to come: here before
    // the install, and in "For you" for an installed app.
    readonly property var setup: Model.setupLines(app, root.multilibOn, installedHere ? [] : root.heldGroups)
    readonly property string size: info === "loading" ? Commons.I18n.t("quickInstall.reading")
      : Model.sizeText(info, app.source === "aur", !!app.multilib && !root.multilibOn)
    readonly property var rows: {
      var out = [{ label: Commons.I18n.t("quickInstall.packages"), value: Model.installsText(app, info) }]
      if (!app.feature && size !== "") out.push({ label: Commons.I18n.t("quickInstall.colSize"), value: size })
      if (!app.feature) out = out.concat(Model.aboutRows(info))
      if (setup.length > 0) out.push({ label: Commons.I18n.t("quickInstall.setup"), value: setup.join(" ") })
      var access = Model.accessText(app, need)
      if (access !== "") out.push({ label: Commons.I18n.t("quickInstall.forYou"), value: access })
      if (app.setup && app.setup.note) out.push({ label: Commons.I18n.t("quickInstall.note"), value: app.setup.note })
      // The apps karchy ships (D-71): removable like any other, except the
      // few karchy itself needs.
      if (app.required) out.push({ label: Commons.I18n.t("quickInstall.comesWith"), value: Commons.I18n.t("quickInstall.requiredBy").arg(app.required) })
      else if (app.default) out.push({ label: Commons.I18n.t("quickInstall.comesWith"), value: Commons.I18n.t("quickInstall.yes") })
      return out
    }

    spacing: Style.spacing.lg

    PanelSeparator { Layout.fillWidth: true }

    GridLayout {
      Layout.fillWidth: true
      columns: 2
      columnSpacing: Style.spacing.xxl
      rowSpacing: Style.spacing.sm

      Repeater {
        model: detailsView.rows.length * 2
        delegate: Text {
          required property int index
          readonly property var pair: detailsView.rows[Math.floor(index / 2)]
          readonly property bool isLabel: index % 2 === 0
          Layout.fillWidth: !isLabel
          Layout.alignment: Qt.AlignTop
          readonly property bool isLink: !isLabel && !!pair.link
          // The website opens in the browser.
          textFormat: isLink ? Text.StyledText : Text.PlainText
          text: isLabel ? pair.label
            : isLink ? "<a href=\"" + Search.escapeHtml(pair.link) + "\">" + Search.escapeHtml(pair.value) + "</a>" : pair.value
          linkColor: Commons.Color.focus
          color: isLabel ? Commons.Color.textSecondary : Commons.Color.foreground
          font.family: Style.font.family
          font.pixelSize: Style.font.bodySmall
          wrapMode: isLabel ? Text.NoWrap : Text.Wrap
          onLinkActivated: function(link) { Qt.openUrlExternally(link) }
          HoverHandler { enabled: parent.isLink; cursorShape: Qt.PointingHandCursor }
        }
      }
    }

    Button {
      id: removeButton
      Layout.alignment: Qt.AlignRight
      Layout.minimumWidth: Style.spacing.rowButtonWidth
      visible: detailsView.installedHere && !detailsView.app.required
      focusable: true
      variant: "destructive"
      bordered: true
      text: Commons.I18n.t("quickInstall.uninstallMore")
      enabled: detailsView.removeEnabled
      Keys.onTabPressed: function(event) { detailsView.tabOut(removeButton, event) }
      Keys.onBacktabPressed: function(event) { detailsView.tabOut(removeButton, event) }
      onClicked: detailsView.remove()
    }
  }

  // A checkbox: the theme's border and fill, a check glyph when picked.
  component PickBox: BorderSurface {
    id: box
    property bool picked: false
    signal toggled()
    implicitWidth: Style.size(18)
    implicitHeight: Style.size(18)
    radius: Style.radius.control
    opacity: enabled ? 1 : 0.4
    color: picked ? Commons.Color.accentMark : "transparent"
    borderSpec: Border.flat(picked ? Commons.Color.accentMark : Style.normalBorderColor, Style.border.control)
    Text {
      anchors.centerIn: parent
      visible: box.picked
      text: Icons.glyph("ui.check")
      color: Commons.Color.accentMarkText
      font.family: Icons.family
      font.pixelSize: Style.font.iconSmall
    }
    TapHandler { enabled: box.enabled; onTapped: box.toggled() }
    HoverHandler { cursorShape: Qt.PointingHandCursor }
  }

  // The app's own icon: from the icon theme (Papirus) when the entry names
  // one the theme has, which is the icon the app shows once installed, else
  // the one karchy keeps for it (default/karchy/quick-install-icons/<id>.png,
  // made by tools/quick-install-icons from the app's AppStream data or its
  // project). An app with neither gets its first letter on a tile tinted
  // from the theme's palette.
  component AppIcon: Item {
    id: icon
    property var app: ({})
    readonly property string themed: app.icon ? Quickshell.iconPath(app.icon, true) : ""
    readonly property string source: themed !== "" ? themed
      : app.id && !app.link && root.karchyPath !== "" ? "file://" + root.karchyPath + "/default/karchy/quick-install-icons/" + app.id + ".png" : ""
    // Kept readable on the window's background, as a letter in light and dark themes.
    readonly property color tint: {
      var keys = Model.tileKeys(app.name)
      var hex = Commons.Color.paletteValues[keys[0]] || Commons.Color.paletteValues[keys[1]]
      return Commons.Color.ensureContrastToward(hex ? Qt.color(hex) : Commons.Color.accent,
        Commons.Color.foreground, Commons.Color.background, 3.0)
    }
    Layout.preferredWidth: Style.size(34)
    Layout.preferredHeight: Style.size(34)
    Layout.alignment: Qt.AlignVCenter

    Image {
      id: image
      anchors.fill: parent
      visible: icon.source !== "" && status === Image.Ready
      source: icon.source
      fillMode: Image.PreserveAspectFit
      sourceSize.width: width * Screen.devicePixelRatio
      sourceSize.height: height * Screen.devicePixelRatio
      asynchronous: true
    }

    // A row that isn't an app has its category's icon (`iconName`) here.
    Rectangle {
      anchors.fill: parent
      visible: !image.visible
      radius: Math.max(Style.radius.control, Style.size(6))
      color: Util.alpha(icon.tint, Style.opacity.soft)
      border.width: Style.border.control
      border.color: Util.alpha(icon.tint, Style.opacity.mark)
      Text {
        anchors.centerIn: parent
        visible: !icon.app.iconName
        textFormat: Text.PlainText
        text: String(icon.app.name || "?").replace(/[^A-Za-z0-9]/g, "").charAt(0).toUpperCase()
        color: icon.tint
        font.family: Style.font.family
        font.pixelSize: Style.font.heading
        font.bold: true
      }
      Text {
        anchors.centerIn: parent
        visible: !!icon.app.iconName
        text: icon.app.iconName ? Icons.glyph(icon.app.iconName) : ""
        color: icon.tint
        font.family: Icons.family
        font.pixelSize: Style.font.icon
      }
    }
  }

  // A font's picture from tools/font-specimens (white on transparent, drawn
  // at twice its size), painted in the secondary text color, as Settings ›
  // Fonts paints it (FontPicker.qml). Only for a font on the list.
  component FontSample: Item {
    id: sample
    property var app: ({})
    readonly property bool shown: picture.status === Image.Ready
    visible: shown
    implicitHeight: shown ? Math.round(Style.font.bodySmall * 22 / 14) : 0
    clip: true
    Image {
      id: picture
      visible: false
      layer.enabled: true
      source: sample.app.font && sample.app.category === "fonts" && root.karchyPath !== ""
        ? "file://" + root.karchyPath + "/default/karchy/font-specimens/" + sample.app.id + ".png" : ""
      height: sample.implicitHeight
      width: sourceSize.height > 0 ? Math.round(sourceSize.width * height / sourceSize.height) : 0
      // The picture starts with the font's name, which the row has already:
      // only the sample, which starts 16 em in (448 of the picture's 44 px
      // height, tools/font-specimens).
      x: -Math.round(448 * height / 44)
      anchors.verticalCenter: parent.verticalCenter
      smooth: true
      mipmap: true
    }
    Rectangle {
      visible: sample.shown
      anchors.fill: picture
      color: Commons.Color.textSecondary
      layer.enabled: visible
      layer.effect: MultiEffect {
        maskEnabled: true
        maskSource: picture
        maskThresholdMin: 0.5
        maskSpreadAtMin: 1.0
      }
    }
  }

  // A small bordered label: "AUR", "Terminal".
  component Tag: BorderSurface {
    property alias text: tagText.text
    implicitWidth: tagText.implicitWidth + Style.spacing.md * 2
    implicitHeight: tagText.implicitHeight + Style.spacing.xxs * 2
    radius: Style.radius.control
    color: "transparent"
    borderSpec: Border.flat(Style.normalBorderColor, Style.border.control)
    Text {
      id: tagText
      anchors.centerIn: parent
      textFormat: Text.PlainText
      color: Commons.Color.textSecondary
      font.family: Style.font.family
      font.pixelSize: Style.font.caption
    }
  }

  // A read that can be asked for again while running; it runs once more
  // after, so the newest state always lands.
  component Query: Process {
    id: query
    property bool again: false
    signal result(string text)

    function request() {
      if (running) again = true
      else if (command.length > 0) running = true
    }

    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: query.result(text)
    }
    onExited: if (again) {
      again = false
      running = true
    }
  }
}
