import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import Karchy.Files
import "Model.js" as Model

// Properties (Alt+Enter): what a file is, where, how big, its dates, what
// opens it (with Change…, the Open with list), and who may open, change or
// run it. A folder's size and what it contains are counted as the dialog
// shows, off the GUI thread; several items show their total. Windows'
// General tab, with Linux's owner, group and others in place of its
// Security tab, worded as GNOME Files words them.
FilesDialog {
  id: root

  property var locations: []
  property var info: ({})
  property var totals: null
  property int measuring: -1
  property string error: ""
  property double nowMs: Date.now()
  readonly property bool many: root.locations.length > 1
  readonly property bool hasMode: !root.many && root.info.mode !== undefined && !root.info.isLink
  readonly property var opener: !root.many && !root.info.isDir && root.info.mime ? Apps.defaultFor(root.info.mime) : ({})

  signal changeApp(var file)

  initialFocus: closeButton

  // The facts are read off the shell's thread (a file on a share can be
  // slow to answer): the dialog opens at once with the name, and fills in.
  property int reading: -1
  property int changing: -1
  function show(locations) {
    root.locations = locations
    root.info = locations.length === 1 ? ({ name: FileOps.nameOf(locations[0]), location: locations[0] }) : ({})
    root.error = ""
    root.totals = null
    root.nowMs = Date.now()
    if (root.measuring >= 0) FileInfo.stop(root.measuring)
    root.measuring = locations.length > 1 ? FileInfo.measure(locations) : -1
    root.reading = locations.length === 1 ? FileInfo.read(locations[0]) : -1
    root.opened = true
  }
  function hide() {
    if (root.measuring >= 0) FileInfo.stop(root.measuring)
    root.measuring = -1
    root.opened = false
  }
  function setAccess(shift, access) {
    const next = Model.withAccess(root.info.mode, shift, access, root.info.isDir)
    root.apply(next)
  }
  function apply(mode) {
    root.changing = FileInfo.setMode(root.info.path, mode)
  }
  function when(ms) {
    if (!(ms > 0)) return ""
    const d = new Date(ms)
    return I18n.t("common.dateTime").arg(I18n.longDate(d)).arg(Qt.formatTime(d, "HH:mm"))
  }

  Connections {
    target: FileInfo
    function onReadDone(id, info) {
      if (id !== root.reading) return
      root.reading = -1
      // An error keeps the name the dialog opened with, for its title.
      root.info = info.error ? Object.assign({ name: root.info.name }, info) : info
      // A folder's contents are counted once it is known to be one.
      if (info.isDir && root.measuring < 0 && root.opened) root.measuring = FileInfo.measure(root.locations)
    }
    function onModeSet(id, error) {
      if (id !== root.changing) return
      root.changing = -1
      root.error = error
      root.reading = FileInfo.read(root.locations[0])
    }
    function onMeasured(id, bytes, files, folders, done, unreadable) {
      if (id !== root.measuring) return
      root.totals = { bytes: bytes, files: files, folders: folders, done: done, unreadable: unreadable }
      if (done) root.measuring = -1
    }
  }

  title: root.many ? Model.countText(root.locations.length) : (root.info.name || "")
  message: root.info.error || ""
  onEscaped: root.hide()

  KeyValueGrid {
    Layout.fillWidth: true
    surface: Commons.Color.popups.background
    foreground: Commons.Color.popups.text
    wrapValues: true
    rows: {
      // Until the facts come (a share can be slow), say so rather than show
      // a size of nothing.
      if (root.reading >= 0) return [{ label: Commons.I18n.t("common.details"), value: Commons.I18n.t("files.reading") }]
      // Gone, or unreadable: the message says so, and nothing else is known.
      if (root.info.error) return []
      const i = root.info, t = root.totals
      const size = Model.totalsText(root.many || i.isDir, i.size, t)
      const out = []
      if (!root.many) out.push({ label: Commons.I18n.t("files.colType"), value: Model.typeLine(i, Apps.describe(i.mime || "")) })
      out.push({ label: Commons.I18n.t("files.location"), value: root.many ? FileOps.parentOf(root.locations[0]) : (i.folder || i.location) })
      if (!root.many && i.isLink) out.push({ label: Commons.I18n.t("files.pointsTo"), value: i.broken ? Commons.I18n.t("files.missingTarget").arg(i.target) : i.target })
      out.push({ label: Commons.I18n.t("files.colSize"), value: size })
      if (root.many || i.isDir) out.push({ label: Commons.I18n.t("files.containsLabel"), value: Model.containsText(t) })
      if (!root.many) {
        if (i.created > 0) out.push({ label: Commons.I18n.t("files.created"), value: root.when(i.created) })
        out.push({ label: Commons.I18n.t("files.modified"), value: root.when(i.modified) })
        if (i.accessed > 0) out.push({ label: Commons.I18n.t("files.accessed"), value: root.when(i.accessed) })
      }
      return out
    }
  }

  // What opens it, and Change… to choose another.
  RowLayout {
    // A program runs itself: nothing opens it.
    visible: !root.many && !root.info.isDir && root.info.mime !== undefined
      && Model.openAction({ mime: root.info.mime, executable: true }) !== "run"
    Layout.fillWidth: true
    spacing: Style.spacing.lg
    Text {
      Layout.fillWidth: true
      textFormat: Text.PlainText
      text: root.opener.name ? Commons.I18n.t("files.opensWith").arg(root.opener.name) : Commons.I18n.t("files.opensWithNone")
      color: Commons.Color.popups.text
      font.family: Style.font.family
      font.pixelSize: Style.font.body
      elide: Text.ElideRight
    }
    Button {
      text: Commons.I18n.t("files.change")
      focusable: true
      bordered: true
      onClicked: root.changeApp({ name: root.info.name, path: root.info.path, location: root.info.location,
        mime: root.info.mime, typeName: Apps.describe(root.info.mime) })
    }
  }

  // Who may open, change or run it.
  ColumnLayout {
    visible: root.hasMode
    Layout.fillWidth: true
    spacing: Style.spacing.sm

    Text {
      Layout.topMargin: Style.spacing.sm
      textFormat: Text.PlainText
      text: Commons.I18n.t("files.permissions")
      color: Commons.Color.popups.text
      font.family: Style.font.family
      font.pixelSize: Style.font.body
      font.bold: true
    }
    Text {
      visible: !root.info.mine
      Layout.fillWidth: true
      textFormat: Text.PlainText
      wrapMode: Text.Wrap
      text: Commons.I18n.t("files.onlyOwner").arg(root.info.owner)
      color: Commons.Color.textSecondary
      font.family: Style.font.family
      font.pixelSize: Style.font.bodySmall
    }
    Repeater {
      model: [
        { label: root.info.mine ? Commons.I18n.t("files.you") : Commons.I18n.t("files.owner").arg(root.info.owner || ""), shift: 6 },
        { label: Commons.I18n.t("files.group").arg(root.info.group || ""), shift: 3 },
        { label: Commons.I18n.t("files.everyoneElse"), shift: 0 }
      ]
      delegate: RowLayout {
        required property var modelData
        Layout.fillWidth: true
        spacing: Style.spacing.lg
        Text {
          Layout.fillWidth: true
          textFormat: Text.PlainText
          text: modelData.label
          color: Commons.Color.popups.text
          font.family: Style.font.family
          font.pixelSize: Style.font.body
          elide: Text.ElideRight
        }
        Dropdown {
          Layout.preferredWidth: Style.size(200)
          enabled: root.info.mine === true
          value: Model.accessOf(root.info.mode || 0, modelData.shift)
          options: Model.accessOptions(root.info.isDir === true)
          onChanged: function(value) { root.setAccess(modelData.shift, value) }
        }
      }
    }
    CheckBox {
      visible: !root.info.isDir
      enabled: root.info.mine === true
      text: Commons.I18n.t("files.allowRun")
      checked: root.info.executable === true
      onToggled: root.apply(Model.withRun(root.info.mode, !checked))
    }
    Text {
      visible: root.error !== ""
      Layout.fillWidth: true
      wrapMode: Text.Wrap
      textFormat: Text.PlainText
      text: root.error
      color: Commons.Color.status.error
      font.family: Style.font.family
      font.pixelSize: Style.font.bodySmall
    }
  }

  buttons: [
    Button { id: closeButton; text: Commons.I18n.t("common.close"); variant: "primary"; focusable: true; onClicked: root.hide() }
  ]
}
