import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Model.js" as Model

// One VM, as the bar panel lists it and the window's sidebar does: its system
// icon, its name, the status line in its status color (Model.statusRole),
// and the run switch (with "Show its screen" beside it while it runs, where
// `showOpen`). While something is under way the line says it ("Cloning…
// 0:12"): a start or a stop shows its spinner on the switch's knob, any
// other action before the words, and the switch waits meanwhile.
//
// The row paints, the host decides: `hasCursor` (keyboard or pointer),
// `current` (the VM the window shows) and `actionCursor` (which trailing
// control the panel's h/l cursor is on: 0 the first shown, 1 the next) come
// from the host, and clicks come back as signals.
CursorSurface {
  id: row

  property var vm: null
  // Its entry of `karchy-vm stats` while the host streams it.
  property var usage: undefined
  // What is under way on it (Model.activity), or null, and the time now
  // (ms) for how long it has taken.
  property var activity: null
  property double now: 0
  property bool showOpen: true
  // The state alone, for a list beside the VM's page (the window's
  // sidebar), where the page shows its use and size.
  property bool brief: false
  property int actionCursor: -1
  property color surface: Commons.Color.popups.background
  property string fontFamily: Style.font.family

  signal clicked()
  signal powerToggled()
  signal openRequested()
  signal pointerEntered()
  signal actionHovered(int index)
  // The right button, for a host with a menu.
  signal menuRequested(real x, real y)

  readonly property bool isRunning: Model.isRunning(vm)
  readonly property bool openShown: showOpen && !!vm && vm.state === "running"
  readonly property string role: Model.statusRole(vm, activity)
  readonly property string statusText: !vm ? ""
    : brief ? Model.stateText(vm, activity, 0)
    : Model.statusLine(vm, usage, activity, now)
  // Readable on the row as it is drawn (selected, under the cursor), not
  // only on the bare surface: the error red on a selected row under the
  // pointer is under 4.5:1 otherwise.
  readonly property color shownSurface: Qt.tint(surface, color)
  readonly property color statusColor: Commons.Color.ensureContrastLightness(
    role === "success" ? Commons.Color.status.success
    : role === "warning" ? Commons.Color.status.warning
    : role === "error" ? Commons.Color.status.error
    : Commons.Color.secondaryText(foreground, shownSurface),
    [shownSurface], Commons.Color.textContrast)
  readonly property bool switchBusy: Model.switchBusy(activity)
  readonly property bool lineBusy: !!Model.shown(activity) && !switchBusy

  foreground: Commons.Color.popups.text
  implicitHeight: content.implicitHeight + Style.spacing.rowPaddingX
  implicitWidth: Style.spacing.rowWidth

  Accessible.role: Accessible.ListItem
  Accessible.name: vm ? vm.name + ", " + statusText : ""

  // The pointer is over the row (a window highlights hover from this; a panel
  // moves its cursor on pointerEntered instead).
  readonly property bool pointerOver: rowMouse.containsMouse

  MouseArea {
    id: rowMouse
    anchors.fill: parent
    hoverEnabled: true
    cursorShape: Qt.PointingHandCursor
    onEntered: row.pointerEntered()
    onPositionChanged: function(mouse) { InputMode.pointerAt(rowMouse.mapToItem(null, mouse.x, mouse.y)) }
    acceptedButtons: Qt.LeftButton | Qt.RightButton
    onClicked: function(mouse) {
      if (mouse.button === Qt.RightButton) row.menuRequested(mouse.x, mouse.y)
      else row.clicked()
    }
  }

  Item {
    id: content
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.verticalCenter: parent.verticalCenter
    anchors.leftMargin: Style.spacing.xl
    anchors.rightMargin: Style.spacing.md
    implicitHeight: Math.max(osIcon.implicitHeight, info.implicitHeight, actions.implicitHeight)

    Text {
      id: osIcon
      textFormat: Text.PlainText
      text: row.vm ? Icons.glyph(Model.osIcon(row.vm.os)) : ""
      color: row.isRunning ? row.foreground : Commons.Color.secondaryText(row.foreground, row.surface)
      font.family: Icons.family
      font.pixelSize: Style.font.icon
      anchors.left: parent.left
      anchors.verticalCenter: parent.verticalCenter
    }

    Column {
      id: info
      spacing: Style.spacing.hairline
      anchors.left: osIcon.right
      anchors.leftMargin: Style.spacing.xl
      anchors.right: actions.left
      anchors.rightMargin: Style.spacing.lg
      anchors.verticalCenter: parent.verticalCenter

      Text {
        textFormat: Text.PlainText
        text: row.vm ? row.vm.name : ""
        color: row.foreground
        font.family: row.fontFamily
        font.pixelSize: Style.font.body
        elide: Text.ElideRight
        width: parent.width
      }
      Row {
        width: parent.width
        spacing: Style.spacing.xs
        Spinner {
          id: lineSpinner
          visible: row.lineBusy
          anchors.verticalCenter: parent.verticalCenter
          size: Style.font.caption
          color: row.statusColor
        }
        Text {
          textFormat: Text.PlainText
          text: row.statusText
          color: row.statusColor
          font.family: row.fontFamily
          font.pixelSize: Style.font.caption
          font.features: { "tnum": 1 }
          elide: Text.ElideRight
          width: parent.width - (lineSpinner.visible ? lineSpinner.width + parent.spacing : 0)
        }
      }
    }

    Row {
      id: actions
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      spacing: Style.spacing.sm

      PanelActionButton {
        visible: row.openShown
        anchors.verticalCenter: parent.verticalCenter
        iconText: Icons.glyph("display")
        tooltipText: Commons.I18n.t("vms.showItsScreen")
        foreground: row.foreground
        fontFamily: row.fontFamily
        hasCursor: row.actionCursor === 0
        onHovered: function(h) { if (h) row.actionHovered(0) }
        onClicked: row.openRequested()
      }

      ToggleSwitch {
        id: power
        anchors.verticalCenter: parent.verticalCenter
        checked: Model.switchOn(row.vm)
        busy: row.switchBusy
        // Another action on this VM runs: the switch waits for it.
        enabled: !row.activity
        foreground: row.foreground
        cursorPad: Style.spacing.xs
        // The host's cursor reaches it (h/l in the panel); in the window the
        // list is one Tab stop and the page has the same action.
        focusable: false
        hasCursor: row.actionCursor === (row.openShown ? 1 : 0)
        accessibleName: row.vm ? row.vm.name : ""
        onHovered: function(h) { if (h) row.actionHovered(row.openShown ? 1 : 0) }
        onToggled: row.powerToggled()

        PanelToolTip {
          visible: power.containsMouse
          text: row.isRunning ? Commons.I18n.t("vms.shutDown") : Commons.I18n.t("vms.start")
          fontFamily: row.fontFamily
        }
      }
    }
  }
}
