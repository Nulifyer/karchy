import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Model.js" as Model

// One agent's screen in the panel: the app used last there, how many more are
// open, the project and the chat it belongs to, the minutes until it closes
// by itself, and Close. Pointing at it says the chat, the folder and the apps
// in full.
//
// Its apps and time come from the screen's own state.json, which the keeper
// writes when a window opens or closes and after each command, so nothing
// asks for them.
CursorSurface {
  id: row

  // One entry of `karchy-agent-screen list --all --json`.
  property var screenInfo: null
  property double now: 0
  property bool closing: false
  property bool failed: false
  property bool closeHasCursor: false
  property color surface: Commons.Color.popups.background
  property string fontFamily: Style.font.family

  signal closeRequested()
  signal pointerEntered()
  signal closeHovered()

  property var told: null
  readonly property double closes: told ? told.closes : 0
  readonly property var apps: Model.apps(told)
  readonly property var appNames: {
    var revision = DesktopEntries.applications.values.length
    return apps.map(function(app) {
      var entry = DesktopEntries.heuristicLookup(app)
      return entry && entry.name ? String(entry.name) : Model.plainName(app)
    })
  }
  readonly property string iconSource: {
    var revision = DesktopEntries.applications.values.length
    if (apps.length === 0) return ""
    var entry = DesktopEntries.heuristicLookup(apps[0])
    var name = entry && entry.icon ? String(entry.icon) : ""
    if (name.charAt(0) === "/") return Util.fileUrl(name)
    return (name !== "" ? Quickshell.iconPath(name, true) : "") || Quickshell.iconPath(apps[0], true)
  }
  readonly property string appText: appNames.length > 0 ? appNames[0] : Commons.I18n.t("agentScreens.noApp")
  readonly property string project: screenInfo && screenInfo.project ? String(screenInfo.project) : ""
  readonly property string chat: screenInfo && screenInfo.chatTitle ? String(screenInfo.chatTitle) : ""
  readonly property int minutes: closes > 0 ? Model.minutesLeft(closes, now) : 0
  readonly property string timeText: failed ? Commons.I18n.t("agentScreens.couldntClose")
    : minutes > 0 ? Commons.I18n.tn("agentScreens.minutes", minutes).arg(Commons.I18n.formatNumber(minutes)) : ""
  readonly property color shownSurface: Qt.tint(surface, color)
  readonly property color dim: Commons.Color.secondaryText(foreground, shownSurface)
  readonly property string everything: [
      chat,
      Model.shortPath(screenInfo ? screenInfo.folder : "", Quickshell.env("HOME")),
      appNames.length > 1 ? Commons.I18n.t("agentScreens.open").arg(appNames.join(", ")) : ""
    ].filter(function(line) { return line !== "" }).join("\n")

  foreground: Commons.Color.popups.text
  implicitHeight: Math.max(name.implicitHeight, close.implicitHeight) + Style.spacing.rowPaddingX
  implicitWidth: Style.spacing.rowWidth

  Accessible.role: Accessible.ListItem
  Accessible.name: [appText, project, chat, timeText].filter(function(t) { return t !== "" }).join(", ")

  FileView {
    path: row.screenInfo ? Quickshell.env("XDG_RUNTIME_DIR") + "/karchy-agent-screen/" + row.screenInfo.name + "/state.json" : ""
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: {
      var state = Model.parseState(text())
      if (state) row.told = state
    }
  }

  MouseArea {
    id: mouse
    anchors.fill: parent
    hoverEnabled: true
    acceptedButtons: Qt.NoButton
    onEntered: row.pointerEntered()
    onPositionChanged: InputMode.pointerMoved()
  }

  PanelToolTip {
    visible: mouse.containsMouse && row.hasCursor && !close.hot && row.everything !== ""
    text: row.everything
    fontFamily: row.fontFamily
  }

  Item {
    id: icon
    width: Style.font.icon
    height: width
    anchors.left: parent.left
    anchors.leftMargin: Style.spacing.xl
    anchors.verticalCenter: parent.verticalCenter

    Image {
      id: picture
      anchors.fill: parent
      visible: status === Image.Ready
      source: row.iconSource
      sourceSize.width: width * Screen.devicePixelRatio
      sourceSize.height: height * Screen.devicePixelRatio
      fillMode: Image.PreserveAspectFit
      asynchronous: true
    }
    Text {
      anchors.centerIn: parent
      visible: !picture.visible
      textFormat: Text.PlainText
      text: Icons.glyph("agent-screens")
      color: row.apps.length > 0 ? row.foreground : row.dim
      font.family: Icons.family
      font.pixelSize: Style.font.icon
    }
  }

  // App, +1, project and chat share the line. The app is what tells screens
  // apart and gives way last; the chat takes what is left.
  Item {
    id: words
    anchors.left: icon.right
    anchors.leftMargin: Style.spacing.lg
    anchors.right: time.left
    anchors.rightMargin: Style.spacing.lg
    anchors.top: parent.top
    anchors.bottom: parent.bottom
    readonly property real gap: Style.spacing.xl

    Text {
      id: name
      anchors.verticalCenter: parent.verticalCenter
      width: Math.min(implicitWidth, parent.width * 0.46)
      textFormat: Text.PlainText
      text: row.appText
      color: row.apps.length > 0 ? row.foreground : row.dim
      font.family: row.fontFamily
      font.pixelSize: Style.font.body
      elide: Text.ElideRight
    }
    Text {
      id: more
      anchors.baseline: name.baseline
      anchors.left: name.right
      anchors.leftMargin: text !== "" ? Style.spacing.xs : 0
      textFormat: Text.PlainText
      text: row.apps.length > 1 ? "+" + Commons.I18n.formatNumber(row.apps.length - 1) : ""
      color: row.dim
      font.family: row.fontFamily
      font.pixelSize: Style.font.body
    }
    Text {
      id: projectText
      anchors.baseline: name.baseline
      anchors.left: more.right
      anchors.leftMargin: text !== "" ? words.gap : 0
      width: Math.min(implicitWidth, parent.width * 0.34)
      textFormat: Text.PlainText
      text: row.project
      color: row.foreground
      font.family: row.fontFamily
      font.pixelSize: Style.font.caption
      elide: Text.ElideRight
    }
    Text {
      anchors.baseline: name.baseline
      anchors.left: projectText.right
      anchors.leftMargin: words.gap
      anchors.right: parent.right
      visible: row.chat !== "" && width > Style.size(24)
      textFormat: Text.PlainText
      text: row.chat
      color: row.dim
      font.family: row.fontFamily
      font.pixelSize: Style.font.caption
      elide: Text.ElideRight
    }
  }

  Text {
    id: time
    anchors.right: close.left
    anchors.rightMargin: Style.spacing.sm
    anchors.baseline: words.top
    anchors.baselineOffset: name.y + name.baselineOffset
    horizontalAlignment: Text.AlignRight
    textFormat: Text.PlainText
    text: row.timeText
    color: Commons.Color.ensureContrastLightness(
      row.failed ? Commons.Color.status.error
      : row.minutes > 0 && Model.closesSoon(row.minutes) ? Commons.Color.status.warning : row.dim,
      [row.shownSurface], Commons.Color.textContrast)
    font.family: row.fontFamily
    font.pixelSize: Style.font.caption
    font.features: { "tnum": 1 }
  }

  PanelActionButton {
    id: close
    property bool hot: false
    anchors.right: parent.right
    anchors.rightMargin: Style.spacing.md
    anchors.verticalCenter: parent.verticalCenter
    iconText: Icons.glyph("ui.close")
    tooltipText: Commons.I18n.t("common.close")
    foreground: row.foreground
    hoverColor: Commons.Color.status.error
    fontFamily: row.fontFamily
    busy: row.closing
    hasCursor: row.closeHasCursor
    onHovered: function(h) { hot = h; if (h) row.closeHovered() }
    onClicked: row.closeRequested()
  }
}
