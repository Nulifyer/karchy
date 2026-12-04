import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons

// An item of a list that opens to show everything about it, as a row of
// Windows Settings with a chevron at its end: a saved network, an account.
// Closed it is one line, the item's name and how it stands; the page puts
// what it opens under it.
//
//   ExpanderRow {
//     name: "Home Wi-Fi"; detail: "Wi-Fi, connected, trusted"
//     leading: Text { text: Icons.glyph("net.wifi.4"); … }
//     open: root.open
//     onToggled: root.toggleRequested()
//   }
//   ColumnLayout { visible: root.open; … }
//
// It never opens itself: `toggled` asks, and the page sets `open`, so a list
// can keep one row open at a time. A click, Enter or Space asks; the
// keyboard follows a click to the row, as it does to a `Button`. `canOpen:
// false` is a row with nothing to open: no chevron, no Tab stop.
BorderSurface {
  id: root

  property string name: ""
  property string detail: ""
  property bool warning: false
  property bool open: false
  property bool canOpen: true
  property alias leading: row.leading

  signal toggled()

  function press() { if (root.canOpen) root.toggled() }

  readonly property bool hot: root.canOpen && mouse.containsMouse

  Layout.fillWidth: true
  implicitHeight: row.implicitHeight + Style.spacing.lg * 2
  radius: Style.radius.control
  activeFocusOnTab: root.canOpen
  color: Style.controlFill(activeFocus, hot, Commons.Color.foreground, Commons.Color.accent)
  borderSpec: Border.controlSpec(activeFocus || hot || root.open ? "hover-cursor" : "normal", Commons.Color.foreground, Commons.Color.accent)
  Keys.onReturnPressed: root.press()
  Keys.onEnterPressed: root.press()
  Keys.onSpacePressed: root.press()
  Accessible.role: root.canOpen ? Accessible.Button : Accessible.StaticText
  Accessible.name: root.name + (root.detail !== "" ? ", " + root.detail : "")
  Accessible.description: !root.canOpen ? "" : root.open ? Commons.I18n.t("common.close") : Commons.I18n.t("common.open")
  Accessible.onPressAction: root.press()

  FocusRing { shown: root.activeFocus }

  ItemRow {
    id: row
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.verticalCenter: parent.verticalCenter
    anchors.leftMargin: Style.spacing.rowPaddingX
    anchors.rightMargin: Style.spacing.rowPaddingX
    name: root.name
    detail: root.detail
    warning: root.warning

    Text {
      visible: root.canOpen
      textFormat: Text.PlainText
      text: Icons.glyph(root.open ? "ui.chevron.up" : "ui.chevron.down")
      color: Commons.Color.textSecondary
      font.family: Icons.family
      font.pixelSize: Style.font.icon
      Accessible.ignored: true
    }
  }

  MouseArea {
    id: mouse
    anchors.fill: parent
    enabled: root.canOpen
    hoverEnabled: true
    cursorShape: Qt.PointingHandCursor
    onClicked: { root.forceActiveFocus(Qt.MouseFocusReason); root.press() }
  }
}
