import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// The head of an opened group in the notifications panel: the app's badge
// and name and how many it holds. A click, or the chevron, closes the group
// back to a stack. The notifications under it carry no badge of their own.
CursorSurface {
  id: head

  property var entry: null          // the group's newest, for the badge
  property var library: null        // the shell's app library, for the badge
  property string label: ""
  property bool system: false
  property int count: 0
  property color surface: Commons.Color.popups.background
  property string fontFamily: Style.font.family

  signal pointerEntered()
  signal triggered()

  readonly property string appName: system ? I18n.t("notifications.system") : label
  readonly property color dim: Commons.Color.secondaryText(foreground, surface)

  foreground: Commons.Color.popups.text
  implicitWidth: Style.spacing.rowWidth
  implicitHeight: badge.height + Style.spacing.md * 2
  color: hasCursor ? fill : Util.alpha(foreground, Style.opacity.faint)

  Accessible.role: Accessible.Button
  Accessible.name: appName + ", " + I18n.formatNumber(count) + ", " + I18n.t("notifications.showLess")
  Accessible.onPressAction: head.triggered()

  MouseArea {
    anchors.fill: parent
    hoverEnabled: true
    cursorShape: Qt.PointingHandCursor
    onEntered: head.pointerEntered()
    onPositionChanged: InputMode.pointerMoved()
    onClicked: head.triggered()
  }

  AppBadge {
    id: badge
    anchors.left: parent.left
    anchors.leftMargin: Style.spacing.lg
    anchors.verticalCenter: parent.verticalCenter
    row: head.entry || ({})
    label: head.system ? "" : head.label
    foreground: head.foreground
    library: head.library
  }

  Text {
    anchors.left: badge.right
    anchors.leftMargin: Style.spacing.lg
    anchors.right: tail.left
    anchors.rightMargin: Style.spacing.md
    anchors.verticalCenter: parent.verticalCenter
    textFormat: Text.PlainText
    text: head.appName
    color: head.dim
    font.family: head.fontFamily
    font.pixelSize: Style.font.caption
    elide: Text.ElideRight
  }

  // The count and the chevron stand where a notification's do, a button's
  // width in from the edge, so the chevrons make one column.
  Row {
    id: tail
    anchors.right: parent.right
    anchors.rightMargin: Style.spacing.sm + chevron.width + spacing
    anchors.verticalCenter: parent.verticalCenter
    spacing: Style.spacing.xxs

    Rectangle {
      anchors.verticalCenter: parent.verticalCenter
      width: Math.max(height, countText.implicitWidth + Style.spacing.md * 2)
      height: countText.implicitHeight + Style.spacing.xxs * 2
      radius: Style.cornerRadius > 0 ? height / 2 : 0
      color: Util.alpha(head.foreground, Style.opacity.line)

      Text {
        id: countText
        anchors.centerIn: parent
        textFormat: Text.PlainText
        text: I18n.formatNumber(head.count)
        color: head.foreground
        font.family: head.fontFamily
        font.pixelSize: Style.font.caption
        font.bold: true
        font.features: { "tnum": 1 }
      }
    }

    PanelActionButton {
      id: chevron
      anchors.verticalCenter: parent.verticalCenter
      iconText: Icons.glyph("ui.chevron.up")
      tooltipText: I18n.t("notifications.showLess")
      foreground: head.dim
      hoverColor: head.foreground
      fontFamily: head.fontFamily
      onClicked: head.triggered()
    }
  }
}
