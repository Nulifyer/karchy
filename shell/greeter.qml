//@ pragma UseQApplication
import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Services.Greetd
import qs.Commons
import qs.Commons as Commons
import "greeter"
import "greeter/Layouts.js" as Layouts
import "plugins/panels/power" as PowerPanel

// karchy's login screen: greetd's greeter (D-130). It runs as the `greeter`
// user in a bare Hyprland (system/greetd/greeter starts both), shows
// greeter/GreeterView.qml on every display, hands the password to greetd,
// and starts the session greetd then allows (/usr/lib/karchy/session).
//
// It shares the desktop shell's tokens and controls (qs.Commons, qs.Ui) and
// the battery's reading (PowerPanel.BatteryReading, UPower's, as the lock
// screen reads it) but none of its plugins, and always wears the default theme: KARCHY_THEME_DIR
// points Commons.Color at it (system/greetd/greeter).
//
// When this screen can't come up, greetd still has a login: the launcher
// falls back to the text greeter. It tells by the two marks made here:
// `ready` once a display shows the screen, and a clean exit after a session
// was started.
//
// KARCHY_GREETER_PREVIEW=1 runs it without greetd, as a window, to look at:
// "karchy-test" is the right password, the power buttons do nothing.
// KARCHY_GREETER_PREVIEW_SIGNED_IN="kid,Alex Adult" makes them ask as they
// do while those people are signed in. The layout button steps through the
// layouts without changing the keyboard.
//
// What it shows of a person comes from files root keeps for this screen,
// which can't open anyone's home (/usr/lib/karchy/account-profile, D-290):
// their picture in /var/lib/AccountsService/icons/<name> and the keyboard
// layouts they type in, /var/lib/karchy/sign-in/<name>.layouts. A person
// without that file types in the install's layout (/etc/vconsole.conf).
ShellRoot {
  id: root

  readonly property bool preview: Quickshell.env("KARCHY_GREETER_PREVIEW") === "1"
  readonly property string sessionCommand: Quickshell.env("KARCHY_GREETER_SESSION") || "/usr/lib/karchy/session"
  // The launcher's folder for the `ready` mark; none in a preview.
  readonly property string runDir: Quickshell.env("KARCHY_GREETER_RUN") || ""
  // Where the last person to sign in is remembered (tmpfiles.d makes it).
  readonly property string lastUserPath: (Quickshell.env("KARCHY_GREETER_STATE") || "/var/lib/karchy-greeter") + "/last-user"

  property var users: []
  property int userIndex: 0
  property string phase: "idle"
  property string failure: ""
  property string passwordText: ""
  // The try under way: its password, whether greetd has had it, and what PAM
  // said along the way (the reason shown when the try fails).
  property string pendingPassword: ""
  // A password entered while the one before it was still being tried: it is
  // tried when that one is refused, and forgotten when it is accepted.
  property string queuedPassword: ""
  property bool answered: false
  property var pamNotes: []
  property bool canSuspend: true
  // A power button pressed while someone else is signed in (D-201): the
  // action that waits for "… anyway", and who they are.
  property string powerPending: ""
  property var othersSignedIn: []
  property bool readyMarked: false
  // The battery on a laptop (D-321), from UPower as the lock screen reads it;
  // a desktop has none and shows nothing.
  PowerPanel.BatteryReading { id: battery }

  readonly property var user: users.length > 0 ? users[Math.min(userIndex, users.length - 1)] : null

  // Keyboard layouts (D-291), as <layout> or <layout>:<variant>: the ones
  // Hyprland was given (system/greetd/hyprland.lua reads the same file), and
  // the chosen person's own when they have some, which this screen loads.
  readonly property var installLayouts: Layouts.ids(vconsoleFile.text())
  readonly property var personLayouts: Layouts.ids(personLayoutsFile.text())
  readonly property var wantedLayouts: personLayouts.length > 0 ? personLayouts : installLayouts
  // What Hyprland has now (Layouts.key; nothing: the install's).
  property string appliedLayouts: ""
  // xkeyboard-config's names: id -> { name, short } (karchy-settings-input).
  property var layoutNames: ({})
  property int activeLayout: 0
  // The main keyboard, whose layout is shown.
  property string mainKeyboard: ""
  readonly property var layouts: Layouts.described(wantedLayouts, layoutNames)

  // Gives Hyprland the chosen person's layouts when they aren't the ones it
  // has; the first is in use after.
  function applyLayouts() {
    var key = Layouts.key(wantedLayouts)
    if (key === (appliedLayouts || Layouts.key(installLayouts))) return
    appliedLayouts = key
    activeLayout = 0
    var call = Layouts.hyprlandCall(wantedLayouts)
    if (preview || call === "") return
    layoutProc.command = ["hyprctl", "eval", call]
    layoutProc.running = true
  }
  onWantedLayoutsChanged: Qt.callLater(applyLayouts)

  function nextLayout() {
    if (layouts.length < 2) return
    if (preview) {
      activeLayout = (activeLayout + 1) % layouts.length
      return
    }
    Quickshell.execDetached(["hyprctl", "switchxkblayout", "all", "next"])
  }

  function fail(message) {
    pendingPassword = ""
    answered = false
    pamNotes = []
    failure = message
    phase = "idle"
    // Not at once: greetd is still closing the refused try (its answer to
    // that is the error onError lets pass), and a session asked for before
    // then fails with "unable to send message".
    if (queuedPassword !== "") retryTimer.restart()
  }

  // With several layouts the one in use may be the wrong one (D-291).
  function wrongPassword() {
    return Commons.I18n.t(layouts.length > 1 ? "password.wrongLayout" : "password.wrong")
  }

  function submit(password) {
    if (phase === "checking" && user && password.length > 0) {
      queuedPassword = password
      return
    }
    if (phase !== "idle" || !user || password.length === 0) return
    failure = ""
    passwordText = ""
    pendingPassword = password
    answered = false
    pamNotes = []
    phase = "checking"
    if (preview) {
      previewTimer.restart()
      return
    }
    Greetd.createSession(user.name)
  }

  function stepUser(delta) {
    if (users.length < 2) return
    chooseUser((userIndex + delta + users.length) % users.length)
  }

  function chooseUser(index) {
    if (phase !== "idle" || index < 0 || index >= users.length || index === userIndex) return
    queuedPassword = ""
    userIndex = index
    failure = ""
    passwordText = ""
  }

  // Restart, Shut down and Sleep ask first while someone else is signed in
  // (a text console, another desktop), as the desktop's power menu does:
  // they could lose unsaved work. Asked at the press, from logind.
  function power(action) {
    if (phase === "starting" || powerProc.running || signedInProc.running) return
    failure = ""
    powerPending = ""
    if (preview) {
      var others = (Quickshell.env("KARCHY_GREETER_PREVIEW_SIGNED_IN") || "").split(",").filter(function(n) { return n !== "" })
      if (others.length > 0) { othersSignedIn = others; powerPending = action }
      return
    }
    signedInProc.action = action
    signedInProc.running = true
  }

  function powerAnyway() {
    var action = powerPending
    powerPending = ""
    if (action === "" || preview || powerProc.running) return
    powerProc.action = action
    // Sleep is logind's choice (suspend-then-hibernate where hibernation is
    // set up), as the desktop's Sleep is: a plain suspend never hibernates.
    powerProc.command = ["systemctl", action === "suspend" ? "sleep" : action, "--no-wall"]
    powerProc.running = true
  }

  // People who can sign in: regular accounts with a login shell, in the
  // order of /etc/passwd, each with the name to show.
  function loadUsers(raw, last) {
    var found = []
    var lines = String(raw || "").split("\n")
    for (var i = 0; i < lines.length; i++) {
      var f = lines[i].split(":")
      if (f.length < 7) continue
      var uid = Number(f[2])
      if (!(uid >= 1000 && uid < 60000)) continue
      if (/(nologin|false)$/.test(f[6])) continue
      var full = f[4].split(",")[0].trim()
      found.push({ name: f[0], label: full !== "" ? full : f[0], picture: "/var/lib/AccountsService/icons/" + f[0] })
    }
    users = found
    var wanted = String(last || "").trim()
    for (var j = 0; j < found.length; j++)
      if (found[j].name === wanted) userIndex = j
  }

  Component.onCompleted: {
    loadUsers(passwdFile.text(), lastUserFile.text())
    if (!preview) keyboardProc.running = true
  }

  FileView {
    id: passwdFile
    path: "/etc/passwd"
    blockLoading: true
    printErrors: false
    // An account added or removed while this screen is showing (over SSH,
    // from a console): the list follows, and the person chosen stays chosen
    // while they are still there.
    watchChanges: true
    onFileChanged: reload()
    onLoaded: if (root.users.length > 0) root.loadUsers(text(), root.user ? root.user.name : "")
  }

  FileView {
    id: lastUserFile
    path: root.lastUserPath
    blockLoading: true
    printErrors: false
  }

  FileView {
    id: vconsoleFile
    path: "/etc/vconsole.conf"
    blockLoading: true
    printErrors: false
  }

  // The chosen person's layouts; a change made while this screen shows (from
  // their session on another seat, or over SSH) follows.
  FileView {
    id: personLayoutsFile
    path: root.user ? "/var/lib/karchy/sign-in/" + root.user.name + ".layouts" : ""
    blockLoading: true
    printErrors: false
    watchChanges: true
    onFileChanged: reload()
  }

  // The layouts' names and short names, once.
  Process {
    id: layoutNamesProc
    command: ["karchy-settings-input", "catalog"]
    running: true
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        try {
          var names = {}
          JSON.parse(text).forEach(function(l) { names[l.id] = { name: l.name, short: l.short } })
          root.layoutNames = names
        } catch (e) {}
      }
    }
  }

  Process {
    id: layoutProc
    onExited: function(exitCode) {
      if (exitCode !== 0) console.warn("greeter: Hyprland did not take the keyboard layouts", command[2])
      keyboardProc.running = true
    }
  }

  // Which layout the main keyboard is in.
  Process {
    id: keyboardProc
    command: ["hyprctl", "-j", "devices"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        try {
          var keyboards = JSON.parse(text).keyboards || []
          for (var i = 0; i < keyboards.length; i++) {
            if (!keyboards[i].main) continue
            root.mainKeyboard = String(keyboards[i].name)
            root.activeLayout = Number(keyboards[i].active_layout_index) || 0
          }
        } catch (e) {}
      }
    }
  }

  // The layout switched (the button, or the switch key).
  Connections {
    target: Hyprland
    enabled: !root.preview
    function onRawEvent(event) {
      if (String(event.name) !== "activelayout") return
      var data = String(event.data)
      if (root.mainKeyboard !== "" && data.slice(0, data.indexOf(",")) !== root.mainKeyboard) return
      keyboardProc.running = true
    }
  }

  Connections {
    target: Greetd
    enabled: !root.preview

    function onAuthMessage(message, error, responseRequired, echoResponse) {
      if (!responseRequired) {
        // Something PAM wants said, such as "The account is locked due to 10
        // failed sign-ins." It is the reason if this try fails.
        var note = String(message || "").trim()
        if (note !== "") root.pamNotes = root.pamNotes.concat([note])
        return
      }
      if (root.answered) {
        // A second question (a new password for an expired one, a code):
        // this screen has one box, so it can't answer.
        Greetd.cancelSession()
        root.fail(Commons.I18n.t("greeter.needsMore"))
        return
      }
      root.answered = true
      Greetd.respond(root.pendingPassword)
      root.pendingPassword = ""
    }

    function onAuthFailure(message) {
      root.fail(root.pamNotes.length > 0 ? root.pamNotes.join(" ") : root.wrongPassword())
    }

    function onReadyToLaunch() {
      root.phase = "starting"
      root.pendingPassword = ""
      root.queuedPassword = ""
      root.passwordText = ""
      if (root.user) lastUserFile.setText(root.user.name + "\n")
      // greetd starts the session once this greeter is gone: quit after.
      Greetd.launch([root.sessionCommand], [], true)
    }

    function onError(error) {
      // After a refused password greetd also answers the session's
      // cancellation with an error ("unable to send message…"): the try is
      // over by then and its reason is on the screen. Only an error during
      // a try is news.
      if (root.phase === "idle") {
        console.warn("greetd:", error)
        return
      }
      root.fail(Commons.I18n.t("greeter.loginError").arg(error))
    }
  }

  // The password that was entered during the try just refused.
  Timer {
    id: retryTimer
    interval: 500
    onTriggered: {
      var next = root.queuedPassword
      root.queuedPassword = ""
      if (next !== "" && root.phase === "idle") root.submit(next)
    }
  }

  // The preview's stand-in for greetd.
  Timer {
    id: previewTimer
    interval: 900
    onTriggered: {
      if (root.pendingPassword === "karchy-test") { root.phase = "starting"; root.queuedPassword = ""; root.passwordText = "" }
      else if (root.pendingPassword === "locked") root.fail("The account is locked due to 10 failed sign-ins. (2 minutes left to unlock)")
      else root.fail(root.wrongPassword())
    }
  }

  Process {
    id: powerProc
    property string action: ""
    stderr: StdioCollector { id: powerErrors }
    onExited: function(exitCode) {
      if (exitCode === 0) return
      var why = String(powerErrors.text || "").trim().split("\n").pop()
      root.failure = Commons.I18n.t("greeter.powerFailed." + powerProc.action) + (why !== "" ? " " + why : "")
    }
  }

  // Who else is signed in, one name per line; exit 1 when nobody is.
  Process {
    id: signedInProc
    property string action: ""
    command: ["karchy-system-signed-in"]
    stdout: StdioCollector { id: signedInOut }
    onExited: function(exitCode) {
      var others = exitCode === 0 ? String(signedInOut.text || "").split("\n").filter(function(n) { return n.trim() !== "" }) : []
      root.othersSignedIn = others
      root.powerPending = signedInProc.action
      if (others.length === 0) root.powerAnyway()
    }
  }

  // Sleep is offered unless karchy turned it off on this machine.
  Process {
    command: ["karchy-sleep-disabled"]
    running: !root.preview
    onExited: function(exitCode) { root.canSuspend = exitCode !== 0 }
  }

  // Tells the launcher the screen is up (it falls back to the text greeter
  // when this never comes).
  Process {
    id: readyProc
    command: ["touch", root.runDir + "/ready"]
  }

  function markReady() {
    if (readyMarked) return
    readyMarked = true
    if (runDir !== "") readyProc.running = true
  }

  Component {
    id: view

    GreeterView {
      users: root.users
      userIndex: root.userIndex
      phase: root.phase
      failure: root.failure
      layouts: root.layouts
      activeLayout: root.activeLayout
      canSuspend: root.canSuspend
      hasBattery: battery.present
      batteryPercent: battery.present ? Math.round(battery.fraction * 100) : 0
      batteryCharging: battery.charging
      powerPending: root.powerPending
      othersSignedIn: root.othersSignedIn
      passwordText: root.passwordText

      onPasswordEdited: function(password) {
        root.passwordText = password
        if (password.length > 0 && root.failure !== "") root.failure = ""
      }
      onSubmitted: function(password) { root.submit(password) }
      onUserStepped: function(delta) { root.stepUser(delta) }
      onUserChosen: function(index) { root.chooseUser(index) }
      onNextLayoutRequested: root.nextLayout()
      onPowerRequested: function(action) { root.power(action) }
      onPowerConfirmed: root.powerAnyway()
      onPowerCancelled: root.powerPending = ""
    }
  }

  // One window for a look at the screen without greetd.
  Loader {
    active: root.preview
    sourceComponent: FloatingWindow {
      implicitWidth: 1280
      implicitHeight: 800
      color: Commons.Color.background
      Loader { anchors.fill: parent; sourceComponent: view }
    }
  }

  // The real thing: every display, with the keyboard.
  Variants {
    model: root.preview ? [] : Quickshell.screens

    PanelWindow {
      required property var modelData

      screen: modelData
      color: Commons.Color.background
      exclusionMode: ExclusionMode.Ignore
      WlrLayershell.namespace: "karchy-greeter"
      WlrLayershell.layer: WlrLayer.Overlay
      WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive
      anchors { top: true; bottom: true; left: true; right: true }

      // Twice the size from 1400 pixels of height, the boot splash's own
      // rule (Plymouth gives a theme no scale, and the greeter's Hyprland
      // runs every display at scale 1), so the two screens stay the same
      // size and in the same place on a high-resolution panel.
      Loader {
        readonly property int factor: parent.height >= 1400 ? 2 : 1
        width: parent.width / factor
        height: parent.height / factor
        scale: factor
        transformOrigin: Item.TopLeft
        sourceComponent: view
        onLoaded: root.markReady()
      }
    }
  }
}
