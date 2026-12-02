import QtQuick
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons

// Base item for plugin popup widgets. Many first-party plugins expose a bar
// button plus a popup from one QML entry point; this base owns the shared
// IPC-backed open/close lifecycle while implementations own button behavior,
// keyboard navigation, and content.
Item {
  id: root

  property QtObject bar: null
  property string moduleName: ""
  property var settings: ({})
  property string ipcTarget: ""
  property bool manageIpc: true
  property alias controller: panelController
  property bool popoutSwitching: false
  property bool popoutSwitchClosing: false

  readonly property bool opened: panelController.open
  readonly property color barForeground: bar ? bar.barForeground : Commons.Color.foreground
  // The panel's content sits on the popups surface, so it takes that
  // surface's colors, never the bar's (a theme may give the bar its own).
  readonly property color panelText: Commons.Color.popups.text
  readonly property color panelSurface: Commons.Color.popups.background

  function open() { panelController.show() }
  function close() { panelController.hide() }
  function closeForPopoutSwitch() {
    popoutSwitchClosing = true
    close()
    Qt.callLater(function() { popoutSwitchClosing = false })
  }
  function toggle() { opened ? close() : open() }
  // The panel's page in Settings ("sound"), which its PanelSettingsLink opens
  // (D-247); empty for a panel without one.
  property string settingsSection: ""

  // Closes the panel and opens Settings at its page. `target` adds where on
  // the page, as karchy-settings takes it ({ connection: "Home" }).
  function showSettings(target) {
    if (settingsSection === "") return
    var payload = Object.assign({ section: settingsSection }, target || {})
    // root.close(): a panel's own close (Network's, the clock's) runs too.
    root.close()
    if (bar && bar.shell) bar.shell.summon("karchy.settings", JSON.stringify(payload))
  }

  function switchPanel(direction) {
    if (bar && typeof bar.switchPanelFrom === "function") return bar.switchPanelFrom(root, direction)
    return false
  }

  // Read a single value from this panel's inline shell.json entry, with a
  // fallback for missing/null values. Matches BarWidget.setting().
  function setting(name, fallback) {
    var value = settings ? settings[name] : undefined
    return value === undefined || value === null ? fallback : value
  }

  PanelController {
    id: panelController
  }

  ShellIpc {
    enabled: root.manageIpc && root.ipcTarget !== ""
    target: root.ipcTarget

    function open(): void { root.open() }
    function close(): void { root.close() }
    function show(): void { root.open() }
    function hide(): void { root.close() }
    function toggle(): void { root.toggle() }
  }

}
