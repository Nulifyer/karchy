import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import "Model.js" as Model

// What one agent screen is, on one line: the app used last there, how many
// more are open, the project and the chat it belongs to, and at the end the
// minutes until it closes by itself. The panel's rows and the live view's
// header show it.
//
// The apps and the time come from the screen's own state.json, which the
// keeper writes when a window opens or closes and after each command, so
// nothing asks for them.
Item {
  id: label

  // One entry of `karchy-agent-screen list --all --json`.
  property var screenInfo: null
  property double now: 0
  // Said in place of the minutes ("Closed", "Couldn't close").
  property string note: ""
  property bool noteIsError: false
  property color foreground: Commons.Color.foreground
  property color surface: Commons.Color.background
  property string fontFamily: Style.font.family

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
  readonly property string timeText: note !== "" ? note
    : minutes > 0 ? Commons.I18n.tn("agentScreens.minutes", minutes).arg(Commons.I18n.formatNumber(minutes)) : ""
  readonly property color dim: Commons.Color.secondaryText(foreground, surface)
  // The line as a screen reader says it, and all of it for a tooltip.
  readonly property string spoken: [appText, project, chat, timeText].filter(function(t) { return t !== "" }).join(", ")
  readonly property string everything: [
      chat,
      Model.shortPath(screenInfo ? screenInfo.folder : "", Quickshell.env("HOME")),
      appNames.length > 1 ? Commons.I18n.t("agentScreens.open").arg(appNames.join(", ")) : ""
    ].filter(function(line) { return line !== "" }).join("\n")

  implicitHeight: name.implicitHeight

  FileView {
    path: label.screenInfo ? Quickshell.env("XDG_RUNTIME_DIR") + "/karchy-agent-screen/" + label.screenInfo.name + "/state.json" : ""
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: {
      var state = Model.parseState(text())
      if (state) label.told = state
    }
  }

  Item {
    id: icon
    width: Style.font.icon
    height: width
    anchors.left: parent.left
    anchors.verticalCenter: parent.verticalCenter

    Image {
      id: picture
      anchors.fill: parent
      visible: status === Image.Ready
      source: label.iconSource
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
      color: label.apps.length > 0 ? label.foreground : label.dim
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
      text: label.appText
      color: label.apps.length > 0 ? label.foreground : label.dim
      font.family: label.fontFamily
      font.pixelSize: Style.font.body
      elide: Text.ElideRight
    }
    Text {
      id: more
      anchors.baseline: name.baseline
      anchors.left: name.right
      anchors.leftMargin: text !== "" ? Style.spacing.xs : 0
      textFormat: Text.PlainText
      text: label.apps.length > 1 ? "+" + Commons.I18n.formatNumber(label.apps.length - 1) : ""
      color: label.dim
      font.family: label.fontFamily
      font.pixelSize: Style.font.body
    }
    Text {
      id: projectText
      anchors.baseline: name.baseline
      anchors.left: more.right
      anchors.leftMargin: text !== "" ? words.gap : 0
      width: Math.min(implicitWidth, parent.width * 0.34)
      textFormat: Text.PlainText
      text: label.project
      color: label.foreground
      font.family: label.fontFamily
      font.pixelSize: Style.font.caption
      elide: Text.ElideRight
    }
    Text {
      anchors.baseline: name.baseline
      anchors.left: projectText.right
      anchors.leftMargin: words.gap
      anchors.right: parent.right
      visible: label.chat !== "" && width > Style.size(24)
      textFormat: Text.PlainText
      text: label.chat
      color: label.dim
      font.family: label.fontFamily
      font.pixelSize: Style.font.caption
      elide: Text.ElideRight
    }
  }

  Text {
    id: time
    anchors.right: parent.right
    anchors.baseline: words.top
    anchors.baselineOffset: name.y + name.baselineOffset
    horizontalAlignment: Text.AlignRight
    textFormat: Text.PlainText
    text: label.timeText
    color: Commons.Color.ensureContrastLightness(
      label.note !== "" ? (label.noteIsError ? Commons.Color.status.error : label.dim)
      : label.minutes > 0 && Model.closesSoon(label.minutes) ? Commons.Color.status.warning : label.dim,
      [label.surface], Commons.Color.textContrast)
    font.family: label.fontFamily
    font.pixelSize: Style.font.caption
    font.features: { "tnum": 1 }
  }
}
