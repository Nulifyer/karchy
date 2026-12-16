import QtQuick
import QtQuick.Effects
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Model.js" as Model

// One agent screen as it happens: what it is over its picture, and once it has
// closed the last picture in grey with the reason.
//
// `karchy-agent-screen __watch` keeps a picture in its memory each time the
// screen changes and says its path, then waits for a line before the next. A still screen costs nothing, and a slow window gets
// fewer pictures, never a queue of old ones.
Item {
  id: view

  property var screenInfo: null
  readonly property string name: screenInfo ? String(screenInfo.name) : ""
  property double now: Date.now()
  property bool shown: false
  // Why the screen closed ({ reason, idle }), once it has.
  property var ending: null
  readonly property bool closed: ending !== null
  // The pictures stopped though the screen runs.
  property bool failed: false
  readonly property string endText: {
    if (failed) return Commons.I18n.t("agentScreens.cantShow")
    if (!ending) return ""
    switch (ending.reason) {
    case "idle": return Commons.I18n.tn("agentScreens.closedIdle", ending.idle).arg(Commons.I18n.formatNumber(ending.idle))
    case "limit": return Commons.I18n.t("agentScreens.closedLimit")
    case "panel": return Commons.I18n.t("agentScreens.closedByYou")
    case "crashed": return Commons.I18n.t("agentScreens.closedCrashed")
    }
    return Commons.I18n.t("agentScreens.closedByAgent")
  }

  function watch() {
    failed = false
    watcher.running = true
  }

  Component.onCompleted: watch()

  Process {
    id: watcher
    command: ["karchy-agent-screen", "__watch", view.name]
    stdinEnabled: true
    stdout: SplitParser { onRead: function(path) { picture.source = Util.fileUrl(path) } }
    onExited: ended.running = true
  }

  // Waits for the screen's closing note, which comes once every program on it
  // has stopped.
  Process {
    id: ended
    command: ["karchy-agent-screen", "__why", view.name]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var note = Model.parseNote(text)
        if (note) view.ending = note
        else view.failed = true
      }
    }
  }

  // The minutes change on the minute, so the clock wakes only then.
  Timer {
    id: minute
    running: !view.closed && label.closes > 0
    interval: Model.nextChange([label.closes], view.now)
    onTriggered: { view.now = Date.now(); restart() }
  }

  Item {
    id: header
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.top: parent.top
    height: Style.size(44)

    ScreenLabel {
      id: label
      anchors.fill: parent
      anchors.leftMargin: Style.spacing.xl
      anchors.rightMargin: Style.spacing.xl
      screenInfo: view.screenInfo
      now: view.now
      note: view.closed ? Commons.I18n.t("agentScreens.closed") : ""
      onClosesChanged: view.now = Date.now()
    }
    HoverHandler { id: pointer }
    PanelToolTip {
      visible: pointer.hovered && label.everything !== ""
      text: label.everything
    }
  }

  Item {
    id: stage
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.top: header.bottom
    anchors.bottom: parent.bottom
    Accessible.role: Accessible.Graphic
    Accessible.name: view.endText !== "" ? view.endText : label.spoken

    Image {
      id: picture
      anchors.fill: parent
      fillMode: Image.PreserveAspectFit
      asynchronous: true
      cache: false
      retainWhileLoading: true
      mipmap: true
      visible: view.shown
      opacity: view.endText !== "" ? 0.3 : 1
      onStatusChanged: {
        if (status === Image.Ready) view.shown = true
        if (status === Image.Ready || status === Image.Error) watcher.write("\n")
      }
      layer.enabled: view.endText !== ""
      layer.effect: MultiEffect { saturation: -1 }
    }

    // Where the picture ends, for an app of the window's own colour.
    Rectangle {
      visible: view.shown
      anchors.centerIn: picture
      width: Math.round(picture.paintedWidth)
      height: Math.round(picture.paintedHeight)
      color: "transparent"
      border.width: 1
      border.color: Qt.alpha(Commons.Color.foreground, 0.12)
    }

    Spinner {
      anchors.centerIn: parent
      visible: !view.shown && view.endText === ""
      size: Style.font.displayLarge
      color: label.dim
    }

    // On a surface of its own, since the picture behind it can be anything.
    BorderSurface {
      visible: view.endText !== ""
      anchors.centerIn: parent
      width: Math.min(Math.max(message.implicitWidth, retry.visible ? retry.implicitWidth : 0) + Style.spacing.panelPadding * 2, parent.width - Style.spacing.xl * 2)
      height: words.implicitHeight + Style.spacing.panelPadding * 2
      radius: Style.radius.surface
      color: Commons.Color.background
      borderSpec: Border.flat(Style.normalBorderColor, Style.border.control)

      Column {
        id: words
        anchors.centerIn: parent
        width: parent.width - Style.spacing.panelPadding * 2
        spacing: Style.spacing.lg

        Text {
          id: message
          width: parent.width
          horizontalAlignment: Text.AlignHCenter
          textFormat: Text.PlainText
          text: view.endText
          color: Commons.Color.foreground
          font.family: Style.font.family
          font.pixelSize: Style.font.body
          wrapMode: Text.Wrap
        }
        Button {
          id: retry
          visible: view.failed
          onVisibleChanged: if (visible) forceActiveFocus()
          anchors.horizontalCenter: parent.horizontalCenter
          text: Commons.I18n.t("agentScreens.tryAgain")
          bordered: true
          focusable: true
          onClicked: view.watch()
        }
      }
    }
  }
}
