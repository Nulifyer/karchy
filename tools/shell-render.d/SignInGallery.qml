import Quickshell
import QtQuick
import qs.Commons
import qs.Commons as Commons
import "../../shell/greeter"
import "../../shell/plugins/lock"

// The sign-in screen (shell/greeter/GreeterView.qml) and the lock screen
// (shell/plugins/lock/LockView.qml) in a window, since their real places are
// greetd's own Hyprland and a session lock. Each is fed made-up people,
// layouts and a battery from the payload, so every case can be drawn:
//
//   {"screen": "greeter" | "lock",
//    "people": 3,            how many people (greeter; the first is chosen)
//    "layouts": 2,           how many keyboard layouts (English, German, Russian)
//    "battery": 64,          the battery in percent; leave out for a desktop
//    "charging": true,
//    "picture": "<png>",     everyone's picture; leave out for none
//    "wallpaper": "<image>", the lock's background
//    "failure": "…"}         what the last try said
//
// On the lock screen a password typed and Return is a wrong password: the
// field says so and shakes (text=abc Return, then wait=80 for a shot mid-shake).
//
//   tools/shell-render --payload '{"screen":"greeter","people":3,"layouts":2}' \
//     ../tools/shell-render.d/SignInGallery.qml shot:1280x800
//
// The layout button and Up/Down step through the made-up layouts and people.
Item {
  id: root

  property var shell: null
  property var manifest: null
  property string karchyPath: ""
  property var request: ({})
  property int userIndex: 0
  property int activeLayout: 0
  property int failedAttempts: 0
  property string lockFailure: ""
  property string lockPassword: ""

  readonly property var names: ["Ada Example", "Sam Rivera", "Kid", "Pat O'Neill", "Lee"]
  readonly property var allLayouts: [
    { id: "us", name: "English (US)", short: "en" },
    { id: "de", name: "German", short: "de" },
    { id: "ru", name: "Russian", short: "ru" }
  ]
  readonly property var users: {
    var n = Number(request.people || 1), out = []
    for (var i = 0; i < n; i++)
      out.push({ name: "user" + i, label: names[i % names.length], picture: request.picture && i !== 1 ? request.picture : "" })
    return out
  }
  readonly property var layouts: allLayouts.slice(0, Math.max(1, Number(request.layouts || 1)))

  function open(payload) {
    try { request = JSON.parse(payload) } catch (e) { request = {} }
  }

  FloatingWindow {
    id: window
    title: "Sign-in screens"
    color: Commons.Color.background
    implicitWidth: 1280
    implicitHeight: 800

    Loader {
      anchors.fill: parent
      active: root.request.screen !== "lock"
      sourceComponent: GreeterView {
        users: root.users
        userIndex: root.userIndex
        failure: root.request.failure || ""
        layouts: root.layouts
        activeLayout: root.activeLayout
        hasBattery: root.request.battery !== undefined
        batteryPercent: Number(root.request.battery || 0)
        batteryCharging: root.request.charging === true
        onUserStepped: function(delta) { root.userIndex = (root.userIndex + delta + root.users.length) % root.users.length }
        onUserChosen: function(index) { root.userIndex = index }
        onNextLayoutRequested: root.activeLayout = (root.activeLayout + 1) % root.layouts.length
      }
    }

    Loader {
      anchors.fill: parent
      active: root.request.screen === "lock"
      sourceComponent: LockView {
        backgroundPath: root.request.wallpaper || ""
        showClock: true
        now: new Date(2026, 11, 3, 9, 41)
        failureMessage: root.lockFailure || root.request.failure || ""
        failedAttempts: root.failedAttempts
        passwordText: root.lockPassword
        onPasswordTextEdited: function(password) { root.lockPassword = password }
        onSubmitPassword: { root.lockFailure = Commons.I18n.t("password.wrong"); root.failedAttempts += 1 }
        onClearFailureRequested: root.lockFailure = ""
        picturePath: root.request.picture || ""
        layouts: root.request.layouts > 1 ? root.layouts : []
        activeLayout: root.activeLayout
        hasBattery: root.request.battery !== undefined
        batteryPercent: Number(root.request.battery || 0)
        batteryCharging: root.request.charging === true
        onNextLayoutRequested: root.activeLayout = (root.activeLayout + 1) % root.layouts.length
      }
    }
  }
}
