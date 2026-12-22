import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "SearchModel.js" as SearchModel

// karchy Settings window (D-27). A normal application window: a tile on a
// tiling workspace, floating at the size it gives itself on a floating one
// (D-175). Each section reads and writes through a
// karchy-settings-* command, which saves JSON under ~/.config/karchy and
// generates config under ~/.local/state/karchy; the user's own files load
// after that and always win.
//
// Open it with: karchy-settings [section] [item]. The summon payload is
// {"section": …} plus whatever opens the section at one thing in it (Network
// takes "item", "connection", "device" or "anchor"); the section gets it as
// `target`.
//
// Keyboard, as in Windows Settings (D-197): the section list is one Tab stop.
// Up/Down or j/k move the keyboard through it without changing the page,
// Enter or Space opens the row's page, and Tab (or Right) goes on to the
// page's first control; Shift+Tab from the page comes back to the open
// page's row. Escape closes what is open on the page first (a dropdown's
// list, an (i) tip, a question), then clears a search, asks before throwing
// away text typed into a form, and only then closes the window. The focused
// control shows the FocusRing and is scrolled into view.
//
// Find a setting (D-254): a search box at the top of the page list finds
// single settings, not only pages (SettingsSearch, SearchIndex.json). Ctrl+F
// goes to it. Choosing a result opens its page with the row in view, marked
// for a moment, and the keyboard on its control.
//
// Narrow (a tile beside other windows, under Style.spacing.windowNarrow): the
// section list goes behind the menu button of a SidebarSwitcher, with the
// window's name beside it; the button is one Tab stop and opens the list as
// a pane over the page, which takes the whole width and keeps its heading. Each page puts its
// labels above their controls where it is under Style.spacing.formWide.
Item {
  id: root

  property var shell: null
  property var manifest: null
  property string karchyPath: Quickshell.env("KARCHY_PATH")
  property bool opened: false
  property string section: "network"
  // What the section was opened at, from the summon payload.
  property var target: ({})
  // The page on screen: the Loader of the open section, and what it loaded.
  property Loader shownLoader: null
  readonly property Item page: shownLoader ? shownLoader.item : null
  // Pages with an action running (D-192). A page whose action runs stays
  // loaded, out of sight, when it is left or the window is closed, until the
  // action is done and the page was seen again; the shell keeps the plugin
  // loaded meanwhile (`actionRunning`). So a command is never cut off, its
  // result waits on its page, and a file chosen after its page was left is
  // still imported.
  property int busyPages: 0
  readonly property bool actionRunning: busyPages > 0
  onSectionChanged: {
    root.textFields = []
    root.landedFocus = null
    root.focusWhenEnabled = null
    if (root.hasSection(root.section)) lastPageFile.setText(root.section + "\n")
    if (!root.target || root.target.section !== root.section) root.target = ({})
    // A question belongs to the page that asked it: leaving the page counts
    // as Cancel, as closing the window does (a display change goes back).
    if (confirmDialog.opened) confirmDialog.canceled()
    volumeDialog.opened = false
    // The keyboard was in the page list, on another page's row: it goes with
    // the page, however that was opened.
    if (root.navHasKeyboard()) root.focusSection(root.currentSectionIndex())
    else root.navCursor = root.currentSectionIndex()
  }

  // The row of the page list the keyboard is on, or would land on: the one
  // row Tab stops at. Arrows move it; away from the list it is the open
  // page's row again.
  property int navCursor: 0
  function navHasKeyboard() {
    var focused = frame.Window.activeFocusItem
    for (var i = 0; i < navRepeater.count; i++)
      if (navRepeater.itemAt(i) === focused) return true
    return false
  }
  // From the list to the page's first control, as Tab goes.
  function focusPage() {
    var row = navRepeater.itemAt(root.navCursor)
    var next = row ? row.nextItemInFocusChain(true) : null
    if (next && next !== row) next.forceActiveFocus(Qt.TabFocusReason)
  }

  // The pages, grouped by what people come to Settings for (user
  // 2026-11-19): connecting and controlling the machine, how it looks and
  // behaves, the system, accounts and access, and About last. The list shows
  // a quiet rule where the group changes; a page hidden on this machine
  // (`visible: false`) leaves no empty group and no doubled rule. Keep the
  // order the same in bin/karchy-settings, the menu's search rows and the
  // docs.
  readonly property var allSections: [
    { id: "network", label: Commons.I18n.t("settings.network"), iconName: "net.network", group: 1 },
    // Only with a Bluetooth adapter, as the bar's panel and Reload › Bluetooth.
    { id: "bluetooth", label: Commons.I18n.t("settings.bluetooth"), iconName: "bluetooth", group: 1, visible: BluetoothControl.available },
    // Only where printing is installed (Quick install's Printers & scanners).
    { id: "printers", label: Commons.I18n.t("settings.printers"), iconName: "printer", group: 1, visible: root.printing },
    { id: "displays", label: Commons.I18n.t("settings.displays"), iconName: "display", group: 1 },
    { id: "sound", label: Commons.I18n.t("settings.sound"), iconName: "audio.speaker", group: 1 },
    { id: "input", label: Commons.I18n.t("settings.input"), iconName: "input.keyboard", group: 1 },
    { id: "keybindings", label: Commons.I18n.t("settings.keybindings"), iconName: "config.keybindings", group: 1 },
    { id: "appearance", label: Commons.I18n.t("settings.appearance"), iconName: "menu.appearance", group: 2 },
    { id: "fonts", label: Commons.I18n.t("settings.fonts"), iconName: "look.font", group: 2 },
    { id: "notifications", label: Commons.I18n.t("settings.notifications"), iconName: "notify.bell", group: 2 },
    { id: "apps", label: Commons.I18n.t("settings.apps"), iconName: "menu.apps", group: 2 },
    { id: "startup", label: Commons.I18n.t("settings.startup"), iconName: "app.launch", group: 2 },
    { id: "power", label: Commons.I18n.t("settings.power"), iconName: "system.power", group: 3 },
    { id: "storage", label: Commons.I18n.t("settings.storage"), iconName: "disk", group: 3 },
    { id: "datetime", label: Commons.I18n.t("settings.datetime"), iconName: "time", group: 3 },
    // Windows' two pages of Time & language (D-345).
    { id: "language", label: Commons.I18n.t("settings.language"), iconName: "language", group: 3 },
    // Where Windows has it: after Time & language, before the accounts.
    { id: "accessibility", label: Commons.I18n.t("settings.accessibility"), iconName: "accessibility", group: 3 },
    { id: "users", label: Commons.I18n.t("settings.users"), iconName: "account.user", group: 4 },
    { id: "security", label: Commons.I18n.t("settings.security"), iconName: "security", group: 4 },
    { id: "ssh", label: Commons.I18n.t("settings.ssh"), iconName: "security.ssh", group: 4 },
    { id: "about", label: Commons.I18n.t("settings.about"), iconName: "info", group: 5 }
  ]
  readonly property var sections: allSections.filter(function(entry) { return entry.visible !== false })
  function hasSection(id) { return root.sections.some(function(entry) { return entry.id === id }) }
  function pageIcon(id) {
    for (var i = 0; i < root.allSections.length; i++)
      if (root.allSections[i].id === id) return root.allSections[i].iconName
    return "settings"
  }
  // The open page left the list (the Bluetooth adapter was taken out).
  onSectionsChanged: if (!root.hasSection(root.section)) root.section = root.sections[0].id

  // After a shell restart (an update), the window opens again at its page.
  function reopenPayload() { return { section: root.section } }

  // The page Settings was last on, kept in a file: the window opens there
  // again, as Windows Settings does, also after the plugin was unloaded.
  FileView {
    id: lastPageFile
    path: (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state") + "/karchy/settings-page"
    blockLoading: true
    printErrors: false
  }
  function lastPage() {
    var id = String(lastPageFile.text() || "").trim()
    return root.hasSection(id) ? id : root.sections[0].id
  }

  function open(payloadJson) {
    var payload = {}
    try { payload = JSON.parse(payloadJson || "{}") } catch (e) {}
    var wanted = payload && payload.section ? String(payload.section) : ""
    // No page named (the menu's Settings row): an open window comes to the
    // front on the page it shows; a closed one opens on the last page.
    if (wanted === "") {
      if (!root.opened) root.section = root.lastPage()
      root.opened = true
      root.refresh()
      return
    }
    // A page this machine doesn't list (Bluetooth without an adapter) opens
    // all the same and says why it is empty, with no row selected for it.
    var known = root.allSections.some(function(entry) { return entry.id === wanted })
    // `karchy settings <page> <setting>`: an item that names a row of the
    // search index opens the page at that row.
    var setting = known && payload.item ? SearchModel.byId(root.searchIndex, wanted, String(payload.item)) : null
    if (setting) payload = { section: wanted, setting: setting.id }
    root.section = known ? wanted : root.lastPage()
    root.target = known && payload ? payload : {}
    if (setting) root.landOn(setting)
    if (root.page && "target" in root.page) root.page.target = root.target
    // Already open: move the keyboard to the section asked for (or let the
    // section put it on the item it was opened at).
    if (root.opened && !root.targetsItem()) Qt.callLater(function() { root.focusSection(root.currentSectionIndex()) })
    root.opened = true
    root.refresh()
  }

  function close() {
    // shell.hide() calls back into close(); stop the second time round.
    if (!root.opened) return
    // Closing counts as Cancel, and while a change waits to be kept as "Go
    // back", as the timer would.
    if (confirmDialog.opened) confirmDialog.canceled()
    volumeDialog.opened = false
    root.opened = false
    root.textFields = []
    root.query = ""
    root.landing = null
    root.hardwareRead = false
    if (root.shell && root.manifest) root.shell.hide(root.manifest.id)
  }

  // Sections that show live state reload it on open and on Hyprland's monitor
  // and config events, so the window never shows a stale screen layout.
  function refresh() {
    if (!printingCheck.running) printingCheck.running = true
    if (root.page && typeof root.page.refresh === "function") root.page.refresh()
  }

  // Whether printing (CUPS) is installed, read each time the window opens:
  // Quick install can add or remove it meanwhile.
  property bool printing: false
  Process {
    id: printingCheck
    command: ["karchy-settings-printers", "available"]
    onExited: function(code) { root.printing = code === 0 }
  }

  Connections {
    target: Hyprland
    function onRawEvent(event) {
      if (!root.opened) return
      var name = String(event.name)
      if (name.indexOf("monitor") === 0 || name === "configreloaded") {
        root.refresh()
        Hyprland.refreshMonitors()
        if (name.indexOf("monitorremoved") === 0) root.monitorLeft = true
        refitTimer.restart()
      }
    }
  }

  // A new scale or resolution changes the screen's logical size, and a
  // floating window keeps its old size and place, so it could end up off the
  // screen with the controls that undo the change. Size it to the screen
  // again and center it, once Hyprland has reported the new monitor size.
  // A tile is left alone: the layout already gave it its place. So is a
  // window whose screen is as it was: Hyprland reloads its config for a theme
  // or a setting too, and the window stays where the person put it, snapped
  // or not.
  property var screenSizes: ({})
  property bool monitorLeft: false

  // The logical size of each monitor, by name.
  function readScreenSizes() {
    var sizes = {}
    var monitors = Hyprland.monitors.values
    for (var i = 0; i < monitors.length; i++) {
      var ipc = monitors[i].lastIpcObject
      if (ipc && ipc.width > 0 && ipc.scale > 0)
        sizes[monitors[i].name] = [ipc.width, ipc.height, ipc.scale, ipc.transform || 0].join(" ")
    }
    return sizes
  }

  // Whether a monitor that was there has another size now, or left. One
  // that was plugged in leaves the window alone.
  function screensChanged() {
    var before = root.screenSizes
    var now = root.readScreenSizes()
    var changed = root.monitorLeft
    for (var name in now)
      if (before[name] !== undefined && before[name] !== now[name]) changed = true
    root.screenSizes = now
    root.monitorLeft = false
    return changed
  }

  // The sizes the window opened on, read afresh: they may have changed while
  // it was closed. With nothing to compare, this pass only notes them.
  onOpenedChanged: {
    if (!root.opened) return
    root.screenSizes = {}
    root.monitorLeft = false
    Hyprland.refreshMonitors()
    refitTimer.restart()
  }

  Timer {
    id: refitTimer
    interval: 400
    onTriggered: if (root.screensChanged()) ownSize.refit(true)
  }

  // On a floating workspace the window opens at its own size (D-175).
  OwnSize {
    id: ownSize
    title: root.windowTitle
    active: root.opened
    width: window.implicitWidth
    height: window.implicitHeight
  }

  function toggle() {
    if (root.opened) root.close()
    else root.open("{}")
  }

  // The question for a change of a volume or a disk (Storage's).
  property alias volumeDialog: volumeDialogItem

  // Sections ask before an action that removes or resets something, or
  // changes what gets installed, through this. The dialog opens on Cancel
  // either way; `destructive: false` draws the action as the primary button
  // instead of in the error color. `declineText` names the other button
  // where "Cancel" would be wrong: nothing is cancelled by "Not now". See
  // ConfirmDialog.
  function ask(message, confirmText, action, destructive, declineText) {
    confirmDialog.returnFocus = frame.Window.activeFocusItem
    confirmDialog.message = message
    confirmDialog.confirmText = confirmText
    confirmDialog.cancelText = declineText || Commons.I18n.t("common.cancel")
    confirmDialog.destructive = destructive !== false
    confirmDialog.onYes = action
    confirmDialog.onNo = null
    confirmDialog.countdown = 0
    confirmDialog.owner = root.shownLoader
    confirmDialog.opened = true
  }

  // Asks to keep a change that could leave the screen unusable, and undoes it
  // unless kept within `seconds`: Escape, the undo button and the timer all
  // undo it. `messageFor(n)` gives the question with n seconds left. Opens on
  // the undo button, so a stray Enter undoes.
  function askToKeep(messageFor, keepText, undoText, seconds, onUndo) {
    // The window was closed before the change was made: nobody can keep it,
    // so it goes back, as closing during the question does.
    if (!root.opened) { if (typeof onUndo === "function") onUndo(); return }
    confirmDialog.returnFocus = frame.Window.activeFocusItem
    confirmDialog.messageFor = messageFor
    confirmDialog.countdown = seconds
    confirmDialog.message = messageFor(seconds)
    confirmDialog.confirmText = keepText
    confirmDialog.cancelText = undoText
    confirmDialog.destructive = false
    confirmDialog.onYes = null
    confirmDialog.onNo = onUndo
    confirmDialog.owner = root.shownLoader
    confirmDialog.opened = true
  }

  // The page's text fields the keyboard has been in, each with the text it
  // held then: a field whose text has changed since holds typing that
  // Escape would lose. Searches (objectName "search") don't count.
  property var textFields: []
  function isTextField(item) {
    return !!item && typeof item.text === "string" && item.cursorPosition !== undefined && item.readOnly === false
  }
  function noteTextField(item) {
    if (!root.isTextField(item) || item.objectName === "search") return
    for (var i = 0; i < root.textFields.length; i++)
      if (root.textFields[i].item === item) return
    root.textFields.push({ item: item, text: item.text })
  }
  function hasTypedText() {
    for (var i = 0; i < root.textFields.length; i++) {
      var field = root.textFields[i]
      if (field.item && field.item.visible && field.item.enabled && field.item.text !== "" && field.item.text !== field.text)
        return true
    }
    return false
  }

  // Opened at one thing in the section: the section moves the keyboard there.
  function targetsItem() {
    var t = root.target || {}
    return !!(t.item || t.connection || t.device || t.anchor || t.setting)
  }

  // ---------- Find a setting ----------
  // The index (SearchIndex.json, read through SearchModel), the words typed,
  // and what they find on this computer.
  FileView {
    id: indexFile
    path: Qt.resolvedUrl("SearchIndex.json").toString().replace(/^file:\/\//, "")
    blockLoading: true
    printErrors: false
  }
  readonly property var searchIndex: SearchModel.parse(indexFile.text())
  property string query: ""
  readonly property var results: root.query.trim() === "" ? [] : SearchModel.search(root.searchIndex, root.query, root.sections, root.hardware)
  readonly property var nearest: root.query.trim() === "" || root.results.length > 0 ? [] : SearchModel.nearest(root.searchIndex, root.query, root.sections, root.hardware)

  // What decides whether a row shows here (a battery, a touchpad), read once
  // a window's search is first used; a display's brightness is asked of the
  // displays, as the Displays page does. Until it is known those rows aren't
  // found.
  property var hardwareProbe: ({})
  property bool hardwareRead: false
  readonly property var hardware: {
    var hw = Object.assign({}, root.hardwareProbe)
    var monitors = Hyprland.monitors.values
    var any = false
    for (var i = 0; i < monitors.length; i++) {
      var channel = DisplayBrightness.of(monitors[i].name)
      if (channel && channel.available) any = true
    }
    hw.displayBrightness = any
    return hw
  }
  onQueryChanged: {
    if (root.query.trim() === "" || root.hardwareRead) return
    root.hardwareRead = true
    hardwareProc.running = true
    var monitors = Hyprland.monitors.values
    for (var i = 0; i < monitors.length; i++) {
      var channel = DisplayBrightness.of(monitors[i].name)
      if (channel && !channel.known) channel.read()
    }
  }
  Process {
    id: hardwareProc
    command: ["karchy-settings-search", "--hardware"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: { try { root.hardwareProbe = JSON.parse(text) } catch (e) {} }
    }
  }

  // Search the menu for the words (nothing in Settings matches): it also
  // finds apps and actions, and offers Quick install.
  function searchMenu() {
    var words = root.query.trim()
    root.query = ""
    if (switcher.popupOpen) switcher.close()
    Quickshell.execDetached(["karchy-shell", "shell", "summon", "karchy.menu", JSON.stringify({ filter: words })])
  }

  // Open a result: its page, with its row in view, marked a moment, and the
  // keyboard on its control (`reason`: Mouse leaves the keyboard where the
  // pointer put it, on the page).
  function openSetting(entry, reason) {
    root.query = ""
    if (switcher.popupOpen) switcher.finish()
    root.section = entry.page
    root.target = { section: entry.page, setting: entry.id }
    root.landOn(entry)
  }

  // The row being looked for on the page that opened. A page fills in as its
  // status arrives, so it is looked for again as the page grows, for a few
  // seconds; then the page is left at its top.
  property var landing: null
  property Item landedFocus: null
  property Item focusWhenEnabled: null
  Connections {
    target: root.focusWhenEnabled
    function onActiveFocusOnTabChanged() {
      var row = root.focusWhenEnabled
      if (!row || !row.activeFocusOnTab) return
      root.focusWhenEnabled = null
      if (root.navHasKeyboard() || switcher.hasKeyboard) { row.forceActiveFocus(Qt.TabFocusReason); root.landedFocus = row }
    }
  }
  function landOn(entry) {
    root.landing = entry
    landingTimeout.restart()
    Qt.callLater(root.tryLanding)
  }
  Timer {
    id: landingTimeout
    interval: 3000
    onTriggered: {
      if (!root.landing) return
      root.landing = null
      root.focusSection(root.currentSectionIndex())
    }
  }
  Connections {
    target: root.page
    function onImplicitHeightChanged() { if (root.landing) Qt.callLater(root.tryLanding) }
  }
  function tryLanding() {
    var entry = root.landing
    if (!entry || !root.page || root.section !== entry.page) return
    var row = root.findRow(root.page, entry)
    if (!row) return
    root.landing = null
    landingTimeout.stop()
    // The control that sets it: the switch of a switch row, else the next
    // control in Tab order when it is on the same line.
    var control = null
    if (typeof row.focusSwitch === "function") { row.focusSwitch(); root.landedFocus = frame.Window.activeFocusItem }
    // The row is the control (a button named for the setting). One that
    // waits for the page's status gets the keyboard once it can take it,
    // unless the person has moved on from the page list meanwhile.
    else if (row.focusable === true) {
      if (row.activeFocusOnTab) { row.forceActiveFocus(Qt.TabFocusReason); root.landedFocus = row }
      else { root.focusSection(root.currentSectionIndex()); root.focusWhenEnabled = row }
    }
    else {
      // Past an (i), which only explains the row.
      var next = row.nextItemInFocusChain(true)
      for (var skip = 0; next && next !== row && typeof next.subject === "string" && skip < 3; skip++)
        next = next.nextItemInFocusChain(true)
      // The row's own: inside it (a heading's action), or inside what comes
      // right after it in its layout (a label's control). A row that only
      // shows a value has none, and the keyboard stays on the page list.
      var owner = root.nextShown(row)
      if (next && next !== row && (root.isInside(next, row) || (owner && root.isInside(next, owner)))) control = next
      if (control) control.forceActiveFocus(Qt.TabFocusReason)
      else root.focusSection(root.currentSectionIndex())
      root.landedFocus = control
    }
    root.revealItem(row)
    rowMark.show(row)
  }
  function isInside(item, ancestor) {
    for (var p = item; p; p = p.parent) if (p === ancestor) return true
    return false
  }
  // The next shown item beside `item` in its parent.
  function nextShown(item) {
    var kids = item.parent ? item.parent.children : []
    var after = false
    for (var i = 0; i < kids.length; i++) {
      if (kids[i] === item) { after = true; continue }
      if (after && kids[i].visible) return kids[i]
    }
    return null
  }
  // The row's item on the page: the first shown item whose name is the
  // entry's label (a switch row's label, a section's title, a text), after
  // its heading when it has one.
  function nameOf(item) {
    if (typeof item.title === "string" && item.title !== "") return item.title
    if (typeof item.label === "string" && item.label !== "") return item.label
    if (typeof item.text === "string" && item.text !== "" && item.cursorPosition === undefined) return item.text
    return ""
  }
  function findRow(page, entry) {
    var underFound = entry.under === ""
    function walk(item) {
      if (!item || !item.visible) return null
      var name = root.nameOf(item)
      if (!underFound && name === entry.under) underFound = true
      else if (underFound && name === entry.label) return item
      var kids = item.children
      for (var i = 0; i < kids.length; i++) {
        var hit = walk(kids[i])
        if (hit) return hit
      }
      return null
    }
    return walk(page)
  }

  // The keyboard on the page list: the open page's row, or the menu button
  // that stands for the list in a narrow window.
  // A page the list doesn't show (Printers with no printing installed) has
  // no row to stand for it: the keyboard goes to its first control instead
  // of onto another page's row, where it would look chosen.
  function focusSection(index) {
    if (root.narrow) { switcher.takeFocus(); return }
    if (!root.hasSection(root.section) && root.page) {
      var first = root.page.nextItemInFocusChain(true)
      if (first && root.isInside(first, root.page)) { first.forceActiveFocus(Qt.TabFocusReason); return }
    }
    var item = navRepeater.itemAt(index)
    if (!item) return
    // The keyboard first: the row that has it can't leave the Tab order.
    item.forceActiveFocus()
    root.navCursor = index
  }

  // The window is too narrow for the page list beside the page.
  readonly property bool narrow: window.width < Style.spacing.windowNarrow
  // The list changes form with the keyboard in it (the window was tiled, or
  // floated again): the keyboard goes to the form that is there now.
  onNarrowChanged: {
    if (!root.opened) return
    var focused = frame.Window.activeFocusItem
    if (switcher.hasKeyboard) { Qt.callLater(function() { root.focusSection(root.currentSectionIndex()) }); return }
    for (var p = focused; p; p = p.parent)
      if (p === sidebar || p === switcher) { Qt.callLater(function() { root.focusSection(root.currentSectionIndex()) }); return }
  }

  function currentSectionIndex() {
    for (var i = 0; i < root.sections.length; i++)
      if (root.sections[i].id === root.section) return i
    return 0
  }

  function pageSource(id) {
    switch (id) {
      case "input": return "InputSection.qml"
      case "keybindings": return "KeybindingsSection.qml"
      case "power": return "PowerSection.qml"
      case "notifications": return "NotificationsSection.qml"
      case "storage": return "StorageSection.qml"
      case "users": return "UsersSection.qml"
      case "security": return "SecuritySection.qml"
      case "ssh": return "SshSection.qml"
      case "datetime": return "DateTimeSection.qml"
      case "language": return "LanguageSection.qml"
      case "accessibility": return "AccessibilitySection.qml"
      case "appearance": return "AppearanceSection.qml"
      case "fonts": return "FontsSection.qml"
      case "apps": return "DefaultAppsSection.qml"
      case "startup": return "StartupSection.qml"
      case "about": return "AboutSection.qml"
      case "displays": return "DisplaysSection.qml"
      case "bluetooth": return "BluetoothSection.qml"
      case "printers": return "PrintersSection.qml"
      case "sound": return "SoundSection.qml"
      default: return "NetworkSection.qml"
    }
  }

  // Bring a row into view: a third of the way down when it was out of sight.
  function revealItem(item) {
    var margin = Style.spacing.lg
    var top = item.mapToItem(content.contentItem, 0, 0).y
    var maxY = Math.max(0, content.contentHeight - content.height)
    if (top - margin < content.contentY || top + item.height + margin > content.contentY + content.height)
      content.contentY = Math.max(0, Math.min(maxY, top - content.height / 3))
  }

  // Keep the focused control on screen as Tab walks down a long page.
  //
  // A control that holds the keyboard for something else says what to show
  // with a `revealItem()` function: a list that is one Tab stop gives its
  // current row, and nothing (null) when the pointer put the keyboard there,
  // since what was clicked is on screen and must stay under the pointer.
  // Without it the whole list was "revealed": a click on a row scrolled the
  // page to the list's end or start, and the next click hit another row.
  function revealFocused(item) {
    var page = root.page
    if (!item || !page) return
    for (var p = item; p && p !== page; p = p.parent) {}
    if (!p) return
    if (typeof item.revealItem === "function") {
      item = item.revealItem()
      if (!item) return
    }
    var margin = Style.spacing.lg
    var top = item.mapToItem(content.contentItem, 0, 0).y
    var bottom = top + item.height
    var maxY = Math.max(0, content.contentHeight - content.height)
    // Something taller than the view is shown from its start.
    var fits = item.height + margin * 2 <= content.height
    if (top - margin < content.contentY) content.contentY = Math.max(0, top - margin)
    else if (bottom + margin > content.contentY + content.height)
      content.contentY = Math.min(maxY, fits ? bottom + margin - content.height : top - margin)
  }

  // The window's name, as a floating window's titlebar, the Alt+Tab switcher
  // and the bar show it. The shell brings the window to the front by this
  // title when it is asked for while open (shell.qml, summon), and Hyprland's
  // rules match it, both together with the shell's class.
  readonly property string windowTitle: "Settings" // i18n: ignore (Hyprland's rules match it)

  FloatingWindow {
    id: window
    visible: root.opened
    title: root.windowTitle
    color: Commons.Color.background
    // Fit the screen it opens on: 900×680 where there is room (the height
    // that shows every page in the list), less where not.
    readonly property var fitScreen: Hyprland.focusedMonitor && Hyprland.focusedMonitor.lastIpcObject
      ? Hyprland.focusedMonitor.lastIpcObject : null
    readonly property real screenWidth: fitScreen ? fitScreen.width / fitScreen.scale : 1280
    readonly property real screenHeight: fitScreen ? fitScreen.height / fitScreen.scale : 800
    implicitWidth: Math.round(Math.min(Style.size(900), screenWidth * 0.85))
    implicitHeight: Math.round(Math.min(Style.size(680), screenHeight * 0.85))

    onVisibleChanged: {
      if (!visible && root.opened) root.close()
      // Start on the open section's entry, so Tab and Escape work at once.
      if (visible && !root.targetsItem()) Qt.callLater(function() { root.focusSection(root.currentSectionIndex()) })
    }
    // Find a setting: the box above the page list, or in the narrow window
    // the navigation pane opened at its box.
    Shortcut {
      sequence: "Ctrl+F"
      enabled: root.opened && !confirmDialog.opened && !volumeDialog.opened
      onActivated: root.narrow ? switcher.openSearch() : sidebarSearch.takeFocus()
    }

    GridLayout {
      id: frame
      anchors.fill: parent
      // Tab stays in the dialog.
      enabled: !volumeDialog.opened
      // The page list beside the page, or over it in a narrow window.
      columns: root.narrow ? 1 : 2
      columnSpacing: 0
      rowSpacing: 0
      readonly property Item focusedItem: frame.Window.activeFocusItem
      onFocusedItemChanged: {
        root.revealFocused(focusedItem)
        root.noteTextField(focusedItem)
      }
      // Keys the focused control leaves unhandled end up here. An open
      // dropdown's list sits in its own popup and takes Escape first.
      // A held or late-repeating Escape that just answered the dialog (a
      // display change can delay its release) doesn't also close the window.
      // Nor does the Escape that just closed a dropdown's list or a tip.
      Keys.onEscapePressed: function(event) {
        if (event.isAutoRepeat || Date.now() - confirmDialog.closedAt < 500 || PopupGuard.justClosed()) return
        // A search is cleared first, as in a browser's find bar.
        var focused = frame.Window.activeFocusItem
        if (root.isTextField(focused) && focused.objectName === "search" && focused.text !== "") {
          focused.text = ""
          return
        }
        // Text typed into a form isn't thrown away by a stray Escape.
        if (root.hasTypedText()) {
          root.ask(Commons.I18n.t("settings.discardAsk"), Commons.I18n.t("settings.discard"), function() { root.close() }, true, Commons.I18n.t("settings.keepEditing"))
          return
        }
        root.close()
      }

      // Section list
      Rectangle {
        id: sidebar
        visible: !root.narrow
        Layout.fillHeight: true
        Layout.preferredWidth: Style.spacing.sidebarWidth
        color: Util.alpha(Commons.Color.foreground, Style.opacity.faint)

        ColumnLayout {
          anchors.fill: parent
          anchors.margins: Style.spacing.panelPadding
          spacing: Style.spacing.sm

          // The window's name, quieter than the page title beside it.
          Text {
            text: Commons.I18n.t("settings.title")
            color: Commons.Color.textSecondary
            font.family: Style.font.family
            font.pixelSize: Style.font.title
            font.bold: true
            Layout.bottomMargin: Style.spacing.lg
          }

          SettingsSearch {
            id: sidebarSearch
            settings: root
            Layout.fillWidth: true
            Layout.fillHeight: searching
            Layout.bottomMargin: searching ? 0 : Style.spacing.md
          }

          // The pages. In a window too low for all of them (its own size
          // is, with every page listed) the list scrolls, with a scrollbar
          // in the sidebar's padding to say so, and the row the keyboard is
          // on is brought into view.
          Flickable {
            id: navList
            visible: !sidebarSearch.searching
            WheelScroll {}
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            contentWidth: width
            contentHeight: navColumn.implicitHeight
            boundsBehavior: Flickable.StopAtBounds
            // In the padding beside the rows, not over their edge. (The
            // sidebar's layout would place a bar made its own child.)
            ScrollBar.vertical: ListScrollBar {
              parent: sidebar
              visible: navList.visible
              x: sidebar.width - Math.round((Style.spacing.panelPadding + width) / 2)
              y: Style.spacing.panelPadding + navList.y
              height: navList.height
            }

            function reveal(item) {
              var top = item.y - Style.spacing.lg, bottom = item.y + item.height + Style.spacing.lg
              var maxY = Math.max(0, contentHeight - height)
              if (top < contentY) contentY = Math.max(0, top)
              else if (bottom > contentY + height) contentY = Math.min(maxY, bottom - height)
            }

            ColumnLayout {
              id: navColumn
              width: navList.width
              spacing: Style.spacing.sm

              Repeater {
                id: navRepeater
                model: root.sections
                delegate: Button {
                  required property var modelData
                  required property int index
                  Layout.fillWidth: true
                  onActiveFocusChanged: {
                    if (activeFocus) { navList.reveal(this); return }
                    // The keyboard left the list: Tab comes back to the open
                    // page's row.
                    Qt.callLater(function() { if (!root.navHasKeyboard()) root.navCursor = root.currentSectionIndex() })
                  }
                  // Where the group changes: room above, with a thin rule in it.
                  readonly property bool startsGroup: index > 0 && root.sections[index - 1].group !== modelData.group
                  Layout.topMargin: startsGroup ? Style.spacing.lg : 0
                  Rectangle {
                    visible: parent.startsGroup
                    anchors.left: parent.left
                    anchors.right: parent.right
                    y: -Math.round((Style.spacing.lg + Style.spacing.sm) / 2) - height
                    height: Math.max(1, Style.spacing.hairline)
                    color: Util.alpha(Commons.Color.foreground, Style.opacity.line)
                  }
                  // One Tab stop for the whole list: the row the keyboard is
                  // on. The others take it from the arrows and the pointer.
                  focusable: true
                  activeFocusOnTab: index === root.navCursor
                  function step(dy) {
                    var next = index + dy
                    if (next < 0 || next >= root.sections.length) return
                    root.focusSection(next)
                  }
                  Keys.onUpPressed: step(-1)
                  Keys.onDownPressed: step(1)
                  Keys.onRightPressed: root.focusPage()
                  Keys.onPressed: function(event) {
                    if (event.text === "k") { step(-1); event.accepted = true }
                    else if (event.text === "j") { step(1); event.accepted = true }
                    else if (event.key === Qt.Key_Home) { root.focusSection(0); event.accepted = true }
                    else if (event.key === Qt.Key_End) { root.focusSection(root.sections.length - 1); event.accepted = true }
                  }
                  leftAlign: true
                  iconText: Icons.glyph(modelData.iconName)
                  text: modelData.label
                  selected: root.section === modelData.id
                  onClicked: { root.navCursor = index; root.section = modelData.id }
                }
              }
            }
          }
        }
      }

      // The same list for a narrow window, behind its menu button.
      SidebarSwitcher {
        id: switcher
        visible: root.narrow
        Layout.fillWidth: true
        title: Commons.I18n.t("settings.title")
        value: root.section
        options: root.sections.map(function(entry, i) {
          return {
            value: entry.id, label: entry.label, icon: Icons.glyph(entry.iconName),
            separator: i > 0 && root.sections[i - 1].group !== entry.group
          }
        })
        onChanged: function(value) { root.section = value }
        searching: narrowSearch.searching
        // After a search result: the row's control, which the landing
        // focused (or will, once the page has it).
        focusPage: function(reason) {
          if (root.landing) return true
          if (!root.landedFocus) return false
          root.landedFocus.forceActiveFocus(Qt.TabFocusReason)
          root.landedFocus = null
          return true
        }
        search: SettingsSearch {
          id: narrowSearch
          anchors.fill: parent
          settings: root
        }
      }

      // Section content. The page's padding at the top and bottom is the
      // view's own margin, not part of what scrolls: a long page (the
      // keybindings, the notification apps, a disk's parts) ends at the
      // padding, and no row is cut by the window's border. A page that
      // scrolls gets room after its last row, so the end can be scrolled up
      // from the window's bottom edge, as Windows Settings does; a page that
      // fits gets none, so it never scrolls for nothing.
      Flickable {
        id: content
        WheelScroll {}
        readonly property real endRoom: Style.spacing.panelPadding * 4
        Layout.fillWidth: true
        Layout.fillHeight: true
        Layout.topMargin: Style.spacing.panelPadding
        Layout.bottomMargin: Style.spacing.panelPadding
        clip: true
        contentWidth: width
        readonly property real pageHeight: root.shownLoader ? root.shownLoader.implicitHeight : 0
        contentHeight: pageHeight > height ? pageHeight + endRoom : pageHeight
        boundsBehavior: Flickable.StopAtBounds

        // The row a search result opened, marked a moment behind its text.
        Rectangle {
          id: rowMark
          property Item row: null
          function show(item) { row = item; markFade.restart() }
          readonly property real pad: Style.spacing.sm
          z: -1
          visible: row !== null
          x: (root.shownLoader ? root.shownLoader.x : 0) - pad
          width: (root.shownLoader ? root.shownLoader.width : 0) + pad * 2
          // The row's place in the page, summed up its parents so that any
          // of them moving (the page filling in above it) moves the mark.
          y: {
            var at = 0
            for (var p = row; p && p !== content.contentItem; p = p.parent) at += p.y
            return at - pad
          }
          height: row ? row.height + pad * 2 : 0
          radius: Style.radius.control
          color: Style.selectedFillFor(Commons.Color.foreground, Commons.Color.accent)
          SequentialAnimation {
            id: markFade
            PropertyAction { target: rowMark; property: "opacity"; value: 1 }
            PauseAnimation { duration: 1600 }
            NumberAnimation { target: rowMark; property: "opacity"; to: 0; duration: Style.duration(Style.motion.slow) }
            PropertyAction { target: rowMark; property: "row"; value: null }
          }
        }
        Connections {
          target: root
          function onSectionChanged() { rowMark.row = null }
        }

        // One Loader per page; only the open one is shown.
        Repeater {
          model: root.allSections
          delegate: Loader {
            id: pageLoader
            required property var modelData
            readonly property string sectionId: modelData.id
            // NetworkAction counts its runs on the nearest page host.
            readonly property bool settingsPageHost: true
            property int actions: 0
            readonly property bool shown: root.opened && root.section === sectionId
            // A page with a command of its own running says so with
            // `actionRunning`, as a window does to the shell.
            readonly property bool busy: actions > 0 || (item !== null && item.actionRunning === true)
            // Left (or the window closed) while busy: kept until seen again.
            property bool held: false
            // Less room at the sides in a narrow window, where the page needs it.
            // In a window wider than the page grows (a full-screen tile on a
            // large monitor), the page stays beside the list, as in Windows
            // Settings: centered, it stood some 500 px away from the rows
            // that open it.
            readonly property real side: root.narrow ? Style.spacing.panelPadding : Style.spacing.panelPadding * 2
            x: side
            width: Math.min(content.width - side * 2, Style.spacing.pageMaxWidth)
            visible: shown
            active: shown || busy || held || confirmDialog.owner === pageLoader
            source: root.pageSource(sectionId)
            onShownChanged: {
              held = !shown && busy
              if (!shown) return
              var kept = item !== null
              root.shownLoader = pageLoader
              // A page kept from before shows what is true now.
              if (kept && typeof item.refresh === "function") item.refresh()
            }
            onBusyChanged: root.busyPages += busy ? 1 : -1
            Component.onDestruction: if (busy) root.busyPages -= 1
            onLoaded: {
              if ("settings" in item) item.settings = root
              if ("target" in item) item.target = root.target
              if (shown) root.shownLoader = pageLoader
            }
          }
        }
      }
    }

    // Storage's question for a volume or a disk (D-376). It is the window's,
    // so it lies over the page list too, and a change goes on when the page
    // is left.
    StorageVolumeDialog {
      id: volumeDialogItem
      anchors.fill: parent
    }

    ConfirmDialog {
      id: confirmDialog
      anchors.fill: parent
      ownsKeys: true
      defaultIndex: 0
      property var onYes: null
      property var onNo: null
      property Item returnFocus: null
      // askToKeep: seconds left, and the question for that many.
      property int countdown: 0
      property var messageFor: null
      property real closedAt: 0
      // The page that asked. It stays loaded until its answer has run, so
      // an answer given as the page goes (Cancel on leaving it) still acts
      // on a live page.
      property Loader owner: null
      function finish() {
        closedAt = Date.now()
        opened = false
        onYes = null
        onNo = null
        countdown = 0
        messageFor = null
        if (returnFocus) returnFocus.forceActiveFocus()
        returnFocus = null
      }
      function answer(action) {
        finish()
        if (typeof action === "function") action()
        // Unless the answer asked again.
        if (!opened) owner = null
      }
      onCanceled: answer(onNo)
      onConfirmed: answer(onYes)
      Timer {
        interval: 1000
        repeat: true
        running: confirmDialog.opened && confirmDialog.countdown > 0
        onTriggered: {
          confirmDialog.countdown -= 1
          if (confirmDialog.countdown <= 0) confirmDialog.canceled()
          else if (confirmDialog.messageFor) confirmDialog.message = confirmDialog.messageFor(confirmDialog.countdown)
        }
      }
    }
  }
}
