// The lock screen's service (shell/plugins/lock/Service.qml): what it decides
// when a password attempt ends, when the computer wakes, and when keys it
// never sees light the screen. Its own functions and handlers run here
// against stand-ins for PAM, the timers and the commands (tests/lib/qml-handlers.js).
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

console.log("lock-service: ALL PASS")
