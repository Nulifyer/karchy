import QtQuick
import Quickshell

// tools/shell-render's stand-in for shell/Ui/OverlayWindow.qml: the real one
// is a layer-shell surface, which needs a compositor. This is a plain window
// of a screen's size with the same properties, so the menu and the other
// overlays draw offscreen as they do over a 1280x800 display. The tool puts
// it in the place of the real file; nothing else of Ui/ is replaced.
FloatingWindow {
  id: window

  property bool shown: false
  property int shownLayer: 0
  property int shownKeyboardFocus: 0
  property string layerNamespace: ""
  property bool onMainDisplay: false
  property var forScreen: null
  property var targetScreen: null
  readonly property var targetMonitor: null
  readonly property bool contentReady: shown
  readonly property bool contentRevealed: shown

  visible: shown
  title: "Overlay"
  color: "transparent"
  implicitWidth: 1280
  implicitHeight: 800
}
