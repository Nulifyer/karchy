import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "StorageModel.js" as Model

// "Restore points" on Settings › Storage (D-223), as Windows' System
// Protection has it: the restore points there are, newest first, and
// "Create restore point…", which asks for a description and makes one.
//
//   the list      `karchy-snapshot-list --json`: date, description and what
//                 it was taken for. The newest five, and the rest behind
//                 "Show all". Going back to one is done from the boot menu
//                 (Snapshots), which the page says; nothing here restores.
//   creating      the description is judged first without a password
//                 (`restore-point check`, the sentence it refuses with goes
//                 under the box), then `karchy-snapshot-create --json` asks
//                 for an administrator's password and makes it. A closed
//                 password prompt leaves the form as it was; a failure says
//                 why above it and keeps what was typed.
//
// Nothing is removed here: snapper keeps the newest few by itself.
ColumnLayout {
  id: root

  // The Storage page: `wide` and `nowMs`.
  property var page: null
  // The restore points, or null when this session may not list them.
  property var points: null
  property bool loaded: false
  // A restore point is being checked or made (the page is kept, D-192).
  readonly property bool running: checkProc.running || createProc.running

  // The form: shown, what the description was refused for, how the last
  // try went ({ kind, text }), and whether every restore point is listed.
  property bool formOpen: false
  property string refusal: ""
  property var note: null
  property bool showAll: false

  // KARCHY_RESTORE_POINT stands in for the helper, as karchy-snapshot-create
  // takes it (tools/shell-render).
  readonly property string helper: Quickshell.env("KARCHY_RESTORE_POINT") || "/usr/lib/karchy/restore-point"
  readonly property var rows: Model.restorePointRows(points, page ? page.nowMs : Date.now(), showAll, Commons.I18n.shortDate)
  readonly property int total: Array.isArray(points) ? points.length : 0
  readonly property bool wide: page ? page.wide : true

  function refresh() { listQuery.request() }

  function open() {
    root.note = null
    root.refusal = ""
    root.formOpen = true
    description.forceActiveFocus()
  }

  function close() {
    if (root.running) return
    root.formOpen = false
    root.refusal = ""
    description.text = ""
    openButton.forceActiveFocus()
  }

  function create() {
    var name = Model.restorePointName(description.text)
    if (root.running || name === "") return
    root.note = null
    root.refusal = ""
    checkProc.said = ""
    checkProc.command = [root.helper, "check", name]
    checkProc.running = true
  }

  Layout.fillWidth: true
  spacing: Style.spacing.xl
  Component.onCompleted: refresh()

  Process {
    id: listQuery
    property bool again: false
    function request() {
      if (running) again = true
      else running = true
    }
    command: ["karchy-snapshot-list", "--json"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: { root.points = Model.restorePoints(text); root.loaded = true }
    }
    onExited: if (again) { again = false; running = true }
  }

  // The exit and the end of stderr arrive in either order: the exit waits
  // for the text.
  Process {
    id: checkProc
    property string said: ""
    property int code: -1
    property int ends: 0
    function settle() {
      if (++ends < 2) return
      ends = 0
      var refusal = Model.restorePointRefusal(code, said)
      if (refusal !== "") {
        root.refusal = refusal
        description.forceActiveFocus()
        return
      }
      createProc.printed = ""
      createProc.said = ""
      createProc.command = ["karchy-snapshot-create", "--json", description.text]
      createProc.running = true
    }
    stderr: StdioCollector {
      waitForEnd: true
      onStreamFinished: { checkProc.said = text; checkProc.settle() }
    }
    onExited: function(exitCode) { checkProc.code = exitCode; checkProc.settle() }
  }

  Process {
    id: createProc
    property string printed: ""
    property string said: ""
    property int code: -1
    property int ends: 0
    function settle() {
      if (++ends < 3) return
      ends = 0
      var outcome = Model.restorePointOutcome(code, printed, said)
      if (outcome.state === "created") {
        root.note = { kind: "info", text: outcome.text }
        root.formOpen = false
        description.text = ""
        openButton.forceActiveFocus()
        root.refresh()
      } else {
        if (outcome.state === "refused") root.refusal = outcome.text
        else if (outcome.state === "failed") root.note = { kind: "error", text: outcome.text }
        // What was typed stays, for another try.
        description.forceActiveFocus()
      }
    }
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: { createProc.printed = text; createProc.settle() }
    }
    stderr: StdioCollector {
      waitForEnd: true
      onStreamFinished: { createProc.said = text; createProc.settle() }
    }
    onExited: function(exitCode) { createProc.code = exitCode; createProc.settle() }
  }

  component Quiet: Text {
    textFormat: Text.PlainText
    color: Commons.Color.textSecondary
    font.family: Style.font.family
    font.pixelSize: Style.font.bodySmall
    font.features: { "tnum": 1 }
  }

  // The list: date, description, what it was taken for.
  ColumnLayout {
    visible: root.rows.length > 0
    Layout.fillWidth: true
    spacing: root.wide ? Style.spacing.md : Style.spacing.lg

    Repeater {
      model: root.rows
      delegate: GridLayout {
        id: pointRow
        required property var modelData
        Layout.fillWidth: true
        columns: root.wide ? 3 : 2
        columnSpacing: Style.spacing.xxl
        rowSpacing: Style.spacing.xxs
        Accessible.role: Accessible.ListItem
        Accessible.name: modelData.description + ", " + modelData.date + (modelData.kind !== "" ? ", " + modelData.kind : "")

        // Narrow, the description leads and the date and kind go under it.
        Quiet {
          visible: root.wide
          Layout.preferredWidth: Style.size(120)
          Layout.alignment: Qt.AlignTop
          text: pointRow.modelData.date
          font.pixelSize: Style.font.body
        }
        Text {
          Layout.fillWidth: true
          Layout.columnSpan: root.wide ? 1 : 2
          textFormat: Text.PlainText
          wrapMode: Text.Wrap
          text: pointRow.modelData.description
          color: Commons.Color.foreground
          font.family: Style.font.family
          font.pixelSize: Style.font.body
        }
        Quiet {
          visible: !root.wide
          Layout.fillWidth: true
          text: pointRow.modelData.date
        }
        Quiet {
          Layout.alignment: Qt.AlignTop | Qt.AlignRight
          text: pointRow.modelData.kind
          font.pixelSize: root.wide ? Style.font.body : Style.font.bodySmall
        }
      }
    }

    Button {
      visible: root.total > Model.restorePointsShown
      focusable: true
      leftAlign: true
      Layout.leftMargin: -horizontalPadding
      iconText: Icons.glyph(root.showAll ? "ui.chevron.down" : "ui.chevron.right")
      text: root.showAll ? Commons.I18n.t("storage.showFewer") : Commons.I18n.t("storage.showAllCount").arg(Commons.I18n.formatNumber(root.total))
      accessibleName: root.showAll ? Commons.I18n.t("storage.showNewest") : Commons.I18n.tn("storage.showAllPoints", root.total).arg(Commons.I18n.formatNumber(root.total))
      onClicked: root.showAll = !root.showAll
    }
  }

  Note {
    visible: root.loaded && Array.isArray(root.points) && root.total === 0
    text: Commons.I18n.t("storage.noRestorePoints")
  }

  // How the last one went, where the form was.
  InlineMessage {
    Layout.fillWidth: true
    kind: root.note ? root.note.kind : "info"
    text: root.note ? root.note.text : ""
    dismissible: true
    onDismissed: root.note = null
  }

  RowLayout {
    visible: !root.formOpen
    spacing: Style.spacing.md
    Button {
      id: openButton
      focusable: true
      bordered: true
      text: Commons.I18n.t("storage.createPointMore")
      onClicked: root.open()
    }
    Button {
      focusable: true
      bordered: true
      text: Commons.I18n.t("storage.updateHistory")
      accessibleName: Commons.I18n.t("storage.updateHistoryName")
      onClicked: Quickshell.execDetached(["karchy-updates", "history"])
    }
  }

  // The form, as Windows' "Create a restore point": a description, Create.
  ColumnLayout {
    visible: root.formOpen
    Layout.fillWidth: true
    Layout.topMargin: Style.spacing.md
    Layout.maximumWidth: Style.spacing.textMaxWidth
    spacing: Style.spacing.md

    Text {
      textFormat: Text.PlainText
      text: Commons.I18n.t("storage.createPoint")
      color: Commons.Color.foreground
      font.family: Style.font.family
      font.pixelSize: Style.font.body
      font.bold: true
    }
    GridLayout {
      Layout.fillWidth: true
      columns: root.wide ? 2 : 1
      columnSpacing: Style.spacing.xxl
      rowSpacing: Style.spacing.xs

      SettingsLabel { text: Commons.I18n.t("storage.description"); Layout.minimumHeight: root.wide ? Style.spacing.controlHeight : 0 }
      TextField {
        id: description
        Layout.fillWidth: true
        // Kept in focus while it is made, so the keyboard stays in the form.
        readOnly: root.running
        placeholderText: Commons.I18n.t("storage.descriptionPlaceholder")
        Accessible.name: Commons.I18n.t("storage.descriptionName")
        Accessible.description: hint.text
        onTextEdited: root.refusal = ""
        onAccepted: root.create()
        Keys.onEscapePressed: root.close()
      }
      Item { visible: root.wide; implicitWidth: 1; implicitHeight: 1 }
      Text {
        id: hint
        Layout.fillWidth: true
        textFormat: Text.PlainText
        wrapMode: Text.Wrap
        text: root.refusal !== "" ? root.refusal : Model.restorePointHint(description.text)
        color: root.refusal !== "" ? Commons.Color.status.error : Commons.Color.textSecondary
        font.family: Style.font.family
        font.pixelSize: root.refusal !== "" ? Style.font.body : Style.font.bodySmall
      }
    }
    RowLayout {
      Layout.fillWidth: true
      Layout.topMargin: Style.spacing.xs
      spacing: Style.spacing.md
      Button {
        focusable: true
        bordered: true
        variant: "primary"
        text: Commons.I18n.t("storage.create")
        accessibleName: Commons.I18n.t("storage.createName")
        enabled: Model.restorePointName(description.text) !== "" || busy
        busy: root.running
        onClicked: root.create()
      }
      Button {
        focusable: true
        bordered: true
        text: Commons.I18n.t("common.cancel")
        enabled: !root.running
        onClicked: root.close()
      }
      Quiet {
        Layout.fillWidth: true
        Layout.leftMargin: Style.spacing.md
        wrapMode: Text.Wrap
        text: checkProc.running ? Commons.I18n.t("storage.checkingDescription") : createProc.running ? Commons.I18n.t("storage.waitingAdmin") : ""
      }
    }
  }
}
