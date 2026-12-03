import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons
import qs.Ui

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
    if (root.hasSection(root.section)) lastPageFile.setText(root.section + "\n")
    if (!root.target || root.target.section !== root.section) root.target = ({})
    // A question belongs to the page that asked it: leaving the page counts
    // as Cancel, as closing the window does (a display change goes back).
    if (confirmDialog.opened) confirmDialog.canceled()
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
    { id: "network", label: "Network", iconName: "net.network", group: 1 },
    // Only with a Bluetooth adapter, as the bar's panel and Reload › Bluetooth.
    { id: "bluetooth", label: "Bluetooth", iconName: "bluetooth", group: 1, visible: BluetoothControl.available },
    { id: "displays", label: "Displays", iconName: "display", group: 1 },
    { id: "sound", label: "Sound", iconName: "audio.speaker", group: 1 },
    { id: "input", label: "Input", iconName: "input.keyboard", group: 1 },
    { id: "keybindings", label: "Keybindings", iconName: "config.keybindings", group: 1 },
    { id: "appearance", label: "Appearance", iconName: "menu.appearance", group: 2 },
    { id: "fonts", label: "Fonts", iconName: "look.font", group: 2 },
    { id: "notifications", label: "Notifications", iconName: "notify.bell", group: 2 },
    { id: "apps", label: "Default apps", iconName: "menu.apps", group: 2 },
    { id: "power", label: "Power", iconName: "system.power", group: 3 },
    { id: "storage", label: "Storage", iconName: "disk", group: 3 },
    { id: "datetime", label: "Date & time", iconName: "time", group: 3 },
    { id: "users", label: "Users", iconName: "account.user", group: 4 },
    { id: "security", label: "Security", iconName: "security", group: 4 },
    { id: "ssh", label: "SSH & Git", iconName: "security.ssh", group: 4 },
    { id: "about", label: "About", iconName: "info", group: 5 }
  ]
  readonly property var sections: allSections.filter(function(entry) { return entry.visible !== false })
  function hasSection(id) { return root.sections.some(function(entry) { return entry.id === id }) }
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
    root.section = known ? wanted : root.lastPage()
    root.target = known && payload ? payload : {}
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
    root.opened = false
    root.textFields = []
    if (root.shell && root.manifest) root.shell.hide(root.manifest.id)
  }

  // Sections that show live state reload it on open and on Hyprland's monitor
  // and config events, so the window never shows a stale screen layout.
  function refresh() {
    if (root.page && typeof root.page.refresh === "function") root.page.refresh()
  }

  Connections {
    target: Hyprland
    function onRawEvent(event) {
      if (!root.opened) return
      var name = String(event.name)
      if (name.indexOf("monitor") === 0 || name === "configreloaded") {
        root.refresh()
        Hyprland.refreshMonitors()
        refitTimer.restart()
      }
    }
  }

  // A new scale or resolution changes the screen's logical size, and a
  // floating window keeps its old size and place, so it could end up off the
  // screen with the controls that undo the change. Size it to the screen
  // again and center it, once Hyprland has reported the new monitor size.
  // A tile is left alone: the layout already gave it its place.
  Timer {
    id: refitTimer
    interval: 400
    onTriggered: ownSize.refit(true)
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
    return !!(t.item || t.connection || t.device || t.anchor)
  }

  // The keyboard on the page list: the open page's row, or the menu button
  // that stands for the list in a narrow window.
  function focusSection(index) {
    if (root.narrow) { switcher.takeFocus(); return }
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
      case "appearance": return "AppearanceSection.qml"
      case "fonts": return "FontsSection.qml"
      case "apps": return "DefaultAppsSection.qml"
      case "about": return "AboutSection.qml"
      case "displays": return "DisplaysSection.qml"
      case "bluetooth": return "BluetoothSection.qml"
      case "sound": return "SoundSection.qml"
      default: return "NetworkSection.qml"
    }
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
  readonly property string windowTitle: "Settings"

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
    implicitWidth: Math.round(Math.min(Style.space(900), screenWidth * 0.85))
    implicitHeight: Math.round(Math.min(Style.space(680), screenHeight * 0.85))

    onVisibleChanged: {
      if (!visible && root.opened) root.close()
      // Start on the open section's entry, so Tab and Escape work at once.
      if (visible && !root.targetsItem()) Qt.callLater(function() { root.focusSection(root.currentSectionIndex()) })
    }
    GridLayout {
      id: frame
      anchors.fill: parent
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
          root.ask("Close Settings and discard what you typed?", "Discard", function() { root.close() }, true, "Keep editing")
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
        color: Util.alpha(Commons.Color.foreground, 0.04)

        ColumnLayout {
          anchors.fill: parent
          anchors.margins: Style.spacing.panelPadding
          spacing: Style.spacing.sm

          // The window's name, quieter than the page title beside it.
          Text {
            text: "Settings"
            color: Commons.Color.textSecondary
            font.family: Style.font.family
            font.pixelSize: Style.font.title
            font.bold: true
            Layout.bottomMargin: Style.spacing.lg
          }

          // The pages. In a window too low for all of them (its own size
          // is, with every page listed) the list scrolls, with a scrollbar
          // in the sidebar's padding to say so, and the row the keyboard is
          // on is brought into view.
          Flickable {
            id: navList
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
                    height: Math.max(1, Style.space(1))
                    color: Util.alpha(Commons.Color.foreground, 0.12)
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
        title: "Settings"
        value: root.section
        options: root.sections.map(function(entry, i) {
          return {
            value: entry.id, label: entry.label, icon: Icons.glyph(entry.iconName),
            separator: i > 0 && root.sections[i - 1].group !== entry.group
          }
        })
        onChanged: function(value) { root.section = value }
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
