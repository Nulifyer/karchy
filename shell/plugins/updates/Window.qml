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
// question. The window stays open and follows the run through
// $XDG_RUNTIME_DIR/karchy/update.json, whoever started it (the notification,
// the menu, a terminal): while it runs there is no Install or Check, a line
// says what it is doing with a way to its terminal, and at the end it says
// how it went (a restart to finish, a failure) and checks again. A failed
// check keeps the list it had. Switching channel runs `karchy channel set`
// in the terminal, after asking.
//
// Page: a PageHeader with the release, channel and check time, Check now and
// the one primary action; then Arch news (read before updating), karchy,
// apps, system components (the ones that need a restart first) and AUR
// packages, each a Section; then the update history, firmware (run by itself
// in a terminal) and the channel last.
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
// are what a narrow row leaves out.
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
  readonly property var runNote: Model.runMessage(run, now)
  property double now: Date.now()
  // Channels with a release, from `karchy channel available`.
  property var channels: []
  property bool showAllSystem: false
  // System rows shown before "Show all".
  readonly property int systemShown: 8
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
  readonly property var karchyChanges: Model.ofKind(plan, "karchy")
  readonly property var appChanges: Model.apps(plan)
  readonly property var systemChanges: Model.system(plan)
  readonly property var aurChanges: Model.ofKind(plan, "aur")
  readonly property var retiredRemove: Model.retired(plan, "remove")
  readonly property var retiredKeep: Model.retired(plan, "keep")
  readonly property var held: Model.held(plan)
  readonly property string quiet: Model.quiet(plan)
  readonly property var restartParts: Model.restartParts(plan)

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
    // An update started elsewhere, or one that was killed: the file says
    // running either way, so ask the command, which knows.
    statusProc.running = true
    // A check a minute old is still the answer; otherwise check again.
    if (!root.plan || root.hasError || Date.now() - Date.parse(root.plan.checked || "") > 60000) root.check()
    if (root.channels.length === 0) channelsProc.running = true
  }

  function close() {
    // shell.hide() calls back into close(); stop the second time round.
    if (!root.opened) return
    root.opened = false
    root.pendingConfirm = null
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
    root.checking = true
    planProc.running = true
  }

  // The plan on the page is the one agreed to: the terminal installs it
  // without asking again, and says so if it changed since (D-194).
  function install() {
    if (root.total === 0 || root.updating || root.hasError || !root.plan.checked) return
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
    // Done (or stopped): the list on the page is history now.
    if (wasRunning && next.state !== "running" && root.opened) {
      root.launching = false
      root.check()
      historyProc.running = true
    }
  }

  function askGoBack(update) {
    root.pendingConfirm = {
      message: Model.goBackMessage(update, root.now),
      confirmText: "Restart now",
      restart: true
    }
  }

  function askSwitch(to) {
    if (to === root.channel) return
    root.pendingConfirm = {
      message: Model.switchMessage(root.channel, to),
      confirmText: "Switch to " + to,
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
        root.takeCheck({ error: "The update check stopped before it finished.", changes: [], news: [], release: {} })
    }
  }

  // A failed check says so and leaves the last good list where it was.
  function takeCheck(next) {
    root.checking = false
    root.now = Date.now()
    if (next.error) {
      root.checkError = { error: next.error, details: next.details || "" }
      if (!root.plan || root.plan.error) root.plan = next
    } else {
      root.checkError = null
      root.plan = next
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
    onExited: function(code) { root.firmwareApplies = code === 0 }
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

  // One row of a list: the name (and, quieter, the package behind a friendly
  // name), then old → new (or `detail`, such as a news post's date), and a
  // restart note.
  component ChangeRow: RowLayout {
    property string name: ""
    property string secondary: ""
    property string oldVersion: ""
    property string newVersion: ""
    property string detail: ""
    property bool restart: false
    // The page's width (`page` below), from the window: the columns are
    // sized from it and not from the row's own width, which the layout sets
    // from those very sizes ("recursive rearrange" in the log).
    readonly property real room: Math.max(0, Math.min(Window.width - root.pagePadding * 2, Style.spacing.pageMaxWidth))
    // Too narrow for a pair of versions beside the name: the new one stays.
    readonly property bool compact: room < Style.spacing.formWide
    Layout.fillWidth: true
    spacing: Style.spacing.lg
    Text {
      id: nameText
      text: parent.name
      color: Commons.Color.foreground
      font.family: Style.font.family
      font.pixelSize: Style.font.body
      elide: Text.ElideRight
      // Long names (a news title) give way before the version column does;
      // beside a pair of versions the name keeps what they leave.
      // In a narrow row the name has what the rest leaves, and gives way first.
      Layout.fillWidth: parent.compact
      Layout.maximumWidth: parent.compact ? Number.POSITIVE_INFINITY : Math.round(parent.room * (parent.detail !== "" ? 0.65 : 0.36))
    }
    Text {
      visible: parent.secondary !== "" && !parent.compact
      text: parent.secondary
      color: Commons.Color.textSecondary
      font.family: Style.font.family
      font.pixelSize: Style.font.body
      elide: Text.ElideRight
    }
    Item { visible: !parent.compact; Layout.fillWidth: true }
    Text {
      visible: parent.restart
      text: "Restart"
      color: Commons.Color.status.warning
      font.family: Style.font.family
      font.pixelSize: Style.font.caption
      font.bold: true
    }
    // A news post's date, or anything else that isn't a pair of versions.
    Text {
      visible: parent.detail !== ""
      text: parent.detail
      color: Commons.Color.textSecondary
      font.family: Style.font.family
      font.pixelSize: Style.font.body
      font.features: { "tnum": 1 }
    }
    // Old and new are two texts, each cut at its own end: one text elided in
    // the middle ran a long version's tail into the next one's head, and the
    // arrow between them was the part that went.
    RowLayout {
      id: versions
      visible: parent.detail === ""
      spacing: Style.spacing.md
      readonly property var pair: Model.versionPair(parent.oldVersion, parent.newVersion)
      // Room for a nightly version (0.1.0rc5.r149.g8e001de-1) in each column.
      readonly property real column: parent.compact ? Math.round(parent.room * 0.4)
        : Math.max(Style.space(96), Math.round((parent.room * 0.6 - arrow.implicitWidth) / 2 - spacing))
      Text {
        visible: !versions.parent.compact
        text: versions.pair.old !== "" ? versions.pair.old : "new"
        color: Commons.Color.textSecondary
        font.family: Style.font.family
        font.pixelSize: Style.font.body
        font.features: { "tnum": 1 }
        Layout.maximumWidth: versions.column
        elide: versions.pair.tails ? Text.ElideLeft : Text.ElideRight
      }
      Text {
        id: arrow
        visible: !versions.parent.compact
        textFormat: Text.PlainText
        text: Icons.glyph("ui.arrow.right")
        color: Commons.Color.textSecondary
        font.family: Icons.family
        font.pixelSize: Style.font.iconSmall
      }
      Text {
        text: versions.pair.next
        color: Commons.Color.foreground
        font.family: Style.font.family
        font.pixelSize: Style.font.body
        font.features: { "tnum": 1 }
        Layout.maximumWidth: versions.column
        elide: versions.pair.tails ? Text.ElideLeft : Text.ElideRight
      }
    }
  }

  // The shell brings the window to the front by this title when it is asked
  // for while open (shell.qml, summon), and Hyprland's rules match it.
  readonly property string windowTitle: "Updates"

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
    implicitWidth: Math.round(Math.min(Style.space(760), screenWidth * 0.85))
    implicitHeight: Math.round(Math.min(Style.space(640), screenHeight * 0.85))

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
        title: "Updates"
        status: {
          var parts = []
          if (root.plan && root.plan.release.installed) parts.push("karchy " + Model.shortVersion(root.plan.release.installed))
          if (root.channel !== "") parts.push(root.channel + " channel")
          if (root.updating) parts.push("installing…")
          else if (root.checking) parts.push("checking…")
          else if (root.hasError) parts.push("couldn't check")
          else if (root.plan && root.plan.checked) parts.push("checked " + Model.ago(root.plan.checked, root.now, Commons.I18n.shortDate))
          return Model.statusLine(parts)
        }
        explanation: "Install runs karchy update in a terminal: it asks for your password once, takes a restore point before it changes anything (the boot menu lists it under Snapshots), lets you review AUR build files, and offers a restart when the kernel or drivers changed. This window shows how it is going."

        Button {
          id: checkButton
          focusable: true
          // The icon is where the spinner goes, so the label stays (D-181).
          iconText: Icons.glyph("ui.refresh")
          text: "Check now"
          tooltipText: "Check for updates again (F5)"
          busy: root.checking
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
          busy: root.updating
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
            actionText: !root.runNote ? "" : root.runNote.action === "show" ? "Show terminal"
              : root.runNote.action === "restart" ? "Restart now" : ""
            onAction: root.runAction(root.runNote.action)
          }

          // Check now, in the header, is the way to try again.
          InlineMessage {
            Layout.fillWidth: true
            kind: "error"
            text: !root.hasError ? ""
              : root.checkError.error + (root.total > 0 && root.plan.checked
                ? " The list below is from the check " + Model.ago(root.plan.checked, root.now, Commons.I18n.shortDate) + "." : "")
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
            details: "Held back: " + root.held.packages.join(", ")
          }

          // The channel has published nothing for 14 days (D-232): Arch's
          // updates still arrive, karchy's own don't.
          InlineMessage {
            Layout.fillWidth: true
            visible: !root.hasError && root.quiet !== ""
            kind: "warning"
            text: root.quiet
            actionText: "Open build status"
            onAction: Quickshell.execDetached(["xdg-open", "https://github.com/Nulifyer/karchy/actions"])
          }

          // First check, nothing to show yet.
          EmptyState {
            Layout.fillWidth: true
            Layout.topMargin: Style.space(60)
            visible: root.plan === null
            centered: true
            busy: true
            title: "Checking for updates"
            body: ""
          }

          EmptyState {
            Layout.fillWidth: true
            Layout.topMargin: Style.space(40)
            visible: root.plan !== null && !root.hasError && root.total === 0 && !root.updating
            centered: true
            iconName: "update"
            title: root.held.packages.length > 0 ? "Everything else is up to date" : "Everything is up to date"
            body: root.plan && root.plan.checked ? "Checked " + Model.ago(root.plan.checked, root.now, Commons.I18n.shortDate) + ". karchy checks by itself every 6 hours." : ""
          }

          // Arch's own announcements: some ask for a manual step before or
          // after updating, so they come first.
          Section {
            Layout.fillWidth: true
            visible: root.total > 0 && root.plan.news.length > 0
            title: "Arch news since your last update"
            subtitle: "Read these before installing; some need a step by hand."
            trailing: Button {
              focusable: true
              text: "Open Arch news"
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
            title: root.plan && root.plan.release.available ? "karchy " + root.plan.release.installed : "karchy"
            titleTo: root.plan && root.plan.release.available ? root.plan.release.available : ""
            subtitle: Model.plural(root.karchyChanges.length, "package", "packages")
              + (root.plan && root.plan.release.available ? ": a new release" : ": updated parts of this release")
            trailing: Button {
              focusable: true
              visible: !!(root.plan && root.plan.release.notes)
              text: "Release notes"
              onClicked: Quickshell.execDetached(["xdg-open", root.plan.release.notes])
            }
            Repeater {
              model: root.karchyChanges
              delegate: ChangeRow {
                required property var modelData
                name: modelData.name
                oldVersion: modelData.old
                newVersion: modelData.new
              }
            }
          }

          Section {
            Layout.fillWidth: true
            visible: root.appChanges.length > 0
            title: "Apps"
            subtitle: Model.plural(root.appChanges.length, "app", "apps")
            Repeater {
              model: root.appChanges
              delegate: ChangeRow {
                required property var modelData
                name: modelData.app
                oldVersion: modelData.old
                newVersion: modelData.new
              }
            }
          }

          // Usually the longest list: the restart ones show, the rest one click away.
          Section {
            Layout.fillWidth: true
            visible: root.systemChanges.length > 0
            title: "System"
            subtitle: Model.plural(root.systemChanges.length, "component", "components")
              + (root.restartParts.length > 0 ? ". Restart afterwards: " + root.restartParts.join(", ") + "." : "")
            trailing: Button {
              focusable: true
              visible: root.systemChanges.length > root.systemShown
              text: root.showAllSystem ? "Show fewer" : "Show all " + root.systemChanges.length
              onClicked: root.showAllSystem = !root.showAllSystem
            }
            Repeater {
              model: root.showAllSystem ? root.systemChanges : root.systemChanges.slice(0, root.systemShown)
              delegate: ChangeRow {
                required property var modelData
                name: modelData.label
                secondary: modelData.label !== modelData.name ? modelData.name : ""
                oldVersion: modelData.old
                newVersion: modelData.new
                restart: modelData.restart
              }
            }
          }

          Section {
            Layout.fillWidth: true
            visible: root.aurChanges.length > 0
            title: "AUR"
            subtitle: "Built on this computer. The terminal shows each package's build files to review first."
            Repeater {
              model: root.aurChanges
              delegate: ChangeRow {
                required property var modelData
                name: modelData.name
                oldVersion: modelData.old
                newVersion: modelData.new
              }
            }
          }

          // Packages karchy no longer uses (D-108): removed by the update
          // when nothing else needs them; one you installed yourself stays.
          Section {
            Layout.fillWidth: true
            visible: root.retiredRemove.length + root.retiredKeep.length > 0
            title: "No longer part of karchy"
            subtitle: root.retiredKeep.length > 0
              ? "Removed by karchy when nothing else needs them. The ones you installed yourself stay."
              : "Removed by karchy when nothing else needs them."
            Repeater {
              model: root.retiredRemove
              delegate: ChangeRow {
                required property var modelData
                name: modelData
                detail: "Removed by karchy"
              }
            }
            Repeater {
              model: root.retiredKeep
              delegate: ChangeRow {
                required property var modelData
                name: modelData
                detail: "Kept: you installed it"
              }
            }
          }

          Text {
            visible: root.total > 0 && !!(root.plan && root.plan.size)
            text: root.plan && root.plan.size ? root.plan.size + " to download" : ""
            color: Commons.Color.textSecondary
            font.family: Style.font.family
            font.pixelSize: Style.font.body
          }

          // What was installed before, newest first; a row opens its
          // packages, and the way back where there still is one.
          Section {
            id: historySection
            Layout.fillWidth: true
            visible: root.history.length > 0
            title: "Update history"
            trailing: Button {
              focusable: true
              visible: root.history.length > root.historyShown
              text: root.showAllHistory ? "Show fewer" : "Show all " + root.history.length
              onClicked: root.showAllHistory = !root.showAllHistory
            }
            Repeater {
              model: root.showAllHistory ? root.history : root.history.slice(0, root.historyShown)
              delegate: ColumnLayout {
                id: entry
                required property var modelData
                readonly property bool open: root.historyOpen === modelData.time
                readonly property string goBack: Model.goBackState(modelData)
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
                    text: Model.historyDate(entry.modelData.time, root.now)
                    accessibleName: (entry.open ? "Hide" : "Show") + " the packages of the update of " + text
                      + ", " + Model.historySummary(entry.modelData)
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
                      text: Model.goBackLine(entry.modelData, root.now)
                      color: Commons.Color.textSecondary
                      font.family: Style.font.family
                      font.pixelSize: Style.font.body
                    }
                    Button {
                      visible: entry.goBack === "offer"
                      focusable: true
                      bordered: true
                      enabled: !root.updating
                      text: "Go back…"
                      accessibleName: "Go back to before the update of " + Model.historyDate(entry.modelData.time, root.now)
                      onClicked: root.askGoBack(entry.modelData)
                    }
                  }

                  Repeater {
                    model: entry.open ? Model.historyPackages(entry.modelData) : []
                    delegate: ChangeRow {
                      required property var modelData
                      name: modelData.name
                      oldVersion: modelData.old
                      newVersion: modelData.next
                      detail: modelData.detail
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
            title: "Firmware"
            info: "For this computer's own firmware (BIOS) and its devices, from their makers through fwupd. The terminal lists what is available and asks before it installs anything."
            Button {
              id: firmwareButton
              focusable: true
              bordered: true
              text: "Check for firmware updates…"
              onClicked: Quickshell.execDetached(["karchy-launch-floating-terminal-with-presentation", "karchy-update-firmware"])
            }
          }

          // Not on a dev checkout, which has no channel.
          Section {
            Layout.fillWidth: true
            visible: root.channel !== ""
            title: "Release channel"
            // A channel with no description of its own (dev) adds nothing.
            subtitle: (Model.channelText[root.channel] ? Model.channelText[root.channel] + ". " : "")
              + "Only karchy's own parts follow the channel; Arch, CachyOS and AUR packages update as usual."
            ButtonGroup {
              options: Model.channelOptions(root.channels, root.channel)
              value: root.channel
              // The group keeps showing the channel in use until a switch succeeds.
              onChanged: function(value) { root.askSwitch(value) }
            }
            Text {
              Layout.fillWidth: true
              visible: root.channels.length > 0 && root.channels.indexOf("stable") < 0
              text: "Stable appears here from karchy's first release."
              color: Commons.Color.textSecondary
              font.family: Style.font.family
              font.pixelSize: Style.font.caption
              wrapMode: Text.WordWrap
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
