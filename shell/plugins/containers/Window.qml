import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Model.js" as Model

// The Containers window (D-63): every container including stopped ones,
// Compose projects, images, volumes, logs, a shell in a running container,
// CPU and memory of each running one, remove and clean up. A normal application
// window like Settings: a tile on a tiling workspace, floating at its own
// size on a floating one (D-175).
// Open it with `karchy containers open [name]` or "Manage containers…" in the
// bar panel, which opens it at the container under the panel's cursor.
// It reads through `karchy-containers` while open: on container and volume
// events, and every 15 seconds for the status text. CPU and memory come from
// `karchy-containers stats`, the engine's own stream, which runs only while
// the window is open and a container runs.
//
// The engine is the person's choice (D-164): the window works with Podman or
// Docker, whichever is installed. With neither it says so and opens Quick
// install at the two; with both it shows Podman's and says why under its
// name; with one that doesn't answer (Docker before its group applies) it
// shows karchy-containers' sentence about it.
//
// Layout (docs/architecture.md, "Panels and windows"): a sidebar of
// containers drawn with the bar panel's ContainerRow (same names, icons,
// status lines and run switch), with Compose projects and images below it;
// then the page: a PageHeader with its one primary action, Cards, and what
// can't be undone apart at the bottom, confirmed with Cancel focused.
//
// Keyboard: Tab walks the filter, the container list, the Compose projects
// and Images buttons, then the page; j/k or Up/Down move through the list;
// Ctrl+F filters; Escape closes.
//
// The right button on a container, a Compose project, an image or a volume
// opens a menu of what its page or row offers (Model.js, containerMenu and
// the two after it), as do the menu key and Shift+F10.
//
// Narrow (a tile beside other windows, under Style.spacing.windowNarrow): the
// sidebar goes behind the menu button of a SidebarSwitcher, with the
// window's name beside it; the button opens the list as a pane over the page,
// each container with its status, then Compose projects and Images with
// their counts. The keyboard starts on the button and Ctrl+F opens the
// pane. The page stacks what it had side by
// side: a fact's name over its value, a section's buttons under its title, a
// "Can't be undone" action's button under what it says.
Item {
  id: root

  property var shell: null
  property var manifest: null
  property bool opened: false
  // "container" (the one in `selectedId`), "projects", "images" or "volumes".
  property string section: "container"
  property string selectedId: ""
  // A name asked for by `open`, picked once the list has it.
  property string wanted: ""
  property string filter: ""

  property string engine: ""
  // The other engine, when both are installed, and the command to type for
  // the one in use (karchy-containers list).
  property string also: ""
  property string cli: ""
  property bool noEngine: false
  // Why the installed engine gave no list; "" while it answers.
  property string engineError: ""
  property bool loaded: false
  property var containers: []
  property var projects: []
  property var images: []
  property var volumes: []
  // What the images, containers and volumes take on disk (karchy-containers
  // disk), read with the Images and Volumes pages.
  property var disk: null
  // Each of those pages shows "all" or only the "unused".
  property string imagesShow: "all"
  property string volumesShow: "all"
  property bool volumesLoaded: false
  // Why the volumes couldn't be read; "" while they can.
  property string volumesError: ""
  // Container id -> {cpu, memory}, the newest reading of each.
  property var stats: ({})
  // Why the stream of readings stopped; "" while it runs.
  property string statsError: ""
  // Item -> the action under way on it (Model.js, "actions": the keys):
  // {verb, label, args, name, place, after, groups, progress}. `after` is 0
  // while the command runs, then the number of the read whose result ends
  // it; `groups` and `progress` are a batch's (Model.batchProgress).
  property var busy: ({})
  // The shell keeps the plugin loaded while an action runs (D-192): a stop
  // the window started finishes when the window is closed, and opening it
  // again shows the action still under way.
  readonly property bool actionRunning: Object.keys(busy).length > 0
  // Item -> its last action's failure, until dismissed or tried again:
  // {verb, text, details, retry (the args), name, place, marks (the keys
  // or engine names it marks, each with its reason), seq}.
  property var failures: ({})
  property int failureCount: 0
  // Every key or name a failure marks -> what failed ({verb, error}).
  readonly property var failedMarks: {
    var marks = {}
    for (var k in failures) {
      var f = failures[k]
      for (var m in f.marks) marks[m] = { verb: f.verb, error: f.marks[m] }
    }
    return marks
  }
  // Where the person is: "container:<id>", "projects", "images", "volumes".
  readonly property string place: section === "container" ? "container:" + selectedId : section
  // What the container on the page runs and with what (karchy-containers
  // details), read as its page opens and for each new run.
  property var details: null
  property bool envShown: false

  // The logs of the container on the page (logsProc), and which container
  // and run of it they are from.
  property string logsText: ""
  property string logsKey: ""
  property bool logsFollow: true
  property double now: Date.now()
  // Folders under it are written with ~.
  readonly property string home: Quickshell.env("HOME") || ""
  // The action the confirmation dialog runs.
  property var pendingConfirm: null

  // New log text arrived for the container on the page.
  signal logsUpdated()

  readonly property int runningCount: Model.runningCount(containers)
  // Under the window's name, in the sidebar and at the top of its pane. No
  // count from an engine that didn't answer.
  readonly property string engineLine: root.engine === "" ? ""
    : root.engineError !== "" ? Model.engineName(root.engine)
    : Commons.I18n.tn("containers.runningEngine", root.runningCount).arg(Commons.I18n.formatNumber(root.runningCount)).arg(Model.engineName(root.engine))
  // The list: containers in no Compose project first, then each project's
  // under its name (Model.group); listRows is the same in that order.
  readonly property var rows: Model.flatten(Model.group(containers))
  // Green while containers run, in a problem's color while one has one,
  // as the bar panel's header.
  readonly property string problemRole: Model.worstRole(containers)
  readonly property color engineLineColor: problemRole === "error" ? Commons.Color.status.error
    : problemRole === "warning" ? Commons.Color.status.warning
    : runningCount > 0 ? Commons.Color.status.success : Commons.Color.textSecondary
  readonly property var listGroups: Model.group(Model.filtered(containers, filter))
  readonly property var listRows: Model.flatten(listGroups)
  readonly property var current: section === "container" ? Model.find(containers, selectedId) : null
  // Follow keeps the view at the newest line while the container runs: a
  // stopped one writes nothing more (D-249).
  readonly property bool following: logsFollow && Model.isRunning(current)
  // The engine streams a running container's logs and gives a stopped
  // one's once; a container started again (a new run) starts them over.
  readonly property string wantedLogsKey: !root.opened || !current ? ""
    : current.id + (Model.isRunning(current) ? ":run:" + current.started : ":stopped:" + current.state + ":" + current.finished)
  onWantedLogsKeyChanged: {
    root.restartLogs()
    root.readDetails()
  }
  function readDetails() {
    var c = root.current
    if (!c || !root.opened) return
    if (!root.details || root.details.id !== c.id) { root.details = null; root.envShown = false }
    detailsProc.command = ["karchy-containers", "details", c.id]
    detailsProc.request()
  }

  // The window is too narrow for the sidebar beside the page; the page for
  // a button beside the words about it.
  readonly property bool narrow: window.width < Style.spacing.windowNarrow
  readonly property bool wide: pages.width >= Style.spacing.formWide
  // The sidebar changes form with the keyboard in it (the window was tiled,
  // or floated again): the keyboard goes to the form that is there now.
  onNarrowChanged: {
    if (!root.opened) return
    var focused = frame.Window.activeFocusItem
    if (switcher.hasKeyboard) { Qt.callLater(root.focusList); return }
    for (var p = focused; p; p = p.parent)
      if (p === sidebar || p === switcher) { Qt.callLater(root.focusList); return }
  }

  // The keyboard went with the control that had it: nothing has it, or
  // only what holds the page does.
  function keyboardLost() {
    var f = frame.Window.activeFocusItem
    if (!f || !f.visible || f === pageLoader) return true
    for (var p = pages; p; p = p.parent) if (p === f) return true
    return false
  }

  // The keyboard is in `area`.
  function keyboardIn(area) {
    for (var p = frame.Window.activeFocusItem; p; p = p.parent) if (p === area) return true
    return false
  }

  // The keyboard on the container list, or on the menu button that stands
  // for it.
  function focusList() {
    if (root.narrow) switcher.takeFocus()
    else containerList.forceActiveFocus()
  }

  function open(payloadJson) {
    var payload = Model.parse(payloadJson || "{}", {})
    root.filter = ""
    if (payload.section) root.section = String(payload.section)
    if (payload.container) {
      root.section = "container"
      root.wanted = String(payload.container)
      root.pickWanted()
    }
    root.opened = true
    root.refresh()
  }

  function close() {
    // shell.hide() calls back into close(); stop the second time round.
    if (!root.opened) return
    root.opened = false
    root.pendingConfirm = null
    if (root.shell && root.manifest) root.shell.hide(root.manifest.id)
  }

  // `tick` (the 15-second timer) leaves the volumes alone unless their page
  // shows: their sizes are counted on disk, and volumes change only by an
  // event, which reads them again.
  function refresh(tick) {
    root.now = Date.now()
    listProc.request()
    imagesProc.request()
    if (!tick || root.section === "volumes") volumesProc.request()
    if (root.section === "images" || root.section === "volumes") diskProc.request()
  }

  function select(c) {
    root.section = "container"
    root.selectedId = c ? c.id : ""
  }

  // The container `dy` places from the selected one in the (filtered) list.
  function step(dy) {
    var list = root.listRows
    if (list.length === 0) return
    var i = -1
    for (var j = 0; j < list.length; j++) if (list[j].id === root.selectedId) i = j
    i = i < 0 ? 0 : Math.max(0, Math.min(list.length - 1, i + dy))
    root.select(list[i])
  }

  function pickWanted() {
    if (root.wanted === "") return
    var c = Model.find(root.containers, root.wanted)
    if (c) { root.select(c); root.wanted = "" }
  }

  // The run switch and the page's primary action: start, stop or resume.
  function power(c) {
    if (!c || root.containerBusy(c)) return
    root.actOn(c, [Model.switchAction(c), c.id], "power")
  }

  // A container's action under way, or its project's (Compose acts on all
  // of them): the busy entry, or null.
  function containerBusy(c) {
    if (!c) return null
    return root.busy[c.id] || (c.project ? root.busy["project:" + c.project] || null : null)
  }
  function busyVerb(key) { return root.busy[key] ? root.busy[key].verb : "" }
  function busyWords(key) { return root.busy[key] ? root.busy[key].label : "" }
  // What a container's row and page say of a failed action on it, or "".
  function containerFailed(c) {
    var f = c ? root.failedMarks[c.id] : null
    return f ? Model.failedWords(f.verb) : ""
  }

  // A container's action, from its page, its row or a project's card;
  // `control` names the button when two can run the same verb.
  function actOn(c, args, control) {
    root.act(c.id, args, { name: c.name, place: "container:" + c.id, control: control || "" })
  }

  onSectionChanged: if (root.opened && (section === "images" || section === "volumes")) diskProc.request()

  function restartLogs() {
    if (root.logsKey === root.wantedLogsKey && (logsProc.running || root.wantedLogsKey === "")) return
    if (logsProc.running) {
      logsProc.again = true
      logsProc.running = false
    } else {
      logsProc.begin()
    }
  }

  function setBusy(key, entry) {
    var next = Object.assign({}, busy)
    if (entry) next[key] = entry
    else delete next[key]
    busy = next
  }
  function setFailure(key, failure) {
    var next = Object.assign({}, failures)
    if (failure) {
      root.failureCount++
      failure.seq = root.failureCount
      next[key] = failure
    } else {
      delete next[key]
    }
    failures = next
  }

  // Runs `args` for the item `key`: busy at once, done once the read after
  // it shows the result (settled), or failed with the engine's reason.
  // `item`: {name (said in a failure), place (where the item is shown),
  // groups (a batch's engine names per item)}.
  function act(key, args, item) {
    root.setFailure(key, null)
    var verb = Model.actionVerb(args)
    root.setBusy(key, { verb: verb, label: Model.busyLabel(args), args: args, name: item.name || "",
      place: item.place || root.place, control: item.control || "", after: 0, groups: item.groups || null,
      progress: item.groups ? Model.batchProgress(item.groups, []) : null })
    var proc = actionComponent.createObject(root, { key: key, command: ["karchy-containers"].concat(args) })
    proc.running = true
  }
  function retry(key) {
    var f = root.failures[key]
    if (f) root.act(key, f.retry, { name: f.name, place: f.place, groups: f.groups, control: f.control })
  }
  // The failures of items shown at `at`, oldest first.
  function failuresAt(at) {
    var keys = []
    for (var k in root.failures) if (root.failures[k].place === at) keys.push(k)
    return keys.sort(function(a, b) { return root.failures[a].seq - root.failures[b].seq })
  }
  // The newest failure of an item shown elsewhere, or "".
  function newestFailureAway(at) {
    var best = ""
    for (var k in root.failures) {
      var f = root.failures[k]
      if (f.place !== at && (best === "" || f.seq > root.failures[best].seq)) best = k
    }
    return best
  }
  // Show goes to the item a failure is about.
  function goTo(place) {
    if (place.indexOf("container:") === 0) root.select(Model.find(root.containers, place.slice(10)))
    else root.section = place
  }

  // The read that shows a verb's result.
  function readFor(verb) {
    var which = Model.confirmedBy(verb)
    return which === "images" ? imagesProc : which === "volumes" ? volumesProc : listProc
  }

  // The command is done: the item stays busy until the next read of what
  // it changed is in.
  function awaitRead(key) {
    var b = root.busy[key]
    if (!b) return
    var read = root.readFor(b.verb)
    root.setBusy(key, Object.assign({}, b, { after: read.runs + 1 }))
    read.request()
  }

  // A read ended: the actions whose result it has are done.
  function readEnded(read) {
    var next = {}, done = false
    for (var k in root.busy) {
      var b = root.busy[k]
      if (b.after > 0 && root.readFor(b.verb) === read && read.runs >= b.after) done = true
      else next[k] = b
    }
    if (done) root.busy = next
  }

  // A batch's line arrived: what it has done so far.
  function batchStep(key, results) {
    var b = root.busy[key]
    if (b && b.groups) root.setBusy(key, Object.assign({}, b, { progress: Model.batchProgress(b.groups, results) }))
  }

  // The command failed. A batch that removed some still waits for the read
  // that drops them; the rest is back as it was at once.
  function failed(key, code, reason, results) {
    var b = root.busy[key]
    if (!b) return
    var failure = { verb: b.verb, name: b.name, place: b.place, control: b.control, retry: b.args, groups: b.groups, marks: {},
      text: Model.failureText(b.verb, b.name), details: reason }
    // 5: karchy-containers' own sentence says it all (a container with no
    // shell), and trying again won't change it.
    if (code === 5) { failure.text = reason; failure.details = ""; failure.retry = null }
    var progress = b.groups ? Model.batchProgress(b.groups, results) : null
    if (progress && progress.failed.length > 0) {
      // Those that stayed are marked, and Try again tries only them.
      var names = [], lines = []
      progress.failed.forEach(function(f) {
        b.groups[f.index].forEach(function(n) { failure.marks[n] = f.error })
        names = names.concat(b.groups[f.index])
        lines.push(b.groups[f.index][0] + ": " + f.error)
      })
      failure.retry = [b.verb].concat(names)
      failure.groups = progress.failed.map(function(f) { return b.groups[f.index] })
      if (b.groups.length > 1) {
        failure.text = Model.batchFailureText(b.verb === "remove-image" ? "images" : "volumes", progress.failed.length, b.groups.length)
        failure.details = lines.join("\n")
      }
    } else {
      failure.marks[key] = reason
      ;(b.groups || []).forEach(function(g) { g.forEach(function(n) { failure.marks[n] = reason }) })
    }
    root.setFailure(key, failure)
    if (progress && progress.removed.length > 0) root.awaitRead(key)
    else root.setBusy(key, null)
  }

  // The confirmed action is kept as data: a function inside a var property
  // does not survive QML's conversion.
  function confirm(message, confirmText, key, args, item) {
    root.pendingConfirm = { message: message, confirmText: confirmText, key: key, args: args, item: item }
  }


  // What asks first, from a page's button or a menu.
  function askRemove(c) {
    root.confirm(Commons.I18n.t("containers.removeAsk").arg(c.name), Commons.I18n.t("containers.remove"), c.id, ["remove", c.id],
      { name: c.name, place: "container:" + c.id })
  }
  function askTakeDown(name) {
    root.confirm(Commons.I18n.t("containers.takeDownAsk").arg(name), Commons.I18n.t("containers.takeDown"),
      "project:" + name, ["compose", "down", name], { name: name, place: "projects" })
  }
  function askRemoveImage(image) {
    var name = Model.imageName(image), refs = Model.imageRefs(image)
    root.confirm(Commons.I18n.t("containers.removeImageAsk").arg(name), Commons.I18n.t("containers.remove"),
      "image:" + image.id, ["remove-image"].concat(refs), { name: name, place: "images", groups: [refs] })
  }
  function askRemoveVolume(volume) {
    var name = Model.volumeName(volume.name)
    root.confirm(Commons.I18n.t("containers.removeVolumeAsk").arg(name), Commons.I18n.t("containers.remove"),
      "volume:" + volume.name, ["remove-volume", volume.name], { name: name, place: "volumes", groups: [[volume.name]] })
  }

  // --------------------------------------------------------------- menus

  // Each opens at a point of `item`. What a menu runs is checked again when
  // it is chosen: an action may have started while the menu was open.
  function openContainerMenu(c, item, x, y) {
    function act(args, control) {
      return function() { if (!root.containerBusy(c)) root.actOn(c, args, control) }
    }
    menu.openAt(item, x, y, Util.menuEntries(Model.containerMenu(c, root.containerBusy(c)), function(entry) {
      switch (entry.id) {
        case "start": return { label: Commons.I18n.t("containers.start"), icon: "media.play", run: act(["start", c.id], "power") }
        case "unpause": return { label: Commons.I18n.t("containers.resume"), icon: "media.play", run: act(["unpause", c.id], "power") }
        case "stop": return { label: Commons.I18n.t("containers.stop"), icon: "media.stop", run: act(["stop", c.id], "power") }
        case "pausedStop": return { label: Commons.I18n.t("containers.stop"), icon: "media.stop", run: act(["stop", c.id], "pausedStop") }
        case "restart": return { label: Commons.I18n.t("containers.restart"), icon: "ui.refresh", run: act(["restart", c.id]) }
        case "shell": return { label: Commons.I18n.t("containers.openShell"), icon: "app.terminal", run: act(["shell", c.name]) }
        case "port": return { label: root.portText(entry.port), icon: "app.browser", run: function() { root.openPort(entry.port) } }
        case "taskManager": return { label: Commons.I18n.t("common.openInTaskManager"), icon: "task.manager", run: function() { root.showInTaskManager(c) } }
        case "copyName": return root.copyEntry(c.name)
        case "remove": return { label: Commons.I18n.t("containers.removeMore"), icon: "ui.delete", destructive: true, run: function() { if (!root.containerBusy(c)) root.askRemove(c) } }
      }
    }))
  }

  function openProjectMenu(name, item, x, y) {
    var key = "project:" + name
    function act(args) {
      return function() { if (root.busyVerb(key) === "") root.act(key, args, { name: name, place: "projects" }) }
    }
    menu.openAt(item, x, y, Util.menuEntries(Model.projectMenu(Model.find(root.projects, name), root.busyVerb(key)), function(entry) {
      switch (entry.id) {
        case "up": return { label: Commons.I18n.t("containers.start"), icon: "media.play", run: act(["compose", "up", name]) }
        case "restart": return { label: Commons.I18n.t("containers.restart"), icon: "ui.refresh", run: act(["compose", "restart", name]) }
        case "down": return { label: Commons.I18n.t("containers.takeDownMore"), icon: "ui.delete", destructive: true, run: function() { if (root.busyVerb(key) === "") root.askTakeDown(name) } }
        case "forget": return { label: Commons.I18n.t("containers.forget"), icon: "ui.close", run: act(["forget", name]) }
      }
    }))
  }

  // An image's or a volume's: `name` is the whole name, as commands take it.
  function openStoredMenu(name, removable, askRemove, item, x, y) {
    menu.openAt(item, x, y, Util.menuEntries(Model.storedMenu(removable), function(entry) {
      return entry.id === "copyName" ? root.copyEntry(name)
        : { label: Commons.I18n.t("containers.removeMore"), icon: "ui.delete", destructive: true, run: askRemove }
    }))
  }

  function copyEntry(name) {
    return { label: Commons.I18n.t("containers.copyName"), icon: "copy",
      run: function() { root.copyText(name) } }
  }
  function copyText(text) { Quickshell.execDetached(["bash", "-c", "printf %s \"$1\" | wl-copy", "copy", text]) }
  function portText(port) { return Commons.I18n.t("containers.openUrl").arg(Model.portUrl(port).replace(/^https?:\/\//, "")) }
  function openPort(port) { Quickshell.execDetached(["xdg-open", Model.portUrl(port)]) }
  function showInTaskManager(c) {
    Quickshell.execDetached(["karchy-task-manager", "processes", "container:" + String(c.id || "").slice(0, 12)])
  }

  // ---------------------------------------------------------------- data

  onOpenedChanged: {
    if (opened) engineProc.running = true
    else watchProc.running = false
  }

  // Which engine, if any; then container events while the window is open.
  Process {
    id: engineProc
    command: ["karchy-containers", "engine"]
    stdout: StdioCollector { waitForEnd: true; onStreamFinished: root.engine = text.trim() }
    onExited: function(code) {
      var arrived = root.noEngine && code === 0
      root.noEngine = code !== 0
      if (root.noEngine || !root.opened) return
      if (!watchProc.running) watchProc.running = true
      // An engine was installed while the window said there was none.
      if (arrived) root.refresh()
    }
  }

  Process {
    id: watchProc
    command: ["setpriv", "--pdeathsig", "TERM", "karchy-containers", "watch"]
    stdout: SplitParser { onRead: function(line) { if (line !== "ready") eventSettle.restart() } }
  }
  Timer { id: eventSettle; interval: 400; onTriggered: root.refresh() }
  // With no engine, the same tick looks for one instead (Quick install may
  // be adding it right now).
  Timer {
    interval: 15000; repeat: true; running: root.opened
    onTriggered: {
      if (root.noEngine) engineProc.running = true
      else root.refresh(true)
    }
  }

  Query {
    id: listProc
    command: ["karchy-containers", "list"]
    onFailed: function(code, reason) {
      // 3: the engine was removed while the window was open.
      if (code === 3) { root.noEngine = true; root.engine = ""; root.also = "" }
      else root.engineError = reason || (root.engine ? Commons.I18n.t("containers.engineNoAnswer").arg(Model.engineName(root.engine)) : Commons.I18n.t("containers.theEngineNoAnswer"))
      root.containers = []
      root.projects = []
    }
    onResult: function(text) {
      var data = Model.parse(text, null)
      if (!data) return
      // The shown container is gone (removed): its neighbour in the list,
      // chosen before the list changes so the page doesn't blink empty,
      // with the keyboard on the list if it was on the page.
      if (root.section === "container" && root.selectedId !== "" && !Model.find(data.containers || [], root.selectedId)) {
        var hadKeys = root.keyboardIn(pages)
        root.selectedId = Model.neighbour(root.rows, Model.flatten(Model.group(data.containers || [])), root.selectedId)
        if (hadKeys) Qt.callLater(root.focusList)
      }
      root.noEngine = false
      root.engineError = ""
      root.engine = data.engine || root.engine
      root.also = data.also || ""
      root.cli = data.cli || ""
      root.containers = data.containers || []
      root.projects = data.projects || []
      root.loaded = true
      // The readings' stream stopped on its own while it is wanted: once
      // more, on this read rather than on a timer of its own.
      if (statsProc.wanted && !statsProc.running) statsProc.running = true
      root.pickWanted()
      // Nothing chosen yet: the first in the list.
      if (root.section === "container" && !root.current) {
        var first = root.rows.length > 0 ? root.rows[0] : null
        root.selectedId = first ? first.id : ""
      }
    }
  }

  Query {
    id: imagesProc
    command: ["karchy-containers", "images"]
    onResult: function(text) { root.images = Model.parse(text, []) }
  }

  Query {
    id: detailsProc
    onResult: function(text) {
      var d = Model.parse(text, null)
      var id = detailsProc.command.length > 2 ? detailsProc.command[2] : ""
      if (d && root.current && root.current.id === id) { d.id = id; root.details = d }
    }
  }

  Query {
    id: diskProc
    command: ["karchy-containers", "disk"]
    onResult: function(text) { root.disk = Model.parse(text, null) }
  }

  Query {
    id: volumesProc
    command: ["karchy-containers", "volumes"]
    onFailed: function(code, reason) {
      root.volumesError = reason || Commons.I18n.t("containers.volumesUnread")
    }
    onResult: function(text) {
      var data = Model.parse(text, null)
      if (!Array.isArray(data)) return
      root.volumes = data
      root.volumesError = ""
      root.volumesLoaded = true
    }
  }

  // CPU and memory: the engine streams a reading of every running container
  // every couple of seconds while this runs. Wanted only while the window is
  // open and a container runs; the readings are applied in batches.
  Process {
    id: statsProc
    readonly property bool wanted: root.opened && !root.noEngine && root.engineError === "" && root.runningCount > 0
    property var pending: ({})
    command: ["karchy-containers", "stats"]
    onWantedChanged: {
      running = wanted
      if (!wanted) { root.stats = ({}); root.statsError = "" }
    }
    onRunningChanged: if (running) root.statsError = ""
    stdout: SplitParser {
      onRead: function(line) {
        var s = Model.parseStats(line)
        if (!s) return
        statsProc.pending[s.id] = s
        if (!statsSettle.running) statsSettle.start()
      }
    }
    stderr: StdioCollector { id: statsErr; waitForEnd: true }
    // Stopped on its own: no figures rather than old ones, until the next
    // read of the list starts it again.
    onExited: function(code) {
      if (!statsProc.wanted) return
      root.statsError = statsErr.text.trim() || Commons.I18n.t("containers.noFigures")
      root.stats = ({})
    }
  }
  Timer {
    id: statsSettle
    interval: 200
    onTriggered: {
      root.stats = Object.assign({}, root.stats, statsProc.pending)
      statsProc.pending = {}
    }
  }

  // The last 300 lines, then each new one while the container runs, as the
  // engine streams them (`karchy-containers logs <c> 300 --follow`); no
  // reading again on a timer. Lines are applied in batches, and the oldest
  // go past maxLines.
  Process {
    id: logsProc
    property bool again: false
    property bool done: false
    property var lines: []
    property var pending: []
    readonly property int maxLines: 5000

    function begin() {
      root.logsKey = root.wantedLogsKey
      lines = []
      pending = []
      done = false
      root.logsText = ""
      if (root.logsKey === "") return
      var c = root.current
      command = ["setpriv", "--pdeathsig", "TERM", "karchy-containers", "logs", c.id, "300"].concat(Model.isRunning(c) ? ["--follow"] : [])
      running = true
    }

    stdout: SplitParser {
      onRead: function(line) {
        logsProc.pending.push(line)
        if (!logsSettle.running) logsSettle.start()
      }
    }
    onExited: {
      logsSettle.stop()
      logsSettle.triggered()
      done = true
      if (again) {
        again = false
        begin()
      }
    }
  }
  Timer {
    id: logsSettle
    interval: 100
    onTriggered: {
      if (logsProc.pending.length === 0) return
      var next = logsProc.lines.concat(logsProc.pending)
      logsProc.pending = []
      if (next.length > logsProc.maxLines) next = next.slice(next.length - logsProc.maxLines)
      logsProc.lines = next
      root.logsText = next.join("\n")
      root.logsUpdated()
    }
  }

  // Copy puts the logs on the clipboard through wl-copy's input, which
  // takes any length. Copied shows once wl-copy has them (copiedAt); a
  // failure is said on the container's page.
  property double copiedAt: 0
  Process {
    id: copyProc
    property string containerId: ""
    property string containerName: ""
    command: ["wl-copy"]
    stdinEnabled: true
    stderr: StdioCollector { id: copyErr; waitForEnd: true }
    onStarted: {
      write(root.logsText)
      stdinEnabled = false
    }
    onExited: function(code) {
      stdinEnabled = true
      if (code === 0) {
        root.copiedAt = Date.now()
        return
      }
      root.setFailure("copy:" + copyProc.containerId, { verb: "copy", name: copyProc.containerName, place: "container:" + copyProc.containerId, retry: null, marks: {},
        text: Commons.I18n.t("containers.couldntCopy"), details: copyErr.text.trim() })
    }
  }

  Component {
    id: actionComponent
    Process {
      id: action
      property string key: ""
      // A batch's lines so far (karchy-containers remove-image|remove-volume).
      property var results: []
      stdout: SplitParser {
        onRead: function(line) {
          var r = Model.parse(line, null)
          if (!r || r.item === undefined) return
          action.results = action.results.concat([r])
          root.batchStep(action.key, action.results)
        }
      }
      stderr: StdioCollector { id: actionErr; waitForEnd: true }
      onExited: function(code) {
        if (code === 0) root.awaitRead(action.key)
        else root.failed(action.key, code, actionErr.text.trim(), action.results)
        root.refresh()
        action.destroy()
      }
    }
  }

  // --------------------------------------------------------------- window

  // Keep the focused control on screen as Tab walks down a long page.
  function revealFocused(item) {
    var p = item
    while (p && p !== pages) p = p.parent
    if (!p) return
    var margin = Style.spacing.panelPadding
    var top = item.mapToItem(content.contentItem, 0, 0).y
    var bottom = top + item.height
    var maxY = Math.max(0, content.contentHeight - content.height)
    if (top - margin < content.contentY) content.contentY = Math.max(0, top - margin)
    else if (bottom + margin > content.contentY + content.height)
      content.contentY = Math.min(maxY, bottom + margin - content.height)
  }

  // The shell brings the window to the front by this title when it is asked
  // for while open (shell.qml, summon), and Hyprland's rules match it.
  readonly property string windowTitle: "Containers" // i18n: ignore (Hyprland's rules match it)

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
    // Fit the screen it opens on: 1000×680 where there is room, less where not.
    readonly property var fitScreen: Hyprland.focusedMonitor && Hyprland.focusedMonitor.lastIpcObject
      ? Hyprland.focusedMonitor.lastIpcObject : null
    readonly property real screenWidth: fitScreen ? fitScreen.width / fitScreen.scale : 1280
    readonly property real screenHeight: fitScreen ? fitScreen.height / fitScreen.scale : 800
    implicitWidth: Math.round(Math.min(Style.size(1000), screenWidth * 0.85))
    implicitHeight: Math.round(Math.min(Style.size(680), screenHeight * 0.85))

    onVisibleChanged: {
      if (!visible && root.opened) root.close()
      // Start in the list, so j/k, Tab and Escape work at once.
      if (visible) Qt.callLater(root.focusList)
    }

    Shortcut {
      sequence: "Ctrl+F"
      enabled: root.opened && !confirmDialog.opened
      onActivated: root.narrow ? switcher.open() : filterField.forceActiveFocus(Qt.ShortcutFocusReason)
    }
    Shortcut {
      sequence: "F5"
      enabled: root.opened
      onActivated: root.refresh()
    }

    GridLayout {
      id: frame
      anchors.fill: parent
      // The sidebar beside the page, or over it in a narrow window.
      columns: root.narrow ? 1 : 2
      columnSpacing: 0
      rowSpacing: 0
      readonly property Item focusedItem: frame.Window.activeFocusItem
      onFocusedItemChanged: root.revealFocused(focusedItem)
      // Keys the focused control leaves unhandled end up here.
      Keys.onEscapePressed: root.close()

      // ---------- Sidebar ----------
      Rectangle {
        id: sidebar
        visible: !root.narrow
        Layout.fillHeight: true
        Layout.preferredWidth: Style.size(270)
        color: Util.alpha(Commons.Color.foreground, Style.opacity.faint)

        ColumnLayout {
          anchors.fill: parent
          anchors.margins: Style.spacing.panelPadding
          spacing: Style.spacing.lg

          // The window's name, quieter than the page title beside it.
          ColumnLayout {
            Layout.fillWidth: true
            spacing: Style.spacing.xxs
            Text {
              text: Commons.I18n.t("containers.title")
              color: Commons.Color.textSecondary
              font.family: Style.font.family
              font.pixelSize: Style.font.title
              font.bold: true
            }
            Text {
              visible: root.engine !== ""
              Layout.fillWidth: true
              text: root.engineLine
              color: root.engineLineColor
              font.family: Style.font.family
              font.pixelSize: Style.font.bodySmall
              elide: Text.ElideRight
            }
            // Both engines: which one this is, and why behind the (i).
            RowLayout {
              visible: root.also !== ""
              Layout.fillWidth: true
              Layout.topMargin: Style.spacing.xs
              spacing: Style.spacing.sm
              Text {
                Layout.fillWidth: true
                Layout.maximumWidth: Math.ceil(implicitWidth)
                text: Model.bothShort(root.also)
                elide: Text.ElideRight
                color: Commons.Color.textSecondary
                font.family: Style.font.family
                font.pixelSize: Style.font.caption
              }
              InfoTip {
                Layout.alignment: Qt.AlignVCenter
                subject: Model.bothShort(root.also)
                text: Model.bothReason(root.engine, root.also)
              }
              Item { Layout.fillWidth: true }
            }
          }

          TextField {
            id: filterField
            visible: !root.noEngine && root.containers.length > 1
            Layout.fillWidth: true
            placeholderText: Commons.I18n.t("common.filterPlaceholder")
            onTextChanged: root.filter = text
            Keys.onEscapePressed: function(event) {
              if (text !== "") text = ""
              else containerList.forceActiveFocus(Qt.TabFocusReason)
            }
            Keys.onDownPressed: containerList.forceActiveFocus(Qt.TabFocusReason)
            onAccepted: {
              if (root.listRows.length > 0) root.select(root.listRows[0])
              containerList.forceActiveFocus(Qt.TabFocusReason)
            }
          }

          // One Tab stop; j/k or the arrows move the selection, and the page
          // follows it.
          Item {
            id: containerList
            Layout.fillWidth: true
            Layout.fillHeight: true
            activeFocusOnTab: !root.noEngine
            Accessible.role: Accessible.List
            Accessible.name: Commons.I18n.t("containers.title")

            Keys.onPressed: function(event) {
              InputMode.keyPressed()
              if (event.key === Qt.Key_Down || event.text === "j") { root.step(1); event.accepted = true }
              else if (event.key === Qt.Key_Up || event.text === "k") { root.step(-1); event.accepted = true }
              else if (event.key === Qt.Key_Home) { root.step(-100000); event.accepted = true }
              else if (event.key === Qt.Key_End) { root.step(100000); event.accepted = true }
              else if (Util.opensMenu(event)) {
                var row = listFlick.currentRow()
                if (row) { row.reveal(); root.openContainerMenu(row.container, row, Style.size(40), row.height) }
                event.accepted = true
              }
            }

            Flickable {
              id: listFlick
              WheelScroll {}
              anchors.fill: parent
              clip: true
              contentHeight: listColumn.implicitHeight
              boundsBehavior: Flickable.StopAtBounds
              // More than fits: a scrollbar, in the sidebar's margin beside
              // the list, so the rows keep their width.
              ScrollBar.vertical: ListScrollBar {
                parent: containerList
                x: containerList.width + (Style.spacing.panelPadding - width) / 2
                y: listFlick.y
                height: listFlick.height
              }

              // The selected container in view, once the list is laid out:
              // the keyboard moved it, or `open` asked for one.
              function revealCurrent() {
                var row = currentRow()
                if (row) row.reveal()
              }
              function currentRow() {
                for (var i = 0; i < listColumn.children.length; i++) {
                  var group = listColumn.children[i]
                  for (var j = 0; group.children && j < group.children.length; j++) {
                    var row = group.children[j]
                    if (row.current === true && typeof row.reveal === "function") return row
                  }
                }
                return null
              }
              Timer { id: revealSettle; interval: 50; onTriggered: listFlick.revealCurrent() }
              Connections {
                target: root
                function onSelectedIdChanged() { revealSettle.restart() }
              }

              Column {
                id: listColumn
                width: listFlick.width
                spacing: Style.spacing.sm

                Repeater {
                  model: root.listGroups
                  delegate: Column {
                    id: groupColumn
                    required property var modelData
                    required property int index
                    width: listColumn.width
                    spacing: Style.spacing.sm
                    topPadding: modelData.project !== "" && index > 0 ? Style.spacing.md : 0

                    // A Compose project's name, how many of its containers
                    // run, and its worst state's colour.
                    RowLayout {
                      id: groupHeading
                      visible: groupColumn.modelData.project !== ""
                      width: parent.width
                      TapHandler {
                        acceptedButtons: Qt.RightButton
                        gesturePolicy: TapHandler.ReleaseWithinBounds
                        onTapped: function(p) { InputMode.pointerMoved(); root.openProjectMenu(groupColumn.modelData.project, groupHeading, p.position.x, p.position.y) }
                      }
                      spacing: Style.spacing.md
                      // The project's action under way, said in place of
                      // the count.
                      readonly property string busyText: root.busyWords("project:" + groupColumn.modelData.project)
                      readonly property string role: busyText !== "" ? "warning" : Model.groupRole(groupColumn.modelData.containers)
                      readonly property color tone: role === "error" ? Commons.Color.status.error
                        : role === "warning" ? Commons.Color.status.warning
                        : role === "success" ? Commons.Color.status.success : Commons.Color.textSecondary
                      Text {
                        Layout.leftMargin: Style.spacing.xl
                        text: Icons.glyph("containers.compose")
                        color: parent.tone
                        font.family: Icons.family
                        font.pixelSize: Style.font.bodySmall
                      }
                      Text {
                        Layout.fillWidth: true
                        textFormat: Text.PlainText
                        text: groupColumn.modelData.project
                        color: Commons.Color.textSecondary
                        font.family: Style.font.family
                        font.pixelSize: Style.font.bodySmall
                        font.bold: true
                        elide: Text.ElideRight
                      }
                      Text {
                        Layout.rightMargin: Style.spacing.md
                        textFormat: Text.PlainText
                        text: parent.busyText !== "" ? parent.busyText
                          : Commons.I18n.tn("containers.ofRunning", groupColumn.modelData.containers.length)
                          .arg(Commons.I18n.formatNumber(Model.runningCount(groupColumn.modelData.containers)))
                          .arg(Commons.I18n.formatNumber(groupColumn.modelData.containers.length))
                        color: parent.tone
                        font.family: Style.font.family
                        font.pixelSize: Style.font.caption
                      }
                    }

                    Repeater {
                      model: groupColumn.modelData.containers
                      delegate: ContainerRow {
                        id: listRow
                        required property var modelData
                        required property int index
                        width: groupColumn.width
                        container: modelData
                        displayName: Model.nameInProject(modelData)
                        busy: root.containerBusy(modelData)
                        failedText: root.containerFailed(modelData)
                        showOpen: false
                        brief: true
                        usage: Model.isRunning(modelData) ? (root.stats[modelData.id] || null) : null
                        current: root.section === "container" && root.selectedId === modelData.id
                        hasCursor: pointerOver || (containerList.activeFocus && current)
                        foreground: Commons.Color.foreground
                        surface: Commons.Color.background
                        // Brought into view (listFlick.revealCurrent); the
                        // first of a project brings its heading along.
                        function reveal() {
                          var top = index === 0 ? groupColumn.y : mapToItem(listColumn, 0, 0).y
                          var bottom = mapToItem(listColumn, 0, height).y
                          if (top < listFlick.contentY) listFlick.contentY = Math.max(0, top)
                          else if (bottom > listFlick.contentY + listFlick.height)
                            listFlick.contentY = Math.min(bottom - listFlick.height, Math.max(0, listFlick.contentHeight - listFlick.height))
                        }
                        onClicked: {
                          root.select(modelData)
                          containerList.forceActiveFocus(Qt.MouseFocusReason)
                        }
                        onPowerToggled: root.power(modelData)
                        onMenuRequested: function(x, y) {
                          root.select(modelData)
                          containerList.forceActiveFocus(Qt.MouseFocusReason)
                          root.openContainerMenu(modelData, listRow, x, y)
                        }
                      }
                    }
                  }
                }

                Text {
                  visible: root.loaded && root.containers.length > 0 && root.listRows.length === 0
                  width: parent.width
                  wrapMode: Text.Wrap
                  text: Commons.I18n.t("containers.noMatch").arg(root.filter)
                  color: Commons.Color.textSecondary
                  font.family: Style.font.family
                  font.pixelSize: Style.font.bodySmall
                }
              }
            }
          }

          PanelSeparator { Layout.fillWidth: true; visible: !root.noEngine }

          Button {
            Layout.fillWidth: true
            visible: !root.noEngine
            focusable: true
            leftAlign: true
            iconText: Icons.glyph("containers.compose")
            text: Commons.I18n.t("containers.composeProjects") + (root.projects.length > 0 ? "  " + Commons.I18n.formatNumber(root.projects.length) : "")
            selected: root.section === "projects"
            onClicked: root.section = "projects"
          }
          Button {
            Layout.fillWidth: true
            visible: !root.noEngine
            focusable: true
            leftAlign: true
            iconText: Icons.glyph("containers.image")
            text: Commons.I18n.t("containers.images") + (root.images.length > 0 ? "  " + Commons.I18n.formatNumber(root.images.length) : "")
            selected: root.section === "images"
            onClicked: root.section = "images"
          }
          Button {
            Layout.fillWidth: true
            visible: !root.noEngine
            focusable: true
            leftAlign: true
            iconText: Icons.glyph("containers.volume")
            text: Commons.I18n.t("containers.volumes") + (root.volumes.length > 0 ? "  " + Commons.I18n.formatNumber(root.volumes.length) : "")
            selected: root.section === "volumes"
            onClicked: root.section = "volumes"
          }
        }
      }

      // The same sidebar for a narrow window, behind its menu button: every
      // container with its status, then Compose projects and Images.
      SidebarSwitcher {
        id: switcher
        visible: root.narrow && !root.noEngine
        Layout.fillWidth: true
        title: Commons.I18n.t("containers.title")
        status: root.engineLine
        statusColor: root.engineLineColor
        value: root.section === "container" ? "container:" + root.selectedId : root.section
        // Both engines: which one this is, and why.
        note: Model.bothNote(root.engine, root.also)
        options: root.rows.map(function(c) {
          return { value: "container:" + c.id, label: c.name, icon: Icons.glyph(Model.stateIcon(c)), detail: Model.busyShown(root.containerBusy(c), c) || root.containerFailed(c) || Model.statusWords(c, true) }
        }).concat([
          { value: "projects", label: Commons.I18n.t("containers.composeProjects"), icon: Icons.glyph("containers.compose"), detail: root.projects.length > 0 ? String(root.projects.length) : "", separator: true },
          { value: "images", label: Commons.I18n.t("containers.images"), icon: Icons.glyph("containers.image"), detail: root.images.length > 0 ? String(root.images.length) : "" },
          { value: "volumes", label: Commons.I18n.t("containers.volumes"), icon: Icons.glyph("containers.volume"), detail: root.volumes.length > 0 ? String(root.volumes.length) : "" }
        ])
        onChanged: function(value) {
          if (value.indexOf("container:") === 0) root.select(Model.find(root.containers, value.slice(10)))
          else root.section = value
        }
      }

      // ---------- Page ----------
      Flickable {
        id: content
        WheelScroll {}
        Layout.fillWidth: true
        Layout.fillHeight: true
        clip: true
        contentWidth: width
        contentHeight: pages.implicitHeight + Style.spacing.panelPadding * 2
        boundsBehavior: Flickable.StopAtBounds
        ScrollBar.vertical: ListScrollBar {}

        ColumnLayout {
          id: pages
          // Less room at the sides in a narrow window, where the page needs it.
          readonly property real side: root.narrow ? Style.spacing.panelPadding : Style.spacing.panelPadding * 2
          // In a window wider than the page grows, the page stays beside the
          // list (D-197).
          x: side
          y: Style.spacing.panelPadding
          width: Math.min(content.width - side * 2, Style.spacing.pageMaxWidth)
          spacing: Style.spacing.xxl

          Loader {
            id: pageLoader
            Layout.fillWidth: true
            active: root.opened
            sourceComponent: root.noEngine ? noEnginePage
              : root.engineError !== "" ? engineErrorPage
              : root.section === "projects" ? projectsPage
              : root.section === "images" ? imagesPage
              : root.section === "volumes" ? volumesPage
              : root.current ? containerPage
              : emptyPage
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
      opened: root.pendingConfirm !== null
      onOpenedChanged: if (opened) returnFocus = frame.Window.activeFocusItem
      message: root.pendingConfirm ? root.pendingConfirm.message : ""
      confirmText: root.pendingConfirm ? root.pendingConfirm.confirmText : ""
      onCanceled: {
        root.pendingConfirm = null
        if (returnFocus) returnFocus.forceActiveFocus()
      }
      onConfirmed: {
        var action = root.pendingConfirm
        root.pendingConfirm = null
        if (returnFocus) returnFocus.forceActiveFocus()
        if (action) root.act(action.key, action.args, action.item)
      }
    }
  }

  // ----------------------------------------------------------------- pages

  Component {
    id: noEnginePage
    EmptyState {
      centered: true
      Layout.fillWidth: true
      iconName: "containers"
      title: Commons.I18n.t("containers.noEngine")
      body: Commons.I18n.t("containers.installEngine")
      actionText: Commons.I18n.t("containers.openQuickInstall")
      // A search that finds exactly the two.
      onAction: Quickshell.execDetached(["karchy-quick-install", "window", "container engine"])
    }
  }

  Component {
    id: engineErrorPage
    EmptyState {
      centered: true
      Layout.fillWidth: true
      iconName: "containers"
      title: root.engine ? Commons.I18n.t("containers.engineNotAnswering").arg(Model.engineName(root.engine)) : Commons.I18n.t("containers.theEngineNotAnswering")
      body: root.engineError
      actionText: Commons.I18n.t("containers.tryAgain")
      onAction: root.refresh()
    }
  }

  Component {
    id: emptyPage
    EmptyState {
      centered: true
      Layout.fillWidth: true
      iconName: "containers"
      busy: !root.loaded
      title: root.loaded ? Commons.I18n.t("containers.noContainers") : Commons.I18n.t("containers.reading")
      body: root.loaded ? Commons.I18n.t("containers.startOne").arg(Model.startHint(root.cli)) : ""
    }
  }

  Component {
    id: containerPage
    ColumnLayout {
      id: page
      spacing: Style.spacing.xxl
      // The page outlives a removed container by a moment.
      readonly property var c: root.current || ({ id: "", name: "", state: "", ports: [] })
      readonly property bool running: Model.isRunning(c)
      readonly property bool paused: c.state === "paused"
      // Its action under way, or its project's (Compose acts on all).
      readonly property var busyEntry: root.containerBusy(c)
      readonly property string busyVerb: busyEntry ? busyEntry.verb : ""
      readonly property string busyText: Model.busyShown(busyEntry, c)
      // Busy for this page's own button only: a project's action keeps them
      // all disabled.
      readonly property bool ownBusy: !!root.busy[c.id]
      readonly property string role: Model.statusRole(c)
      readonly property color roleColor: role === "success" ? Commons.Color.status.success
        : role === "warning" ? Commons.Color.status.warning
        : role === "error" ? Commons.Color.status.error : Commons.Color.textSecondary
      // The newest CPU and memory reading, and what to say before one.
      readonly property var usage: root.stats[c.id] || null
      readonly property string usageState: root.statsError !== "" ? Commons.I18n.t("containers.notAvailable") : Commons.I18n.t("containers.readingShort")
      // Where every window page's values and controls start.
      readonly property real labelColumn: Style.spacing.formControlColumn
      readonly property var d: root.details && root.details.id === c.id ? root.details : null

      PageHeader {
        iconName: Model.stateIcon(page.c)
        iconColor: page.roleColor
        title: page.c.name
        status: page.busyText !== "" ? page.busyText : Model.statusWords(page.c)
        statusColor: page.busyText !== "" ? Commons.Color.status.warning : page.roleColor

        Button {
          visible: page.running || busy
          focusable: true
          text: Commons.I18n.t("containers.openShell")
          tooltipText: Commons.I18n.t("containers.openShellTip")
          iconText: Icons.glyph("app.terminal")
          bordered: true
          busy: page.ownBusy && page.busyVerb === "shell"
          enabled: page.busyVerb === "" || busy
          onClicked: root.actOn(page.c, ["shell", page.c.name])
        }
        Button {
          visible: page.running || busy
          focusable: true
          text: Commons.I18n.t("containers.restart")
          iconText: Icons.glyph("ui.refresh")
          bordered: true
          busy: page.ownBusy && page.busyVerb === "restart"
          enabled: page.busyVerb === "" || busy
          onClicked: root.actOn(page.c, ["restart", page.c.id])
        }
        // A paused container resumes, or stops from where it is.
        Button {
          visible: page.paused || busy
          focusable: true
          text: Commons.I18n.t("containers.stop")
          iconText: Icons.glyph("media.stop")
          bordered: true
          busy: page.ownBusy && !!page.busyEntry && page.busyEntry.control === "pausedStop"
          enabled: page.busyVerb === "" || busy
          onClicked: root.actOn(page.c, ["stop", page.c.id], "pausedStop")
        }
        Button {
          focusable: true
          variant: "primary"
          text: page.running ? Commons.I18n.t("containers.stop")
            : page.paused ? Commons.I18n.t("containers.resume") : Commons.I18n.t("containers.start")
          iconText: Icons.glyph(page.running ? "media.stop" : "media.play")
          busy: page.ownBusy && !!page.busyEntry && page.busyEntry.control === "power"
          enabled: page.busyVerb === "" || busy
          onClicked: root.power(page.c)
        }
      }

      Messages {}

      Section {
        title: Commons.I18n.t("containers.overview")
        KeyValueGrid {
          Layout.fillWidth: true
          // One label column for Overview and Details, whatever this
          // container's labels are, so values don't jump between pages.
          valueColumn: page.labelColumn
          rows: [{ label: Commons.I18n.t("containers.image"), value: Model.shortImage(page.c.image) }]
            .concat(page.c.project ? [{ label: Commons.I18n.t("containers.composeProject"), value: page.c.project + (page.c.service ? " · " + page.c.service : "") }] : [])
            .concat(page.running ? [
              { label: Commons.I18n.t("containers.cpu"), value: page.usage ? Model.cpuText(page.usage.cpu) : page.usageState },
              { label: Commons.I18n.t("containers.memory"), value: page.usage ? Model.bytesText(page.usage.memory) : page.usageState }
            ] : [])
            .concat([
              { label: Commons.I18n.t("containers.created"), value: Model.ago(page.c.created, root.now) },
              { label: "ID", value: String(page.c.id || "").slice(0, 12), copyable: true, mono: true, tooltip: Commons.I18n.t("containers.copyId") }
            ])
          onCopyRequested: function(value) { root.copyText(value) }
        }
        // The same container in Task manager, beside the computer's other
        // apps (D-351).
        Button {
          visible: page.running
          focusable: true
          bordered: true
          iconText: Icons.glyph("task.manager")
          trailingIconText: Icons.glyph("ui.open-external")
          text: Commons.I18n.t("containers.taskManager")
          tooltipText: Commons.I18n.t("containers.taskManagerTip")
          onClicked: root.showInTaskManager(page.c)
        }
      }

      Section {
        visible: page.c.ports && page.c.ports.length > 0
        title: Commons.I18n.t("containers.ports")
        subtitle: page.running ? "" : Commons.I18n.t("containers.startToOpen")
        Flow {
          Layout.fillWidth: true
          spacing: Style.spacing.md
          Repeater {
            model: page.c.ports || []
            delegate: Button {
              required property var modelData
              focusable: true
              bordered: true
              iconText: Icons.glyph("app.browser")
              text: root.portText(modelData)
              tooltipText: Model.portLabel(modelData)
              enabled: page.running
              onClicked: root.openPort(modelData)
            }
          }
        }
      }

      // What it runs and with what. The environment's values can hold
      // passwords, so they show only when asked for.
      Section {
        title: Commons.I18n.t("containers.details")
        KeyValueGrid {
          id: detailsGrid
          Layout.fillWidth: true
          valueColumn: page.labelColumn
          wrapValues: true
          rows: !page.d ? [{ label: Commons.I18n.t("containers.command"), value: Commons.I18n.t("containers.readingShort") }]
            : [{ label: Commons.I18n.t("containers.command"), value: page.d.command, mono: true },
               { label: Commons.I18n.t("containers.restartPolicy"), value: Model.restartPolicyText(page.d.restartPolicy, page.d.maxRetries) }]
              .concat(page.d.workdir && page.d.workdir !== "/" ? [{ label: Commons.I18n.t("containers.folder"), value: page.d.workdir, mono: true }] : [])
              .concat(page.d.user ? [{ label: Commons.I18n.t("containers.user"), value: page.d.user }] : [])
              .concat(page.c.ports && page.c.ports.length > 0 ? [{ label: Commons.I18n.t("containers.ports"), value: Model.portsText(page.c.ports) }] : [])
              .concat((page.d.mounts || []).map(function(m, i) {
                return { label: i === 0 ? Commons.I18n.t("containers.mounts") : "",
                  value: Model.mountLine(m, root.home) }
              }))
        }

        // The environment: names, and values behind Show values.
        RowLayout {
          visible: !!page.d && (page.d.env || []).length > 0
          Layout.fillWidth: true
          // The grid's label column and the gap after it (KeyValueGrid), so
          // the button stands where the values above start.
          spacing: Style.spacing.lg
          Text {
            Layout.preferredWidth: detailsGrid.labelWidth
            textFormat: Text.PlainText
            text: Commons.I18n.t("containers.environment")
            color: Commons.Color.textSecondary
            font.family: Style.font.family
            font.pixelSize: Style.font.body
          }
          Button {
            focusable: true
            bordered: true
            iconText: Icons.glyph(root.envShown ? "ui.hide" : "ui.show")
            text: root.envShown ? Commons.I18n.t("containers.hideValues") : Commons.I18n.t("containers.showValues")
            onClicked: root.envShown = !root.envShown
          }
          Item { Layout.fillWidth: true }
        }
        GridLayout {
          visible: !!page.d && (page.d.env || []).length > 0
          Layout.fillWidth: true
          Layout.leftMargin: detailsGrid.labelWidth + Style.spacing.lg
          columns: 2
          columnSpacing: Style.spacing.lg
          rowSpacing: Style.spacing.xxs
          Repeater {
            model: page.d ? (page.d.env || []).length * 2 : 0
            delegate: Text {
              required property int index
              readonly property var item: page.d.env[Math.floor(index / 2)]
              readonly property bool isName: index % 2 === 0
              Layout.fillWidth: !isName
              textFormat: Text.PlainText
              text: isName ? item.name : (root.envShown ? item.value : "••••••")
              color: isName ? Commons.Color.textSecondary : Commons.Color.foreground
              font.family: Style.font.mono
              font.pixelSize: Style.font.bodySmall
              wrapMode: isName ? Text.NoWrap : Text.WrapAnywhere
            }
          }
        }
      }

      Section {
        id: logsCard
        title: Commons.I18n.t("containers.logs")
        info: Commons.I18n.t("containers.logsInfo")
        // Find: each match in turn, selected and scrolled to.
        property var matches: []
        property int matchIndex: -1
        function findAll() {
          var q = findField.text.toLowerCase()
          var found = []
          if (q !== "") {
            var hay = root.logsText.toLowerCase()
            for (var at = hay.indexOf(q); at !== -1 && found.length < 10000; at = hay.indexOf(q, at + q.length)) found.push(at)
          }
          matches = found
          if (found.length === 0) { matchIndex = -1; logsBody.deselect(); return }
          if (matchIndex < 0 || matchIndex >= found.length) matchIndex = found.length - 1
          showMatch()
        }
        function step(dir) {
          if (matches.length === 0) return
          matchIndex = (matchIndex + dir + matches.length) % matches.length
          showMatch()
        }
        function showMatch() {
          var at = matches[matchIndex]
          logsBody.select(at, at + findField.text.length)
          var r = logsBody.positionToRectangle(at)
          if (r.y < logsView.contentY || r.y + r.height > logsView.contentY + logsView.height)
            logsView.contentY = Math.max(0, Math.min(r.y - logsView.height / 2, logsView.contentHeight - logsView.height))
        }
        Connections {
          target: root
          function onLogsUpdated() { if (findField.text !== "") logsCard.findAll() }
        }

        trailing: [
          // Only while it runs: a stopped container has nothing more to follow.
          Button {
            visible: page.running
            focusable: true
            bordered: true
            iconText: Icons.glyph("ui.arrow.down")
            text: Commons.I18n.t("containers.follow")
            tooltipText: Commons.I18n.t("containers.followTip")
            selected: root.logsFollow
            onClicked: root.logsFollow = !root.logsFollow
          },
          Button {
            id: copyButton
            property bool copied: false
            focusable: true
            bordered: true
            iconText: Icons.glyph(copied ? "ui.check" : "copy")
            text: copied ? Commons.I18n.t("containers.copied") : Commons.I18n.t("containers.copy")
            tooltipText: Commons.I18n.t("containers.copyTip")
            enabled: root.logsText !== ""
            onClicked: {
              if (copyProc.running) return
              root.setFailure("copy:" + page.c.id, null)
              copyProc.containerId = page.c.id
              copyProc.containerName = page.c.name
              copyProc.running = true
            }
            Connections {
              target: root
              function onCopiedAtChanged() {
                copyButton.copied = true
                copiedTimer.restart()
              }
            }
            Timer { id: copiedTimer; interval: 2000; onTriggered: copyButton.copied = false }
          },
          Button {
            focusable: true
            text: Commons.I18n.t("containers.openTerminal")
            iconText: Icons.glyph("ui.open-external")
            bordered: true
            onClicked: Quickshell.execDetached(["karchy-containers", "follow", page.c.name])
          }
        ]

        RowLayout {
          Layout.fillWidth: true
          spacing: Style.spacing.sm
          TextField {
            id: findField
            // Its own width where there is room; in a narrow page it gives
            // way to the buttons after it.
            Layout.fillWidth: true
            Layout.preferredWidth: Style.size(220)
            Layout.maximumWidth: Style.size(220)
            placeholderText: Commons.I18n.t("containers.find")
            onTextChanged: { logsCard.matchIndex = -1; logsCard.findAll() }
            Keys.onReturnPressed: function(event) { logsCard.step((event.modifiers & Qt.ShiftModifier) ? -1 : 1) }
            Keys.onEnterPressed: function(event) { logsCard.step((event.modifiers & Qt.ShiftModifier) ? -1 : 1) }
            Keys.onEscapePressed: function(event) {
              if (text !== "") text = ""
              else event.accepted = false
            }
          }
          PanelActionButton {
            focusable: true
            iconText: Icons.glyph("ui.chevron.up")
            tooltipText: Commons.I18n.t("containers.findPrevious")
            enabled: logsCard.matches.length > 0
            onClicked: logsCard.step(-1)
          }
          PanelActionButton {
            focusable: true
            iconText: Icons.glyph("ui.chevron.down")
            tooltipText: Commons.I18n.t("containers.findNext")
            enabled: logsCard.matches.length > 0
            onClicked: logsCard.step(1)
          }
          Text {
            visible: findField.text !== ""
            textFormat: Text.PlainText
            text: logsCard.matches.length === 0 ? Commons.I18n.t("containers.noMatchShort")
              : Commons.I18n.t("containers.matchOf").arg(Commons.I18n.formatCount(logsCard.matchIndex + 1)).arg(Commons.I18n.formatCount(logsCard.matches.length))
            color: Commons.Color.textSecondary
            font.family: Style.font.family
            font.pixelSize: Style.font.bodySmall
            font.features: { "tnum": 1 }
          }
          Item { Layout.fillWidth: true }
        }

        // As tall as the page's view allows, so a long log can be read at
        // the window's full height once scrolled to.
        BorderSurface {
          Layout.fillWidth: true
          Layout.preferredHeight: Math.max(Style.size(260), content.height - Style.size(150))
          radius: Style.radius.control
          color: Util.alpha(Commons.Color.foreground, Style.opacity.faint)
          borderSpec: Border.flat(Style.normalBorderColor, Style.border.control)

          Flickable {
            id: logsView
            WheelScroll {}
            anchors.fill: parent
            anchors.margins: Style.spacing.lg
            clip: true
            contentWidth: width
            contentHeight: logsBody.implicitHeight
            boundsBehavior: Flickable.StopAtBounds
            ScrollBar.vertical: ListScrollBar {}

            // Following, the view stays at the end as lines arrive; a
            // person reading further up keeps their place.
            Connections {
              target: root
              function onLogsUpdated() {
                if ((root.following || logsView.atYEnd) && findField.text === "")
                  Qt.callLater(function() { logsView.contentY = Math.max(0, logsView.contentHeight - logsView.height) })
              }
            }

            TextEdit {
              id: logsBody
              width: logsView.width
              readOnly: true
              selectByMouse: true
              persistentSelection: true
              wrapMode: TextEdit.Wrap
              textFormat: TextEdit.PlainText
              text: root.logsText !== "" ? root.logsText : (logsProc.running && !logsProc.done ? Commons.I18n.t("containers.readingLogs") : Commons.I18n.t("containers.noOutput"))
              color: root.logsText !== "" ? Commons.Color.foreground : Commons.Color.textSecondary
              selectionColor: Style.selectionFill
              Keys.forwardTo: [logsMenu]
              TextMenu { id: logsMenu }
              font.family: Style.font.mono
              font.pixelSize: Style.font.bodySmall
            }
          }
        }
      }

      // Apart at the bottom: what can't be undone, asked about first.
      Section {
        title: Commons.I18n.t("containers.cantUndo")
        DangerRow {
          title: Commons.I18n.t("containers.removeThis")
          description: page.running || page.paused ? Commons.I18n.t("containers.removeNoteRunning") : Commons.I18n.t("containers.removeNote")
          actionText: Commons.I18n.t("containers.removeMore")
          actionBusy: page.ownBusy && page.busyVerb === "remove"
          actionEnabled: (!page.running && !page.paused && page.busyVerb === "") || actionBusy
          onTriggered: root.askRemove(page.c)
        }
      }

      Item { Layout.preferredHeight: Style.spacing.lg }
    }
  }

  Component {
    id: projectsPage
    ColumnLayout {
      id: projectsView
      spacing: Style.spacing.xxl
      readonly property var sorted: Model.projectsSorted(root.projects)
      onSortedChanged: Qt.callLater(projectKeys.restore)

      PageHeader {
        iconName: "containers.compose"
        title: Commons.I18n.t("containers.composeProjects")
        explanation: Commons.I18n.t("containers.projectsExplanation")
      }

      Messages { ownShown: false }

      EmptyState {
        visible: root.projects.length === 0
        centered: true
        Layout.fillWidth: true
        iconName: "containers.compose"
        title: Commons.I18n.t("containers.noProjects")
        body: Commons.I18n.t("containers.runCompose")
      }

      RowKeys { id: projectKeys; rows: projectCards }

      Repeater {
        id: projectCards
        model: projectsView.sorted
        delegate: Card {
          id: projectCard
          required property var modelData
          required property int index
          readonly property string key: "project:" + modelData.name
          readonly property string itemKey: key
          // The keyboard on `which` of its buttons, else the first that
          // can take it (projectKeys).
          function takeKeys(which) {
            var named = { up: upButton, restart: restartButton, down: downButton, forget: forgetButton }
            var order = [named[which], upButton, restartButton, downButton, forgetButton]
            for (var i = 0; i < order.length; i++) {
              var b = order[i]
              if (b && b.visible && b.enabled) { b.forceActiveFocus(); return true }
            }
            return false
          }
          readonly property string busyVerb: root.busyVerb(key)
          readonly property string busyAction: root.busyWords(key)
          readonly property var item: ({ name: modelData.name, place: "projects" })
          readonly property var members: Model.projectContainers(root.containers, modelData.name)
          readonly property var state: Model.projectStatus(modelData, members)
          readonly property bool allRunning: modelData.total > 0 && modelData.running === modelData.total
          iconName: "containers.compose"
          iconColor: state.role === "error" ? Commons.Color.status.error
            : state.role === "warning" ? Commons.Color.status.warning
            : state.role === "success" ? Commons.Color.status.success : Commons.Color.textSecondary
          title: modelData.name
          subtitle: [busyAction !== "" ? busyAction : state.text, Model.homePath(modelData.workdir, root.home)]
            .filter(function(s) { return s }).join(" · ")
          trailing: [
            // Up also recreates a service whose container was removed, so
            // it stays offered while anything doesn't run.
            Button {
              id: upButton
              visible: !projectCard.allRunning || busy
              focusable: true
              text: Commons.I18n.t("containers.start")
              iconText: Icons.glyph("media.play")
              bordered: true
              busy: projectCard.busyVerb === "up"
              enabled: projectCard.busyVerb === "" || busy
              onActiveFocusChanged: projectKeys.track(activeFocus, projectCard.key, "up", projectCard.index)
              onClicked: root.act(projectCard.key, ["compose", "up", projectCard.modelData.name], projectCard.item)
            },
            Button {
              id: restartButton
              visible: projectCard.modelData.running > 0 || busy
              focusable: true
              text: Commons.I18n.t("containers.restart")
              iconText: Icons.glyph("ui.refresh")
              bordered: true
              busy: projectCard.busyVerb === "restart"
              enabled: projectCard.busyVerb === "" || busy
              onActiveFocusChanged: projectKeys.track(activeFocus, projectCard.key, "restart", projectCard.index)
              onClicked: root.act(projectCard.key, ["compose", "restart", projectCard.modelData.name], projectCard.item)
            },
            Button {
              id: downButton
              visible: projectCard.modelData.total > 0 || busy
              focusable: true
              variant: "destructive"
              text: Commons.I18n.t("containers.takeDownMore")
              busy: projectCard.busyVerb === "down"
              enabled: projectCard.busyVerb === "" || busy
              onActiveFocusChanged: projectKeys.track(activeFocus, projectCard.key, "down", projectCard.index)
              onClicked: root.askTakeDown(projectCard.modelData.name)
            },
            Button {
              id: forgetButton
              visible: projectCard.modelData.total === 0 || busy
              focusable: true
              text: Commons.I18n.t("containers.forget")
              tooltipText: Commons.I18n.t("containers.forgetTip")
              bordered: true
              busy: projectCard.busyVerb === "forget"
              enabled: projectCard.busyVerb === "" || busy
              onActiveFocusChanged: projectKeys.track(activeFocus, projectCard.key, "forget", projectCard.index)
              onClicked: root.act(projectCard.key, ["forget", projectCard.modelData.name], projectCard.item)
            }
          ]

          TapHandler {
            id: cardRight
            acceptedButtons: Qt.RightButton
            gesturePolicy: TapHandler.ReleaseWithinBounds
            onTapped: function(p) { InputMode.pointerMoved(); root.openProjectMenu(projectCard.modelData.name, cardRight.parent, p.position.x, p.position.y) }
          }
          Keys.onPressed: function(event) {
            if (!Util.opensMenu(event)) return
            root.openProjectMenu(projectCard.modelData.name, projectCard, Style.size(40), Style.size(40))
            event.accepted = true
          }

          // What its last action couldn't do, with Try again.
          FailureMessage { failureKey: projectCard.key }

          // Its containers, each a way to its page.
          Repeater {
            model: projectCard.members
            delegate: ContainerRow {
              id: memberRow
              required property var modelData
              Layout.fillWidth: true
              container: modelData
              displayName: Model.nameInProject(modelData)
              busy: root.containerBusy(modelData)
              failedText: root.containerFailed(modelData)
              showOpen: false
              brief: true
              hasCursor: pointerOver
              foreground: Commons.Color.foreground
              surface: Commons.Color.background
              onClicked: root.select(modelData)
              onPowerToggled: root.power(modelData)
              onMenuRequested: function(x, y) { root.openContainerMenu(modelData, memberRow, x, y) }
            }
          }
        }
      }
    }
  }

  Component {
    id: imagesPage
    ColumnLayout {
      id: imagesView
      spacing: Style.spacing.xxl
      readonly property var unused: Model.unusedImages(root.images)
      readonly property var shown: root.imagesShow === "unused" ? unused : root.images
      readonly property var batch: root.busy["unused-images"] || null
      readonly property bool cleaning: !!root.busy["prune"]
      // Clean up and Remove unused both remove images: while one runs, the
      // other and each row's Remove wait.
      readonly property bool working: batch !== null || cleaning
      onShownChanged: Qt.callLater(imagesKeys.restore)

      PageHeader {
        iconName: "containers.image"
        title: Commons.I18n.t("containers.images")
        status: imagesView.cleaning ? Model.busyLabel("prune")
          : imagesView.batch ? Model.batchLabel(imagesView.batch.progress)
          : root.images.length === 0 ? ""
          : root.disk && root.disk.images ? Commons.I18n.tn("containers.imagesTotal", root.images.length).arg(Commons.I18n.formatCount(root.images.length)).arg(Model.bytesText(root.disk.images.size))
          : Commons.I18n.tn("containers.imagesCount", root.images.length).arg(Commons.I18n.formatCount(root.images.length))
        statusColor: imagesView.working ? Commons.Color.status.warning : Commons.Color.textSecondary

        // The engine's own clean-up (system prune): stopped containers,
        // untagged images no container uses, unused networks. The question
        // names what goes and how much space it frees.
        Button {
          id: cleanUpButton
          focusable: true
          bordered: true
          iconText: Icons.glyph("containers.prune")
          text: Commons.I18n.t("containers.cleanUpMore")
          busy: imagesView.cleaning
          enabled: !imagesView.working || busy
          onClicked: root.confirm(Model.cleanupAsk(Model.cleanup(root.containers, root.images, root.disk)),
            Commons.I18n.t("containers.cleanUp"), "prune", ["prune"], { name: "", place: "images" })
        }
        Button {
          visible: root.images.length > 0
          focusable: true
          bordered: true
          iconText: Icons.glyph("ui.delete")
          text: Commons.I18n.t("containers.removeUnusedMore")
          busy: imagesView.batch !== null
          enabled: (imagesView.unused.length > 0 && !imagesView.working) || busy
          onClicked: {
            var groups = imagesView.unused.map(Model.imageRefs)
            var refs = []
            groups.forEach(function(g) { refs = refs.concat(g) })
            var n = imagesView.unused.length
            var ask = Commons.I18n.tn("containers.removeUnusedImagesAsk", n).arg(Commons.I18n.formatCount(n))
            if (root.disk && root.disk.images && root.disk.images.reclaimable > 0)
              ask += " " + Commons.I18n.t("containers.freesUpTo").arg(Model.bytesText(root.disk.images.reclaimable))
            root.confirm(ask, Commons.I18n.t("containers.remove"), "unused-images", ["remove-image"].concat(refs),
              { name: "", place: "images", groups: groups })
          }
        }
      }

      Messages {}

      EmptyState {
        visible: root.images.length === 0
        centered: true
        Layout.fillWidth: true
        iconName: "containers.image"
        title: Commons.I18n.t("containers.noImages")
        body: Commons.I18n.t("containers.imagesNote")
      }

      UseFilter {
        id: imagesFilter
        visible: root.images.length > 0
        value: root.imagesShow
        accessibleName: Commons.I18n.t("containers.images")
        onChanged: function(v) { root.imagesShow = v }
      }

      ColumnLayout {
        visible: root.images.length > 0
        Layout.fillWidth: true
        spacing: 0

        Text {
          visible: imagesView.shown.length === 0
          text: Commons.I18n.t("containers.noUnusedImages")
          color: Commons.Color.textSecondary
          font.family: Style.font.family
          font.pixelSize: Style.font.bodySmall
        }

        Repeater {
          id: imageRows
          model: imagesView.shown
          delegate: SizeRow {
            required property var modelData
            required property int index
            readonly property var refs: Model.imageRefs(modelData)
            readonly property string ownVerb: root.busyVerb("image:" + modelData.id)
            itemKey: modelData.id
            keys: imagesKeys
            iconName: "containers.image"
            detailWidth: Style.size(100)
            name: Model.imageName(modelData)
            extra: modelData.name === "<none>" ? modelData.id
              : modelData.tags > 1 ? Commons.I18n.tn("containers.moreTags", modelData.tags - 1).arg(Commons.I18n.formatNumber(modelData.tags - 1)) : ""
            rowIndex: index
            work: ownVerb !== "" ? "current" : Model.batchItemState(imagesView.batch, refs)
            failed: root.failedMarks[refs[0]] !== undefined
            idleDetail: Model.imageUsed(modelData) ? Commons.I18n.t("containers.inUse") : Commons.I18n.t("containers.unused")
            age: Model.ago(modelData.created, root.now)
            sizeText: Model.bytesText(modelData.size)
            removeTip: Model.imageUsed(modelData) ? Commons.I18n.t("containers.imageInUse") : Commons.I18n.t("containers.removeImage")
            removable: !Model.imageUsed(modelData) && !imagesView.working
            removeBusy: ownVerb !== ""
            onRemoveRequested: root.askRemoveImage(modelData)
            onMenuRequested: function(item, x, y) {
              var image = modelData
              root.openStoredMenu(refs[0], removable && !removeBusy, function() { root.askRemoveImage(image) }, item, x, y)
            }
          }
        }
      }

      RowKeys { id: imagesKeys; rows: imageRows; fallback: imagesFilter }

      Item { Layout.preferredHeight: Style.spacing.lg }
    }
  }

  Component {
    id: volumesPage
    ColumnLayout {
      id: volumesView
      spacing: Style.spacing.xxl
      readonly property var all: Model.volumesBySize(root.volumes)
      readonly property var unused: Model.unusedVolumes(all)
      readonly property var shown: root.volumesShow === "unused" ? unused : all
      readonly property var batch: root.busy["unused-volumes"] || null
      readonly property bool listed: root.volumesError === "" && root.volumes.length > 0
      onShownChanged: Qt.callLater(volumesKeys.restore)

      PageHeader {
        iconName: "containers.volume"
        title: Commons.I18n.t("containers.volumes")
        status: volumesView.batch ? Model.batchLabel(volumesView.batch.progress)
          : volumesView.listed ? Commons.I18n.tn("containers.volumesTotal", root.volumes.length)
          .arg(Commons.I18n.formatCount(root.volumes.length)).arg(Model.bytesText(Model.sizeSum(root.volumes))) : ""
        statusColor: volumesView.batch ? Commons.Color.status.warning : Commons.Color.textSecondary

        Button {
          visible: volumesView.listed
          focusable: true
          bordered: true
          iconText: Icons.glyph("ui.delete")
          text: Commons.I18n.t("containers.removeUnusedMore")
          busy: volumesView.batch !== null
          enabled: volumesView.unused.length > 0 || busy
          onClicked: {
            var n = volumesView.unused.length
            var bytes = Model.sizeSum(volumesView.unused)
            var ask = Commons.I18n.tn("containers.removeUnusedVolumesAsk", n).arg(Commons.I18n.formatCount(n))
            if (bytes > 0) ask += " " + Commons.I18n.t("containers.frees").arg(Model.bytesText(bytes))
            var names = volumesView.unused.map(function(v) { return v.name })
            root.confirm(ask, Commons.I18n.t("containers.remove"), "unused-volumes", ["remove-volume"].concat(names),
              { name: "", place: "volumes", groups: names.map(function(v) { return [v] }) })
          }
        }
      }

      Messages {}

      EmptyState {
        visible: root.volumesError === "" && root.volumes.length === 0
        centered: true
        Layout.fillWidth: true
        iconName: "containers.volume"
        busy: !root.volumesLoaded
        title: root.volumesLoaded ? Commons.I18n.t("containers.noVolumes") : Commons.I18n.t("containers.readingVolumes")
        body: root.volumesLoaded ? Commons.I18n.t("containers.volumesNote") : ""
      }

      EmptyState {
        visible: root.volumesError !== ""
        centered: true
        Layout.fillWidth: true
        iconName: "containers.volume"
        title: Commons.I18n.t("containers.volumesFailed")
        body: root.volumesError
        actionText: Commons.I18n.t("containers.tryAgain")
        onAction: volumesProc.request()
      }

      UseFilter {
        id: volumesFilter
        visible: volumesView.listed
        value: root.volumesShow
        accessibleName: Commons.I18n.t("containers.volumes")
        onChanged: function(v) { root.volumesShow = v }
      }

      ColumnLayout {
        visible: volumesView.listed
        Layout.fillWidth: true
        spacing: 0

        Text {
          visible: volumesView.shown.length === 0
          text: Commons.I18n.t("containers.noUnusedVolumes")
          color: Commons.Color.textSecondary
          font.family: Style.font.family
          font.pixelSize: Style.font.bodySmall
        }

        Repeater {
          id: volumeRows
          model: volumesView.shown
          delegate: SizeRow {
            required property var modelData
            required property int index
            readonly property string key: "volume:" + modelData.name
            readonly property bool used: Model.volumeUsed(modelData)
            readonly property string ownVerb: root.busyVerb(key)
            itemKey: modelData.name
            keys: volumesKeys
            iconName: "containers.volume"
            name: Model.volumeName(modelData.name)
            rowIndex: index
            work: ownVerb !== "" ? "current" : Model.batchItemState(volumesView.batch, [modelData.name])
            failed: root.failedMarks[modelData.name] !== undefined
            idleDetail: Model.volumeUse(modelData)
            age: Model.ago(modelData.created, root.now)
            sizeText: Model.bytesText(modelData.size)
            removeTip: used ? Commons.I18n.t("containers.volumeInUse") : Commons.I18n.t("containers.removeVolume")
            removable: !used && volumesView.batch === null
            removeBusy: ownVerb !== ""
            onRemoveRequested: root.askRemoveVolume(modelData)
            onMenuRequested: function(item, x, y) {
              var volume = modelData
              root.openStoredMenu(volume.name, removable && !removeBusy, function() { root.askRemoveVolume(volume) }, item, x, y)
            }
          }
        }
      }

      RowKeys { id: volumesKeys; rows: volumeRows; fallback: volumesFilter }

      Item { Layout.preferredHeight: Style.spacing.lg }
    }
  }

  // ----------------------------------------------------------- components

  // Under a page's header: what failed on this page, each with Try again,
  // and the newest failure from elsewhere, naming its item, with Show. Each
  // stays until dismissed or tried again. `ownShown: false` where the
  // page's items say their own (a project's card).
  component Messages: ColumnLayout {
    id: messages
    property bool ownShown: true
    readonly property var own: ownShown ? root.failuresAt(root.place) : []
    readonly property string away: root.newestFailureAway(root.place)
    Layout.fillWidth: true
    spacing: Style.spacing.md
    visible: own.length > 0 || away !== ""
    Repeater {
      model: messages.own
      FailureMessage { required property string modelData; failureKey: modelData }
    }
    FailureMessage { failureKey: messages.away; away: true }
  }

  // One failure: the sentence naming the item, the engine's reason behind
  // Details, and Try again (Show where the item is elsewhere).
  component FailureMessage: InlineMessage {
    property string failureKey: ""
    property bool away: false
    readonly property var failure: root.failures[failureKey] || null
    kind: "error"
    text: failure ? failure.text : ""
    details: failure ? failure.details : ""
    actionText: !failure ? "" : away ? Commons.I18n.t("containers.show")
      : failure.retry ? Commons.I18n.t("containers.tryAgain") : ""
    dismissible: true
    onAction: {
      if (away) root.goTo(failure.place)
      else root.retry(failureKey)
    }
    onDismissed: root.setFailure(failureKey, null)
  }


  // One destructive action with what it does, in a "Can't be undone"
  // section: its button beside the words, or under them on a narrow page.
  component DangerRow: GridLayout {
    id: danger
    property string title: ""
    property string description: ""
    property string actionText: ""
    property bool actionEnabled: true
    property bool actionBusy: false
    signal triggered()
    Layout.fillWidth: true
    columns: root.wide ? 2 : 1
    columnSpacing: Style.spacing.xxl
    rowSpacing: Style.spacing.md
    ColumnLayout {
      Layout.fillWidth: true
      spacing: Style.spacing.xxs
      Text {
        Layout.fillWidth: true
        text: danger.title
        color: Commons.Color.foreground
        font.family: Style.font.family
        font.pixelSize: Style.font.body
        font.bold: true
      }
      Text {
        Layout.fillWidth: true
        text: danger.description
        wrapMode: Text.Wrap
        color: Commons.Color.textSecondary
        font.family: Style.font.family
        font.pixelSize: Style.font.bodySmall
      }
    }
    Button {
      focusable: true
      variant: "destructive"
      text: danger.actionText
      enabled: danger.actionEnabled
      busy: danger.actionBusy
      onClicked: danger.triggered()
    }
  }

  // All, or only what no container uses: the Images and Volumes pages.
  component UseFilter: ButtonGroup {
    Layout.fillWidth: true
    options: [
      { value: "all", label: Commons.I18n.t("containers.showAll") },
      { value: "unused", label: Commons.I18n.t("containers.unused") }
    ]
  }

  // One image or volume on a line: its name, whether it is used, its age
  // (on a wide page), its size in a column of its own, and a quiet Remove;
  // red stays in the question Remove asks. An item in use keeps its Remove,
  // disabled, with the reason in its tooltip. While it is removed its
  // detail says so in the warning color, with the Spinner in its Remove,
  // or in its icon's place when a page's Remove unused removes it; one
  // that stayed says so in the error color.
  component SizeRow: Item {
    id: sizeRow
    // What names it in the page's list (an image's ID, a volume's name),
    // its place there, and the page's RowKeys.
    property string itemKey: ""
    property int rowIndex: -1
    property var keys: null
    property string iconName: ""
    property string name: ""
    // Beside the name, quieter: an untagged image's ID, an image's other tags.
    property string extra: ""
    // What it says while nothing happens to it: "In use", "Used by web".
    property string idleDetail: ""
    // Its removal (Model.batchItemState): "current", "waiting", "removed",
    // "failed", or "".
    property string work: ""
    // Its last removal failed.
    property bool failed: false
    // Wide enough for "Used by web and 2 more"; an image's In use needs less.
    property real detailWidth: Style.size(170)
    property string age: ""
    property string sizeText: ""
    property string removeTip: ""
    property bool removable: true
    property bool removeBusy: false
    signal removeRequested()
    signal menuRequested(Item item, real x, real y)

    TapHandler {
      acceptedButtons: Qt.RightButton
      gesturePolicy: TapHandler.ReleaseWithinBounds
      onTapped: function(p) { InputMode.pointerMoved(); sizeRow.menuRequested(sizeRow, p.position.x, p.position.y) }
    }
    // The keyboard on its Remove.
    Keys.onPressed: function(event) {
      if (!Util.opensMenu(event)) return
      sizeRow.menuRequested(removeButton, 0, removeButton.height)
      event.accepted = true
    }

    readonly property bool erred: work === "failed" || (failed && work === "")
    readonly property string detail: work === "current" ? Model.busyLabel("remove")
      : work === "waiting" ? Commons.I18n.t("containers.waiting")
      : work === "removed" ? Commons.I18n.t("containers.removed")
      : erred ? Model.failedWords("remove")
      : idleDetail

    // The keyboard on its Remove, when it can take it.
    function takeKeys(control) {
      if (!removeButton.visible || !removeButton.enabled) return false
      removeButton.forceActiveFocus()
      return true
    }

    Layout.fillWidth: true
    implicitHeight: Math.max(sizeName.implicitHeight, removeButton.size) + Style.spacing.xs * 2

    Rectangle {
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.bottom: parent.bottom
      height: Style.border.control
      color: Util.alpha(Commons.Color.foreground, Style.opacity.faint)
    }

    RowLayout {
      anchors.fill: parent
      spacing: Style.spacing.lg

      Item {
        implicitWidth: sizeIcon.implicitWidth
        implicitHeight: sizeIcon.implicitHeight
        Text {
          id: sizeIcon
          opacity: rowSpinner.visible ? 0 : 1
          text: Icons.glyph(sizeRow.iconName)
          color: Commons.Color.textSecondary
          font.family: Icons.family
          font.pixelSize: Style.font.icon
        }
        Spinner {
          id: rowSpinner
          visible: sizeRow.work === "current" && !sizeRow.removeBusy
          anchors.centerIn: sizeIcon
          size: Style.font.icon
          color: Commons.Color.status.warning
        }
      }
      Text {
        id: sizeName
        // Its own width with `extra` after it, the row's room without; it
        // gives way first where a narrow page has less (a layout only
        // shrinks what may fill).
        Layout.fillWidth: true
        Layout.maximumWidth: sizeRow.extra === "" ? Number.POSITIVE_INFINITY : Math.ceil(implicitWidth)
        Layout.minimumWidth: Math.min(implicitWidth, root.wide ? Style.size(120) : Style.size(80))
        textFormat: Text.PlainText
        text: sizeRow.name
        color: Commons.Color.foreground
        font.family: Style.font.family
        font.pixelSize: Style.font.body
        elide: Text.ElideMiddle
      }
      Text {
        visible: sizeRow.extra !== ""
        Layout.fillWidth: true
        textFormat: Text.PlainText
        text: sizeRow.extra
        color: Commons.Color.textSecondary
        font.family: Style.font.family
        font.pixelSize: Style.font.bodySmall
        font.features: { "tnum": 1 }
        elide: Text.ElideRight
      }
      Text {
        Layout.preferredWidth: root.wide ? sizeRow.detailWidth : Style.size(56)
        textFormat: Text.PlainText
        text: sizeRow.detail
        color: sizeRow.work === "current" ? Commons.Color.status.warning
          : sizeRow.erred ? Commons.Color.status.error : Commons.Color.textSecondary
        font.family: Style.font.family
        font.pixelSize: Style.font.bodySmall
        elide: Text.ElideRight
      }
      Text {
        visible: root.wide
        Layout.preferredWidth: Style.size(120)
        textFormat: Text.PlainText
        text: sizeRow.age
        color: Commons.Color.textSecondary
        font.family: Style.font.family
        font.pixelSize: Style.font.bodySmall
        elide: Text.ElideRight
      }
      Text {
        Layout.preferredWidth: sizeWidth.advanceWidth
        horizontalAlignment: Text.AlignRight
        textFormat: Text.PlainText
        text: sizeRow.sizeText
        color: Commons.Color.foreground
        font.family: Style.font.family
        font.pixelSize: Style.font.bodySmall
        font.features: { "tnum": 1 }
        TextMetrics { id: sizeWidth; font.family: Style.font.family; font.pixelSize: Style.font.bodySmall; font.features: { "tnum": 1 }; text: "999.9 MB" }
      }
      PanelActionButton {
        id: removeButton
        focusable: true
        iconText: Icons.glyph("ui.delete")
        tooltipText: sizeRow.removeTip
        hoverColor: Commons.Color.status.error
        busy: sizeRow.removeBusy
        enabled: sizeRow.removable || busy
        onClicked: sizeRow.removeRequested()
        onActiveFocusChanged: if (sizeRow.keys) sizeRow.keys.track(activeFocus, sizeRow.itemKey, "", sizeRow.rowIndex)
      }
    }
  }

  // Keeps the keyboard in a page's list while each read draws it again
  // (its rows are made anew): on the same item's control, else the next
  // row's that can take it, else the one before, else `fallback`, else the
  // container list. Rows have `itemKey` and `takeKeys(control)`.
  component RowKeys: QtObject {
    id: rowKeys
    property Item rows: null
    property Item fallback: null
    property string focused: ""
    property string control: ""
    property int index: -1

    // A row's control gained or lost the keyboard. Lost to another
    // control (not to the row going), it is forgotten.
    function track(has, key, which, at) {
      if (has) {
        rowKeys.focused = key
        rowKeys.control = which
        rowKeys.index = at
        return
      }
      Qt.callLater(function() { if (!root.keyboardLost() && rowKeys.focused === key) rowKeys.focused = "" })
    }
    function restore() {
      if (rowKeys.focused === "" || !rowKeys.rows || !root.keyboardLost()) return
      var list = rowKeys.rows, count = list.count, i, item
      for (i = 0; i < count; i++) {
        item = list.itemAt(i)
        if (item && item.itemKey === rowKeys.focused && item.takeKeys(rowKeys.control)) return
      }
      for (i = Math.max(0, Math.min(rowKeys.index, count - 1)); i < count; i++)
        if (list.itemAt(i) && list.itemAt(i).takeKeys("")) return
      for (i = Math.min(rowKeys.index, count) - 1; i >= 0; i--)
        if (list.itemAt(i) && list.itemAt(i).takeKeys("")) return
      rowKeys.focused = ""
      if (rowKeys.fallback && rowKeys.fallback.visible) rowKeys.fallback.forceActiveFocus()
      else root.focusList()
    }
  }

  // A read that can be asked for again while running; it runs once more
  // after, so the newest state always lands.
  // `runs` counts its starts, so an action knows which read shows its
  // result (root.awaitRead).
  component Query: Process {
    id: query
    property bool again: false
    property int runs: 0
    signal result(string text)
    // The command failed: its exit code and what it said, which for
    // karchy-containers is one sentence for a person.
    signal failed(int code, string reason)

    function request() {
      if (running) again = true
      else if (command.length > 0) running = true
    }

    onRunningChanged: if (running) runs++
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: query.result(text)
    }
    stderr: StdioCollector { id: queryError; waitForEnd: true }
    onExited: function(code) {
      if (code !== 0) query.failed(code, queryError.text.trim())
      root.readEnded(query)
      if (again) {
        again = false
        running = true
      }
    }
  }
}
