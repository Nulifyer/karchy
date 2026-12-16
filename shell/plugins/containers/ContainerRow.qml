import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Model.js" as Model

// One container, as the bar panel lists it and the window's sidebar does: its
// state icon in its status color, its name, the status line, and the run
// switch (with "Open <port>" beside it while it runs and publishes a port,
// where `showOpen`).
//
// While an action runs on it (`busy`, Model.js "actions"), the status says
// so in the warning color and one Spinner shows it: in the run switch when
// the switch's own change runs (its knob where it was put), else in the
// state icon's place, with the switch disabled. A failed action is said in
// the error color (`failedText`) until it is dismissed or tried again.
//
// The row paints, the host decides: `hasCursor` (keyboard or pointer),
// `current` (the container the window shows) and `actionCursor` (which
// trailing control the panel's h/l cursor is on: 0 the first shown, 1 the
// next) come from the host, and clicks come back as signals.
CursorSurface {
  id: row

  property var container: null
  // The name shown: the container's own, or a shorter one where a heading
  // already says its Compose project.
  property string displayName: container ? container.name : ""
  // The action under way on it or its project ({verb, label}), or null.
  property var busy: null
  // What its last action couldn't do ("Couldn't stop"), or "".
  property string failedText: ""
  readonly property string busyVerb: busy ? busy.verb : ""
  // What the row says of it: a Compose up leaves the running ones be.
  readonly property string busyText: Model.busyShown(busy, container)
  property bool showOpen: true
  // The status alone, for a list beside the container's page (the window's
  // sidebar), where the page shows its image and ports.
  property bool brief: false
  // The newest CPU and memory reading ({cpu, memory}), shown in place of the
  // status where `brief` (the window's sidebar), or null.
  property var usage: null
  // A problem (Model.problem) says itself in place of the figures.
  readonly property bool usageShown: brief && busyText === "" && failedText === "" && usage !== null && Model.problem(container) === ""
  property int actionCursor: -1
  property color surface: Commons.Color.popups.background
  property string fontFamily: Style.font.family

  signal clicked()
  signal powerToggled()
  // The right button, for a host with a menu.
  signal menuRequested(real x, real y)
  signal openRequested()
  signal pointerEntered()
  signal actionHovered(int index)

  readonly property bool isRunning: Model.isRunning(container)
  readonly property bool openShown: showOpen && isRunning && !!container && container.ports && container.ports.length > 0
  readonly property string role: Model.statusRole(container)
  readonly property string statusText: !container ? ""
    : brief ? (busyText || failedText || Model.statusWords(container, true))
    : Model.statusLine(container, busyText, failedText)
  readonly property color statusColor: role === "success" ? Commons.Color.status.success
    : role === "warning" ? Commons.Color.status.warning
    : role === "error" ? Commons.Color.status.error
    : Commons.Color.secondaryText(foreground, surface)
  // The status line takes the problem's color; a container that is fine
  // keeps it quiet, its icon saying it runs.
  readonly property bool problemShown: Model.problem(container) !== ""

  foreground: Commons.Color.popups.text
  implicitHeight: content.implicitHeight + Style.spacing.rowPaddingX
  implicitWidth: Style.spacing.rowWidth

  Accessible.role: Accessible.ListItem
  Accessible.name: !container ? ""
    : container.name + ", " + (usageShown && failedText === "" ? Commons.I18n.t("containers.usageName").arg(Model.cpuText(usage.cpu)).arg(Model.bytesText(usage.memory)) : statusText)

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
    implicitHeight: Math.max(stateIcon.implicitHeight, info.implicitHeight, actions.implicitHeight)

    Text {
      id: stateIcon
      opacity: iconSpinner.visible ? 0 : 1
      textFormat: Text.PlainText
      text: row.container ? Icons.glyph(Model.stateIcon(row.container)) : ""
      color: row.statusColor
      font.family: Icons.family
      font.pixelSize: Style.font.icon
      anchors.left: parent.left
      anchors.verticalCenter: parent.verticalCenter
    }
    // The action's one Spinner, where the switch isn't the one working.
    Spinner {
      id: iconSpinner
      visible: row.busyText !== "" && !power.busy
      size: Style.font.icon
      color: Commons.Color.status.warning
      anchors.centerIn: stateIcon
    }

    Column {
      id: info
      spacing: Style.spacing.hairline
      anchors.left: stateIcon.right
      anchors.leftMargin: Style.spacing.xl
      anchors.right: actions.left
      anchors.rightMargin: Style.spacing.lg
      anchors.verticalCenter: parent.verticalCenter

      Text {
        textFormat: Text.PlainText
        text: row.displayName
        color: row.foreground
        font.family: row.fontFamily
        font.pixelSize: Style.font.body
        // A Compose name's end (the service and its number) tells two apart.
        elide: Text.ElideMiddle
        width: parent.width
      }
      Text {
        visible: !row.usageShown
        textFormat: Text.PlainText
        text: row.statusText
        color: row.busyText !== "" ? Commons.Color.status.warning
          : row.failedText !== "" ? Commons.Color.status.error
          : row.problemShown ? row.statusColor
          : Commons.Color.secondaryText(row.foreground, row.surface)
        font.family: row.fontFamily
        font.pixelSize: Style.font.caption
        elide: Text.ElideRight
        width: parent.width
      }
      // CPU and memory in columns of a fixed width, so the row holds still
      // as the figures change.
      Row {
        visible: row.usageShown
        spacing: Style.spacing.sm
        UsageText { text: "CPU" }
        UsageText {
          width: cpuWidth.advanceWidth
          horizontalAlignment: Text.AlignRight
          text: row.usage ? Model.cpuText(row.usage.cpu) : ""
        }
        UsageText { leftPadding: Style.spacing.lg; text: Commons.I18n.t("containers.mem") }
        UsageText {
          width: memoryWidth.advanceWidth
          horizontalAlignment: Text.AlignRight
          text: row.usage ? Model.bytesText(row.usage.memory) : ""
        }
      }
      TextMetrics { id: cpuWidth; font.family: row.fontFamily; font.pixelSize: Style.font.caption; font.features: { "tnum": 1 }; text: "100.0%" }
      TextMetrics { id: memoryWidth; font.family: row.fontFamily; font.pixelSize: Style.font.caption; font.features: { "tnum": 1 }; text: "999 MB" }
    }

    Row {
      id: actions
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      spacing: Style.spacing.sm

      PanelActionButton {
        visible: row.openShown
        anchors.verticalCenter: parent.verticalCenter
        iconText: Icons.glyph("app.browser")
        tooltipText: row.openShown ? Commons.I18n.t("containers.openUrl").arg(Model.portUrl(row.container.ports[0])) : ""
        foreground: row.foreground
        fontFamily: row.fontFamily
        hasCursor: row.actionCursor === 0
        onHovered: function(h) { if (h) row.actionHovered(0) }
        onClicked: row.openRequested()
      }

      ToggleSwitch {
        id: power
        anchors.verticalCenter: parent.verticalCenter
        checked: row.isRunning
        // Busy for its own change; any other action on the container (or
        // its project's) keeps it still.
        busy: row.busy !== null && Model.switchesPower(row.busyVerb)
        enabled: row.busy === null || busy
        foreground: row.foreground
        cursorPad: Style.spacing.xs
        // The host's cursor reaches it (h/l in the panel); in the window the
        // list is one Tab stop and the page has the same action.
        focusable: false
        hasCursor: row.actionCursor === (row.openShown ? 1 : 0)
        accessibleName: row.container ? row.container.name : ""
        onHovered: function(h) { if (h) row.actionHovered(row.openShown ? 1 : 0) }
        onToggled: row.powerToggled()

        PanelToolTip {
          visible: power.containsMouse
          text: row.isRunning ? Commons.I18n.t("containers.stop")
            : Model.switchAction(row.container) === "unpause" ? Commons.I18n.t("containers.resume") : Commons.I18n.t("containers.start")
          fontFamily: row.fontFamily
        }
      }
    }
  }

  component UsageText: Text {
    textFormat: Text.PlainText
    color: Commons.Color.secondaryText(row.foreground, row.surface)
    font.family: row.fontFamily
    font.pixelSize: Style.font.caption
    font.features: { "tnum": 1 }
  }
}
