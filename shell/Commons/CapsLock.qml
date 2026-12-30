pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import "CapsLockModel.js" as Model

// Whether Caps Lock (and Num Lock) is on: for the "Caps Lock is on" line under
// every password field (D-249: the lock screen's, the sign-in screen's, the
// password dialog's and the password card's), the bar's Caps Lock indicator
// and the toast both keys show (services/LockKeys.qml, D-386). Qt doesn't say,
// and Hyprland sends no event when it changes. In the shell the keys
// themselves ask again, from anywhere; the fields also report what they see,
// which is all the sign-in screen has:
//
//   - a field taking the keyboard asks Hyprland (`hyprctl devices -j`, the
//     main keyboard's capsLock), which is where the state starts;
//   - the Caps Lock key itself, pressed and let go in a field, asks again
//     (xkb turns it on at the press and off at the release);
//   - every letter typed corrects it at once: upper case without Shift is
//     on, lower case off (Model.fromTyped).
//
// Nothing runs between those. The sign-in screen runs in a Hyprland of its
// own, which answers the same question.
Singleton {
  id: root

  property bool active: false
  property bool numLock: false

  // Hyprland answered, and no newer question waits.
  signal answered()

  // The key event of a password field: Caps Lock asks Hyprland, a letter
  // says it directly.
  function observe(event) {
    if (event.key === Qt.Key_CapsLock) {
      refresh()
      return
    }
    var typed = Model.fromTyped(event.text, !!(event.modifiers & Qt.ShiftModifier),
      !!(event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier)))
    if (typed !== null) root.active = typed
  }

  function refresh() {
    if (devices.running) devices.again = true
    else devices.running = true
  }

  Process {
    id: devices
    property bool again: false
    command: ["hyprctl", "devices", "-j"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var state = Model.fromDevices(text)
        if (state === null) return
        root.active = state.capsLock
        root.numLock = state.numLock
        if (!devices.again) root.answered()
      }
    }
    onExited: {
      if (!again) return
      again = false
      running = true
    }
  }
}
