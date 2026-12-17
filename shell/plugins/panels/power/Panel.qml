import QtQuick
import Quickshell
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// The bar's battery: the icon (and the percentage, where it is switched on
// with a right click or `karchy-shell karchy.power togglePercentage`), and
// the panel it opens (PanelView.qml). Shown only on a computer with a
// battery.
Panel {
  id: root
  moduleName: "karchy.power"
  ipcTarget: "karchy.power"
  settingsSection: "power"
  // manageIpc: false so this panel can own the single IpcHandler the target
  // permits — needed for the togglePercentage method below.
  manageIpc: false
  readonly property bool showPercentage: setting("showPercentage", false) === true
  // With the percentage shown the button paints a text block wider than an
  // icon, so the open-panel mark takes the painted width instead of the
  // icon-sized fraction of the slot the fallback assumes.
  readonly property real openPanelIndicatorWidth: showPercentage && !button.vertical ? button.glyphPaintedWidth : 0
  // What the battery is doing, read the same way as at the top of Settings ›
  // Power (BatteryReading.qml); the panel's content reads this one too.
  BatteryReading { id: batteryReading }
  readonly property bool batteryPresent: batteryReading.present
  // 0..1 charge level.
  readonly property real batteryFraction: batteryReading.fraction

  function togglePercentage() {
    root.settings = Object.assign({}, root.settings, { showPercentage: !root.showPercentage })
    if (root.bar && root.bar.shell) root.bar.shell.updateEntryInline(root.moduleName, root.settings)
  }

  ShellIpc {
    target: "karchy.power"

    function open() { root.open() }
    function close() { root.close() }
    function show() { root.open() }
    function hide() { root.close() }
    function toggle() { root.toggle() }
    function togglePercentage() { root.togglePercentage() }
  }

  onOpenedChanged: {
    if (opened && !batteryPresent) {
      // Deferred: closing here writes the very property whose change
      // is being notified, which QML reports as a binding loop for
      // Panel.opened on every open attempt without a battery.
      Qt.callLater(function() { root.close() })
    }
  }

  onBatteryPresentChanged: if (!batteryPresent) close()

  visible: batteryPresent
  implicitWidth: batteryPresent ? button.implicitWidth : 0
  implicitHeight: batteryPresent ? button.implicitHeight : 0

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: Icons.glyph(batteryReading.iconName())
    labelText: root.showPercentage && !vertical ? Commons.I18n.formatNumber(Math.round(root.batteryFraction * 100)) + "%" : ""
    slotSize: Style.bar.iconSlot * (root.showPercentage && !vertical ? 2 : 1)
    tooltipText: ""
    accessibleName: Commons.I18n.t("lock.battery").arg(Math.round(root.batteryFraction * 100))
    onPressed: function(b) {
      if (!root.batteryPresent) return
      if (b === Qt.RightButton) root.togglePercentage()
      else root.toggle()
    }
  }

  KeyboardPanel {
    id: panel
    anchorItem: button
    owner: root
    bar: root.bar
    open: root.opened && root.batteryPresent
    focusTarget: panel.loadedContent
    contentWidth: panel.fittedContentWidth(Style.spacing.panelWidth)
    contentHeight: panel.fittedContentHeight(panel.loadedContentHeight)

    content: PanelView {
      anchors.fill: parent
      host: root
      bar: root.bar
      batteryReading: batteryReading
      opened: root.opened
      panelText: root.panelText
      panelSurface: root.panelSurface
    }
  }
}
