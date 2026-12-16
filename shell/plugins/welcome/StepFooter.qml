import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// The foot of the welcome: a dot for each step, which goes to it, then Skip,
// Back and Next. Back is there from the second step on and Skip until the
// last, where Next reads Done; Next keeps its place on every step.
RowLayout {
  id: foot

  property var titles: []
  property int at: 0
  readonly property bool last: at === titles.length - 1
  readonly property bool backFocused: backButton.activeFocus
  signal skip()
  signal back()
  signal next()
  signal picked(int step)

  function focusNext() { nextButton.forceActiveFocus(Qt.OtherFocusReason) }

  Layout.fillWidth: true
  spacing: Style.spacing.controlGap

  Row {
    Layout.alignment: Qt.AlignVCenter
    // The first dot stands on the content's edge, not its hit area.
    Layout.leftMargin: -Style.spacing.lg
    Repeater {
      model: foot.titles
      Item {
        id: dot
        required property var modelData
        required property int index
        readonly property bool here: index === foot.at
        width: pill.width + Style.spacing.lg * 2
        height: Style.size(24)
        activeFocusOnTab: true
        Accessible.role: Accessible.PageTab
        Accessible.name: String(modelData)
        Accessible.description: Commons.I18n.t("welcome.stepOf").arg(index + 1).arg(foot.titles.length)
        Accessible.selected: here
        Accessible.onPressAction: foot.picked(index)
        Keys.onSpacePressed: foot.picked(index)
        Keys.onReturnPressed: foot.picked(index)
        Keys.onEnterPressed: foot.picked(index)

        Rectangle {
          id: pill
          anchors.centerIn: parent
          width: dot.here ? Style.size(18) : Style.size(6)
          height: Style.size(6)
          radius: height / 2
          color: dot.here ? Commons.Color.focus
            : Style.outlineFor(Commons.Color.foreground, dotMouse.containsMouse ? Style.hoverBorderAlpha : Style.normalBorderAlpha)
        }
        FocusRing { shown: dot.activeFocus }
        PanelToolTip {
          visible: dotMouse.containsMouse || dot.activeFocus
          text: String(dot.modelData)
        }
        MouseArea {
          id: dotMouse
          anchors.fill: parent
          hoverEnabled: true
          cursorShape: Qt.PointingHandCursor
          onClicked: foot.picked(dot.index)
        }
      }
    }
  }
  Item { Layout.fillWidth: true }
  Button {
    visible: !foot.last
    text: Commons.I18n.t("welcome.skip")
    focusable: true
    onClicked: foot.skip()
  }
  Button {
    id: backButton
    visible: foot.at > 0
    Layout.preferredWidth: Math.max(implicitWidth, Style.spacing.rowButtonWidth)
    text: Commons.I18n.t("welcome.back")
    bordered: true
    focusable: true
    onClicked: foot.back()
  }
  Button {
    id: nextButton
    Layout.preferredWidth: Math.max(implicitWidth, Style.spacing.rowButtonWidth)
    text: foot.last ? Commons.I18n.t("welcome.done") : Commons.I18n.t("welcome.next")
    bordered: true
    focusable: true
    variant: "primary"
    onClicked: foot.next()
  }
}
