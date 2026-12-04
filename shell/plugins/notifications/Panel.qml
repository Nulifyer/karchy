import QtQuick
import QtQuick.Controls
import Quickshell
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// Notifications in the bar (D-112): a bell, with a dot while notifications
// wait unseen, and the panel it opens (PanelView.qml), which lists the ones
// nobody answered, their history, and the Do not disturb switch.
Panel {
  id: root
  moduleName: "karchy.notifications"
  ipcTarget: "karchy.notifications"
  settingsSection: "notifications"

  readonly property var service: bar && bar.shell ? bar.shell.serviceFor("karchy.notifications") : null
  readonly property int unseenCount: service ? service.unseenCount : 0
  readonly property bool doNotDisturb: service ? service.doNotDisturb === true : false
  readonly property string fontFamily: bar ? bar.fontFamily : Style.font.family

  function toggleDoNotDisturb() {
    if (service) service.setDoNotDisturb(!doNotDisturb)
  }

  // Super+Shift+Alt+Comma: the panel, open at History (the last day's
  // dismissed and answered notifications), as Windows' Win+N opens its list.
  property bool historyWanted: false
  ShellIpc {
    target: "notificationHistory"
    function open(): void {
      root.historyWanted = true
      if (!root.opened) root.open()
    }
  }

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: Icons.glyph(root.doNotDisturb ? "notify.silenced" : "notify.bell")
    tooltipText: root.doNotDisturb ? I18n.t("notifications.doNotDisturbIsOn")
      : root.unseenCount > 0
        ? I18n.tn("notifications.newCount", root.unseenCount).arg(I18n.formatNumber(root.unseenCount))
        : I18n.t("notifications.title")
    onPressed: function(b) {
      if (b === Qt.RightButton) root.toggleDoNotDisturb()
      else root.toggle()
    }

    // Notifications wait unseen in the panel. A dot is round in every theme,
    // square corners or not: a square read as a second icon beside the bell.
    Rectangle {
      visible: root.unseenCount > 0
      width: Style.size(5)
      height: width
      radius: width / 2
      antialiasing: true
      color: Commons.Color.accent
      // Centred just outside the icon's top-right corner. Centred on the
      // corner itself, its edge met the bell's shoulder by a pixel at 1× and
      // at 1.6×; a pixel further out there is background between them.
      readonly property real reach: Style.bar.iconSize * 0.45 + Style.spacing.hairline
      x: Math.round(parent.width / 2 + reach - width / 2)
      y: Math.round(parent.height / 2 - reach - height / 2)
    }
  }

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  KeyboardPanel {
    id: panel
    anchorItem: button
    owner: root
    bar: root.bar
    open: root.opened
    focusTarget: panel.loadedContent
    contentWidth: panel.fittedContentWidth(Style.spacing.panelWidth)
    contentHeight: panel.fittedContentHeight(panel.loadedContentHeight)

    content: PanelView {
      anchors.fill: parent
      host: root
      service: root.service
      opened: root.opened
      startInHistory: root.historyWanted
      onHistoryStarted: root.historyWanted = false
      availableHeight: panel.availableCardHeight
      panelText: root.panelText
      panelSurface: root.panelSurface
      fontFamily: root.fontFamily
    }
  }
}
