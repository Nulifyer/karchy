import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import Karchy.Files
import "../settings" as Settings
import "../settings/StorageModel.js" as StorageModel
import "Model.js" as Model

// One Files window (Window.qml holds them all). Explorer's arrangement,
// which people know: the navigation pane (Home, the pinned folders, Drives
// with each drive, the network locations, the Trash), the address bar with
// Back, Forward and Up, the search box, the command bar, the folder, and a
// status line. Drives is the "This PC" view. A share opens by its address
// (smb://nas/media or \\nas\media) and asks for its password in the window;
// pinned folders are the GTK bookmarks, so the file picker has them too, and
// each folder keeps its own view (Details or Icons, and its sort).
//
// The folder is read, sorted, searched and watched by Karchy.Files
// (native/files) off the drawing thread; copies, moves and the Trash run
// there too, with progress, a question when a name is taken, and Undo.
//
// A file opens in the app chosen for its type (Settings › Default apps), a
// program runs, and a type no app opens asks which (Open with…).
//
// Keyboard: as Explorer's. Ctrl+L or Alt+D the address, Ctrl+F or Ctrl+E
// the search box (typing filters the folder, Enter searches its subfolders),
// Alt+Left/Right back and forward, Alt+Up or Backspace up, Ctrl+X/C/V, F2
// rename, Delete to the Trash, Shift+Delete delete, Ctrl+Shift+N new
// folder, Alt+Enter Properties, Ctrl+H hidden items, Ctrl+1/Ctrl+2
// Details/Icons, Ctrl+Z undo, F5 refresh, Ctrl+N a new window, Ctrl+W
// close. Escape clears the search, then the selection; as in Explorer it
// never closes the window.
Item {
  id: root

  // Window.qml: the other windows, and which one was used last.
  property var host: null
  property bool opened: true
  // The window used last: it answers the questions no one window asked (a
  // drive's password; a job's goes to the window that started it).
  readonly property bool isActive: root.host !== null && root.host.activeWindow === root
  // Whether a job's question opens here (Window.qml › askerOf).
  function asksFor(jobId) { return root.host !== null ? root.host.askerOf(jobId) === root : true }
  readonly property bool windowActive: frame.Window.active
  onWindowActiveChanged: if (root.windowActive && root.host) root.host.activeWindow = root

  readonly property string home: FileOps.home
  property string location: ""
  property var backStack: []
  property var forwardStack: []
  readonly property bool atDrives: location === Model.drives
  readonly property bool atTrash: location === Model.trash
  property string filter: ""
  property double nowMs: Date.now()
  // The folder's own view: Details or Icons, and how it sorts.
  property string layout: "details"
  // Disk usage: the folder as a map of what takes up its space, beside its
  // list sorted by size (UsageMap). It stays on from folder to folder until
  // Details or Icons is chosen, and is no folder's own view.
  property bool usage: false
  readonly property bool usageShown: root.usage && folder.search === ""
  // What a toast says, and what its button undoes.
  property string toastText: ""
  property bool toastUndo: false
  // Why the folder couldn't be shown, from connecting to its server.
  property string connectError: ""
  property bool connecting: false
  // Jobs started here: their verb and what they had, for the toast.
  property var started: ({})
  // A name to select once the folder has it (a new folder, a pasted file).
  property string reveal: ""
  // More names to select with it (several files shown at once).
  property var revealMore: []
  property bool renameRevealed: false

  readonly property bool narrow: window.width < Style.spacing.windowNarrow
  // Narrower still for the text size (a 480 px tile at a large text size):
  // New, and the Trash's Restore and Delete, keep their icons too, named on
  // hover, so the command bar fits.
  readonly property bool tight: window.width < Style.size(360)
  readonly property var volume: FileOps.volumeOf(location)
  // The status line's free space. Read again when the folder's contents
  // change, and when a job ends (a copy or a delete anywhere can change it),
  // once what the job wrote is on the disk: btrfs counts it only then.
  property int spaceReads: 0
  readonly property var space: { spaceReads; return atDrives || atTrash ? ({}) : FileOps.space(location) }
  function readSpace() {
    root.spaceReads++
    const id = FileOps.settle(root.location)
    if (id >= 0) root.whenAnswered(id, function() { root.spaceReads++ })
  }
  readonly property var pins: Model.parseBookmarks(bookmarks.text())
  readonly property bool pinned: Model.pinIndex(pins, location) !== -1
  // A read-only drive or another person's folder can be looked in, not
  // changed: New, Paste, Cut, Rename and Delete are off there.
  readonly property bool canWrite: !atDrives && !atTrash && !Model.isServer(location) && folder.writable
  // The Trash's items can always be deleted.
  readonly property bool canRemove: atTrash || folder.writable
  readonly property int selected: folder.selectedCount

  // ------------------------------------------------------------ answers

  // What Karchy.Files does with files or servers runs on its background
  // threads (a share that stops answering mustn't freeze the shell): a call
  // returns an id, and its answer comes later. Each window keeps what to do
  // with the answers to its own calls; FileOps' answers reach every window.
  property var waiting: ({})
  function whenAnswered(id, then) {
    const next = Object.assign({}, root.waiting)
    next[id] = then
    root.waiting = next
  }
  Connections {
    target: FileOps
    function onAnswered(id, result) {
      const then = root.waiting[id]
      if (!then) return
      const next = Object.assign({}, root.waiting)
      delete next[id]
      root.waiting = next
      then(result)
    }
  }

  // ------------------------------------------------------------ the picker

  // Another app's Open or Save dialog (D-207): the request FilePicker brought
  // (Model.js › the picker has its shape), or null for a Files window.
  property var picker: null
  readonly property bool picking: root.picker !== null
  readonly property var pickerWords: root.picking ? Model.pickerWords(root.picker) : ({})
  readonly property bool pickerSaving: root.picking && root.pickerWords.saving
  readonly property bool pickerFolder: root.picking && root.pickerWords.folder
  // The type chosen in the type box, an index into the request's filters.
  property int pickerFilter: -1
  // The app's own choices (a checkbox, or a list): id -> value.
  property var pickerChoices: ({})
  property string pickerError: ""
  // The window opens under a title Hyprland's picker rule knows (it floats
  // in front, as a dialog does); once placed it shows the app's title.
  property bool pickerPlaced: false
  readonly property string pickerMark: root.picking ? "Files picker " + root.picker.id : "" // i18n: ignore (Hyprland's rule matches it)

  function startPicker(request) {
    root.picker = request
    const filters = request.filters || []
    root.pickerFilter = request.currentFilter >= 0 ? request.currentFilter : (filters.length ? 0 : -1)
    const choices = {}
    ;(request.choices || []).forEach(function(c) { choices[c.id] = c.value })
    root.pickerChoices = choices
    const remembered = root.viewState.pickerFolders ? root.viewState.pickerFolders[request.app || ""] : ""
    root.go(Model.pickerStart(request, remembered, root.home))
    nameField.text = request.kind === "save" ? (request.currentName || FileOps.nameOf(request.currentFile || "")) : ""
  }

  // The selection fills the file name box, as in Windows' dialogs.
  function pickerFromSelection() {
    if (!root.picking || nameField.activeFocus) return
    const picked = folder.selectedEntries().filter(function(e) { return root.pickerFolder ? e.isDir : !e.isDir })
    if (picked.length === 0) return
    nameField.text = Model.pickerNameText(picked.map(function(e) { return e.name }))
    root.pickerError = ""
  }

  // Open, Save or Select Folder.
  function pickerAccept() {
    if (!root.picking) return
    root.pickerError = ""
    const typed = nameField.text.trim()
    if (root.pickerFolder) {
      const chosen = folder.selectedEntries().filter(function(e) { return e.isDir })
      const named = Model.pickerNames(typed)
      const target = chosen.length && Model.pickerNameText(chosen.map(function(e) { return e.name })) === typed
        ? chosen[0].location
        : named.length === 1 && named[0] !== FileOps.nameOf(root.location) ? Model.pickerTarget(root.location, named[0]) : root.location
      root.whenAnswered(FileOps.lookup(FileOps.normalize(target)), function(r) {
        if (!r.isDir) { root.pickerError = Commons.I18n.t("files.notAFolder").arg(typed); return }
        if (root.picker.kind !== "savefiles") { root.pickerFinish([FileOps.normalize(target)]); return }
        const dir = FileOps.normalize(target)
        root.pickerFinish((root.picker.files || []).map(function(f) { return Model.pickerTarget(dir, f) }))
      })
      return
    }
    if (!root.pickerSaving) {
      const chosen = folder.selectedEntries().filter(function(e) { return !e.isDir })
      if (chosen.length && Model.pickerNameText(chosen.map(function(e) { return e.name })) === typed) {
        root.pickerFinish(chosen.map(function(e) { return e.path !== "" ? e.path : e.location }))
        return
      }
      const names = Model.pickerNames(typed)
      if (names.length === 0) { root.pickerError = Commons.I18n.t("files.chooseFile"); return }
      if (names.length > 1 && !root.pickerWords.multiple) { root.pickerError = Commons.I18n.t("files.chooseOne"); return }
      const targets = names.map(function(n) { return FileOps.normalize(Model.pickerTarget(root.location, n)) })
      root.whenAnswered(FileOps.lookup(targets[0]), function(r) {
        if (r.isDir && targets.length === 1) { root.go(targets[0]); nameField.text = ""; return }
        if (!r.exists) { root.pickerError = Commons.I18n.t("files.notHere").arg(names[0]); return }
        root.pickerFinish(targets)
      })
      return
    }
    if (typed === "") { root.pickerError = Commons.I18n.t("files.typeName"); return }
    // A file a search found is saved over where it is, as in Windows' dialogs.
    const found = folder.selectedEntries().filter(function(e) { return !e.isDir && e.folder !== "" && e.name === typed })
    const target = FileOps.normalize(found.length === 1 ? found[0].location : Model.pickerTarget(root.location, typed))
    if (target === "") { root.pickerError = Commons.I18n.t("files.badName").arg(typed); return }
    root.whenAnswered(FileOps.lookup(target), function(r) {
      if (r.isDir) { root.go(target); nameField.text = ""; return }
      // A GTK 3 app that asks this itself says so (confirmOverwrite false,
      // D-209), so the question isn't asked twice.
      if (!r.exists || root.picker.confirmOverwrite === false) { root.pickerFinish([target]); return }
      root.confirm({
        message: Commons.I18n.t("files.replaceAsk").arg(FileOps.nameOf(target)),
        confirmText: Commons.I18n.t("files.replace"),
        run: function() { root.pickerFinish([target]) }
      })
    })
  }

  // The answer: file:// addresses the app can open (a share's through its
  // gvfs folder), the app's choices, and the type chosen.
  function pickerFinish(locations) {
    const uris = []
    for (let i = 0; i < locations.length; i++) {
      const path = FileOps.localPath(locations[i])
      if (path === "") {
        root.pickerError = Commons.I18n.t("files.notGivable")
        return
      }
      uris.push(FileOps.uriOf(path))
    }
    const choices = Object.keys(root.pickerChoices).map(function(k) { return [k, String(root.pickerChoices[k])] })
    root.rememberPickerFolder()
    FilePicker.finish(root.picker.id, 0, { uris: uris, choices: choices, currentFilter: root.pickerFilter })
    root.close()
  }

  // The next dialog of the same app opens where this one was.
  function rememberPickerFolder() {
    if (!root.picking || root.atDrives || root.atTrash || root.location === "") return
    const next = JSON.parse(JSON.stringify(root.viewState || {}))
    next.pickerFolders = next.pickerFolders || {}
    next.pickerFolders[root.picker.app || ""] = root.location
    root.viewState = next
    viewsFile.setText(JSON.stringify(next, null, 1) + "\n")
  }

  Connections {
    target: FilePicker
    enabled: root.picking
    // The app stopped waiting.
    function onCloseRequested(id) { if (id === root.picker.id) root.close() }
  }
  Connections {
    target: folder
    enabled: root.picking
    function onSelectionChanged() { root.pickerFromSelection() }
  }
  // Placed by Hyprland under its first title: now the app's own.
  Connections {
    target: Hyprland
    enabled: root.picking && !root.pickerPlaced
    function onRawEvent(event) {
      if (String(event.name) !== "openwindow") return
      const ours = "," + Quickshell.appId + "," + root.pickerMark
      if (String(event.data).slice(-ours.length) === ours) root.pickerPlaced = true
    }
  }
  // Once, if that event never comes: the app's title all the same.
  Timer {
    running: root.picking && root.opened && !root.pickerPlaced
    interval: 2000
    onTriggered: root.pickerPlaced = true
  }

  // ------------------------------------------------------------ open, go

  // { location, select: [locations], properties, usage }: a folder, a file (its
  // folder with the file selected: "Show in folder"), or files in one
  // folder to select; `properties` opens their Properties too, `usage` shows
  // the folder in Disk usage.
  function open(payload) {
    payload = payload || {}
    if (payload.picker) { root.startPicker(payload.picker); return }
    const raw = String(payload.location || "")
    const asked = raw === Model.drives ? Model.drives : raw !== "" ? FileOps.normalize(raw) : ""
    const select = (Array.isArray(payload.select) ? payload.select : []).map(function(l) { return FileOps.normalize(String(l)) })
      .filter(function(l) { return l !== "" })
    const show = function(items) {
      root.reveal = FileOps.nameOf(items[0])
      root.revealMore = items.map(function(l) { return FileOps.nameOf(l) })
      root.go(FileOps.parentOf(items[0]))
    }
    root.nowMs = Date.now()
    if (payload.usage === true && Model.canMeasure(asked)) root.showUsage(asked)
    else if (asked === Model.drives || asked === Model.trash || Model.isRemote(asked)) root.go(asked)
    else if (select.length > 0) show(select)
    else if (asked !== "") {
      // A file shows its folder with it selected; whether it is one is
      // asked off the shell's thread.
      root.whenAnswered(FileOps.lookup(asked), function(r) {
        if (r.exists && !r.isDir) show([asked])
        else root.go(asked)
      })
    } else if (root.location === "") root.go(root.home)
    if (payload.properties === true && asked !== "") {
      const list = select.length ? select : [asked]
      Qt.callLater(function() { propertiesDialog.show(list) })
    }
    // An archive opened from elsewhere (Files is the archive app): its
    // folder, the archive selected, and Extract All.
    if (payload.extract) Qt.callLater(function() { extractDialog.show(FileOps.normalize(String(payload.extract))) })
  }

  function close() {
    if (!root.opened) return
    // A dialog closed without a choice is canceled.
    if (root.picking && FilePicker.pending(root.picker.id)) FilePicker.finish(root.picker.id, 1)
    root.opened = false
    if (root.host) root.host.windowClosed(root)
  }

  function go(target, how) {
    target = String(target || "")
    if (target === "" || target === root.location) { if (target !== "") folder.reload(); return }
    if (how !== "history") {
      if (root.location !== "") root.backStack = root.backStack.concat([root.location]).slice(-50)
      root.forwardStack = []
    }
    root.saveView()
    if (root.usage && !Model.canMeasure(target)) root.endUsage()
    folder.search = ""
    if (view.renaming >= 0) view.endRename()
    root.connecting = false
    root.location = target
    root.filter = ""
    root.connectError = ""
    filterField.text = ""
    const fromAddress = addressBar.editing
    addressBar.stopEditing()
    root.loadView()
    if (target !== Model.drives) folder.location = target
    root.applyUsage()
    drives.active = root.opened
    if (target === Model.drives) drives.refresh()
    // The keyboard follows into the page when it was in the page.
    if (fromAddress || view.activeFocus || drivesView.activeFocus) Qt.callLater(root.focusPage)
  }
  function focusPage() {
    // A Save dialog opens on its file name, the name selected without its
    // extension, as Windows' Save As does: typing replaces it.
    if (root.pickerSaving) {
      nameField.forceActiveFocus(Qt.OtherFocusReason)
      if (!root.pickerNameShown) {
        root.pickerNameShown = true
        // After the field has taken the keyboard, which puts the cursor at the end.
        Qt.callLater(function() {
          const dot = nameField.text.lastIndexOf(".")
          nameField.select(0, dot > 0 ? dot : nameField.text.length)
        })
      }
      return
    }
    if (root.atDrives) drivesView.forceActiveFocus(Qt.OtherFocusReason)
    else view.forceActiveFocus(Qt.OtherFocusReason)
  }
  property bool pickerNameShown: false
  function back() {
    if (root.backStack.length === 0) return
    const prev = root.backStack[root.backStack.length - 1]
    root.forwardStack = [root.location].concat(root.forwardStack)
    root.backStack = root.backStack.slice(0, -1)
    root.reveal = FileOps.nameOf(root.location)
    root.go(prev, "history")
  }
  function forward() {
    if (root.forwardStack.length === 0) return
    const next = root.forwardStack[0]
    root.backStack = root.backStack.concat([root.location])
    root.forwardStack = root.forwardStack.slice(1)
    root.go(next, "history")
  }
  function up() {
    if (root.atDrives || root.atTrash) return
    const parent = FileOps.parentOf(root.location)
    if (parent === "") { root.go(Model.drives); return }
    root.reveal = FileOps.nameOf(root.location)
    root.go(parent)
  }

  // A typed address: a folder, a file (its folder, the file selected), or
  // a share; anything else is said under the bar.
  function submitAddress(text) {
    const t = text.trim()
    if (t.toLowerCase() === "drives") { root.go(Model.drives); return }
    const target = FileOps.normalize(t)
    if (target === "") {
      addressBar.error = Commons.I18n.t("files.cantFind").arg(t)
      return
    }
    if (Model.isRemote(target) || target === Model.trash) { root.go(target); return }
    root.whenAnswered(FileOps.lookup(target), function(r) {
      if (r.isDir) root.go(target)
      else if (r.exists) { root.reveal = FileOps.nameOf(target); root.go(FileOps.parentOf(target)) }
      else addressBar.error = Commons.I18n.t("files.cantFind").arg(t)
    })
  }

  // ------------------------------------------------------------ views

  // ~/.local/state/karchy/files/views.json: each folder's layout and sort,
  // and whether hidden items show. A folder is listed only once its view
  // differs from its default (Model.defaultSort: Downloads newest first),
  // so a sort picked in one folder stays in that folder.
  property var viewState: ({})
  readonly property string downloads: FileOps.userDir("DOWNLOAD")
  function loadView() {
    if (root.usage) return
    let v = root.viewState.folders ? root.viewState.folders[root.location] : null
    const d = Model.defaultSort(root.location, root.downloads, root.home)
    root.layout = v && v.layout ? v.layout : (root.location === Model.trash ? "details" : (root.viewState.layout || "details"))
    folder.setFolderSort(v && v.sort ? v.sort : d.sort, v && v.sort ? !!v.desc : d.desc)
    folder.showHidden = !!root.viewState.showHidden
  }
  function saveView() {
    if (root.location === "" || root.atDrives || root.usage) return
    const next = JSON.parse(JSON.stringify(root.viewState || {}))
    next.folders = next.folders || {}
    // The folder's own sort: a search's isn't kept.
    const mine = { layout: root.layout, sort: folder.folderSortKey, desc: folder.folderSortDescending }
    const d = Model.defaultSort(root.location, root.downloads, root.home)
    const plain = mine.layout === (root.atTrash ? "details" : (next.layout || "details")) && mine.sort === d.sort && mine.desc === d.desc
    if (plain) delete next.folders[root.location]
    else next.folders[root.location] = mine
    next.showHidden = folder.showHidden
    // Written only when it changed: every folder opened calls this.
    const text = JSON.stringify(next, null, 1) + "\n"
    if (text === JSON.stringify(root.viewState || {}, null, 1) + "\n") return
    root.viewState = next
    viewsFile.setText(text)
  }
  function setLayout(name) {
    if (root.usage) root.endUsage()
    root.layout = name
    root.saveView()
  }

  // ------------------------------------------------------------ Disk usage

  // Measures `location` (this folder when none is given) and shows it. Hidden
  // items show too: they are often what takes the space.
  function showUsage(location) {
    if (location && location !== root.location) root.go(location)
    if (root.usage || root.picking || !Model.canMeasure(root.location)) return
    root.usage = true
    folder.showHidden = true
    folder.setFolderSort("size", true)
    root.applyUsage()
  }
  function endUsage() {
    root.usage = false
    disk.clear()
    folder.used = ({})
    root.loadView()
  }
  // A folder under the one measured shows at once; any other is measured.
  function applyUsage() {
    if (!root.usage) return
    if (!disk.covers(root.location)) { disk.measure(root.location); return }
    folder.used = disk.measuring ? ({}) : disk.sizes(root.location)
  }
  DiskUsage {
    id: disk
    onChanged: root.applyUsage()
    // What changed here while it was measured.
    onMeasuringChanged: if (!measuring && root.usage) refresh(root.location)
  }
  // What goes to the Trash still takes its space, there.
  readonly property string trashFiles: (Quickshell.env("XDG_DATA_HOME") || root.home + "/.local/share") + "/Trash/files"

  FileView {
    id: viewsFile
    path: (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state") + "/karchy/files/views.json"
    blockLoading: true
    atomicWrites: true
    printErrors: false
    watchChanges: true
    onFileChanged: reload()
    // A new window opens its folder before this has been read: the folder's
    // own view is applied once it has.
    onLoaded: {
      try { root.viewState = JSON.parse(text()) || {} } catch (e) { root.viewState = {} }
      if (root.location !== "") root.loadView()
    }
  }

  // ------------------------------------------------------------ pins

  FileView {
    id: bookmarks
    path: (Quickshell.env("XDG_CONFIG_HOME") || Quickshell.env("HOME") + "/.config") + "/gtk-3.0/bookmarks"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
  }
  function pin(location) {
    if (Model.pinIndex(root.pins, location) !== -1) return
    bookmarks.setText(Model.bookmarksText(root.pins.concat([{ uri: Model.uriFor(location), location: location, label: "" }])))
    root.toast(Commons.I18n.t("files.pinned").arg(Model.placeName(location, root.home)), false)
  }
  function unpin(location) {
    bookmarks.setText(Model.bookmarksText(root.pins.filter(function(p) { return p.location !== location })))
  }
  function movePin(location, step) {
    const list = root.pins.slice()
    const i = Model.pinIndex(list, location), j = i + step
    if (i < 0 || j < 0 || j >= list.length) return
    const t = list[i]; list[i] = list[j]; list[j] = t
    bookmarks.setText(Model.bookmarksText(list))
  }

  // ------------------------------------------------------------ the sidebar

  readonly property var sideRows: {
    const rows = [{ label: Commons.I18n.t("files.home"), icon: "files.home", location: root.home }]
    if (root.pins.length) rows.push({ kind: "heading", label: Commons.I18n.t("files.pinnedHeading") })
    root.pins.forEach(function(p) {
      rows.push({ label: p.label || Model.placeName(p.location, root.home), icon: Model.pinGlyph(p.location), location: p.location, pin: true })
    })
    rows.push({ kind: "heading", label: "" })
    rows.push({ label: Commons.I18n.t("files.drives"), icon: "files.drives", location: Model.drives })
    drives.devices.forEach(function(d) {
      rows.push({ label: d.name, icon: d.kind === "usb" ? "disk.usb" : d.kind === "phone" ? "files.phone" : "disk",
        location: d.state === "open" ? d.target : "", place: d, indent: true, busy: drives.mounting === d.path })
    })
    if (drives.network.length) {
      rows.push({ kind: "heading", label: Commons.I18n.t("files.network") })
      drives.network.forEach(function(d) {
        rows.push({ label: d.name, icon: "files.network", location: d.state === "open" ? d.target : "", place: d })
      })
    }
    rows.push({ kind: "heading", label: "" })
    rows.push({ label: Commons.I18n.t("files.trash"), icon: "files.trash", location: Model.trash })
    return rows
  }

  function chooseSide(row) {
    if (row.location) root.go(row.location)
    else if (row.place) drives.open(row.place)
  }

  // ------------------------------------------------------------ files

  function openRow(i) {
    const e = folder.get(i)
    if (!e.name) return
    if (e.isDir) { root.go(e.location); return }
    if (root.picking) {
      folder.selectOnly(i)
      nameField.text = e.name
      root.pickerAccept()
      return
    }
    root.openEntry(e)
  }

  // A program that may run runs; a launcher that may run starts its app;
  // anything else opens in the app chosen for its type, and a type no app
  // opens asks which.
  function openEntry(e) {
    const path = e.path !== "" ? e.path : e.location
    const action = Model.openAction(e)
    // A program runs in its own folder, as one started from Explorer does.
    if (action === "run") { root.launch(["sh", "-c", 'cd "$1" && exec "$2"', "run", FileOps.parentOf(path), path]); return }
    if (action === "launch") { root.launch(["gio", "launch", path]); return }
    if (action === "broken") { root.toast(Commons.I18n.t("files.brokenLink").arg(e.name), false); return }
    if (action === "blocked") {
      root.confirm({
        message: Commons.I18n.t("files.blockedProgram").arg(e.name),
        confirmText: Commons.I18n.t("files.properties"),
        destructive: false,
        run: function() { propertiesDialog.show([path]) }
      })
      return
    }
    const app = Apps.defaultFor(e.mime)
    // An archive opens in Extract All, unless another app was chosen for it.
    if (e.kind === "archive" && e.path !== "" && (!app.id || app.id === "karchy-files.desktop")) { extractDialog.show(e.path); return }
    if (!app.id) { openWithDialog.show(e); return }
    root.launch(["gtk-launch", app.id, path])
  }

  function openWith(e) {
    openWithDialog.show(e)
  }

  // In its own scope under app-graphical.slice, as the launcher starts apps,
  // so an app doesn't belong to the shell.
  function launch(argv) {
    Util.execArgv(["sh", "-c", 'if command -v uwsm-app >/dev/null; then exec setsid uwsm-app -- "$@"; else exec setsid "$@"; fi', "sh"].concat(argv))
  }

  // Properties of the selection, or of the folder itself.
  function properties() {
    const list = root.selected ? root.selection() : (root.atDrives || root.atTrash ? [] : [root.location])
    if (list.length) propertiesDialog.show(list)
  }

  // The folder an item is in, with it selected (a search result's).
  function openLocation(e) {
    const parent = FileOps.parentOf(e.location)
    root.reveal = e.name
    root.revealMore = []
    if (parent !== root.location) { root.go(parent); return }
    // The search's own folder: the search ends and the list is the folder.
    filterField.text = ""
    folder.search = ""
  }

  function openTerminal(location) {
    Util.execArgv(["xdg-terminal-exec", "--dir=" + FileOps.localPath(location)])
  }

  function selection() { return folder.selectedLocations() }

  // Not in the Trash: a file cut there and pasted elsewhere would leave its
  // .trashinfo behind (Restore puts it back).
  function cut() { if (root.selected && root.canWrite) { FileOps.setClipboard(root.selection(), true); root.toast(Commons.I18n.t("files.readyToMove").arg(Model.countText(root.selected)), false) } }
  function copy() { if (root.selected) { FileOps.setClipboard(root.selection(), false); root.toast(Commons.I18n.t("files.readyToCopy").arg(Model.countText(root.selected)), false) } }

  function paste(into) {
    const target = into || root.location
    if (!FileOps.clipboardHasFiles || !root.canWrite) return
    const list = FileOps.clipboardLocations
    if (FileOps.clipboardIsCut) {
      // Cut and pasted where it already is: nothing to move, and the files
      // stay cut, as in Explorer.
      const moving = list.filter(function(l) { return FileOps.parentOf(l) !== target })
      if (moving.length === 0) return
      root.track(FileOps.move(moving, target), "Moved", moving.length, target)
      FileOps.clearClipboard()
    } else root.track(FileOps.copy(list, target), "Copied", list.length, target)
  }

  function trashSelection() {
    if (!root.selected || !root.canRemove) return
    if (root.atTrash) { root.askDelete(); return }
    if (!folder.isLocal) { root.askDelete(); return }
    const list = root.selection()
    root.track(FileOps.trash(list), "Moved to the Trash", list.length, "")
  }

  function askDelete() {
    const list = root.selection()
    if (!list.length || !root.canRemove) return
    root.confirm({
      message: list.length === 1
        ? Commons.I18n.t("files.deleteOneAsk").arg(folder.get(folder.indexOfName(folder.selectedNames()[0])).name)
        : Commons.I18n.tn("files.deleteManyAsk", list.length).arg(Model.number(list.length)),
      confirmText: Commons.I18n.t("common.delete"),
      run: function() { root.track(FileOps.deleteForever(list), "Deleted", list.length, "") }
    })
  }

  function restoreSelection() {
    const list = root.selection()
    if (list.length) root.track(FileOps.restore(list), "Restored", list.length, "")
  }

  function emptyTrash() {
    root.confirm({
      message: Commons.I18n.t("files.emptyTrashAsk"),
      confirmText: Commons.I18n.t("files.emptyTrash"),
      run: function() { root.track(FileOps.emptyTrash(), "Emptied the Trash", 0, "") }
    })
  }

  function newFolder() {
    if (!root.canWrite) return
    root.made(FileOps.makeFolder(root.location, Commons.I18n.t("files.newFolderName")), root.location)
  }

  // A new folder or file, once made: selected, with its name to type.
  function made(id, where) {
    root.whenAnswered(id, function(r) {
      if (r.error) { root.toast(r.error, false); return }
      if (root.location !== where) return
      root.reveal = FileOps.nameOf(r.location)
      root.renameRevealed = true
      folder.reload()
    })
  }

  function newFile(template) {
    if (!root.canWrite) return
    root.made(FileOps.makeFile(root.location, template ? template.name : Commons.I18n.t("files.newFileName"), template ? template.path : ""), root.location)
  }

  function rename() {
    if (root.selected !== 1 || !root.canWrite) return
    view.startRename(folder.indexOfName(folder.selectedNames()[0]))
  }

  // A rename being done: the field stays until it is, and Enter and the
  // field losing the keyboard don't send it twice.
  property bool renameSent: false
  function commitRename(row, name) {
    if (root.renameSent) return
    const e = folder.get(row)
    if (!e.name || name === e.name) { view.endRename(); return }
    root.renameSent = true
    const where = root.location
    root.whenAnswered(FileOps.rename(e.location, name), function(r) {
      root.renameSent = false
      if (r.error) { if (root.location === where) view.renameError = r.error; return }
      if (root.location !== where) return
      root.reveal = FileOps.nameOf(r.location)
      view.endRename()
      folder.reload()
    })
  }

  function copyPath() {
    const list = root.selected ? root.selection() : [root.location]
    FileOps.copyText(list.join("\n"))
    root.toast(list.length === 1 ? Commons.I18n.t("files.pathCopied") : Commons.I18n.tn("files.pathsCopied", list.length).arg(Model.number(list.length)), false)
  }

  // What a drop would do, "move" or "copy", and "" when the place can't take
  // the files: onto the Trash it trashes; on the same drive it moves, onto
  // another it copies, as Explorer does; Ctrl copies, Shift moves.
  function dropAction(locations, target, modifiers) {
    if (target === root.location && target !== Model.trash && !root.canWrite) return ""
    const ok = Model.droppable(locations, target, FileOps.parentOf)
    if (ok.length === 0) return ""
    return target === Model.trash ? "move" : Model.dropAction(FileOps.sameDevice(ok[0], target), modifiers)
  }

  function dropFiles(locations, target, modifiers) {
    const action = root.dropAction(locations, target, modifiers)
    if (action === "") return
    const ok = Model.droppable(locations, target, FileOps.parentOf)
    if (target === Model.trash) root.track(FileOps.trash(ok), "Moved to the Trash", ok.length, "")
    else if (action === "move") root.track(FileOps.move(ok, target), "Moved", ok.length, target)
    else root.track(FileOps.copy(ok, target), "Copied", ok.length, target)
  }

  // A job that was refused before it started (a folder into itself) is 0.
  function track(id, verb, count, target, after) {
    if (!id) { root.toast(FileOps.lastError(), false); return }
    const next = Object.assign({}, root.started)
    next[id] = { verb: verb, count: count, target: target, after: after }
    root.started = next
  }

  Connections {
    target: FileOps
    function onJobFinished(id, ok, message, touched, result) {
      const info = root.started[id]
      // What was pasted or dropped here is selected, as Explorer does.
      const landed = info && info.target === root.location && result && result.landed ? result.landed : []
      if (landed.length > 0) {
        root.reveal = FileOps.nameOf(landed[0])
        root.revealMore = landed.map(function(l) { return FileOps.nameOf(l) })
      }
      if (touched.indexOf(root.location) !== -1 || touched.indexOf(folder.location) !== -1) folder.reload()
      if (root.usage) touched.concat([root.trashFiles]).forEach(function(t) {
        disk.refresh(t, (result && result.landed || []).filter(function(l) { return FileOps.parentOf(l) === t }).map(function(l) { return FileOps.nameOf(l) }))
      })
      drives.refresh()
      root.readSpace()
      // The window that ran the job asks whether the disk is now low
      // (karchy-disk-space); a failed copy may have filled it.
      if (info) Quickshell.execDetached(["karchy-disk-space", "check"])
      if (!info || !ok) return
      if (info.after) { info.after(touched); return }
      // A copy, move or Trash counts what it did: the items skipped at a
      // name already taken aren't in it, and when it did nothing it says
      // nothing. Undo is offered only for a job that added a step, so it
      // never takes back an earlier one.
      const counted = ["Moved", "Copied", "Moved to the Trash"].indexOf(info.verb) !== -1
      const count = counted ? result.handled : info.count
      if (counted && count === 0) return
      root.toast(root.doneText(info.verb, count, info.target), counted && result.undoable)
    }
  }

  // What a finished job says: "Moved 3 items to Documents", "Deleted".
  function doneText(verb, count, target) {
    const what = count > 0 ? Model.countText(count) : ""
    const where = target ? Model.placeName(target, root.home) : ""
    if (verb === "Moved to the Trash") return Commons.I18n.t("files.doneTrashed").arg(what)
    if (count > 0 && where !== "" && verb === "Moved") return Commons.I18n.t("files.doneMovedTo").arg(what).arg(where)
    if (count > 0 && where !== "" && verb === "Copied") return Commons.I18n.t("files.doneCopiedTo").arg(what).arg(where)
    const done = { "Moved": [Commons.I18n.t("files.doneMoved"), Commons.I18n.t("files.verbMoved")],
      "Copied": [Commons.I18n.t("files.doneCopied"), Commons.I18n.t("files.verbCopied")],
      "Deleted": [Commons.I18n.t("files.doneDeleted"), Commons.I18n.t("files.verbDeleted")],
      "Restored": [Commons.I18n.t("files.doneRestored"), Commons.I18n.t("files.verbRestored")],
      "Emptied the Trash": [Commons.I18n.t("files.verbEmptied"), Commons.I18n.t("files.verbEmptied")],
      "Extracted": [Commons.I18n.t("files.verbExtracted"), Commons.I18n.t("files.verbExtracted")],
      "Compressed": [Commons.I18n.t("files.verbCompressed"), Commons.I18n.t("files.verbCompressed")] }[verb]
    if (!done) return verb
    return count > 0 ? done[0].arg(what) : done[1]
  }

  function toast(text, undo) {
    root.toastText = text
    root.toastUndo = undo
    toastTimer.restart()
  }
  Timer { id: toastTimer; interval: 6000; onTriggered: root.toastText = "" }

  // ------------------------------------------------------------ the folder

  FolderModel {
    id: folder
    types: root.picking && root.pickerFilter >= 0 && root.picker.filters[root.pickerFilter] ? root.picker.filters[root.pickerFilter].rules : []
    dirsOnly: root.pickerFolder
    filter: root.filter
    onLoaded: function(fresh) {
      root.nowMs = Date.now()
      if (root.reveal !== "") {
        if (view.revealName(root.reveal, true)) {
          if (root.revealMore.length > 1) folder.selectNames(root.revealMore)
          if (root.renameRevealed) Qt.callLater(function() { view.startRename(view.current) })
          root.reveal = ""
          root.revealMore = []
          root.renameRevealed = false
        } else if (fresh) { root.reveal = ""; root.revealMore = [] }
      } else if (fresh) view.setCurrent(0, "")
      // Something came, went or changed since this folder was measured.
      if (root.usage && search === "") disk.refresh(root.location)
    }
    onCountChanged: root.spaceReads++
    onStatusChanged: {
      if (status === FolderModel.NeedsMount && !root.connecting) {
        root.connecting = true
        Mounts.connectTo(location)
      }
    }
  }

  DrivesData {
    id: drives
    active: root.opened
    onOpened: function(location) { root.go(location) }
    onFailed: function(message) { root.toast(message, false) }
    // The drive this window shows went away (ejected, unplugged, locked):
    // the window goes to Drives and says so, as Explorer goes back to This
    // PC, rather than showing a folder that doesn't exist.
    onDevicesChanged: {
      const was = root.onDrive
      if (Model.driveGone(was, root.location, drives.devices)) {
        root.onDrive = null
        // A volume being formatted goes and comes back; nothing was unplugged.
        if (!volumeDialog.running) root.toast(Commons.I18n.t("files.notConnected").arg(was.name), false)
        root.go(Model.drives)
        return
      }
      root.onDrive = root.driveOf(root.location)
    }
  }
  // { path, target, name } of the drive (not the system's) this window is on.
  property var onDrive: null
  onLocationChanged: {
    root.onDrive = root.driveOf(root.location)
    if (root.host && root.host.folderChanged) root.host.folderChanged()
  }
  function driveOf(location) { return Model.driveOf(location, drives.devices) }

  Connections {
    target: Mounts
    function onConnected(location, ok, error, denied) {
      if (!root.connecting || location !== folder.location) return
      // A wrong password: ask again, keeping the user name (GIO itself
      // just fails).
      if (!ok && denied && passwordDialog.answered) {
        passwordDialog.retry = true
        Mounts.connectTo(location)
        return
      }
      root.connecting = false
      passwordDialog.answered = false
      passwordDialog.retry = false
      if (ok) folder.reload()
      else root.connectError = error === "canceled" ? Commons.I18n.t("files.connectCanceled").arg(Model.serverOf(location))
        : denied ? Commons.I18n.t("files.connectDenied") : error
    }
    function onAsked(question) {
      if (root.connecting || (root.isActive && !root.host.anyConnecting())) passwordDialog.ask(question)
    }
    function onDisconnected(location, ok, error) {
      if (!ok) root.toast(error, false)
      else if (root.location.indexOf(location) === 0) root.go(Model.drives)
    }
  }

  // ------------------------------------------------------------ archives

  // Files' own archive actions (D-208), as Explorer's: Extract All into a
  // folder chosen in a window, Extract here, and Compress to ZIP file.
  // Each is a job, with its progress, the question when a name is taken,
  // a protected archive's password, and Undo.
  function archiveRows(e, paths, many) {
    if (root.picking || root.atTrash || !folder.isLocal || !e || paths.some(function(p) { return !p })) return []
    const rows = []
    if (e.kind === "archive" && !many) {
      rows.push({ label: Commons.I18n.t("files.extractAll"), icon: "files.archive", run: function() { extractDialog.show(e.path) } })
      rows.push({ label: Commons.I18n.t("files.extractHere"), icon: "files.archive", enabled: root.canWrite, run: function() { root.extractHere(e.path) } })
    }
    rows.push({ label: Commons.I18n.t("files.compressZip"), icon: "files.archive", enabled: root.canWrite, run: function() { root.compress(paths, e) } })
    return rows
  }

  function extractHere(path) {
    const where = root.location
    root.track(FileOps.extract(path, "", true), "Extracted", 0, "", function(touched) {
      // The folder it made, or the one item it held, is selected.
      if (root.location === where && touched[0] && touched[0] !== where) { root.reveal = FileOps.nameOf(touched[0]); folder.reload() }
      root.toast(Commons.I18n.t("files.extracted").arg(FileOps.nameOf(path)), FileOps.canUndo)
    })
  }

  function extractTo(path, destination, showAfter) {
    root.track(FileOps.extract(path, destination, false), "Extracted", 0, "", function(touched) {
      // As Explorer does: the files in a window of their own.
      if (showAfter && touched[0]) root.host.newWindow({ location: touched[0] })
      else root.toast(Commons.I18n.t("files.extractedTo").arg(FileOps.nameOf(path)).arg(Model.placeName(touched[0] || destination, root.home)), FileOps.canUndo)
    })
  }

  // The archive is named after the item right-clicked, as Explorer names
  // it ("Report.pdf" makes "Report.zip"), and its name is ready to change.
  function compress(paths, e) {
    const where = root.location
    const stem = e.isDir ? e.name : (FileOps.archiveStem(e.name).replace(/\.[^.]+$/, "") || e.name)
    root.track(FileOps.compress(paths, FileOps.normalize(where + "/" + stem + ".zip")), "Compressed", 0, "", function(touched) {
      if (root.location !== where || !touched[0]) return
      root.reveal = FileOps.nameOf(touched[0])
      root.renameRevealed = true
      folder.reload()
    })
  }

  // ------------------------------------------------------------ menus

  function itemMenu(row, item, x, y) {
    const e = row >= 0 ? folder.get(row) : null
    const many = root.selected > 1
    let list
    if (root.atTrash) {
      list = e ? [
        { label: Commons.I18n.t("files.restore"), icon: "files.restore", run: root.restoreSelection },
        { separator: true },
        { label: Commons.I18n.t("files.deletePermanently"), icon: "ui.delete", destructive: true, keys: "Shift+Del", run: root.askDelete }
      ] : [
        { label: Commons.I18n.t("files.emptyTrashMore"), icon: "ui.delete", destructive: true, enabled: folder.count > 0, run: root.emptyTrash }
      ]
    } else if (e) {
      const paths = folder.selectedEntries().map(function(x) { return x.path })
      const apps = root.picking ? [] : Model.appActions(e, paths, root.location, function(p) { return Apps.installed(p) }).map(function(a) {
        return { label: a.label, icon: a.icon, run: function() { root.launch(a.argv) } }
      })
      list = [
        { label: Commons.I18n.t("common.open"), icon: "files.open", keys: "Enter", enabled: !many, run: function() { root.openRow(row) } },
        root.picking ? null
          : e.isDir ? { label: Commons.I18n.t("files.openNewWindow"), icon: "files.window.new", enabled: !many, run: function() { root.host.newWindow({ location: e.location }) } }
          : { label: Commons.I18n.t("files.openWith"), icon: "files.openwith", enabled: !many, run: function() { root.openWith(e) } },
        e.isDir && !root.picking ? { label: Commons.I18n.t("files.openTerminal"), icon: "files.terminal", enabled: !many && e.path !== "", run: function() { root.openTerminal(e.location) } } : null,
        e.isDir && !root.picking && !root.usageShown ? { label: Commons.I18n.t("files.usage"), icon: "disk", enabled: !many && Model.canMeasure(e.location), run: function() { root.showUsage(e.location) } } : null,
        // A search result: the folder it is in, with it selected.
        folder.search !== "" && !many ? { label: e.isDir ? Commons.I18n.t("files.openFolderLocation") : Commons.I18n.t("files.openFileLocation"), icon: "files.folder", run: function() { root.openLocation(e) } } : null,
      ].concat(apps).concat(root.archiveRows(e, paths, many)).concat([
        { separator: true },
        { label: Commons.I18n.t("common.cut"), icon: "files.cut", keys: "Ctrl+X", enabled: root.canWrite, run: root.cut },
        { label: Commons.I18n.t("common.copy"), icon: "files.copy", keys: "Ctrl+C", run: root.copy },
        e.isDir && !many ? { label: Commons.I18n.t("files.pasteInto"), icon: "files.paste", enabled: FileOps.clipboardHasFiles, run: function() { root.paste(e.location) } } : null,
        { separator: true },
        { label: Commons.I18n.t("files.rename"), icon: "files.rename", keys: "F2", enabled: !many && root.canWrite, run: root.rename },
        { label: Commons.I18n.t("files.moveToTrash"), icon: "files.trash", keys: "Del", enabled: folder.isLocal && root.canRemove, run: root.trashSelection },
        { label: Commons.I18n.t("files.deletePermanently"), icon: "ui.delete", destructive: true, keys: "Shift+Del", enabled: root.canRemove, run: root.askDelete },
        { separator: true },
        e.isDir && !many ? (Model.pinIndex(root.pins, e.location) === -1
          ? { label: Commons.I18n.t("files.pin"), icon: "files.pin", run: function() { root.pin(e.location) } }
          : { label: Commons.I18n.t("files.unpin"), icon: "files.pin.off", run: function() { root.unpin(e.location) } }) : null,
        { label: many ? Commons.I18n.t("files.copyPaths") : Commons.I18n.t("files.copyPath"), icon: "files.copy.path", run: root.copyPath },
        { separator: true },
        { label: Commons.I18n.t("files.properties"), icon: "files.properties", keys: "Alt+Enter", run: root.properties }
      ])
    } else {
      list = [
        { label: Commons.I18n.t("files.new"), icon: "files.file.new", enabled: root.canWrite, more: root.newItems },
        { label: Commons.I18n.t("files.sortBy"), icon: "files.sort", more: root.sortItems },
        { label: Commons.I18n.t("files.view"), icon: root.usage ? "disk" : root.layout === "icons" ? "files.view.grid" : "files.view.list", more: root.viewItems },
        { separator: true },
        { label: Commons.I18n.t("common.paste"), icon: "files.paste", keys: "Ctrl+V", enabled: FileOps.clipboardHasFiles && root.canWrite, run: function() { root.paste() } },
        root.picking ? null : { label: Commons.I18n.t("files.openTerminal"), icon: "files.terminal", enabled: folder.isLocal, run: function() { root.openTerminal(root.location) } },
        { separator: true },
        root.pinned ? { label: Commons.I18n.t("files.unpin"), icon: "files.pin.off", run: function() { root.unpin(root.location) } }
          : { label: Commons.I18n.t("files.pin"), icon: "files.pin", run: function() { root.pin(root.location) } },
        { label: Commons.I18n.t("files.copyPath"), icon: "files.copy.path", run: root.copyPath },
        { separator: true },
        { label: Commons.I18n.t("files.properties"), icon: "files.properties", keys: "Alt+Enter", enabled: !Model.isServer(root.location), run: root.properties }
      ]
    }
    menu.openAt(item, x, y, list)
  }

  function newItems() {
    const list = [{ label: Commons.I18n.t("files.folder"), icon: "files.folder.new", keys: "Ctrl+Shift+N", enabled: root.canWrite, run: root.newFolder }]
    FileOps.templates().forEach(function(t) {
      list.push({ label: t.label, icon: "files.file.new", enabled: root.canWrite, run: function() { root.newFile(t) } })
    })
    list.push({ label: Commons.I18n.t("files.emptyFile"), icon: "files.file.new", enabled: root.canWrite, run: function() { root.newFile(null) } })
    return list
  }

  function sideMenu(row, item, x, y) {
    if (!row) return
    if (row.location === Model.trash) trashPeek.location = Model.trash
    const list = root.sideItems(row)
    if (list.length) menu.openAt(item, x, y, list)
  }

  function sideItems(row) {
    let list = []
    if (row.location) list.push({ label: Commons.I18n.t("common.open"), icon: "files.open", run: function() { root.go(row.location) } })
    if (row.pin) list = list.concat([
      { label: Commons.I18n.t("files.moveUp"), icon: "ui.arrow.up", enabled: Model.pinIndex(root.pins, row.location) > 0, run: function() { root.movePin(row.location, -1) } },
      { label: Commons.I18n.t("files.moveDown"), icon: "ui.arrow.down", enabled: Model.pinIndex(root.pins, row.location) < root.pins.length - 1, run: function() { root.movePin(row.location, 1) } },
      { separator: true },
      { label: Commons.I18n.t("files.unpin"), icon: "files.pin.off", run: function() { root.unpin(row.location) } }
    ])
    if (row.place) list = list.concat(root.placeItems(row.place))
    if (row.location === Model.trash) list.push({ label: Commons.I18n.t("files.emptyTrashMore"), icon: "ui.delete", destructive: true, enabled: trashPeek.totalCount > 0, run: root.emptyTrash })
    return list
  }

  // Whether the Trash has anything in it, for its menu in the navigation
  // pane: read as the menu opens, and left alone once it closes.
  FolderModel {
    id: trashPeek
    onLoaded: if (menu.opened && location !== "") menu.items = root.sideItems({ location: Model.trash })
  }

  function placeItems(place) {
    const list = []
    if (place.state !== "open") list.push({ label: place.state === "unlock" ? Commons.I18n.t("files.unlockMore") : Commons.I18n.t("files.mount"), icon: "files.open", run: function() { drives.open(place) } })
    if (place.state === "open" && Model.canMeasure(place.target)) list.push({ label: Commons.I18n.t("files.usage"), icon: "disk", run: function() { root.showUsage(place.target) } })
    if (place.state === "open" && (place.kind === "usb" || place.kind === "phone" || (place.gio && place.canEject)))
      list.push({ label: Commons.I18n.t("files.eject"), icon: "files.eject", run: function() { drives.eject(place) } })
    else if (place.gio && place.state === "open")
      list.push({ label: Commons.I18n.t("files.disconnect"), icon: "files.eject", run: function() { drives.eject(place) } })
    // Format, as Explorer has it on a drive; the rest is Settings' (D-376).
    const volume = drives.volumeOf(place)
    if (volume && StorageModel.volumeMenu(volume.row, volume.disk, drives.administrator).some(function(group) { return group.some(function(e) { return e.id === "format" }) }))
      list.push({ label: Commons.I18n.t("storage.formatMore"), icon: "disk", enabled: !volumeDialog.running, run: function() { volumeDialog.ask("format", StorageModel.volumeTarget(volume.row, volume.disk, volume.space)) } })
    if (place.state === "open" && place.target) list.push({ label: Commons.I18n.t("files.copyPath"), icon: "files.copy.path", run: function() { FileOps.copyText(place.target); root.toast(Commons.I18n.t("files.pathCopied"), false) } })
    return list
  }

  function toggleHidden() {
    folder.showHidden = !folder.showHidden
    root.saveView()
  }

  function sortItems() {
    const keys = root.atTrash
      ? [["name", Commons.I18n.t("files.colName")], ["origin", Commons.I18n.t("files.colOrigin")], ["deleted", Commons.I18n.t("files.colDeleted")], ["size", Commons.I18n.t("files.colSize")]]
      : [["name", Commons.I18n.t("files.colName")], ["modified", Commons.I18n.t("files.colModified")], ["type", Commons.I18n.t("files.colType")], ["size", Commons.I18n.t("files.colSize")]]
    // Search results come best match first until a column is chosen.
    if (folder.search !== "") keys.unshift(["relevance", Commons.I18n.t("files.colRelevance")])
    return keys.map(function(k) {
      return { label: k[1], checked: folder.sortKey === k[0], run: function() { folder.sortKey = k[0]; root.saveView() } }
    }).concat(folder.sortKey === "relevance" ? [] : [
      // Relevance has no direction to choose.
      { separator: true },
      { label: Commons.I18n.t("files.ascending"), checked: !folder.sortDescending, run: function() { folder.sortDescending = false; root.saveView() } },
      { label: Commons.I18n.t("files.descending"), checked: folder.sortDescending, run: function() { folder.sortDescending = true; root.saveView() } }
    ])
  }

  function viewItems() {
    return [
      { label: Commons.I18n.t("common.details"), icon: "files.view.list", checked: !root.usage && root.layout === "details", keys: "Ctrl+1", run: function() { root.setLayout("details") } },
      { label: Commons.I18n.t("files.icons"), icon: "files.view.grid", checked: !root.usage && root.layout === "icons", keys: "Ctrl+2", run: function() { root.setLayout("icons") } },
      root.picking || !Model.canMeasure(root.location) ? null
        : { label: Commons.I18n.t("files.usage"), icon: "disk", checked: root.usage, run: function() { root.showUsage() } },
      // Disk usage always has them.
      root.usage ? null : { separator: true },
      root.usage ? null : { label: Commons.I18n.t("files.hiddenItems"), checked: folder.showHidden, keys: "Ctrl+H", run: root.toggleHidden }
    ]
  }

  // The confirmation dialog's question: { message, confirmText, run, and
  // destructive: false for one that loses nothing }.
  property var pendingConfirm: null
  function confirm(q) { root.pendingConfirm = q }

  // ------------------------------------------------------------ the window

  readonly property string windowTitle: root.picking ? (root.pickerPlaced ? root.pickerWords.title : root.pickerMark)
    : Model.windowTitle(root.atDrives ? Model.drives : root.location, root.home)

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
    readonly property var fitScreen: Hyprland.focusedMonitor && Hyprland.focusedMonitor.lastIpcObject
      ? Hyprland.focusedMonitor.lastIpcObject : null
    readonly property real screenWidth: fitScreen ? fitScreen.width / fitScreen.scale : 1280
    readonly property real screenHeight: fitScreen ? fitScreen.height / fitScreen.scale : 800
    // A dialog opens smaller than a Files window, as Windows' does.
    implicitWidth: Math.round(Math.min(Style.size(root.picking ? 960 : 1100), screenWidth * 0.85))
    implicitHeight: Math.round(Math.min(Style.size(root.picking ? 620 : 700), screenHeight * 0.85))

    onVisibleChanged: {
      if (!visible && root.opened) root.close()
      if (visible) Qt.callLater(root.focusPage)
    }

    // Typing in a field keeps its own keys: Ctrl+C copies text there.
    readonly property bool typing: {
      const f = frame.Window.activeFocusItem
      return !!f && f.visible && f.cursorPosition !== undefined
    }
    readonly property bool dialogOpen: confirmDialog.opened || conflictDialog.opened || passwordDialog.opened || locationDialog.opened
      || propertiesDialog.opened || openWithDialog.opened || questionDialog.opened || extractDialog.opened || archivePasswordDialog.opened || volumeDialog.opened
    readonly property bool modal: dialogOpen || menu.opened
    // The keyboard comes back to the folder when a dialog closes.
    onDialogOpenChanged: if (!dialogOpen) Qt.callLater(root.focusPage)

    component Key: Shortcut {
      property bool always: false
      enabled: root.opened && !window.modal && (always || !window.typing)
    }
    Key { sequences: ["Ctrl+L", "Alt+D"]; always: true; onActivated: addressBar.edit() }
    Key { sequences: ["Ctrl+F", "Ctrl+E"]; always: true; onActivated: { filterField.forceActiveFocus(Qt.ShortcutFocusReason); filterField.selectAll() } }
    Key { sequence: "Ctrl+N"; always: true; enabled: root.opened && !window.modal && !root.picking; onActivated: root.host.newWindow({ location: root.atDrives ? Model.drives : root.location }) }
    Key { sequence: "Ctrl+W"; always: true; onActivated: root.close() }
    Key { sequences: ["Alt+Return", "Alt+Enter"]; onActivated: root.properties() }
    Key { sequence: "Alt+Left"; always: true; onActivated: root.back() }
    Key { sequence: "Alt+Right"; always: true; onActivated: root.forward() }
    Key { sequences: ["Alt+Up", "Backspace"]; onActivated: root.up() }
    Key { sequence: "F5"; always: true; onActivated: { folder.reload(); drives.refresh(); if (root.usage) disk.measure(root.location) } }
    Key { sequence: "Ctrl+X"; onActivated: root.cut() }
    Key { sequence: "Ctrl+C"; onActivated: root.copy() }
    Key { sequence: "Ctrl+V"; onActivated: root.paste() }
    Key { sequence: "Ctrl+A"; onActivated: folder.selectAll() }
    Key { sequence: "F2"; onActivated: root.rename() }
    Key { sequence: "Delete"; onActivated: root.trashSelection() }
    Key { sequence: "Shift+Delete"; onActivated: root.askDelete() }
    Key { sequence: "Ctrl+Shift+N"; onActivated: root.newFolder() }
    Key { sequence: "Ctrl+H"; enabled: root.opened && !window.modal && !window.typing && !root.usage; onActivated: root.toggleHidden() }
    Key { sequence: "Ctrl+1"; onActivated: root.setLayout("details") }
    Key { sequence: "Ctrl+2"; onActivated: root.setLayout("icons") }
    Key { sequence: "Ctrl+Z"; onActivated: FileOps.undo() }

    GridLayout {
      id: frame
      anchors.fill: parent
      // Behind a dialog nothing takes the keyboard: Tab stays in the dialog.
      enabled: !window.dialogOpen
      columns: root.narrow ? 1 : 2
      columnSpacing: 0
      rowSpacing: 0
      Keys.onEscapePressed: {
        if (root.filter !== "" || folder.search !== "") { filterField.text = ""; folder.search = ""; view.forceActiveFocus(Qt.OtherFocusReason) }
        else if (root.picking) root.close()
        else if (root.selected > 0) folder.clearSelection()
      }

      // ---------- Sidebar ----------
      Rectangle {
        visible: !root.narrow
        Layout.fillHeight: true
        Layout.preferredWidth: Style.size(220)
        color: Util.alpha(Commons.Color.foreground, Style.opacity.faint)

        Sidebar {
          id: sidebar
          anchors.fill: parent
          anchors.margins: Style.spacing.md
          rows: root.sideRows
          current: root.location
          activeFocusOnTab: true
          onChosen: function(row) { root.chooseSide(row) }
          onMenuRequested: function(row, item, x, y) { root.sideMenu(row, item, x, y) }
          dropTest: root.dropAction
          onDropRequested: function(locations, target, mods) { root.dropFiles(locations, target, mods) }
        }
      }

      SidebarSwitcher {
        id: switcher
        visible: root.narrow
        Layout.fillWidth: true
        title: Commons.I18n.t("files.title")
        value: root.location
        options: root.sideRows.filter(function(r) { return r.kind !== "heading" && r.location }).map(function(r) {
          return { value: r.location, label: r.label, icon: Icons.glyph(r.icon) }
        })
        onChanged: function(value) { root.go(value) }
      }

      // ---------- The page ----------
      ColumnLayout {
        Layout.fillWidth: true
        Layout.fillHeight: true
        spacing: 0

        // Back, Forward, Up, the address and the filter.
        RowLayout {
          Layout.fillWidth: true
          Layout.margins: Style.spacing.md
          Layout.bottomMargin: Style.spacing.xs
          spacing: Style.spacing.xs
          Button {
            iconText: Icons.glyph("ui.arrow.left")
            tooltipText: Commons.I18n.t("files.back")
            enabled: root.backStack.length > 0
            onClicked: root.back()
          }
          Button {
            iconText: Icons.glyph("ui.arrow.right")
            tooltipText: Commons.I18n.t("files.forward")
            enabled: root.forwardStack.length > 0
            onClicked: root.forward()
          }
          Button {
            iconText: Icons.glyph("files.up")
            tooltipText: Commons.I18n.t("files.up")
            enabled: !root.atDrives && !root.atTrash
            onClicked: root.up()
          }
          AddressBar {
            id: addressBar
            Layout.fillWidth: true
            Layout.leftMargin: Style.spacing.sm
            crumbs: Model.crumbs(root.location, root.home, root.volume)
            address: root.atDrives ? Commons.I18n.t("files.drives") : root.location
            onNavigate: function(location) { root.go(location) }
            onSubmitted: function(text) { root.submitAddress(text) }
          }
          TextField {
            id: filterField
            visible: !root.atDrives
            Layout.preferredWidth: root.narrow ? Style.size(120) : Style.size(220)
            Layout.leftMargin: Style.spacing.sm
            placeholderText: root.atTrash ? Commons.I18n.t("files.filterPlaceholder") : Commons.I18n.t("files.searchPlaceholder")
            // Typing filters the folder at once; Enter searches its
            // subfolders too, as Explorer's search box does. Typing during a
            // search changes it (FolderModel.search), and emptying the box
            // ends it.
            onTextChanged: {
              root.filter = text
              if (folder.search !== "") folder.search = text.trim()
            }
            Keys.onEscapePressed: function(event) {
              if (text !== "") text = ""
              folder.search = ""
              view.forceActiveFocus(Qt.OtherFocusReason)
              event.accepted = true
            }
            Keys.onDownPressed: view.forceActiveFocus(Qt.TabFocusReason)
            onAccepted: {
              if (text.trim() !== "" && !root.atTrash && !Model.isServer(root.location)) folder.search = text.trim()
              view.forceActiveFocus(Qt.TabFocusReason)
            }
          }
        }

        // The command bar: what can be done to the selection, then the
        // folder's sort and view.
        RowLayout {
          id: commands
          visible: !root.atDrives
          Layout.fillWidth: true
          Layout.leftMargin: Style.spacing.md
          Layout.rightMargin: Style.spacing.md
          Layout.bottomMargin: Style.spacing.xs
          spacing: Style.spacing.xxs

          Button {
            id: newButton
            visible: !root.atTrash
            text: root.tight ? "" : Commons.I18n.t("files.new")
            tooltipText: root.tight ? Commons.I18n.t("files.new") : ""
            iconText: Icons.glyph("files.new")
            enabled: root.canWrite
            onClicked: menu.openAt(newButton, 0, newButton.height, root.newItems())
          }
          Rectangle { visible: !root.atTrash; implicitWidth: Style.spacing.hairline; implicitHeight: Style.size(18); color: Util.alpha(Commons.Color.foreground, Style.opacity.line); Layout.leftMargin: Style.spacing.sm; Layout.rightMargin: Style.spacing.sm }
          Button { visible: !root.atTrash; iconText: Icons.glyph("files.cut"); tooltipText: Commons.I18n.t("files.cutTip"); enabled: root.selected > 0 && root.canWrite; onClicked: root.cut() }
          Button { visible: !root.atTrash; iconText: Icons.glyph("files.copy"); tooltipText: Commons.I18n.t("files.copyTip"); enabled: root.selected > 0; onClicked: root.copy() }
          Button { visible: !root.atTrash; iconText: Icons.glyph("files.paste"); tooltipText: Commons.I18n.t("files.pasteTip"); enabled: FileOps.clipboardHasFiles && root.canWrite; onClicked: root.paste() }
          Button { visible: !root.atTrash; iconText: Icons.glyph("files.rename"); tooltipText: Commons.I18n.t("files.renameTip"); enabled: root.selected === 1 && root.canWrite; onClicked: root.rename() }
          Button {
            visible: !root.atTrash
            iconText: Icons.glyph("files.trash")
            tooltipText: folder.isLocal ? Commons.I18n.t("files.trashTip") : Commons.I18n.t("files.deleteTip")
            enabled: root.selected > 0 && root.canRemove
            onClicked: root.trashSelection()
          }
          Button { visible: root.atTrash; text: root.tight ? "" : Commons.I18n.t("files.restore"); tooltipText: root.tight ? Commons.I18n.t("files.restore") : ""; iconText: Icons.glyph("files.restore"); enabled: root.selected > 0; onClicked: root.restoreSelection() }
          Button { visible: root.atTrash; text: root.tight ? "" : Commons.I18n.t("common.delete"); tooltipText: root.tight ? Commons.I18n.t("files.deleteTip") : ""; iconText: Icons.glyph("ui.delete"); enabled: root.selected > 0; onClicked: root.askDelete() }
          Button {
            visible: root.atTrash
            text: Commons.I18n.t("files.emptyTrashMore")
            iconText: Icons.glyph("ui.delete")
            variant: "destructive"
            enabled: folder.count > 0
            onClicked: root.emptyTrash()
          }
          Item { Layout.fillWidth: true }
          Button {
            id: sortButton
            // A narrow window keeps the icons, named on hover.
            text: root.narrow ? "" : Commons.I18n.t("files.sort")
            tooltipText: root.narrow ? Commons.I18n.t("files.sort") : ""
            iconText: Icons.glyph("files.sort")
            onClicked: menu.openAt(sortButton, 0, sortButton.height, root.sortItems())
          }
          Button {
            id: viewButton
            text: root.narrow ? "" : Commons.I18n.t("files.view")
            tooltipText: root.narrow ? Commons.I18n.t("files.view") : ""
            iconText: Icons.glyph(root.usage ? "disk" : root.layout === "icons" ? "files.view.grid" : "files.view.list")
            onClicked: menu.openAt(viewButton, 0, viewButton.height, root.viewItems())
          }
        }

        Rectangle { Layout.fillWidth: true; implicitHeight: Style.spacing.hairline; color: Util.alpha(Commons.Color.foreground, Style.opacity.quiet) }

        // The folder, Drives, or why neither can be shown.
        Item {
          id: page
          Layout.fillWidth: true
          Layout.fillHeight: true
          // Disk usage's map: beside the list, over it where the page is too
          // narrow for both, and left out where it is too low as well.
          readonly property bool mapped: root.usageShown && view.visible && (!stacked || height >= Style.size(320))
          readonly property bool stacked: width < Style.size(600)
          readonly property real listWidth: mapped && !stacked ? Math.round(Math.max(Style.size(260), Math.min(Style.size(380), width * 0.36))) : width
          readonly property real mapHeight: mapped && stacked ? Math.round(height * 0.5) : 0

          DrivesView {
            id: drivesView
            anchors.fill: parent
            visible: root.atDrives
            drives: drives
            activeFocusOnTab: visible
            onMenuRequested: function(place, item, x, y) { const l = root.placeItems(place); if (l.length) menu.openAt(item, x, y, l) }
            onAddLocation: locationDialog.show()
          }

          FolderView {
            id: view
            y: page.mapHeight
            width: page.listWidth
            height: parent.height - page.mapHeight
            visible: !root.atDrives && folder.status === FolderModel.Ready && folder.count > 0
            model: folder
            layout: root.usage ? "details" : root.layout
            nowMs: root.nowMs
            activeFocusOnTab: visible
            onActivated: function(row) { root.openRow(row) }
            onMenuRequested: function(row, item, x, y) { root.itemMenu(row, item, x, y) }
            dropTest: root.dropAction
            onDropRequested: function(locations, target, mods) { root.dropFiles(locations, target, mods) }
            onRenameCommitted: function(row, name) { root.commitRename(row, name) }
            onRenameCanceled: view.endRename()
          }

          UsageMap {
            x: page.stacked ? 0 : page.listWidth
            width: page.stacked ? parent.width : parent.width - page.listWidth
            height: page.stacked ? page.mapHeight : parent.height
            visible: page.mapped
            usage: disk
            model: folder
            view: view
            location: root.location
            placeName: Model.placeName(root.location, root.home)
          }
          Rectangle {
            visible: page.mapped
            x: page.stacked ? 0 : page.listWidth
            y: page.mapHeight
            width: page.stacked ? parent.width : Style.spacing.hairline
            height: page.stacked ? Style.spacing.hairline : parent.height
            color: Util.alpha(Commons.Color.foreground, Style.opacity.quiet)
          }

          // An empty folder still takes a right-click and a drop.
          Item {
            anchors.fill: parent
            visible: !root.atDrives && !view.visible
            TapHandler {
              acceptedButtons: Qt.RightButton
              enabled: folder.status === FolderModel.Ready
              onTapped: function(p) { root.itemMenu(-1, parent, p.position.x, p.position.y) }
            }
            DropTarget {
              id: emptyDrop
              anchors.fill: parent
              enabled: folder.status === FolderModel.Ready && root.canWrite
              location: root.location
              test: root.dropAction
              onFilesDropped: function(locations, modifiers) { root.dropFiles(locations, root.location, modifiers) }
            }
            DropMark { anchors.fill: parent; whole: true; visible: emptyDrop.marked }

            EmptyState {
              anchors.centerIn: parent
              width: Math.min(parent.width - Style.spacing.panelPadding * 2, Style.spacing.dialogWidth)
              centered: true
              readonly property var empty: Model.emptyState(folder.status, root.filter, folder.hiddenCount, folder.totalCount, root.atTrash, folder.search, folder.searching,
                !root.atTrash && !Model.isServer(root.location))
              busy: (folder.status === FolderModel.Loading && (slowLoad.slow || folder.search !== "")) || root.connecting
                || (folder.searching && folder.count === 0)
              iconName: folder.status === FolderModel.Failed || folder.status === FolderModel.NotFound || root.connectError !== "" ? "ui.close.circle"
                : root.atTrash ? "files.trash" : "files.folder"
              title: root.connecting ? Commons.I18n.t("files.connecting").arg(Model.serverOf(folder.location))
                : root.connectError !== "" ? Commons.I18n.t("files.cantOpen").arg(Model.serverOf(folder.location))
                : folder.status === FolderModel.Loading ? (folder.search !== "" ? Commons.I18n.t("files.searching") : slowLoad.slow ? Commons.I18n.t("files.opening").arg(Model.placeName(folder.location, root.home)) : "")
                : folder.status === FolderModel.NotFound ? Commons.I18n.t("files.folderGone")
                : folder.status === FolderModel.Failed ? Commons.I18n.t("files.cantOpen").arg(Model.placeName(folder.location, root.home))
                : empty.title
              body: root.connectError !== "" ? root.connectError
                : folder.status === FolderModel.Failed || folder.status === FolderModel.NotFound ? folder.errorText
                : folder.status === FolderModel.Ready ? empty.body : ""
              actionText: root.connectError !== "" || folder.status === FolderModel.Failed ? Commons.I18n.t("files.tryAgain")
                : folder.status === FolderModel.NotFound ? Commons.I18n.t("files.goUp")
                : folder.status === FolderModel.Ready ? (empty.actionText || "") : ""
              onAction: {
                if (root.connectError !== "") { root.connectError = ""; root.connecting = true; Mounts.connectTo(folder.location) }
                else if (folder.status === FolderModel.Failed) folder.reload()
                else if (folder.status === FolderModel.NotFound) root.up()
                else if (empty.action === "Clear filter" || empty.action === "Clear search") { filterField.text = ""; folder.search = "" }
                else if (empty.action === "Search subfolders") folder.search = root.filter.trim()
                else if (empty.action === "Show hidden items") root.toggleHidden()
              }
            }
            // A spinner only for a folder that takes a while: most open in
            // a frame or two, and a flash of one is noise.
            Timer {
              id: slowLoad
              property bool slow: false
              interval: 250
              running: folder.status === FolderModel.Loading
              onRunningChanged: if (running) slow = false
              onTriggered: slow = true
            }
          }
        }

        Transfers {
          id: transfers
          Layout.fillWidth: true
          onlyIds: root.picking ? Object.keys(root.started).map(Number) : null
        }

        // Another app's dialog (D-207): the file name and its type, the app's
        // own choices, and Open or Save beside Cancel, as Windows' dialogs
        // have them.
        Rectangle {
          visible: root.picking
          Layout.fillWidth: true
          implicitHeight: Style.spacing.hairline
          color: Util.alpha(Commons.Color.foreground, Style.opacity.quiet)
        }
        ColumnLayout {
          id: pickerBar
          visible: root.picking
          Layout.fillWidth: true
          Layout.margins: Style.spacing.md
          spacing: Style.spacing.sm

          RowLayout {
            Layout.fillWidth: true
            spacing: Style.spacing.lg
            Text {
              textFormat: Text.PlainText
              text: root.pickerWords.nameLabel || ""
              color: Commons.Color.foreground
              font.family: Style.font.family
              font.pixelSize: Style.font.body
            }
            TextField {
              id: nameField
              // The name stays selected while the window comes to the front.
              persistentSelection: true
              Layout.fillWidth: true
              placeholderText: root.pickerFolder ? FileOps.nameOf(root.location) : ""
              onAccepted: root.pickerAccept()
              onTextEdited: root.pickerError = ""
              Keys.onEscapePressed: function(event) { root.close(); event.accepted = true }
            }
            Dropdown {
              visible: root.picking && !root.pickerFolder && (root.picker.filters || []).length > 0
              Layout.preferredWidth: Style.size(240)
              options: root.picking ? Model.pickerFilterOptions(root.picker.filters) : []
              value: String(root.pickerFilter)
              onChanged: function(value) { root.pickerFilter = Number(value) }
            }
          }
          Text {
            visible: root.pickerError !== ""
            Layout.fillWidth: true
            wrapMode: Text.Wrap
            textFormat: Text.PlainText
            text: root.pickerError
            color: Commons.Color.status.error
            font.family: Style.font.family
            font.pixelSize: Style.font.bodySmall
          }
          RowLayout {
            Layout.fillWidth: true
            spacing: Style.spacing.lg
            Repeater {
              model: root.picking ? (root.picker.choices || []) : []
              delegate: RowLayout {
                required property var modelData
                spacing: Style.spacing.sm
                // A choice with no options is a checkbox; one with options a list.
                CheckBox {
                  visible: modelData.options.length === 0
                  text: modelData.label
                  checked: root.pickerChoices[modelData.id] === "true"
                  onToggled: {
                    const next = Object.assign({}, root.pickerChoices)
                    next[modelData.id] = checked ? "false" : "true"
                    root.pickerChoices = next
                  }
                }
                Text {
                  visible: modelData.options.length > 0
                  textFormat: Text.PlainText
                  text: modelData.label
                  color: Commons.Color.foreground
                  font.family: Style.font.family
                  font.pixelSize: Style.font.body
                }
                Dropdown {
                  visible: modelData.options.length > 0
                  Layout.preferredWidth: Style.size(180)
                  options: modelData.options.map(function(o) { return { value: o.id, label: o.label } })
                  value: root.pickerChoices[modelData.id] || ""
                  onChanged: function(value) {
                    const next = Object.assign({}, root.pickerChoices)
                    next[modelData.id] = value
                    root.pickerChoices = next
                  }
                }
              }
            }
            Item { Layout.fillWidth: true }
            Button {
              text: root.pickerWords.accept || ""
              variant: "primary"
              focusable: true
              onClicked: root.pickerAccept()
            }
            Button {
              text: Commons.I18n.t("common.cancel")
              focusable: true
              bordered: true
              onClicked: root.close()
            }
          }
        }

        // The status line: what the folder holds, what is selected, and the
        // room left on its drive.
        // Its ends line up with the column headers' text (FolderView's gutter).
        RowLayout {
          id: statusLine
          visible: !root.atDrives && !root.picking
          // What Disk usage measured here.
          readonly property var held: { disk.revision; return root.usageShown ? disk.totals(root.location) : ({}) }
          Layout.fillWidth: true
          Layout.leftMargin: Style.spacing.lg
          Layout.rightMargin: Style.spacing.lg
          Layout.preferredHeight: Style.size(26)
          spacing: Style.spacing.huge
          Text {
            textFormat: Text.PlainText
            text: folder.search !== "" ? Model.searchText(folder.count, folder.searching, folder.searchLimited)
              : folder.status !== FolderModel.Ready ? ""
              // Of the items the folder shows: hidden ones count only when shown.
              : root.filter !== "" ? (folder.count > 0 ? Commons.I18n.t("files.filteredEnter") : Commons.I18n.t("files.filtered"))
                  .arg(Model.number(folder.count)).arg(Model.countText(folder.totalCount - (folder.showHidden ? 0 : folder.hiddenCount)))
              : statusLine.held.bytes !== undefined ? Model.usageText(folder.count, statusLine.held.bytes)
              : Model.countText(folder.count)
            color: Commons.Color.textSecondary
            font.family: Style.font.family
            font.pixelSize: Style.font.bodySmall
            font.features: { "tnum": 1 }
          }
          Text {
            Layout.fillWidth: true
            textFormat: Text.PlainText
            text: Model.selectionText(folder.selectedCount, folder.selectedSize, folder.selectedFolders)
            color: Commons.Color.textSecondary
            font.family: Style.font.family
            font.pixelSize: Style.font.bodySmall
            font.features: { "tnum": 1 }
            elide: Text.ElideRight
          }
          // Folders Disk usage couldn't look in aren't in its sizes.
          Text {
            visible: statusLine.held.unreadable > 0
            textFormat: Text.PlainText
            text: visible ? Model.unreadableText(statusLine.held.unreadable) : ""
            color: Commons.Color.textSecondary
            font.family: Style.font.family
            font.pixelSize: Style.font.bodySmall
          }
          // Why New, Paste and the rest are off here.
          Text {
            visible: !root.atTrash && folder.status === FolderModel.Ready && !folder.writable
            textFormat: Text.PlainText
            text: Commons.I18n.t("files.readOnly")
            color: Commons.Color.textSecondary
            font.family: Style.font.family
            font.pixelSize: Style.font.bodySmall
          }
          Text {
            visible: root.space.free !== undefined
            textFormat: Text.PlainText
            text: root.space.free !== undefined ? Commons.I18n.t("files.free").arg(Model.sizeText(false, root.space.free)) : ""
            color: Commons.Color.textSecondary
            font.family: Style.font.family
            font.pixelSize: Style.font.bodySmall
            font.features: { "tnum": 1 }
          }
        }
      }
    }

    // A result with no other place to show: what a paste, a move or the
    // Trash did, with Undo where it can be undone.
    BorderSurface {
      visible: root.toastText !== ""
      anchors.horizontalCenter: parent.horizontalCenter
      anchors.bottom: parent.bottom
      // Above the progress lines and the status line, never over them. A
      // hidden layout keeps the height it last had, so each counts only
      // while shown.
      anchors.bottomMargin: (transfers.visible ? transfers.height : 0) + (statusLine.visible ? statusLine.height : 0) + (pickerBar.visible ? pickerBar.height : 0) + Style.spacing.lg
      z: 20
      width: Math.min(parent.width - Style.size(32), toastRow.implicitWidth + Style.spacing.xxl * 2)
      height: toastRow.implicitHeight + Style.spacing.md * 2
      radius: Style.radius.surface
      color: Commons.Color.popups.background
      borderSpec: Border.flat(Commons.Color.popups.border, Style.border.control)
      RowLayout {
        id: toastRow
        anchors.centerIn: parent
        spacing: Style.spacing.lg
        Text {
          Layout.maximumWidth: Style.spacing.dialogWidth
          textFormat: Text.PlainText
          text: root.toastText
          color: Commons.Color.popups.text
          font.family: Style.font.family
          font.pixelSize: Style.font.body
          elide: Text.ElideMiddle
        }
        Button {
          visible: root.toastUndo
          text: Commons.I18n.t("files.undo")
          onClicked: { FileOps.undo(); root.toastText = "" }
        }
      }
    }

    // While a selection box is drawn, nothing the pointer passes over lights up.
    Item {
      anchors.fill: parent
      visible: view.banding
      HoverHandler { blocking: true }
    }

    ContextMenu { id: menu; parent: window.contentItem; onClosed: trashPeek.location = "" }

    ConfirmDialog {
      id: confirmDialog
      anchors.fill: parent
      ownsKeys: true
      opened: root.pendingConfirm !== null
      message: root.pendingConfirm ? root.pendingConfirm.message : ""
      confirmText: root.pendingConfirm ? root.pendingConfirm.confirmText : ""
      destructive: !root.pendingConfirm || root.pendingConfirm.destructive !== false
      onCanceled: { root.pendingConfirm = null; view.forceActiveFocus(Qt.OtherFocusReason) }
      onConfirmed: {
        const q = root.pendingConfirm
        root.pendingConfirm = null
        if (q && q.run) q.run()
        view.forceActiveFocus(Qt.OtherFocusReason)
      }
    }

    // The destination already has the name: replace it, keep both, or skip.
    FormDialog {
      id: conflictDialog
      anchors.fill: parent
      readonly property var job: FileOps.jobs.filter(function(j) { return j.state === "asking" && j.question.kind !== "password" })[0] || null
      readonly property var q: job ? job.question : ({})
      opened: job !== null && root.opened && root.asksFor(job.id)
      title: Commons.I18n.t("files.replaceOrSkip")
      message: q.name ? (q.existing && q.existing.isDir ? Commons.I18n.t("files.hasFolderNamed") : Commons.I18n.t("files.hasFileNamed")).arg(q.folder).arg(q.name) : ""
      onEscaped: if (job) FileOps.resolve(job.id, "skip", forAll.checked)

      KeyValueGrid {
        Layout.fillWidth: true
        rows: [
          { label: Commons.I18n.t("files.from").arg(conflictDialog.q.from || ""), value: Model.fileFacts(conflictDialog.q.source, I18n.shortDate, root.nowMs, conflictDialog.q.existing) },
          { label: Commons.I18n.t("files.in").arg(conflictDialog.q.folder || ""), value: Model.fileFacts(conflictDialog.q.existing, I18n.shortDate, root.nowMs, conflictDialog.q.source) }
        ]
      }
      CheckBox {
        id: forAll
        visible: conflictDialog.job && conflictDialog.job.totalItems > 1
        text: Commons.I18n.t("files.forEvery")
        onToggled: checked = !checked
      }
      buttons: [
        Button { text: Commons.I18n.t("files.keepBoth"); variant: "primary"; focusable: true; onClicked: FileOps.resolve(conflictDialog.job.id, "both", forAll.checked) },
        Button { text: Commons.I18n.t("files.replace"); focusable: true; bordered: true; onClicked: FileOps.resolve(conflictDialog.job.id, "replace", forAll.checked) },
        Button { text: Commons.I18n.t("files.skip"); focusable: true; bordered: true; onClicked: FileOps.resolve(conflictDialog.job.id, "skip", forAll.checked) }
      ]
    }

    // A protected archive's password, asked by its extraction (D-208).
    FormDialog {
      id: archivePasswordDialog
      anchors.fill: parent
      readonly property var job: FileOps.jobs.filter(function(j) { return j.state === "asking" && j.question.kind === "password" })[0] || null
      readonly property var q: job ? job.question : ({})
      opened: job !== null && root.opened && root.asksFor(job.id)
      initialFocus: archivePassword
      title: Commons.I18n.t("files.passwordNeeded")
      message: Commons.I18n.t("files.archivePassword").arg(q.name || "")
      onOpenedChanged: if (opened) archivePassword.text = ""
      onEscaped: if (job) FileOps.cancel(job.id)
      function send() {
        if (job && archivePassword.text !== "") FileOps.resolve(job.id, archivePassword.text, false)
        archivePassword.text = ""
      }

      TextField { id: archivePassword; Layout.fillWidth: true; password: true; placeholderText: Commons.I18n.t("files.passwordLabel"); onAccepted: archivePasswordDialog.send() }
      Text {
        visible: archivePasswordDialog.q.wrong === true
        Layout.fillWidth: true
        text: Commons.I18n.t("files.wrongPassword")
        color: Commons.Color.status.error
        font.family: Style.font.family
        font.pixelSize: Style.font.bodySmall
        wrapMode: Text.Wrap
      }
      buttons: [
        Button { text: "OK"; variant: "primary"; focusable: true; enabled: archivePassword.text !== ""; onClicked: archivePasswordDialog.send() },
        Button { text: Commons.I18n.t("common.cancel"); focusable: true; bordered: true; onClicked: if (archivePasswordDialog.job) FileOps.cancel(archivePasswordDialog.job.id) }
      ]
    }

    // Extract All (D-208): where the files go, asked as Explorer asks it.
    FormDialog {
      id: extractDialog
      anchors.fill: parent
      property string archive: ""
      initialFocus: destField
      title: Commons.I18n.t("files.extractAllTitle")
      message: Commons.I18n.t("files.extractTo")
      onEscaped: extractDialog.opened = false
      onOpenedChanged: if (!opened) Qt.callLater(root.focusPage)
      function show(path) {
        extractDialog.archive = path
        destField.text = FileOps.parentOf(path) + "/" + FileOps.archiveStem(path)
        showAfter.checked = true
        extractDialog.opened = true
      }
      function run() {
        const dest = FileOps.normalize(destField.text.trim())
        if (dest === "" || !FileOps.localPath(dest)) { root.toast(Commons.I18n.t("files.chooseLocal"), false); return }
        extractDialog.opened = false
        root.extractTo(extractDialog.archive, dest, showAfter.checked)
      }

      RowLayout {
        Layout.fillWidth: true
        spacing: Style.spacing.controlGap
        TextField { id: destField; Layout.fillWidth: true; onAccepted: extractDialog.run() }
        Button {
          text: Commons.I18n.t("files.browse")
          focusable: true
          bordered: true
          enabled: !browse.running
          onClicked: {
            browse.command = ["karchy-file-choose", "--folders", "--title", Commons.I18n.t("files.selectDestination"), "--folder", FileOps.parentOf(extractDialog.archive)]
            browse.running = true
          }
        }
      }
      CheckBox { id: showAfter; text: Commons.I18n.t("files.showExtracted"); checked: true; onToggled: checked = !checked }
      buttons: [
        Button { text: Commons.I18n.t("files.extract"); variant: "primary"; focusable: true; enabled: destField.text.trim() !== ""; onClicked: extractDialog.run() },
        Button { text: Commons.I18n.t("common.cancel"); focusable: true; bordered: true; onClicked: extractDialog.opened = false }
      ]

      Process {
        id: browse
        stdout: StdioCollector {
          waitForEnd: true
          onStreamFinished: { const p = text.trim(); if (p !== "") destField.text = p }
        }
      }
    }

    // A share's sign-in, asked by GIO while connecting.
    FormDialog {
      id: passwordDialog
      anchors.fill: parent
      property var q: ({})
      // A password was given for this connection, and it was refused.
      property bool answered: false
      property bool retry: false
      function ask(question) {
        // A question with choices (a server whose identity can't be checked,
        // a certificate) is the person's to answer, never answered for them.
        if (question.kind === "choice") { questionDialog.ask(question); return }
        // Asked again after a password was given: GIO's way of saying it was
        // refused.
        if (passwordDialog.answered) passwordDialog.retry = true
        passwordDialog.q = question
        if (!passwordDialog.retry || userField.text === "") userField.text = question.user || ""
        if (!passwordDialog.retry) domainField.text = question.domain || ""
        passwordField.text = ""
        passwordDialog.opened = true
        if (passwordDialog.retry) Qt.callLater(function() { passwordField.forceActiveFocus(Qt.OtherFocusReason) })
      }
      function reply(anonymous) {
        Mounts.answer(q.request, { user: userField.text, domain: domainField.text, password: passwordField.text,
          anonymous: anonymous, remember: remember.checked ? "always" : "never" })
        passwordDialog.answered = !anonymous
        passwordDialog.opened = false
      }
      function cancel() {
        Mounts.abort(q.request)
        passwordDialog.opened = false
        passwordDialog.q = ({})
        passwordDialog.retry = false
        passwordDialog.answered = false
      }
      title: Commons.I18n.t("files.connectTo").arg(Model.serverOf(folder.location) || Commons.I18n.t("files.theServer"))
      message: passwordDialog.retry ? Commons.I18n.t("files.retryPassword")
        : Commons.I18n.t("files.enterPassword").arg(Model.placeName(folder.location, root.home))
      onEscaped: passwordDialog.cancel()

      Text { text: Commons.I18n.t("files.userName"); color: Commons.Color.popups.text; font.family: Style.font.family; font.pixelSize: Style.font.bodySmall; visible: passwordDialog.q.needUser !== false }
      TextField { id: userField; Layout.fillWidth: true; visible: passwordDialog.q.needUser !== false; onAccepted: passwordField.forceActiveFocus() }
      Text { text: Commons.I18n.t("files.domain"); color: Commons.Color.popups.text; font.family: Style.font.family; font.pixelSize: Style.font.bodySmall; visible: passwordDialog.q.needDomain === true }
      TextField { id: domainField; Layout.fillWidth: true; visible: passwordDialog.q.needDomain === true }
      Text { text: Commons.I18n.t("files.passwordLabel"); color: Commons.Color.popups.text; font.family: Style.font.family; font.pixelSize: Style.font.bodySmall }
      TextField { id: passwordField; Layout.fillWidth: true; password: true; onAccepted: passwordDialog.reply(false) }
      CheckBox { id: remember; visible: passwordDialog.q.canRemember === true; text: Commons.I18n.t("files.rememberPassword"); checked: true; onToggled: checked = !checked }
      buttons: [
        Button { text: Commons.I18n.t("files.connect"); variant: "primary"; focusable: true; onClicked: passwordDialog.reply(false) },
        Button { text: Commons.I18n.t("common.cancel"); focusable: true; bordered: true; onClicked: passwordDialog.cancel() },
        Button { visible: passwordDialog.q.anonymousAllowed === true; text: Commons.I18n.t("files.connectGuest"); focusable: true; bordered: true; onClicked: passwordDialog.reply(true) }
      ]
    }

    // Format a drive: Settings › Storage's own question (D-376).
    Settings.StorageVolumeDialog {
      id: volumeDialog
      anchors.fill: parent
      onOpenedChanged: if (!opened) Qt.callLater(root.focusPage)
      onFinished: drives.refresh()
    }

    PropertiesDialog {
      id: propertiesDialog
      anchors.fill: parent
      onChangeApp: function(file) { openWithDialog.show(file, true) }
      onOpenedChanged: if (!opened) Qt.callLater(root.focusPage)
    }

    OpenWithDialog {
      id: openWithDialog
      anchors.fill: parent
      onOpenedChanged: if (!opened && !propertiesDialog.opened) Qt.callLater(root.focusPage)
      onChosen: function(app, always) {
        if (always) {
          const error = Apps.setDefault(openWithDialog.file.mime, app.id)
          if (error !== "") root.toast(error, false)
          if (propertiesDialog.opened) propertiesDialog.info = Object.assign({}, propertiesDialog.info)
        }
        // Change… only chooses; Open with… opens the file too.
        if (!openWithDialog.changeOnly) root.launch(["gtk-launch", app.id, openWithDialog.file.path || openWithDialog.file.location])
      }
    }

    // A question GIO asks while connecting, with its own choices: GIO's
    // message is a first line and the explanation under it.
    FormDialog {
      id: questionDialog
      anchors.fill: parent
      property var q: ({ choices: [] })
      function ask(question) {
        questionDialog.q = question
        questionDialog.opened = true
      }
      function choose(i) {
        questionDialog.opened = false
        Mounts.answer(questionDialog.q.request, { choice: i })
      }
      readonly property var lines: String(questionDialog.q.message || "").split("\n")
      title: questionDialog.lines[0] || Commons.I18n.t("files.connectTo").arg(Model.serverOf(folder.location) || Commons.I18n.t("files.theServer"))
      message: questionDialog.lines.slice(1).join("\n").trim()
      onEscaped: { questionDialog.opened = false; Mounts.abort(questionDialog.q.request) }
      buttons: [
        Repeater {
          model: questionDialog.q.choices || []
          Button {
            required property var modelData
            required property int index
            text: modelData
            // No choice is drawn as the one to take: the first is often
            // "Log In Anyway".
            bordered: true
            focusable: true
            onClicked: questionDialog.choose(index)
          }
        }
      ]
    }

    // Drives › Add a network location: an address to open, pinned so it is
    // in the sidebar next time.
    FormDialog {
      id: locationDialog
      anchors.fill: parent
      property string error: ""
      function show() { addressField.text = ""; locationDialog.error = ""; locationDialog.opened = true }
      function go() {
        const target = FileOps.normalize(addressField.text)
        if (!Model.isRemote(target)) { locationDialog.error = Commons.I18n.t("files.typeShare"); return }
        locationDialog.opened = false
        if (pinIt.checked) root.pin(target)
        root.go(target)
      }
      title: Commons.I18n.t("files.addLocation")
      onEscaped: locationDialog.opened = false
      Text { text: Commons.I18n.t("files.address"); color: Commons.Color.popups.text; font.family: Style.font.family; font.pixelSize: Style.font.bodySmall }
      TextField { id: addressField; Layout.fillWidth: true; placeholderText: Commons.I18n.t("files.sharePlaceholder"); onAccepted: locationDialog.go(); onTextEdited: locationDialog.error = "" }
      Text {
        visible: locationDialog.error !== ""
        Layout.fillWidth: true
        wrapMode: Text.Wrap
        text: locationDialog.error
        color: Commons.Color.status.error
        font.family: Style.font.family
        font.pixelSize: Style.font.bodySmall
      }
      CheckBox { id: pinIt; text: Commons.I18n.t("files.pinIt"); checked: true; onToggled: checked = !checked }
      buttons: [
        Button { text: Commons.I18n.t("files.connect"); variant: "primary"; focusable: true; onClicked: locationDialog.go() },
        Button { text: Commons.I18n.t("common.cancel"); focusable: true; bordered: true; onClicked: locationDialog.opened = false }
      ]
    }
  }
}
