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

// The Updates window: what `karchy update` would install, read before it
// runs, and the release channel. Opened by the bar's updates indicator, the
// menu (Update), Settings › About and `karchy updates`.
//
// It checks with `karchy-update --plan` (no root, nothing installed) when it
// opens and on Check now (F5). Install runs `karchy-update --confirmed
// <checked>` in the floating terminal (D-194): no second check and question
// there, only the password, AUR build review, config merges and the restart
// question. A list more than a minute old (the window left open) is checked
// again first: the same list installs, a changed one stands on the page with
// a line saying so, for Install again. The window stays open and follows the run through
// $XDG_RUNTIME_DIR/karchy/update.json, whoever started it (this window, or
// `karchy update` in a terminal): while it runs there is no Install or Check, a line
// says what it is doing with a way to its terminal, and at the end it says
// how it went (a restart to finish, a failure) and checks again. A failed
// check keeps the list it had. Switching channel runs `karchy channel set`
// in the terminal, after asking.
//
// Opening is quick (D-250): the window shows the last check's list at once
// (`karchy-update --saved-plan`, which has it only while no package changed
// since), with its check time and "checking…" in the header, and Install
// waits for the new check. One spinner says a check runs, Check now's; with
// no list yet the page says "Checking for updates" without a second one.
// The history waits for the list, so it never stands where the list comes.
//
// Page: a PageHeader with the release, channel and check time, Check now and
// the one primary action; then Arch news (read before updating) and the
// update in three groups, each a Section with its count and an (i) that says
// what it holds: karchy (its versions as the release is written, without
// the package release), Apps and System. System shows what needs a restart,
// the packages of one name at one version as one row with their count
// ("Device firmware  15 packages"), and "Show all" lists every package. Every package is in one of them, and `karchy update` in a terminal
// lists the same groups with the same names in the same order
// (karchy-update's classify_changes decides both). An AUR package is an app
// or a system package like any other; its row says AUR. Then what karchy no
// longer uses, the update history, firmware (run by itself in a terminal)
// and the channel last.
//
// Update history (D-199, as Windows Update has it): the updates this
// computer installed, from `karchy-update-history` (pacman's log), newest
// first. A row opens its packages. Where the restore point from before an
// update is still there (D-223), "Go back…" says how the restart leads to it
// and restarts; the restore itself is karchy's existing one, offered by the
// desktop once the snapshot runs (karchy-snapshot-boot, D-100). Where it is
// gone, the row says why (Model.goBackLine).
//
// Narrow (a tile beside other windows): less padding at the sides, the
// header's buttons under the title, and a row keeps the name and the new
// version; the version it replaces and the package behind a friendly name
// are what a narrow row leaves out (the package stays, whole, where two rows
// of a group have one name). In between, a row whose names don't fit beside
// both versions drops the old one before anything is cut short.
Item {
  id: root

  property var shell: null
  property var manifest: null
  property bool opened: false

  property var plan: null
  property bool checking: false
  // The last check's failure, beside the list it leaves standing.
  property var checkError: null
  // The update running now, or the last one's result (Model.parseRun).
  property var run: ({ state: "none" })
  readonly property bool updating: run.state === "running" || launching
  // Install pressed, the terminal not yet started.
  property bool launching: false
  // Install pressed on an old list: it installs once the check agrees.
  property bool installAfterCheck: false
  // That check found a different list, now on the page.
  property bool listChanged: false
  // A run that failed at its check says what the window's own check says
  // (offline): one message, the check's, which tells how old the list is.
  readonly property var runNote: {
    var note = Model.runMessage(run, now)
    var sameFailure = checkError && (note && note.text === checkError.error
      || run.state === "failed" && Model.stepId(run) === "check")
    return sameFailure ? null : note
  }
  property double now: Date.now()
  // Channels with a release, from `karchy channel available`.
  property var channels: []
  // System shows what needs a restart (Model.collapsed) until "Show all".
  property bool showAllSystem: false
  property var pendingConfirm: null
  // Update history: the updates installed, which one is open (its time; 0
  // for none), and how many show before "Show all".
  property var history: []
  property double historyOpen: 0
  property bool showAllHistory: false
  readonly property int historyShown: 5

  readonly property string channel: plan && plan.channel ? plan.channel : ""
  readonly property bool hasError: checkError !== null
  readonly property int total: Model.count(plan)
  readonly property var karchyChanges: Model.karchyRows(plan)
  readonly property var appChanges: Model.ofKind(plan, "app")
  readonly property var systemChanges: Model.ofKind(plan, "system")
  // Names that more than one row of a group has (Model.repeated).
  readonly property var appRepeats: Model.repeated(appChanges)
  readonly property var systemShort: Model.collapsed(plan)
  readonly property var systemRows: showAllSystem ? systemChanges : systemShort
  readonly property var systemRepeats: Model.repeated(systemRows)
  readonly property bool hasAur: plan !== null && plan.changes.some(function(c) { return c.source === "aur" })
  // Each list's version columns; System's from all its rows, so Show all
  // doesn't move them.
  readonly property var karchyColumns: versionColumns(karchyChanges)
  readonly property var appColumns: versionColumns(appChanges)
  readonly property var systemColumns: versionColumns(systemChanges)
  // Each list's widest name with what stands beside it; System's from its
  // rows folded and not, so Show all doesn't change whether old versions show.
  readonly property real karchyLabel: labelColumn(karchyChanges, function(c) { return [c.name, "", ""] })
  readonly property real appLabel: labelColumn(appChanges, function(c) { return [c.label, Model.secondary(c), c.source === "aur" ? "AUR" : ""] })
  readonly property real systemLabel: labelColumn(systemChanges.concat(systemShort), function(c) {
    return [c.label, c.count > 1 ? Model.packagesText(c.count) : Model.secondary(c), c.source === "aur" ? "AUR" : ""]
  })
  // The firmware updates fwupd knows of (karchy-update-firmware-list, D-300),
  // as rows of the same columns.
  property var firmware: []
  readonly property var firmwareRows: firmware.map(function(f) { return { old: f.current, new: f.version, restart: f.restart } })
  readonly property var firmwareColumns: versionColumns(firmwareRows)
  readonly property var retiredRemove: Model.retired(plan, "remove")
  readonly property var retiredKeep: Model.retired(plan, "keep")
  readonly property var held: Model.held(plan)
  readonly property string quiet: Model.quiet(plan)

  // Less room at the sides in a narrow window, where the lists need it.
  readonly property bool narrow: window.width < Style.spacing.windowNarrow
  readonly property int pagePadding: narrow ? Style.spacing.panelPadding : Style.spacing.panelPadding * 2

  // `karchy-updates firmware` opens the window at its Firmware part, and
  // `karchy-updates history` at the update history.
  property string revealSection: ""
  function open(payloadJson) {
    var payload = {}
    try { payload = JSON.parse(payloadJson || "{}") } catch (e) {}
    root.opened = true
    root.showAllSystem = false
    root.now = Date.now()
    root.showAllHistory = false
    root.revealSection = payload && (payload.section === "firmware" || payload.section === "history") ? payload.section : ""
    if (root.revealSection !== "") reveal.restart()
    historyProc.running = true
    if (root.firmwareApplies) firmwareProc.running = true
    // An update started elsewhere, or one that was killed: the file says
    // running either way, so ask the command, which knows.
    statusProc.running = true
    // The last check's list while this one runs, when there is one.
    if (!root.plan) savedProc.running = true
    // A check a minute old is still the answer; otherwise check again.
    if (!root.plan || root.hasError || Date.now() - Date.parse(root.plan.checked || "") > 60000) root.check()
    if (root.channels.length === 0) channelsProc.running = true
  }

  function close() {
    // shell.hide() calls back into close(); stop the second time round.
    if (!root.opened) return
    root.opened = false
    root.pendingConfirm = null
    root.installAfterCheck = false
    if (root.shell && root.manifest) root.shell.hide(root.manifest.id)
  }

  // A news post's "2026-11-20" as the short date.
  function newsDate(day) {
    var parts = String(day || "").split("-")
    if (parts.length !== 3) return String(day || "")
    return Commons.I18n.shortDate(new Date(Number(parts[0]), Number(parts[1]) - 1, Number(parts[2])))
  }

  function check() {
    // During an update the list is what it is installing.
    if (planProc.running || root.updating) return
    if (!root.installAfterCheck) root.listChanged = false
    root.checking = true
    planProc.running = true
  }

  // The plan on the page is the one agreed to: the terminal installs it
  // without asking again, and says so if it changed since (D-194).
  function install() {
    if (root.total === 0 || root.updating || root.hasError || !root.plan.checked || root.checking) return
    root.listChanged = false
    // The mirrors publish all day: an old list is checked again first.
    if (Date.now() - Date.parse(root.plan.checked) > 60000) {
      root.installAfterCheck = true
      root.check()
      return
    }
    root.launching = true
    launchTimeout.restart()
    // Detached: the update can restart the shell, which ends its own children.
    Quickshell.execDetached(["karchy-launch-floating-terminal-with-presentation",
      "karchy-update", "--confirmed", root.plan.checked])
  }

  function runAction(action) {
    if (action === "show") Quickshell.execDetached(["karchy-update", "--focus"])
    else if (action === "restart") Quickshell.execDetached(["karchy-system", "reboot"])
  }

  function setRun(next) {
    var wasRunning = root.run.state === "running"
    root.run = next
    root.now = Date.now()
    if (next.state === "running") root.launching = false
    // Done (or stopped): the list on the page is history now. Installed, it
    // is gone from the page, so a check that fails after it (offline) never
    // shows what was just installed as still to come.
    if (wasRunning && next.state !== "running" && root.opened) {
      root.launching = false
      if (next.state === "done") { root.plan = null; root.checkError = null }
      root.check()
      historyProc.running = true
    }
  }

  function askGoBack(update) {
    root.pendingConfirm = {
      message: Model.goBackMessage(update, root.now, Commons.I18n.shortDate),
      confirmText: Commons.I18n.t("updates.restartNow"),
      restart: true
    }
  }

  function askSwitch(to) {
    if (to === root.channel) return
    root.pendingConfirm = {
      message: Model.switchMessage(root.channel, to),
      confirmText: Commons.I18n.t("updates.switchTo").arg(to),
      channel: to
    }
  }

  Process {
    id: planProc
    command: ["karchy-update", "--plan"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.takeCheck(Model.parse(text))
    }
    onExited: function(code) {
      if (code !== 0 && root.checking)
        root.takeCheck({ error: Commons.I18n.t("updates.checkStopped"), changes: [], news: [], release: {} })
    }
  }

  // The last check's list (karchy-update --saved-plan): shown while the new
  // check runs, never in place of its answer, and not installed from (Install
  // waits for the check).
  Process {
    id: savedProc
    command: ["karchy-update", "--saved-plan"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        if (root.plan || text.trim() === "") return
        var saved = Model.parse(text)
        if (!saved.error && saved.checked) root.plan = saved
      }
    }
  }

  // A failed check says so and leaves the last good list where it was.
  function takeCheck(next) {
    var shown = root.plan
    var installing = root.installAfterCheck
    root.installAfterCheck = false
    root.checking = false
    root.now = Date.now()
    if (next.error) {
      root.checkError = { error: next.error, details: next.details || "" }
      if (!root.plan || root.plan.error) root.plan = next
    } else {
      root.checkError = null
      root.plan = next
      // Offline at opening, the channels are read again once the check gets through.
      if (root.channels.length === 0 && !channelsProc.running) channelsProc.running = true
      // Install on an old list: the same list installs; a changed one is
      // read first.
      if (installing && Model.count(next) > 0) {
        if (Model.samePlan(shown, next)) root.install()
        else root.listChanged = true
      }
    }
  }

  Process {
    id: statusProc
    command: ["karchy-update", "--status"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.setRun(Model.parseRun(text))
    }
  }

  // Follows the run as it writes each step and its result.
  FileView {
    path: Quickshell.env("XDG_RUNTIME_DIR") + "/karchy/update.json"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: if (root.opened) root.setRun(Model.parseRun(text()))
  }

  // The terminal didn't start the update (a command it couldn't run).
  Timer {
    id: launchTimeout
    interval: 20000
    onTriggered: root.launching = false
  }

  // Firmware updates come through fwupd, which needs UEFI firmware to talk
  // to (or is already installed for some other device).
  property bool firmwareApplies: false
  Process {
    running: true
    command: ["sh", "-c", "[ -d /sys/firmware/efi ] || command -v fwupdmgr >/dev/null"]
    onExited: function(code) {
      root.firmwareApplies = code === 0
      if (root.firmwareApplies && root.opened) firmwareProc.running = true
    }
  }

  // What fwupd already knows, from its own metadata refresh: quick, no
  // network, no root. A failed read keeps the last list.
  Process {
    id: firmwareProc
    command: ["karchy-update-firmware-list"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        try { root.firmware = JSON.parse(text) || [] } catch (e) {}
      }
    }
  }

  // Once the window is laid out: the part asked for in view, and the
  // keyboard on the Firmware button for that part.
  Timer {
    id: reveal
    interval: 150
    onTriggered: {
      var section = root.revealSection === "history" ? historySection : firmwareSection
      if (!section.visible) return
      if (root.revealSection === "firmware") firmwareButton.forceActiveFocus()
      var top = section.mapToItem(page, 0, 0).y
      content.contentY = Math.max(0, Math.min(top, content.contentHeight - content.height))
    }
  }

  // Reads pacman's log: quick, no root, nothing changed.
  Process {
    id: historyProc
    command: ["karchy-update-history"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        root.history = Model.parseHistory(text)
        // The history section arrives with this read.
        if (root.revealSection === "history") reveal.restart()
      }
    }
  }

  Process {
    id: channelsProc
    command: ["karchy-channel", "available"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.channels = text.split("\n").filter(function(c) { return c !== "" })
    }
  }

  // "Checked 5 min ago" stays true while the window is open.
  Timer {
    interval: 30000
    repeat: true
    running: root.opened
    onTriggered: root.now = Date.now()
  }

  // One row of a list: the name (and, quieter, the package behind a name
  // that isn't its own, then AUR for one built here), then old → new (or `detail`, such as a news post's date) and a
  // restart note. The versions stand in the list's columns (`columns`, from
  // root.versionColumns), so a list's arrows and Restart notes line up as a
  // table's columns do.
  component ChangeRow: RowLayout {
    id: row
    property string name: ""
    property string secondary: ""
    // The row's name is another row's too: the package's name stays in a
    // narrow row, where it is all that tells them apart.
    property bool keepSecondary: false
    // Where the package comes from when that isn't the repositories: "AUR".
    property string tag: ""
    property string oldVersion: ""
    property string newVersion: ""
    property string detail: ""
    property bool restart: false
    // The list's columns ({ old, next, restart }); without them the row
    // sizes its own.
    property var columns: null
    // The list's widest name with its package and source (root.labelColumn):
    // where that one doesn't fit beside both versions, no row of the list
    // shows its old version, so the list keeps one shape. 0: the row's own.
    property real labelColumn: 0
    // How far the list stands in from the page's edge (an update's packages
    // in the history).
    property real inset: 0
    // The page's width (`page` below), from the window: the columns are
    // sized from it and not from the row's own width, which the layout sets
    // from those very sizes ("recursive rearrange" in the log).
    readonly property real room: Math.max(0, Math.min(Window.width - root.pagePadding * 2, Style.spacing.pageMaxWidth) - inset)
    // Too narrow for a pair of versions beside the name: the new one stays.
    readonly property bool compact: room < Style.spacing.formWide
    readonly property bool hasVersions: detail === ""
    readonly property var pair: Model.versionPair(oldVersion, newVersion)
    // A column is as wide as the list's widest version, up to a share of the
    // row: a longer one (a nightly build's, glibc's) is cut in the middle
    // rather than pushing the list's columns to the left.
    readonly property real cap: compact ? Math.round(room * 0.4) : Math.max(Style.size(96), Math.round(room * 0.28))
    readonly property real oldColumn: Math.min(columns ? columns.old : Math.ceil(oldText.implicitWidth), cap)
    readonly property real newColumn: Math.min(columns ? columns.next : Math.ceil(newText.implicitWidth), cap)
    readonly property real restartColumn: (columns ? columns.restart : restart) ? Math.ceil(restartMetrics.advanceWidth) : 0
    // What the row's end takes; the name has the rest.
    readonly property real tail: (restartColumn > 0 ? restartColumn + spacing : 0)
      + (!hasVersions ? Math.ceil(detailText.implicitWidth)
        : brief ? newColumn
        : oldColumn + arrow.implicitWidth + newColumn + 2 * versions.spacing)
    // The package's name beside the row's, where it shows.
    readonly property real secondaryRoom: secondary !== "" && (!compact || keepSecondary) ? Math.ceil(secondaryText.implicitWidth) + spacing : 0
    // The name, the package and the source don't fit beside both versions:
    // the old version goes before any of them is cut short. The new one
    // keeps its column, so the list's rows still line up.
    readonly property bool tight: hasVersions && !compact
      && Math.max(labelColumn, Math.ceil(nameText.implicitWidth) + secondaryRoom + tagRoom) + spacing
        + (restartColumn > 0 ? restartColumn + spacing : 0) + oldColumn + arrow.implicitWidth + newColumn + 2 * versions.spacing > room
    // The new version alone.
    readonly property bool brief: compact || tight
    readonly property real tagRoom: tag !== "" ? Math.ceil(tagText.implicitWidth) + spacing : 0
    Layout.fillWidth: true
    spacing: Style.spacing.lg
    Text {
      id: nameText
      text: row.name
      color: Commons.Color.foreground
      font.family: Style.font.family
      font.pixelSize: Style.font.body
      elide: Text.ElideRight
      Layout.maximumWidth: Math.max(0, row.room - row.tail - row.spacing - row.tagRoom - (row.keepSecondary ? row.secondaryRoom : 0))
    }
    // Gives way first: it has what the name leaves. Not where it is what
    // tells two rows of one name apart: there it is never cut short.
    Text {
      id: secondaryText
      visible: row.secondary !== "" && (!row.compact || row.keepSecondary)
      text: row.secondary
      color: Commons.Color.textSecondary
      font.family: Style.font.family
      font.pixelSize: Style.font.body
      elide: row.keepSecondary ? Text.ElideNone : Text.ElideRight
      Layout.maximumWidth: row.keepSecondary ? Math.ceil(implicitWidth)
        : Math.max(0, row.room - row.tail - Math.ceil(nameText.implicitWidth) - 3 * row.spacing - row.tagRoom)
    }
    // Short, so it stays in a narrow row too.
    Text {
      id: tagText
      visible: row.tag !== ""
      textFormat: Text.PlainText
      text: row.tag
      color: Commons.Color.textSecondary
      font.family: Style.font.family
      font.pixelSize: Style.font.caption
      font.letterSpacing: Style.size(0.5)
    }
    Item { Layout.fillWidth: true }
    // A news post's date, or anything else that isn't a pair of versions.
    Text {
      id: detailText
      visible: !row.hasVersions
      text: row.detail
      color: Commons.Color.textSecondary
      font.family: Style.font.family
      font.pixelSize: Style.font.body
      font.features: { "tnum": 1 }
    }
    // Old and new are two texts, each cut on its own: one text elided in the
    // middle ran a long version's tail into the next one's head, and the
    // arrow between them was the part that went. The old one stands against
    // the arrow and the new one follows it, so the arrows form a column.
    RowLayout {
      id: versions
      visible: row.hasVersions
      spacing: Style.spacing.md
      Text {
        id: oldText
        visible: !row.brief
        text: row.pair.old !== "" ? row.pair.old : "new"
        color: Commons.Color.textSecondary
        font: versionMetrics.font
        horizontalAlignment: Text.AlignRight
        Layout.preferredWidth: row.oldColumn
        // Where only a dev build's stamp differs, the end is what differs.
        elide: row.pair.tails ? Text.ElideLeft : Text.ElideMiddle
      }
      Text {
        id: arrow
        visible: !row.brief
        textFormat: Text.PlainText
        text: Icons.glyph("ui.arrow.right")
        color: Commons.Color.textSecondary
        font.family: Icons.family
        font.pixelSize: Style.font.iconSmall
      }
      Text {
        id: newText
        text: row.pair.next
        color: Commons.Color.foreground
        font: versionMetrics.font
        // Alone in a narrow row: its end lines up from list to list.
        horizontalAlignment: row.compact ? Text.AlignRight : Text.AlignLeft
        Layout.preferredWidth: row.newColumn
        elide: row.pair.tails ? Text.ElideLeft : Text.ElideMiddle
      }
    }
    // The list's Restart column, last, as a table's status column: on every
    // row of a list that has one, so the versions before it line up.
    Text {
      visible: row.restartColumn > 0
      Layout.preferredWidth: row.restartColumn
      text: row.restart ? Commons.I18n.t("updates.needsRestart") : ""
      color: Commons.Color.textSecondary
      font: restartMetrics.font
    }
  }

  // The versions' font, which measures a list's columns, and the Restart
  // note's.
  FontMetrics {
    id: versionMetrics
    font.family: Style.font.family
    font.pixelSize: Style.font.body
    font.features: { "tnum": 1 }
  }
  TextMetrics {
    id: restartMetrics
    text: Commons.I18n.t("updates.needsRestart")
    font.family: Style.font.family
    font.pixelSize: Style.font.body
  }
  // The names' font, which measures a list's widest name (the source,
  // smaller, measures a little wide).
  FontMetrics {
    id: labelMetrics
    font.family: Style.font.family
    font.pixelSize: Style.font.body
  }
  // A list's widest row name (root.karchyLabel and the others): the name,
  // then the package and the source each after a gap, as ChangeRow sets
  // them. `parts` gives a row's [name, package, source].
  function labelColumn(rows, parts) {
    var font = labelMetrics.font
    var gap = Style.spacing.lg
    return (rows || []).reduce(function(widest, c) {
      var p = parts(c)
      var w = Math.ceil(labelMetrics.advanceWidth(p[0]))
      if (p[1]) w += gap + Math.ceil(labelMetrics.advanceWidth(p[1]))
      if (p[2]) w += gap + Math.ceil(labelMetrics.advanceWidth(p[2]))
      return Math.max(widest, w)
    }, 0)
  }
  // A list's version columns (Model.versionColumns), measured in the
  // versions' font.
  function versionColumns(rows) {
    // Read here, so a new font measures again.
    var font = versionMetrics.font
    return Model.versionColumns(rows, function(text) { return versionMetrics.advanceWidth(text) })
  }

  // The shell brings the window to the front by this title when it is asked
  // for while open (shell.qml, summon), and Hyprland's rules match it.
  readonly property string windowTitle: "Updates" // i18n: ignore (Hyprland's rules match it)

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
    readonly property var fitScreen: Hyprland.focusedMonitor && Hyprland.focusedMonitor.lastIpcObject
      ? Hyprland.focusedMonitor.lastIpcObject : null
    readonly property real screenWidth: fitScreen ? fitScreen.width / fitScreen.scale : 1280
    readonly property real screenHeight: fitScreen ? fitScreen.height / fitScreen.scale : 800
    implicitWidth: Math.round(Math.min(Style.size(760), screenWidth * 0.85))
    implicitHeight: Math.round(Math.min(Style.size(640), screenHeight * 0.85))

    onVisibleChanged: {
      if (!visible && root.opened) root.close()
      if (visible) Qt.callLater(function() { (primaryButton.visible ? primaryButton : checkButton).forceActiveFocus() })
    }

    Shortcut {
      sequence: "F5"
      enabled: root.opened && !confirmDialog.opened
      onActivated: root.check()
    }

    ColumnLayout {
      id: frame
      anchors.fill: parent
      spacing: 0
      Keys.onEscapePressed: root.close()

      // The header stays put while the lists scroll: the action is always in reach.
      PageHeader {
        Layout.fillWidth: true
        Layout.leftMargin: root.pagePadding
        Layout.rightMargin: root.pagePadding
        Layout.maximumWidth: Style.spacing.pageMaxWidth
        Layout.alignment: Qt.AlignHCenter
        Layout.topMargin: Style.spacing.panelPadding
        Layout.bottomMargin: Style.spacing.lg
        iconName: "update"
        title: Commons.I18n.t("updates.title")
        status: {
          var parts = []
          if (root.plan && root.plan.release.installed) parts.push(Commons.I18n.t("updates.header.version").arg(Model.shortVersion(root.plan.release.installed)))
          if (root.channel !== "") parts.push(Commons.I18n.t("updates.header.channel").arg(root.channel))
          if (root.updating) parts.push(Commons.I18n.t("updates.header.installing"))
          else if (root.checking) {
            // The list on the page is the last check's until this one ends.
            if (root.plan && root.plan.checked && !root.plan.error)
              parts.push(Commons.I18n.t("updates.header.checked").arg(Model.ago(root.plan.checked, root.now, Commons.I18n.shortDate)))
            parts.push(Commons.I18n.t("updates.header.checking"))
          }
          else if (root.hasError) parts.push(Commons.I18n.t("updates.header.couldntCheck"))
          else {
            if (root.total > 0 && root.plan && root.plan.size) parts.push(Commons.I18n.t("updates.header.toDownload").arg(root.plan.size))
            if (root.total > 0 && root.plan && root.plan.restart === true) parts.push(Commons.I18n.t("updates.header.restart"))
            if (root.plan && root.plan.checked) parts.push(Commons.I18n.t("updates.header.checked").arg(Model.ago(root.plan.checked, root.now, Commons.I18n.shortDate)))
          }
          return Model.statusLine(parts)
        }
        explanation: Commons.I18n.t("updates.explanation")

        Button {
          id: checkButton
          focusable: true
          // The icon is where the spinner goes, so the label stays (D-181).
          iconText: Icons.glyph("ui.refresh")
          text: Commons.I18n.t("updates.checkNow")
          tooltipText: Commons.I18n.t("updates.checkNowTip")
          busy: root.checking && !root.installAfterCheck
          enabled: !root.updating
          onClicked: root.check()
        }
        Button {
          id: primaryButton
          // Nothing to install: the page says so instead.
          visible: root.total > 0 && !root.hasError
          focusable: true
          variant: "primary"
          iconText: Icons.glyph("package.install")
          text: Model.installLabel(root.plan)
          busy: root.updating || root.installAfterCheck
          enabled: !root.checking
          onClicked: root.install()
        }
      }

      Flickable {
        id: content
        WheelScroll {}
        Layout.fillWidth: true
        Layout.fillHeight: true
        clip: true
        contentWidth: width
        contentHeight: page.implicitHeight + Style.spacing.panelPadding * 2
        boundsBehavior: Flickable.StopAtBounds
        ScrollBar.vertical: ListScrollBar {}

        ColumnLayout {
          id: page
          // In a window wider than the page grows, the page stands in the middle.
          x: Math.max(root.pagePadding, Math.round((content.width - width) / 2))
          y: Style.spacing.lg
          width: Math.min(content.width - root.pagePadding * 2, Style.spacing.pageMaxWidth)
          spacing: Style.spacing.xxl

          // The update running now, or how the last one went.
          InlineMessage {
            Layout.fillWidth: true
            kind: root.runNote ? root.runNote.kind : "info"
            text: root.runNote ? root.runNote.text : ""
            actionText: !root.runNote ? "" : root.runNote.action === "show" ? Commons.I18n.t("updates.showTerminal")
              : root.runNote.action === "restart" ? Commons.I18n.t("updates.restartNow") : ""
            onAction: root.runAction(root.runNote.action)
          }

          // Install found the list changed since it was shown.
          InlineMessage {
            Layout.fillWidth: true
            kind: "info"
            text: root.listChanged && !root.hasError && !root.updating ? Commons.I18n.t("updates.listChanged") : ""
          }

          // Check now, in the header, is the way to try again.
          InlineMessage {
            Layout.fillWidth: true
            kind: "error"
            text: !root.hasError ? ""
              : root.total > 0 && root.plan.checked
                ? Commons.I18n.t("updates.errorListFrom").arg(root.checkError.error).arg(Model.ago(root.plan.checked, root.now, Commons.I18n.shortDate))
                : root.checkError.error
            details: root.hasError ? root.checkError.details : ""
          }

          // Hyprland held while the window titlebars don't support its new
          // series (D-227): those packages stay as they are, the rest
          // installs. From 3 days on the line says for how long and is a
          // warning (D-232).
          InlineMessage {
            Layout.fillWidth: true
            visible: !root.hasError && root.held.packages.length > 0
            kind: root.held.long ? "warning" : "info"
            text: root.held.message
            details: Commons.I18n.t("updates.heldBack").arg(root.held.packages.join(", "))
          }

          // The channel has published nothing for 14 days (D-232): Arch's
          // updates still arrive, karchy's own don't.
          InlineMessage {
            Layout.fillWidth: true
            visible: !root.hasError && root.quiet !== ""
            kind: "warning"
            text: root.quiet
            actionText: Commons.I18n.t("updates.openBuildStatus")
            onAction: Quickshell.execDetached(["xdg-open", "https://github.com/Nulifyer/karchy/actions"])
          }

          // What Install does, beside it before it is pressed.
          Text {
            Layout.fillWidth: true
            visible: primaryButton.visible && !root.updating
            text: Commons.I18n.t("updates.installNote") + (root.hasAur ? " " + Commons.I18n.t("updates.installNoteAur") : "")
            wrapMode: Text.Wrap
            color: Commons.Color.textSecondary
            font.family: Style.font.family
            font.pixelSize: Style.font.body
          }

          // First check, no earlier list to show: Check now holds the one
          // spinner (D-250), so this place only says what is going on.
          EmptyState {
            Layout.fillWidth: true
            Layout.topMargin: Style.size(60)
            visible: root.plan === null && root.checking
            centered: true
            title: Commons.I18n.t("updates.checking")
            body: ""
          }

          EmptyState {
            Layout.fillWidth: true
            Layout.topMargin: Style.size(40)
            visible: root.plan !== null && !root.hasError && root.total === 0 && !root.updating
            centered: true
            iconName: "update"
            title: root.held.packages.length > 0 || root.firmware.length > 0 ? Commons.I18n.t("updates.elseUpToDate") : Commons.I18n.t("updates.allUpToDate")
            body: ""
          }

          // Arch's own announcements: some ask for a manual step before or
          // after updating, so they come first.
          Section {
            Layout.fillWidth: true
            visible: root.total > 0 && root.plan.news.length > 0
            title: Commons.I18n.t("updates.archNews")
            subtitle: Commons.I18n.t("updates.manualStep")
            trailing: Button {
              focusable: true
              bordered: true
              text: Commons.I18n.t("updates.openArchNews")
              onClicked: Quickshell.execDetached(["xdg-open", "https://archlinux.org/news/"])
            }
            Repeater {
              model: root.plan ? root.plan.news : []
              delegate: ChangeRow {
                required property var modelData
                name: modelData.title
                detail: root.newsDate(modelData.date)
              }
            }
          }

          Section {
            Layout.fillWidth: true
            visible: root.karchyChanges.length > 0
            title: Model.groupTitle("karchy", root.karchyChanges.length)
            info: Commons.I18n.t("updates.karchyInfo")
            // The release, where karchy's own package isn't a row to say it.
            subtitle: {
              if (!root.plan || !root.plan.release.available || Model.hasReleaseRow(root.karchyChanges)) return ""
              var pair = Model.versionPair(root.plan.release.installed, root.plan.release.available)
              return Commons.I18n.t("updates.versionChange").arg(pair.old).arg(pair.next)
            }
            trailing: Button {
              focusable: true
              bordered: true
              visible: !!(root.plan && root.plan.release.notes)
              text: Commons.I18n.t("updates.releaseNotes")
              onClicked: Quickshell.execDetached(["xdg-open", root.plan.release.notes])
            }
            Repeater {
              model: root.karchyChanges
              delegate: ChangeRow {
                required property var modelData
                name: modelData.name
                oldVersion: modelData.old
                newVersion: modelData.new
                columns: root.karchyColumns
                labelColumn: root.karchyLabel
              }
            }
          }

          Section {
            Layout.fillWidth: true
            visible: root.appChanges.length > 0
            title: Model.groupTitle(Commons.I18n.t("updates.apps"), root.appChanges.length)
            info: Commons.I18n.t("updates.appsInfo")
            Repeater {
              model: root.appChanges
              delegate: ChangeRow {
                required property var modelData
                name: modelData.label
                secondary: Model.secondary(modelData)
                keepSecondary: root.appRepeats[modelData.label] === true
                tag: modelData.source === "aur" ? "AUR" : ""
                oldVersion: modelData.old
                newVersion: modelData.new
                columns: root.appColumns
                labelColumn: root.appLabel
              }
            }
          }

          // Usually the longest list: the restart ones show, the rest one click away.
          Section {
            Layout.fillWidth: true
            visible: root.systemChanges.length > 0
            title: Model.groupTitle(Commons.I18n.t("updates.system"), root.systemChanges.length)
            info: Commons.I18n.t("updates.systemInfo")
            trailing: Button {
              focusable: true
              bordered: true
              visible: root.systemChanges.length !== root.systemShort.length
              text: root.showAllSystem ? Commons.I18n.t("updates.showFewer") : Commons.I18n.t("updates.showAll").arg(Commons.I18n.formatNumber(root.systemChanges.length))
              onClicked: root.showAllSystem = !root.showAllSystem
            }
            Repeater {
              model: root.systemRows
              delegate: ChangeRow {
                required property var modelData
                name: modelData.label
                secondary: modelData.count > 1 ? Model.packagesText(modelData.count) : Model.secondary(modelData)
                keepSecondary: modelData.count > 1 || root.systemRepeats[modelData.label] === true
                tag: modelData.source === "aur" ? "AUR" : ""
                oldVersion: modelData.old
                newVersion: modelData.new
                restart: modelData.restart
                columns: root.systemColumns
                labelColumn: root.systemLabel
              }
            }
          }

          // Packages karchy no longer uses (D-108): removed by the update
          // when nothing else needs them; one you installed yourself stays.
          Section {
            Layout.fillWidth: true
            visible: root.retiredRemove.length + root.retiredKeep.length > 0
            title: Model.retiredTitle(Commons.I18n.t("updates.retired"), root.plan)
            info: Commons.I18n.t("updates.retiredInfo")
            Repeater {
              model: root.retiredRemove
              delegate: ChangeRow {
                required property var modelData
                name: modelData
                detail: Commons.I18n.t("updates.removed")
              }
            }
            Repeater {
              model: root.retiredKeep
              delegate: ChangeRow {
                required property var modelData
                name: modelData
                detail: Commons.I18n.t("updates.kept")
              }
            }
          }

          // What was installed before, newest first; a row opens its
          // packages, and the way back where there still is one.
          Section {
            id: historySection
            Layout.fillWidth: true
            // After the list (or the check's failure), never where it comes.
            visible: root.history.length > 0 && root.plan !== null
            onVisibleChanged: if (visible && root.revealSection === "history") reveal.restart()
            title: Commons.I18n.t("updates.history")
            trailing: Button {
              focusable: true
              bordered: true
              visible: root.history.length > root.historyShown
              text: root.showAllHistory ? Commons.I18n.t("updates.showFewer") : Commons.I18n.t("updates.showAll").arg(Commons.I18n.formatNumber(root.history.length))
              onClicked: root.showAllHistory = !root.showAllHistory
            }
            Repeater {
              model: root.showAllHistory ? root.history : root.history.slice(0, root.historyShown)
              delegate: ColumnLayout {
                id: entry
                required property var modelData
                readonly property bool open: root.historyOpen === modelData.time
                readonly property string goBack: Model.goBackState(modelData)
                // Its packages and their columns, read when it opens.
                readonly property var packages: open ? Model.historyPackages(modelData) : []
                readonly property var columns: root.versionColumns(packages)
                Layout.fillWidth: true
                spacing: Style.spacing.md

                RowLayout {
                  Layout.fillWidth: true
                  spacing: Style.spacing.lg
                  Button {
                    focusable: true
                    leftAlign: true
                    // The arrow lines up with the heading; the padding hangs out.
                    Layout.leftMargin: -horizontalPadding
                    iconText: Icons.glyph(entry.open ? "ui.chevron.down" : "ui.chevron.right")
                    text: Model.historyDate(entry.modelData.time, root.now, Commons.I18n.shortDate)
                    accessibleName: (entry.open ? Commons.I18n.t("updates.hidePackages") : Commons.I18n.t("updates.showPackages"))
                      .arg(text).arg(Model.historySummary(entry.modelData))
                    onClicked: root.historyOpen = entry.open ? 0 : entry.modelData.time
                  }
                  // The release change and the package count; the count
                  // alone where the row has no room for both.
                  Text {
                    id: summary
                    Layout.fillWidth: true
                    horizontalAlignment: Text.AlignRight
                    textFormat: Text.PlainText
                    text: summaryFull.width <= summary.width ? summaryFull.text : Model.historySummary(entry.modelData, true)
                    color: Commons.Color.textSecondary
                    font.family: Style.font.family
                    font.pixelSize: Style.font.body
                    font.features: { "tnum": 1 }
                    elide: Text.ElideRight
                    TextMetrics {
                      id: summaryFull
                      font: summary.font
                      text: Model.historySummary(entry.modelData, false)
                    }
                  }
                }

                ColumnLayout {
                  visible: entry.open
                  Layout.fillWidth: true
                  Layout.leftMargin: Style.spacing.xxl
                  spacing: Style.spacing.md

                  RowLayout {
                    visible: entry.goBack !== ""
                    Layout.fillWidth: true
                    spacing: Style.spacing.lg
                    Text {
                      Layout.fillWidth: true
                      textFormat: Text.PlainText
                      wrapMode: Text.Wrap
                      text: Model.goBackLine(entry.modelData, root.now, Commons.I18n.shortDate)
                      color: Commons.Color.textSecondary
                      font.family: Style.font.family
                      font.pixelSize: Style.font.body
                    }
                    Button {
                      visible: entry.goBack === "offer"
                      focusable: true
                      bordered: true
                      enabled: !root.updating
                      text: Commons.I18n.t("updates.goBackMore")
                      accessibleName: Commons.I18n.t("updates.goBackTo").arg(Model.historyDate(entry.modelData.time, root.now, Commons.I18n.shortDate))
                      onClicked: root.askGoBack(entry.modelData)
                    }
                  }

                  Repeater {
                    model: entry.packages
                    delegate: ChangeRow {
                      required property var modelData
                      name: modelData.name
                      oldVersion: modelData.old
                      newVersion: modelData.next
                      detail: modelData.detail
                      columns: entry.columns
                      inset: Style.spacing.xxl
                    }
                  }
                }
              }
            }
          }

          // Not part of `karchy update`: firmware comes from the makers, is
          // rare, and can need a restart into the firmware's own updater, so
          // it runs by itself in a terminal, which lists what there is and
          // asks before installing.
          Section {
            id: firmwareSection
            Layout.fillWidth: true
            visible: root.firmwareApplies
            title: Commons.I18n.t("updates.firmware")
            info: Commons.I18n.t("updates.firmwareInfo")
            trailing: Button {
              id: firmwareButton
              focusable: true
              bordered: true
              text: root.firmware.length > 0 ? Commons.I18n.t("updates.updateFirmware") : Commons.I18n.t("updates.checkFirmware")
              onClicked: Quickshell.execDetached(["karchy-launch-floating-terminal-with-presentation", "karchy-update-firmware"])
            }
            Repeater {
              model: root.firmware
              delegate: ChangeRow {
                required property var modelData
                name: modelData.name
                oldVersion: modelData.current
                newVersion: modelData.version
                restart: modelData.restart
                columns: root.firmwareColumns
              }
            }
          }

          // Not on a dev checkout, which has no channel.
          Section {
            Layout.fillWidth: true
            visible: root.channel !== ""
            title: Commons.I18n.t("updates.channel")
            // A channel with no description of its own (dev) adds nothing.
            subtitle: Model.channelText()[root.channel] || ""
            info: Commons.I18n.t("updates.channelInfo")
            ButtonGroup {
              options: Model.channelOptions(root.channels, root.channel).map(function(c) { return { value: c, label: Model.channelLabel(c) } })
              value: root.channel
              // The group keeps showing the channel in use until a switch succeeds.
              onChanged: function(value) { root.askSwitch(value) }
            }
          }
        }
      }
    }

    ConfirmDialog {
      id: confirmDialog
      anchors.fill: parent
      ownsKeys: true
      destructive: false
      // A restart starts on Cancel: Enter twice must not restart the computer.
      defaultIndex: root.pendingConfirm && root.pendingConfirm.restart ? 0 : 1
      opened: root.pendingConfirm !== null
      message: root.pendingConfirm ? root.pendingConfirm.message : ""
      confirmText: root.pendingConfirm ? root.pendingConfirm.confirmText : ""
      onCanceled: root.pendingConfirm = null
      onConfirmed: {
        var to = root.pendingConfirm ? root.pendingConfirm.channel || "" : ""
        var restart = !!(root.pendingConfirm && root.pendingConfirm.restart)
        root.pendingConfirm = null
        // "Go back": the restart is the whole of it (Model.goBackMessage).
        if (restart) { Quickshell.execDetached(["karchy-system", "reboot"]); return }
        if (to === "") return
        // Detached: the switch reloads the shell, which ends its own children.
        Quickshell.execDetached(["karchy-launch-floating-terminal-with-presentation", "karchy-channel", "set", to])
        root.close()
      }
    }
  }
}
