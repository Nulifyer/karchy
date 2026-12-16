import QtQuick
import Quickshell
import Quickshell.Hyprland
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// The live view (D-367): a window that shows what an agent's screen shows, as
// it happens, with the agent's pointer. It is for looking only: nothing typed
// or clicked here reaches the screen, closing it leaves the agent at work,
// and watching doesn't put off the time the screen closes by itself.
//
// One window: a click on another row of the bar's panel shows that screen
// here. It opens with a screen's entry of `karchy-agent-screen list`:
//   karchy-shell shell summon karchy.agent-screens '{"screen":{"name":…}}'
Item {
  id: root

  property var shell: null
  property var manifest: null
  property bool opened: false
  property var screenInfo: null

  // The shell's own name for the window; which screen it is, the header says.
  readonly property string windowTitle: "Agent screens" // i18n: ignore (Hyprland's rules match it)

  function open(payloadJson) {
    var payload = {}
    try { payload = JSON.parse(payloadJson || "{}") } catch (e) {}
    var asked = payload && payload.screen && payload.screen.name ? payload.screen : null
    if (!asked) { if (!root.screenInfo) Qt.callLater(root.leave); else root.opened = true; return }
    if (!root.screenInfo || root.screenInfo.name !== asked.name) root.screenInfo = asked
    root.opened = true
  }

  // Asked for with no screen: there is nothing to show.
  function leave() {
    if (root.shell && root.manifest) root.shell.hide(root.manifest.id)
  }

  // shell.hide calls back into close(); only the first call does anything.
  function close() {
    if (!root.opened) return
    root.opened = false
    root.leave()
  }

  // After a restart of the shell it opens again, while its screen is there.
  function reopenPayload() {
    return root.screenInfo && !(views.count > 0 && views.itemAt(0).closed) ? { screen: root.screenInfo } : null
  }

  OwnSize {
    id: ownSize
    title: root.windowTitle
    active: root.opened
    width: window.implicitWidth
    height: window.implicitHeight
  }

  FloatingWindow {
    id: window
    visible: root.opened
    title: root.windowTitle
    color: Commons.Color.background
    readonly property var fitScreen: Hyprland.focusedMonitor && Hyprland.focusedMonitor.lastIpcObject
      ? Hyprland.focusedMonitor.lastIpcObject : null
    readonly property real screenWidth: fitScreen ? fitScreen.width / fitScreen.scale : 1280
    readonly property real screenHeight: fitScreen ? fitScreen.height / fitScreen.scale : 800
    implicitWidth: Math.round(Math.min(Style.size(960), screenWidth * 0.85))
    implicitHeight: Math.round(Math.min(Style.size(584), screenHeight * 0.85))

    onVisibleChanged: if (!visible && root.opened) root.close()

    Item {
      anchors.fill: parent
      focus: true
      Keys.onEscapePressed: root.close()

      // Another screen is another view: its picture, its watcher, its end.
      Repeater {
        id: views
        model: root.opened && root.screenInfo ? [root.screenInfo] : []
        delegate: LiveScreen {
          required property var modelData
          anchors.fill: parent
          screenInfo: modelData
        }
      }
    }
  }
}
