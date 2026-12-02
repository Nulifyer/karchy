pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import "CapsLockModel.js" as Model

// Whether Caps Lock is on, for the "Caps Lock is on" line under every
// password field (D-249): the lock screen's, the sign-in screen's, the
// password dialog's and the password card's. Qt doesn't say, and Hyprland
// sends no event when it changes, so the fields report what they see:
//
//   - a field taking the keyboard asks Hyprland (`hyprctl devices -j`, the
//     main keyboard's capsLock), which is where the state starts;
//   - the Caps Lock key itself, pressed and let go in a field, asks again
//     (xkb turns it on at the press and off at the release);
//   - every letter typed corrects it at once: upper case without Shift is
//     on, lower case off (Model.fromTyped).
//
// Nothing runs while no password field has the keyboard. The sign-in screen
// runs in a Hyprland of its own, which answers the same question.
Singleton {
  id: root

  property bool active: false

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
        if (state !== null) root.active = state
      }
    }
    onExited: {
      if (!again) return
      again = false
      running = true
    }
  }
}
