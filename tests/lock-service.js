// The lock screen's service (shell/plugins/lock/Service.qml): what it decides
// when a password attempt ends, when the computer wakes, and when keys it
// never sees light the screen, and when its view (LockView.qml) shakes the
// field. Their own functions and handlers run here against stand-ins for PAM,
// the timers and the commands (tests/lib/qml-handlers.js).
// Usage: bun tests/lock-service.js "$PWD"
const assert = require("assert")
const root = process.argv[2] || "."
const { read, timer, process: command } = require("./lib/qml-handlers.js")
const qml = read(root + "/shell/plugins/lock/Service.qml")
const FingerprintModel = require(root + "/shell/plugins/lock/FingerprintModel.js")
const eq = (a, b, msg) => assert.deepStrictEqual(a, b, msg)

const PamResult = { Success: 0, Failed: 1, Error: 2, MaxTries: 3 }
const I18n = { t: key => key, tn: key => ({ arg: n => key + " " + n }), formatNumber: n => String(n) }

// ---- A password attempt is settled once (PAM may end one through both
// onError and onCompleted), and its password is dropped either way.
function passwordAttempt(events, properties) {
  const state = Object.assign({
    PamResult, I18n, Math,
    lockRequested: true, authenticatingPassword: true,
    enteredPassword: "secret", pendingPassword: "secret",
    failedAttempts: 0, failureMessage: "", lockoutMinutes: 0,
    woke: 0, unlocked: 0,
    runWake: () => { state.woke++ },
    finishUnlock: () => { state.unlocked++ }
  }, properties)
  qml.define(state, ["handlePasswordFailure"])
  const completed = qml.handler(state, "passwordPam", "onCompleted")
  const error = qml.handler(state, "passwordPam", "onError")
  for (const [kind, result] of events) kind === "error" ? error(result) : completed(result)
  return state
}

let attempt = passwordAttempt([["error", "x"], ["completed", PamResult.Error]])
eq(attempt.failedAttempts, 1, "onError then onCompleted is one wrong password")
eq([attempt.pendingPassword, attempt.enteredPassword, attempt.authenticatingPassword], ["", "", false], "…and the password is dropped")
eq(attempt.woke, 1, "…and the lock screen is woken once")

attempt = passwordAttempt([["completed", PamResult.Failed], ["error", "x"]])
eq(attempt.failedAttempts, 1, "onCompleted then onError is one wrong password")

// The wait pam_faillock gave is said, and a second report does not take it back.
attempt = passwordAttempt([["error", "x"], ["completed", PamResult.Failed]], { lockoutMinutes: 2 })
eq(attempt.failureMessage, "password.lockedOut 2", "the account's wait stays in the message when PAM reports twice")

attempt = passwordAttempt([["completed", PamResult.Failed]])
eq([attempt.failedAttempts, attempt.failureMessage], [1, "password.wrong"], "a wrong password")

attempt = passwordAttempt([["completed", PamResult.Success]])
eq([attempt.unlocked, attempt.failedAttempts, attempt.pendingPassword, attempt.authenticatingPassword], [1, 0, "", false], "the right password unlocks")

attempt = passwordAttempt([["completed", PamResult.Success], ["error", "x"]])
eq([attempt.unlocked, attempt.failedAttempts], [1, 0], "an error after the unlock is no wrong password")

// The lock already gone (the fingerprint unlocked meanwhile).
attempt = passwordAttempt([["error", "x"]], { lockRequested: false })
eq([attempt.failedAttempts, attempt.pendingPassword, attempt.authenticatingPassword, attempt.woke], [0, "", false, 0], "an error after the lock is gone drops the password and counts nothing")
attempt = passwordAttempt([["completed", PamResult.Success]], { lockRequested: false })
eq([attempt.unlocked, attempt.pendingPassword, attempt.authenticatingPassword], [0, "", false], "an answer after the lock is gone unlocks nothing")

// ---- The lock screen as a whole: its timers, the fingerprint reader's
// pause, and the commands that turn the screen off and on.
function lockScreen(properties) {
  const state = Object.assign({
    Date, Math, FingerprintModel,
    lockRequested: true, authenticatingPassword: false,
    screenDark: false, saverShown: false, saverWanted: false, blankWhenLocked: true,
    screensaver: null, idleService: null,
    resumedAtMs: 0,
    fingerprintConfigured: true, fingerprintAuthenticating: false, fingerprintPaused: false,
    fingerprintSleptWhilePaused: false, fingerprintRetryDueMs: Date.now() - 1000, fingerprintRetryBackoffMs: 250,
    fingerprintLastNudgeMs: 0, fingerprintLastSettleMs: 0, fingerprintResumedAtMs: 0, fingerprintUnreachedStreak: 0,
    fingerprintPam: { active: false },
    fingerprintRetryTimer: timer(),
    idleBlankTimer: timer({ idleMs: 5000, resumeMs: 15000, armedAt: 0 }),
    sleepWatchTimer: timer({ interval: 1000, lastTickMs: Date.now() }),
    wakeProcess: command(), blankProcess: command(), saverCheck: command(),
    events: [],
    logEvent: event => { state.events.push(event) },
    currentlyLocked: () => state.lockRequested
  }, properties)
  qml.define(state, ["resumeBlankMs", "armBlankTimer", "markResumed", "noteResumed", "wake", "runWake", "runBlank", "rest", "hideSaver",
    "pauseFingerprint", "resumeFingerprint", "nudgeFingerprint", "armFingerprintRetry", "noteFingerprintResumed"])
  return state
}

// ---- A resume. The screen the lock had turned off comes back on: opening
// the lid is no key press, so nothing else would turn it on.
let lock = lockScreen()
lock.runBlank()
eq([lock.screenDark, lock.fingerprintPaused, lock.blankProcess.running], [true, true, true], "left alone, the lock turns the screen off and rests the reader")
lock.noteResumed()
eq(lock.wakeProcess.running, true, "a resume turns a screen the lock had turned off back on")
eq(lock.screenDark, false, "…and the lock knows it is on")
eq([lock.fingerprintPaused, lock.fingerprintRetryTimer.running, lock.fingerprintRetryTimer.interval], [false, true, FingerprintModel.MATCH_RETRY_MS], "…with the reader back at once")
// The time a resume gets, less the moment this test took to ask.
const resumeTime = t => t.running && t.interval > 14000 && t.interval <= 15000
eq(resumeTime(lock.idleBlankTimer), true, "…and stays on for the time a resume gets")

// A lock screen that was lit keeps its screen as it is: no command runs.
lock = lockScreen()
lock.noteResumed()
eq([lock.wakeProcess.running, resumeTime(lock.idleBlankTimer)], [false, true], "a resume with the screen on runs nothing, and gives the same time")

// ---- A key the lock screen never sees. Hyprland turns the screen on for a
// volume key, and the key is Hyprland's own binding: the lock follows the
// compositor's idle time (lockIdleMonitor) to turn the screen off again.
function withIdleMonitor(state) {
  state.lockIdleMonitor = { isIdle: false, get enabled() { return qml.binding(state, "lockIdleMonitor", "enabled") } }
  const changed = qml.handler(state, "lockIdleMonitor", "onIsIdleChanged")
  state.input = quiet => { state.lockIdleMonitor.isIdle = quiet; changed() }
  const countdownEnded = qml.handler(state, "idleBlankTimer", "onTriggered")
  state.endCountdown = () => { state.idleBlankTimer.running = false; countdownEnded() }
  return state
}

lock = withIdleMonitor(lockScreen())
eq(lock.lockIdleMonitor.enabled, true, "the lock follows the compositor's idle time while locked")
lock.armBlankTimer()
lock.input(true)
lock.endCountdown()
eq([lock.screenDark, lock.fingerprintPaused, lock.blankProcess.running], [true, true, true], "left alone, the lock turns the screen off and rests the reader")

// The key wakes the lock as a key on it does: the reader is back at once,
// and the usual countdown runs.
lock.input(false)
eq([lock.screenDark, lock.wakeProcess.running], [false, true], "a key the lock never sees wakes it")
eq([lock.fingerprintPaused, lock.fingerprintRetryTimer.running, lock.fingerprintRetryTimer.interval], [false, true, FingerprintModel.MATCH_RETRY_MS], "…with the fingerprint reader back at once")
eq([lock.idleBlankTimer.running, lock.idleBlankTimer.interval], [true, 5000], "…and the usual countdown")

// More such keys while it is lit start nothing new.
const retries = lock.fingerprintRetryTimer.restarts
lock.wakeProcess.running = false
lock.input(true)
lock.input(false)
eq([lock.fingerprintRetryTimer.restarts, lock.wakeProcess.running], [retries, false], "keys while the lock is lit start no new attempt and no command")

// The countdown ending under such keys waits for them to stop, so the next
// one is a change the compositor reports.
lock.blankProcess.running = false
lock.endCountdown()
eq([lock.screenDark, lock.blankProcess.running, lock.idleBlankTimer.running], [false, false, false], "the countdown ending while keys still come rests nothing")
lock.input(true)
eq([lock.screenDark, lock.fingerprintPaused, lock.blankProcess.running], [true, true, true], "…and the lock rests once they have been quiet")

// A screen lit behind the lock's back while the compositor already counted
// input (a key right after the idle service turned the screen off) reports
// no change: the quiet that follows turns it off again.
lock.blankProcess.running = false
lock.input(true)
eq(lock.blankProcess.running, true, "a screen lit behind the lock's back goes off again once input is quiet")

// Where the power source has a screensaver, the lock screen left alone shows it.
lock = withIdleMonitor(lockScreen({ saverWanted: true }))
lock.armBlankTimer()
lock.endCountdown()
eq([lock.saverCheck.running, lock.blankProcess.running], [false, false], "with a screensaver, too, the countdown waits for input to be quiet")
lock.input(true)
eq([lock.saverCheck.running, lock.blankProcess.running], [true, false], "…then asks for the screensaver")
lock = withIdleMonitor(lockScreen({ saverShown: true }))
lock.input(false)
lock.input(true)
eq([lock.saverCheck.running, lock.blankProcess.running, lock.wakeProcess.running], [false, false, false], "a screensaver on the lock screen goes on through keys the lock never sees")

// Not while the lock screen is lit and counting down, checking a password, or showing the screensaver.
lock = withIdleMonitor(lockScreen())
lock.armBlankTimer()
lock.input(true)
eq(lock.blankProcess.running, false, "quiet input leaves a lit lock screen to its own countdown")
lock = withIdleMonitor(lockScreen({ screenDark: true, authenticatingPassword: true }))
lock.input(true)
eq(lock.blankProcess.running, false, "…and a password check to finish")
lock = withIdleMonitor(lockScreen({ lockRequested: false, screenDark: true }))
lock.input(true)
eq(lock.blankProcess.running, false, "…and does nothing once unlocked")
lock.input(false)
eq(lock.wakeProcess.running, false, "…also for input")
eq(lock.lockIdleMonitor.enabled, false, "the lock stops following idle time once unlocked")

// ---- The lid opening (karchy-system-lid-open asks `lock wake`): no key
// press, so the lock is told.
lock = lockScreen()
lock.runBlank()
eq(lock.wake(), "ok", "lock wake answers ok while locked")
eq([lock.screenDark, lock.wakeProcess.running, lock.fingerprintPaused], [false, true, false], "…and turns the screen on, with the reader back")
eq([lock.idleBlankTimer.running, lock.idleBlankTimer.interval, lock.resumedAtMs], [true, 5000, 0], "…for the usual countdown")
lock = lockScreen({ lockRequested: false })
eq([lock.wake(), lock.wakeProcess.running], ["unlocked", false], "unlocked, lock wake says so and leaves the screen to its caller")

// The lid opens as the computer wakes, before the sleep watch's next tick
// has seen the resume: it is the resume all the same.
lock = lockScreen()
lock.runBlank()
lock.sleepWatchTimer.running = true
lock.sleepWatchTimer.lastTickMs = Date.now() - 60000
lock.wake()
eq([lock.sleepWatchTimer.running, lock.resumedAtMs > 0], [false, true], "a wake that finds the computer slept is the resume")
eq(resumeTime(lock.idleBlankTimer), true, "…with the time a resume gets before the screen turns off")
eq([lock.fingerprintPaused, lock.fingerprintResumedAtMs > 0, lock.fingerprintRetryTimer.interval], [false, true, FingerprintModel.MATCH_RETRY_MS], "…and the reader's fresh start after a sleep")
// The watch running without a sleep (a lock request the idle service made).
lock = lockScreen()
lock.runBlank()
lock.sleepWatchTimer.running = true
lock.wake()
eq([lock.sleepWatchTimer.running, lock.resumedAtMs, lock.idleBlankTimer.interval], [true, 0, 5000], "a wake with no sleep behind it is no resume")

// ---- The view (LockView.qml): a wrong password shakes the field.
const view = read(root + "/shell/plugins/lock/LockView.qml")
function lockView(properties) {
  const state = Object.assign({
    viewReady: true, failedAttempts: 0, Style: { reduceMotion: false },
    shakeAnimation: { restarts: 0, stops: 0, restart() { this.restarts++ }, stop() { this.stops++ } },
    shakeTransform: { x: 0 }
  }, properties)
  const changed = view.handler(state, "root", "onFailedAttemptsChanged")
  state.attempts = n => { state.failedAttempts = n; changed() }
  return state
}

let field = lockView()
field.attempts(1)
field.attempts(2)
eq(field.shakeAnimation.restarts, 2, "each wrong password shakes the field")

// A new lock starts the count at 0: no shake, and a field caught mid-shake
// goes back to its place.
field.shakeTransform.x = -8
field.attempts(0)
eq([field.shakeAnimation.restarts, field.shakeAnimation.stops, field.shakeTransform.x], [2, 1, 0], "the count back at 0 shakes nothing and centres the field")

// A view made while the count is above 0 (a screen plugged in while locked).
field = lockView({ viewReady: false })
field.attempts(3)
eq(field.shakeAnimation.restarts, 0, "a view still being built does not shake")

// Animations off in Settings › Accessibility.
field = lockView({ Style: { reduceMotion: true } })
field.attempts(1)
eq([field.shakeAnimation.restarts, field.shakeTransform.x], [0, 0], "with animations off the field stays still")
eq(/duration: (?!Style\.duration\()/.test(view.source.slice(view.source.indexOf("id: shakeAnimation"), view.source.indexOf("PasswordInput {"))), false, "every step of the shake takes its time through Style.duration")

console.log("lock-service: ALL PASS")
