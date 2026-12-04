import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "AboutModel.js" as About

// Settings › About: what this machine is and which karchy it runs, as
// fastfetch shows it in a terminal (D-212). The list is karchy's fastfetch
// config printed by `karchy-about rows`: the same groups, rows and words as
// the About window, beside karchy's mark. What the page adds is what can be
// done here: Rename this computer beside the name, Change… beside the theme, Copy.
ColumnLayout {
  id: root
  spacing: Style.spacing.xxl

  // The Settings window, for its confirm dialog (set by its Loader).
  property var settings: null

  // { name, groups: [{ title, rows: [{ icon, label, value }] }] }
  property var model: ({ name: "", groups: [] })
  // The list was asked for and came back: empty then means it failed.
  property bool loaded: false
  readonly property bool failed: loaded && model.groups.length === 0
  property string notesUrl: ""
  property bool copied: false

  readonly property bool wide: width >= Style.spacing.formWide
  readonly property real iconColumn: Style.size(18)
  readonly property real labelColumn: Style.size(84)

  function refresh() {
    rowsProc.running = true
    rendererProc.running = true
  }

  Component.onCompleted: {
    root.refresh()
    notesProc.running = true
  }
  // Uptime, storage and the rest are read when the page is opened and when
  // it is shown again; nothing is asked on a timer.
  onVisibleChanged: if (visible && loaded) root.refresh()

  Process {
    id: rowsProc
    command: ["karchy-about", "rows"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        root.model = About.parse(text)
        root.loaded = true
      }
    }
  }

  Process {
    id: notesProc
    command: ["karchy-about", "notes"]
    stdout: StdioCollector { waitForEnd: true; onStreamFinished: root.notesUrl = text.trim() }
  }

  // The theme's name is one of the rows: read again when the theme changes.
  FileView {
    path: Quickshell.env("HOME") + "/.local/state/karchy/current/theme.name"
    watchChanges: true
    printErrors: false
    onFileChanged: { reload(); if (root.loaded) rowsProc.running = true }
  }

  function copy() {
    Quickshell.execDetached(["bash", "-c", "printf %s \"$1\" | wl-copy", "copy", About.copyText(root.model)])
    root.copied = true
    copiedTimer.restart()
  }
  Timer { id: copiedTimer; interval: 2000; onTriggered: root.copied = false }

  // Rename this computer (D-196): the name is checked by the root helper itself
  // (no password for a name it would refuse), then set through pkexec.
  readonly property string nameHelper: "/usr/lib/karchy/computer-name"
  readonly property string computerName: model.name
  property bool renaming: false
  property string nameError: ""
  property string renameFailure: ""

  function startRenaming() {
    root.renaming = true
    root.nameError = ""
    root.renameFailure = ""
    newName.text = root.computerName
    Qt.callLater(function() { newName.forceActiveFocus(); newName.selectAll() })
  }

  function stopRenaming() {
    root.renaming = false
    root.nameError = ""
    root.renameFailure = ""
    Qt.callLater(function() { renameButton.forceActiveFocus() })
  }

  // The helper's sentence: its last line.
  function sentence(text) {
    var lines = String(text || "").split("\n").map(function(l) { return l.trim() }).filter(function(l) { return l !== "" })
    return lines.length === 0 ? "" : lines[lines.length - 1]
  }

  function rename() {
    if (renameAct.running) return
    var name = newName.text.trim()
    root.nameError = ""
    root.renameFailure = ""
    if (name === root.computerName) { root.stopRenaming(); return }
    renameAct.start([root.nameHelper, "check", name], function(ok) {
      if (!ok) {
        root.nameError = root.sentence(renameAct.error) || Commons.I18n.t("about.nameRefused")
        newName.forceActiveFocus()
        return
      }
      Qt.callLater(function() {
        renameAct.start(["pkexec", root.nameHelper, "set", name], function(done, out, cancelled) {
          if (cancelled) return
          if (!done) { root.renameFailure = root.sentence(renameAct.error); rowsProc.running = true; return }
          rowsProc.running = true
          root.stopRenaming()
        })
      })
    })
  }

  NetworkAction { id: renameAct; polkit: true }

  component FieldError: Text {
    visible: text !== ""
    Layout.fillWidth: true
    textFormat: Text.PlainText
    color: Commons.Color.status.error
    font.family: Style.font.family
    font.pixelSize: Style.font.body
    wrapMode: Text.Wrap
  }

  // What draws the desktop (karchy-hw-renderer): the GPU, or the processor
  // when no driver could be used.
  property var renderer: ({})
  Process {
    id: rendererProc
    command: ["karchy-hw-renderer", "--json"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        try { root.renderer = JSON.parse(text) } catch (e) { root.renderer = {} }
      }
    }
  }
  Process {
    id: warnProc
    onRunningChanged: if (!running) rendererProc.running = true
  }

  // The theme's colors as the terminal has them (colors 1 to 7 of every
  // terminal karchy themes), in fastfetch's order.
  readonly property var paletteNames: ["red", "green", "yellow", "blue", "magenta", "cyan", "foreground"]
  // One colour of the theme's palette, under the theme's name.
  readonly property real swatchWidth: Style.size(24)

  // One group of the list: its heading, then a row per fact.
  component Group: ColumnLayout {
    id: group
    property string title: ""
    property var rows: []
    Layout.fillWidth: true
    spacing: Style.spacing.md

    PanelSectionHeader {
      visible: group.title !== ""
      text: group.title
      Accessible.role: Accessible.Heading
      Accessible.name: group.title
    }

    Repeater {
      model: group.rows

      RowLayout {
        id: fact
        required property var modelData
        readonly property bool isTheme: modelData.label === "Theme"
        Layout.fillWidth: true
        spacing: Style.spacing.lg

        Text {
          Layout.preferredWidth: root.iconColumn
          Layout.alignment: fact.isTheme ? Qt.AlignVCenter : Qt.AlignTop
          horizontalAlignment: Text.AlignHCenter
          textFormat: Text.PlainText
          text: fact.modelData.icon
          color: Commons.Color.focus
          font.family: Icons.family
          font.pixelSize: Style.font.icon
          Accessible.ignored: true
        }
        Text {
          Layout.preferredWidth: root.labelColumn
          Layout.alignment: fact.isTheme ? Qt.AlignVCenter : Qt.AlignTop
          textFormat: Text.PlainText
          text: fact.modelData.label
          color: Commons.Color.focus
          font.family: Style.font.family
          font.pixelSize: Style.font.body
          elide: Text.ElideRight
        }
        Text {
          // Its own width beside the theme's button (cut short where the
          // line can't hold both), the rest of the line otherwise.
          Layout.fillWidth: true
          Layout.maximumWidth: fact.isTheme ? Math.ceil(implicitWidth) + 1 : Number.POSITIVE_INFINITY
          Layout.alignment: fact.isTheme ? Qt.AlignVCenter : Qt.AlignTop
          textFormat: Text.PlainText
          text: fact.modelData.value
          color: Commons.Color.foreground
          font.family: Style.font.family
          font.pixelSize: Style.font.body
          font.features: { "tnum": 1 }
          wrapMode: fact.isTheme ? Text.NoWrap : Text.Wrap
          elide: fact.isTheme ? Text.ElideRight : Text.ElideNone
          Accessible.name: fact.modelData.label + ": " + fact.modelData.value
        }
        // The theme picker, as Settings › Appearance opens it.
        Button {
          id: changeTheme
          visible: fact.isTheme
          focusable: true
          bordered: true
          text: Commons.I18n.t("appearance.change")
          accessibleName: Commons.I18n.t("appearance.changeTheme")
          onClicked: Quickshell.execDetached(["karchy-shell", "shell", "summon", "karchy.image-picker", "{\"source\":\"themes\"}"])
        }
        Item { visible: fact.isTheme; Layout.fillWidth: true; implicitHeight: 1 }
      }
    }
  }

  PageHeader {
    title: Commons.I18n.t("about.title")
    explanation: Commons.I18n.t("about.explanation")
    ConfigFileLink { closes: root.settings; file: ".config/hypr/hyprland.lua" }
    Button {
      focusable: true
      bordered: true
      enabled: root.model.groups.length > 0
      iconText: Icons.glyph("copy")
      text: root.copied ? Commons.I18n.t("ssh.copied") : Commons.I18n.t("network.copy")
      accessibleName: Commons.I18n.t("about.copyList")
      onClicked: root.copy()
    }
  }

  InlineMessage {
    Layout.fillWidth: true
    kind: "error"
    text: root.failed ? Commons.I18n.t("about.readFailed") : ""
    actionText: Commons.I18n.t("printers.tryAgain")
    onAction: root.refresh()
  }

  GridLayout {
    Layout.fillWidth: true
    columns: root.wide ? 2 : 1
    columnSpacing: Style.size(36)
    rowSpacing: Style.spacing.huge

    // karchy's mark in its two colors (D-213), as fastfetch draws it.
    KarchyMark {
      Layout.alignment: root.wide ? Qt.AlignTop : Qt.AlignHCenter
      Layout.preferredWidth: size
      Layout.preferredHeight: size
      size: root.wide ? Style.size(124) : Style.size(68)
      Accessible.ignored: true
    }

    ColumnLayout {
      Layout.fillWidth: true
      Layout.alignment: Qt.AlignTop
      spacing: Style.spacing.huge

      // The name, and the button that changes it (Windows' System › About);
      // the button goes under the name where both don't fit on a line.
      Flow {
        Layout.fillWidth: true
        spacing: Style.spacing.xxl

        Text {
          width: Math.min(Math.ceil(implicitWidth) + 1, parent.width)
          height: Math.max(implicitHeight, renameButton.height)
          verticalAlignment: Text.AlignVCenter
          textFormat: Text.PlainText
          text: root.computerName
          color: Commons.Color.focus
          font.family: Style.font.family
          font.pixelSize: Style.font.heading
          font.bold: true
          elide: Text.ElideRight
          Accessible.name: Commons.I18n.t("about.deviceName").arg(text)
        }
        Button {
          id: renameButton
          focusable: true
          bordered: true
          enabled: !root.renaming && root.computerName !== ""
          text: Commons.I18n.t("about.rename")
          onClicked: root.startRenaming()
        }
      }

      Section {
        visible: root.renaming
        Layout.topMargin: 0
        title: Commons.I18n.t("about.rename")
        contentSpacing: Style.spacing.xxl

        GridLayout {
          Layout.fillWidth: true
          columns: 1
          rowSpacing: Style.spacing.md

          SettingsLabel { text: Commons.I18n.t("about.newName"); Layout.minimumHeight: 0 }
          TextField {
            id: newName
            Layout.fillWidth: true
            Layout.maximumWidth: Style.size(460)
            Accessible.name: Commons.I18n.t("about.newNameName")
            enabled: !renameAct.running
            onTextEdited: { root.nameError = ""; root.renameFailure = "" }
            onAccepted: root.rename()
          }
          Note {
            text: Commons.I18n.t("about.nameRules")
          }
          FieldError { text: root.nameError }
        }

        InlineMessage {
          Layout.fillWidth: true
          kind: "error"
          text: root.renameFailure
        }

        RowLayout {
          spacing: Style.spacing.controlGap
          Button {
            focusable: true
            variant: "primary"
            text: Commons.I18n.t("about.renameButton")
            busy: renameAct.running
            onClicked: root.rename()
          }
          Button {
            focusable: true
            bordered: true
            text: Commons.I18n.t("common.cancel")
            enabled: !renameAct.running
            onClicked: root.stopRenaming()
          }
        }

        PanelSeparator { Layout.fillWidth: true; Layout.topMargin: Style.spacing.md }
      }

      Repeater {
        model: root.model.groups
        Group {
          required property var modelData
          title: modelData.title
          rows: modelData.rows
        }
      }

      // The theme's colors, under its name: fastfetch's last line.
      Row {
        visible: About.row(root.model, "Theme") !== null
        // Under the theme's name, or under its label where the line is too
        // short for that (a narrow window with large text), so the row
        // never pushes the page wider.
        readonly property real full: root.iconColumn + root.labelColumn + Style.spacing.lg * 2
        Layout.leftMargin: root.width >= full + root.paletteNames.length * root.swatchWidth
          ? full : root.iconColumn + Style.spacing.lg
        Layout.topMargin: -Style.spacing.lg
        spacing: 0
        Accessible.ignored: true
        Repeater {
          model: root.paletteNames
          Rectangle {
            required property string modelData
            width: root.swatchWidth
            height: Style.size(14)
            color: Commons.Color.paletteValues[modelData] || Commons.Color.foreground
          }
        }
      }
    }
  }

  // Drawing on the processor: what it means, the likely cause and the fix.
  InlineMessage {
    Layout.fillWidth: true
    kind: "warning"
    text: root.renderer.software
      ? Commons.I18n.t("about.softwareRenderer").arg(root.renderer.reason).arg(root.renderer.fix)
      : ""
  }

  // The login warning can be turned back on after "Don't show again".
  SettingRow {
    visible: root.renderer.software === true || root.renderer.warn === false
    label: Commons.I18n.t("about.warnRenderer")
    checked: root.renderer.warn !== false
    onToggled: {
      warnProc.command = ["karchy-hw-renderer", checked ? "stop-warning" : "warn-again"]
      warnProc.running = true
    }
  }

  Section {
    // On one line where they fit, wrapping where the page is a narrow tile.
    Flow {
      Layout.fillWidth: true
      spacing: Style.spacing.md

      Button {
        focusable: true
        variant: "primary"
        text: Commons.I18n.t("about.updates")
        // The Updates window: what's waiting, Install, and the release channel.
        // It takes Settings' place: Settings steps aside, where it would float
        // in front of it or halve its tile.
        onClicked: {
          Quickshell.execDetached(["karchy-updates"])
          if (root.settings) root.settings.close()
        }
      }

      // This release's notes on GitHub; a nightly or a dev build has none.
      Button {
        visible: root.notesUrl !== ""
        focusable: true
        bordered: true
        text: Commons.I18n.t("about.releaseNotes")
        onClicked: Quickshell.execDetached(["xdg-open", root.notesUrl])
      }

      // The same list in the About window: fastfetch in a terminal.
      Button {
        focusable: true
        bordered: true
        text: Commons.I18n.t("about.openTerminal")
        accessibleName: Commons.I18n.t("about.openTerminalName")
        onClicked: Quickshell.execDetached(["karchy-launch-about"])
      }
    }
  }
}
