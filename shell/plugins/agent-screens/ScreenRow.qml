import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// One agent's screen in the panel: what it is (ScreenLabel) and Close. A
// click opens the live view. Pointing at it says the chat, the folder and
// the apps in full.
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
  readonly property double closes: label.closes

  signal openRequested()
  signal closeRequested()
  signal pointerEntered()
  signal closeHovered()

  foreground: Commons.Color.popups.text
  implicitHeight: Math.max(label.implicitHeight, close.implicitHeight) + Style.spacing.rowPaddingX
  implicitWidth: Style.spacing.rowWidth

  Accessible.role: Accessible.ListItem
  Accessible.name: label.spoken
  Accessible.onPressAction: row.openRequested()

  MouseArea {
    id: mouse
    anchors.fill: parent
    hoverEnabled: true
    cursorShape: Qt.PointingHandCursor
    onEntered: row.pointerEntered()
    onPositionChanged: InputMode.pointerMoved()
    onClicked: row.openRequested()
  }

  PanelToolTip {
    visible: mouse.containsMouse && row.hasCursor && !close.hot && label.everything !== ""
    text: label.everything
    fontFamily: row.fontFamily
  }

  ScreenLabel {
    id: label
    anchors.left: parent.left
    anchors.leftMargin: Style.spacing.xl
    anchors.right: close.left
    anchors.rightMargin: Style.spacing.sm
    anchors.top: parent.top
    anchors.bottom: parent.bottom
    screenInfo: row.screenInfo
    now: row.now
    note: row.failed ? Commons.I18n.t("agentScreens.couldntClose") : ""
    noteIsError: row.failed
    foreground: row.foreground
    surface: Qt.tint(row.surface, row.color)
    fontFamily: row.fontFamily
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
