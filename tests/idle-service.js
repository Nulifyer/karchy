// The idle service (shell/plugins/services/idle/Service.qml): who counts as
// back while the screensaver starts, and what ends a screensaver it started.
// Its own functions and handlers run here against stand-ins for the idle
// monitor, the timers, the screensaver and the commands
// (tests/lib/qml-handlers.js). The times themselves are tests/idle-times.js.
// Usage: bun tests/idle-service.js "$PWD"
const assert = require("assert")
const root = process.argv[2] || "."
const { read, timer, process: command } = require("./lib/qml-handlers.js")
const qml = read(root + "/shell/plugins/services/idle/Service.qml")
const eq = (a, b, msg) => assert.deepStrictEqual(a, b, msg)

// An idle stretch whose screensaver started a moment ago: the launch grace
// runs, the lock is still to come.
function idleStretch(properties) {
  const state = Object.assign({
    Date, Math,
    idleEnabled: true, idledThisCycle: true, lockEnabled: true,
    screensaverStartedThisCycle: true, screensaverShown: true,
    screenOffThisCycle: false, suspendWaiting: false, idleSince: Date.now() - 150000,
    idleInhibited: false,
    idleMonitor: { isIdle: true },
    screensaverLaunchGraceTimer: timer({ running: true }),
    screensaverTimer: timer(), lockTimer: timer({ running: true }), suspendTimer: timer(),
    screenOffTimer: timer(), dimTimer: timer(),
    lockProcess: command(), wakeProcess: command(),
    screensaver: { ended: [], end: reason => { state.screensaver.ended.push(reason) } },
    events: [],
    logEvent: (event, details) => { state.events.push(details ? event + ": " + details : event) },
    undimScreen: () => {},
    sessionLocked: () => false
  }, properties)
  qml.define(state, ["runProcess", "endScreensaver", "endIdleStretch", "cancelIdleCycle", "lockSystem", "userReturned", "handleActiveSignal"])
  state.active = () => { state.idleMonitor.isIdle = false; state.handleActiveSignal() }
  const graceEnded = qml.handler(state, "screensaverLaunchGraceTimer", "onTriggered")
  state.endGrace = () => { state.screensaverLaunchGraceTimer.running = false; graceEnded() }
  const inhibitedChanged = qml.handler(state, "root", "onIdleInhibitedChanged")
  state.hold = held => { state.idleInhibited = held; inhibitedChanged() }
  const lockDue = qml.handler(state, "lockTimer", "onTriggered")
  state.reachLockTime = () => { state.lockTimer.running = false; lockDue() }
  return state
}
const ran = process => process.running && process.command[2]

// ---- A key the screensaver never sees (volume: Hyprland's own binding),
// pressed in the 3 seconds after it started. The monitor reports it once, and
// the grace holds it back; when the grace ends, somebody is back.
let idle = idleStretch()
idle.active()
eq([idle.idledThisCycle, idle.screensaver.ended], [true, []], "activity inside the launch grace is held back")
idle.endGrace()
eq(idle.screensaver.ended, ["activity"], "the grace ending with somebody back ends the screensaver")
eq([idle.idledThisCycle, idle.lockTimer.running, ran(idle.wakeProcess)], [false, false, "karchy-system-wake"], "…and the idle stretch, with its lock")

// Nobody came: the screensaver goes on and the lock is still to come.
idle = idleStretch()
idle.endGrace()
eq([idle.idledThisCycle, idle.lockTimer.running, idle.screensaver.ended], [true, true, []], "the grace ending with nobody back changes nothing")

// The launcher did not start it (turned off, a low battery).
idle = idleStretch({ screensaverShown: false })
idle.active()
idle.endGrace()
eq([idle.idledThisCycle, idle.screensaver.ended, idle.events.includes("idle-cycle-cancel: screensaver-not-running")], [false, [], true], "no screensaver on screen and somebody back: the stretch ends")
idle = idleStretch({ screensaverShown: false })
idle.endGrace()
eq([idle.idledThisCycle, idle.lockTimer.running], [true, true], "no screensaver on screen and nobody back: the lock is still to come")

// After the grace, activity ends both at once.
idle = idleStretch()
idle.screensaverLaunchGraceTimer.running = false
idle.active()
eq([idle.idledThisCycle, idle.screensaver.ended], [false, ["activity"]], "activity after the grace ends the screensaver and the stretch")

// ---- The lock's time falling inside the grace (a lock set within 3 seconds
// of the screensaver): somebody already back is not locked out.
idle = idleStretch()
idle.active()
idle.reachLockTime()
eq([idle.lockProcess.running, idle.screensaver.ended, idle.idledThisCycle], [false, ["activity"], false], "the lock's time inside the grace, with somebody back: no lock, and the screensaver ends")
idle = idleStretch()
idle.reachLockTime()
eq([ran(idle.lockProcess), idle.screensaver.ended], ["karchy-system-lock", []], "the lock's time inside the grace, with nobody back: the session locks under the screensaver")
idle = idleStretch()
idle.endGrace()
idle.reachLockTime()
eq(ran(idle.lockProcess), "karchy-system-lock", "the lock's time after the grace: the session locks")

// ---- An app starts holding the screen awake (a video that starts playing:
// org.freedesktop.ScreenSaver, karchy-system-idle-inhibit) while the
// screensaver is up, with nobody there to dismiss it.
idle = idleStretch()
idle.endGrace()
idle.hold(true)
eq(idle.screensaver.ended, ["idle is held"], "an app that starts holding the screen awake ends the screensaver")
eq([idle.idledThisCycle, idle.lockTimer.running, ran(idle.wakeProcess)], [false, false, "karchy-system-wake"], "…and the idle stretch, with its lock")
idle.hold(false)
eq(idle.screensaver.ended.length, 1, "letting go changes nothing by itself: idle time counts afresh")
// Before the screensaver, and after the lock took it over, there is none of this service's to end.
idle = idleStretch({ screensaverStartedThisCycle: false, screensaverShown: false })
idle.hold(true)
eq([idle.screensaver.ended, idle.idledThisCycle], [[], false], "held before the screensaver: the stretch ends, nothing else")
idle = idleStretch({ idledThisCycle: false, screensaverStartedThisCycle: false })
idle.hold(true)
eq([idle.screensaver.ended, idle.wakeProcess.running], [[], false], "held with no idle stretch running: nothing happens")

// ---- Locked by hand, then idle: the lock screen turned the screen off. The
// monitor reports activity for a window that opens behind the lock (the
// compositor looks at its inhibitors again), with no input at all.
idle = idleStretch({ screensaverStartedThisCycle: false, screensaverShown: false, sessionLocked: () => true })
idle.screensaverLaunchGraceTimer.running = false
idle.active()
eq([idle.idledThisCycle, idle.wakeProcess.running], [false, false], "activity while locked ends the idle stretch and leaves the screen to the lock screen")

console.log("idle-service: ALL PASS")
