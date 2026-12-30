import QtQuick
import Quickshell.Hyprland
import qs.Commons
import "../Commons/CapsLockModel.js" as Model

// Caps Lock and Num Lock, pressed anywhere (D-386): a toast says which way
// the key went, and the bar's Caps Lock indicator follows. Hyprland passes
// both keys on to the app in front and sends this shortcut at the press and
// at the release (default/hypr/bindings/media.lua): xkb turns a lock on at
// the press and off at the release, so each asks for the state.
//
// Only a change is told: the first answer is where the state starts, and a
// press that changed nothing (Shift + Caps Lock is the compose key) says
// nothing.
Item {
  id: root

  // The shell host, for summoning the toast.
  property var host: null
  property var last: null
  property bool pressed: false

  function say(change) {
    var words = change.key === "caps"
      ? (change.on ? I18n.t("lockKeys.capsOn") : I18n.t("lockKeys.capsOff"))
      : (change.on ? I18n.t("lockKeys.numOn") : I18n.t("lockKeys.numOff"))
    if (root.host) root.host.summon("karchy.osd", JSON.stringify({
      icon: change.key === "caps" ? "input.caps-lock" : "input.num-lock",
      message: words
    }))
  }

  function ask() {
    root.pressed = true
    CapsLock.refresh()
  }

  Component.onCompleted: CapsLock.refresh()

  Connections {
    target: CapsLock
    function onAnswered() {
      var now = { capsLock: CapsLock.active, numLock: CapsLock.numLock }
      // A password field asks too, when another keyboard is in use, say:
      // only what a key press changed is told.
      if (root.pressed) Model.changes(root.last, now).forEach(root.say)
      root.pressed = false
      root.last = now
    }
  }

  GlobalShortcut {
    appid: "karchy"
    name: "lock-keys"
    description: I18n.t("lockKeys.shortcut")
    onPressed: root.ask()
    onReleased: root.ask()
  }
}
