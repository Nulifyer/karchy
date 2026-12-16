import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Pam
import Quickshell.Services.UPower
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "FingerprintModel.js" as FingerprintModel
import "../screensaver"
import "../osd"
import "../panels/power" as PowerPanel

Item {
  id: root

  property var shell: null
  // The OSD's state (plugins/osd), for its card on the lock screen.
  readonly property var osd: shell && shell.panelLoaders && shell.panelLoaders["karchy.osd"] ? shell.panelLoaders["karchy.osd"].item : null
  property string karchyPath: ""

  readonly property string home: Quickshell.env("HOME")
  readonly property string stateHome: home + "/.local/state"
  readonly property string userName: Quickshell.env("USER") || Quickshell.env("LOGNAME")
  readonly property string currentBackgroundLink: stateHome + "/karchy/current/background"
  // The account picture, where /usr/lib/karchy/account-profile keeps it
  // (D-290), with "?<time it changed>" as Settings › Users shows it: the
  // file is replaced in place, and a new time reads it again instead of the
  // image cache's copy. Read at each lock and preview.
  readonly property string pictureFile: "/var/lib/AccountsService/icons/" + userName
  property string picturePath: ""
  function readPicture() {
    if (!pictureProc.running) pictureProc.running = true
  }
  Process {
    id: pictureProc
    command: ["stat", "-Lc", "%Y", root.pictureFile]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var changed = text.trim()
        root.picturePath = /^[0-9]+$/.test(changed) ? root.pictureFile + "?" + changed : ""
      }
    }
  }
  onPreviewVisibleChanged: if (previewVisible) readPicture()
  // The battery, on a machine with one (D-291). Charging as the power panel
  // and Settings › Power read it: plugged in and full, or held at the charge
  // limit, isn't charging.
  readonly property var battery: UPower.displayDevice
  readonly property bool hasBattery: !!(battery && battery.isPresent)
  readonly property int batteryPercent: hasBattery ? Math.round(Number(battery.percentage || 0) * 100) : 0
  readonly property bool batteryCharging: hasBattery && batteryReading.charging
  PowerPanel.BatteryReading { id: batteryReading }

  // The person's keyboard layouts, followed while the screen is locked
  // (D-291): the lock offers the switch when there are two or more.
  KeyboardLayouts {
    id: keyboardLayouts
    watching: root.locked || root.previewVisible
  }

  property bool lockRequested: false
  property bool pendingSessionLock: false
  property bool authenticatingPassword: false
  property bool fingerprintAuthenticating: false
  property bool passwordPamConfigured: false
  property bool fingerprintConfigured: false
  property int fingerprintUnreachedStreak: 0
  property bool fingerprintAttemptReachedDevice: false
  property bool fingerprintAttemptFastError: false
  property double fingerprintAttemptPromptedAtMs: 0
  property double fingerprintLastNudgeMs: 0
  property double fingerprintLastSettleMs: 0
  property double fingerprintResumedAtMs: 0
  // When the sleep watch last saw this lock come back from a suspend or
  // hibernation (wall clock), 0 when it hasn't.
  property double resumedAtMs: 0
  property int fingerprintProbeStreak: 0
  // While the lock has the displays off no new attempt starts, so the reader
  // isn't held awake all night; any wake starts it again.
  property bool fingerprintPaused: false
  // The sleep watch is stopped while paused, so a sleep seen after the
  // pre-suspend lock request is marked here instead.
  property bool fingerprintSleptWhilePaused: false
  // When the armed retry is due, so time spent blank counts toward it.
  property double fingerprintRetryDueMs: 0
  // The backoff the armed retry was set to; a wake shortens the timer to the
  // remaining wait, so the input guard reads the tier from here instead.
  property int fingerprintRetryBackoffMs: 0
  // Outputs the lock last saw, so only a display arriving counts as a wake.
  property int knownScreenCount: 0
  property bool previewVisible: false
  property string enteredPassword: ""
  property string pendingPassword: ""
  property string failureMessage: ""
  property int failedAttempts: 0
  property string backgroundPath: ""
  property string videoPosterPath: ""
  property int backgroundVersion: 0
  // The wallpaper file's mtime and size. The lock caches its wallpaper by
  // version, so a file overwritten in place must bump the version too.
  property string backgroundSignature: ""
  property string lastEvent: "init"
  property string lastEventAt: ""
  readonly property bool videoBackground: Util.isVideoPath(backgroundPath)
  property bool strandedLock: false
  property bool strandedLockResolved: false

  readonly property bool locked: lockRequested || sessionLock.locked || sessionLock.secure

  // Decisions read the lock state afresh. A property binding that missed a change
  // notification once reported locked after an unlock, and a lock request before
  // suspend then took that for done and never locked the session.
  function currentlyLocked() {
    return lockRequested || sessionLock.locked || sessionLock.secure
  }
  readonly property bool authenticating: authenticatingPassword || fingerprintAuthenticating
  // A prompt clears the unavailable notice before the attempt finishes.
  // Settings › Appearance › Lock screen; on unless turned off. The clock uses
  // 12-hour time when the bar's clock does, so the two never disagree.
  readonly property var lockConfig: shell && shell.shellConfig && shell.shellConfig.lock
    ? shell.shellConfig.lock : ({})
  readonly property bool showClock: lockConfig.clock !== false
  readonly property bool clockTwelveHour: {
    var layout = shell && shell.shellConfig && shell.shellConfig.bar ? shell.shellConfig.bar.layout : null
    if (!layout) return false
    for (var slot in layout) {
      var entries = layout[slot]
      if (!Array.isArray(entries)) continue
      for (var i = 0; i < entries.length; i++)
        if (entries[i] && entries[i].id === "karchy.clock")
          return /(^|[^h])h/.test(String(entries[i].format || "").replace(/'[^']*'/g, ""))
    }
    return false
  }
  // The lock turns the screen off shortly after it appears or was last used,
  // but only where a screen-off time is set for the power source in use
  // (Settings › Power, resolved by the idle service). With "Never" the lock
  // stays lit. Without the idle service the lock keeps turning it off.
  readonly property var idleService: shell && shell.serviceFor
    ? shell.serviceFor("karchy.idle") : null
  readonly property bool blankWhenLocked: !idleService || idleService.screenOffEnabled !== false
  // The screensaver (D-184). The lock screen draws it while saverShown: the
  // screensaver the session locked under goes on, and a lock screen left
  // alone shows it again 5 seconds after it was last used, where the power
  // source in use has a screensaver. A key, the pointer or a finger on the
  // reader brings the password field back.
  readonly property var screensaver: shell && shell.services ? shell.serviceFor("karchy.screensaver") : null
  readonly property bool saverWanted: !!screensaver && !!idleService && idleService.screensaverTimeoutSeconds > 0
  property bool saverShown: false
  // The lock turned the screen off, and nothing has woken it since.
  property bool screenDark: false

  function showSaver(reason) {
    if (!lockRequested || !screensaver || saverShown || screenDark) return
    saverShown = true
    screensaver.holdForLock(true)
    logEvent("screensaver: " + reason)
  }

  function hideSaver() {
    if (!saverShown) return
    saverShown = false
    if (screensaver) screensaver.holdForLock(false)
  }

  // The lock screen left alone: the screensaver where there is one and the
  // launcher lets it start (not turned off, not on a low battery), else the
  // screen off where a screen-off time is set.
  function rest() {
    if (saverWanted) {
      if (!saverCheck.running) saverCheck.running = true
      return
    }
    if (blankWhenLocked) runBlank()
  }

  // The idle service's screen-off time came while locked.
  function blankNow() {
    if (!lockRequested) return
    idleBlankTimer.stop()
    runBlank()
  }
  readonly property bool fingerprintUnavailable: FingerprintModel.isUnavailable(fingerprintProbeStreak) || (fingerprintConfigured && (!fingerprintAttemptReachedDevice || fingerprintAttemptFastError) && FingerprintModel.isUnavailable(fingerprintUnreachedStreak))

  function realScreenCount() {
    var screens = Quickshell.screens || []
    var count = 0

    for (var i = 0; i < screens.length; i++) {
      var screen = screens[i]
      if (screen && screen.name && screen.width > 0 && screen.height > 0) count += 1
    }

    return count
  }

  function hasRealScreen() {
    return realScreenCount() > 0
  }

  function queueSessionLock() {
    pendingSessionLock = true
    if (!sessionLockStabilizeTimer.running) logEvent("lock-pending: screen-stabilizing")
    sessionLockStabilizeTimer.restart()
    if (!pendingSessionLockTimer.running) pendingSessionLockTimer.start()
  }

  function requestSessionLock() {
    if (!lockRequested || sessionLock.locked || sessionLock.secure) return
    if (sessionLockStabilizeTimer.running) return

    if (!hasRealScreen()) {
      if (!pendingSessionLock || lastEvent !== "lock-pending: no-real-screen") logEvent("lock-pending: no-real-screen")
      pendingSessionLock = true
      if (!pendingSessionLockTimer.running) pendingSessionLockTimer.start()
      return
    }

    pendingSessionLock = false
    pendingSessionLockTimer.stop()
    sessionLock.locked = true
  }

  // ext-session-lock outlives its client, and a restart carries no lock over, so
  // a session locked this early may be an orphan behind Hyprland's failsafe. It
  // may also be another shell's live lock, which Hyprland would let this one
  // take over and then strand on exit, so the helper answers undetermined while
  // another locker runs. Outputs are often still absent here, so ask until the
  // answer means something.
  function checkStrandedLock() {
    if (strandedLockResolved || strandedLockCheckProc.running) return

    // A lock this shell took is nobody's orphan.
    if (currentlyLocked()) {
      strandedLockResolved = true
      return
    }

    strandedLockCheckProc.running = true
  }

  function recoverStrandedLock() {
    if (!strandedLock || currentlyLocked() || !passwordPamConfigured) return

    strandedLock = false
    logEvent("lock-stranded: recovering")
    beginLock()
  }

  function refreshBackground() {
    if (!readlinkProc.running) readlinkProc.running = true
  }

  function refreshPoster() {
    if (!root.videoBackground) {
      root.videoPosterPath = ""
      return
    }
    if (posterProc.running) return
    posterProc.sourcePath = root.backgroundPath
    posterProc.running = true
  }

  function refreshFingerprintStatus() {
    if (!fingerprintCheckProc.running) fingerprintCheckProc.running = true
  }

  // Only definitive enrollment results may disable authentication.
  function applyFingerprintProbe(text) {
    var status = FingerprintModel.classifyProbe(text)
    if (status === "unknown") {
      if (fingerprintConfigured) return
      fingerprintProbeStreak += 1
      if (lockRequested) {
        fingerprintRecheckTimer.interval = FingerprintModel.retryDelayMs(fingerprintProbeStreak)
        fingerprintRecheckTimer.restart()
      }
      return
    }
    fingerprintProbeStreak = 0
    fingerprintRecheckTimer.stop()
    fingerprintConfigured = status === "yes"
    if (lockRequested && fingerprintConfigured) {
      // A pending retry already owns the next attempt.
      if (!fingerprintRetryTimer.running) startFingerprint()
    } else if (!fingerprintConfigured) {
      // abort() delivers no completion signal, so close the attempt here
      // too; settle returns before arming a retry while unconfigured.
      if (fingerprintPam.active) fingerprintPam.abort()
      settleFingerprintAttempt()
      fingerprintRetryTimer.stop()
    }
  }

  function logEvent(event) {
    lastEvent = event
    lastEventAt = new Date().toISOString()
    console.log("karchy lock " + lastEventAt + " " + event)
  }

  function resetAuthenticationState() {
    enteredPassword = ""
    pendingPassword = ""
    failureMessage = ""
    failedAttempts = 0
    authenticatingPassword = false
    fingerprintAuthenticating = false
    fingerprintUnreachedStreak = 0
    fingerprintAttemptFastError = false
    fingerprintAttemptPromptedAtMs = 0
    fingerprintLastNudgeMs = 0
    fingerprintLastSettleMs = 0
    fingerprintResumedAtMs = 0
    resumedAtMs = 0
    fingerprintProbeStreak = 0
    fingerprintPaused = false
    fingerprintSleptWhilePaused = false
    fingerprintRecheckTimer.stop()
    fingerprintRetryTimer.stop()
    fingerprintReachTimer.stop()
    sleepWatchTimer.stop()
    if (passwordPam.active) passwordPam.abort()
    if (fingerprintPam.active) fingerprintPam.abort()
  }

  function beginLock() {
    if (!passwordPamConfigured) {
      logEvent("lock-denied: missing-pam")
      return false
    }

    resetAuthenticationState()
    screenDark = false
    lockRequested = true
    // Here, not on `locked`: that binding can stay true after an unlock (see
    // currentlyLocked), and the next lock would show the picture before.
    readPicture()
    // Locking under the screensaver: it goes on, on the lock screen.
    // Under one whose screen has already turned off, the screen stays off.
    if (screensaver && screensaver.overlayShown && screensaver.paused) screenDark = true
    else if (screensaver && screensaver.overlayShown) showSaver("locked under it")
    else armBlankTimer()
    logEvent("lock-requested")
    queueSessionLock()

    Qt.callLater(function() {
      root.refreshBackground()
      root.refreshFingerprintStatus()
    })

    return true
  }

  // logind's LockedHint for this session follows the lock (D-198), for
  // `loginctl` and anything else that asks whether the session is locked.
  // One call at a time; the last state asked for is the one that stays.
  property bool lockedHintSent: false
  property bool lockedHintWanted: false
  function setLockedHint(value) {
    lockedHintWanted = value
    if (lockedHintProc.running || lockedHintSent === value) return
    lockedHintProc.value = value
    lockedHintProc.running = true
  }

  function finishUnlock() {
    if (!root.currentlyLocked()) return

    lockRequested = false
    pendingSessionLock = false
    sessionLockStabilizeTimer.stop()
    pendingSessionLockTimer.stop()
    resetAuthenticationState()
    idleBlankTimer.stop()
    hideSaver()
    sessionLock.locked = false
    logEvent("unlocked")
    setLockedHint(false)
    runWake()
  }

  // Right after a resume the screen stays on for the normal screen-off time
  // (Settings › Power), at least resumeMs, before the 5 seconds of D-100
  // apply again: the person who just opened the lid or pressed a key needs
  // time to start typing. Every arm in that window (the screen coming back,
  // a key, a failed password) waits at least until it ends.
  function resumeBlankMs() {
    var screenOff = idleService && idleService.screenOffTimeoutSeconds > 0
      ? idleService.screenOffTimeoutSeconds * 1000 : 0
    return Math.max(idleBlankTimer.resumeMs, screenOff)
  }

  function armBlankTimer(delayMs) {
    if (!blankWhenLocked && !saverWanted) {
      idleBlankTimer.stop()
      return
    }
    var now = Date.now()
    var delay = delayMs || idleBlankTimer.idleMs
    var sinceResume = now - resumedAtMs
    var window = resumeBlankMs()
    if (resumedAtMs > 0 && sinceResume >= 0 && sinceResume < window)
      delay = Math.max(delay, window - sinceResume)
    idleBlankTimer.interval = delay
    idleBlankTimer.armedAt = now
    idleBlankTimer.restart()
  }

  // A suspend or hibernation ended while locked.
  function markResumed() {
    resumedAtMs = Date.now()
    logEvent("resumed: screen off in " + Math.round(resumeBlankMs() / 1000) + "s unless used")
    if (fingerprintPaused) fingerprintSleptWhilePaused = true
  }

  // The sleep watch saw it.
  function noteResumed() {
    markResumed()
    // A screen the lock had turned off stays off through the resume, and
    // opening the lid is no input that turns it on.
    if (screenDark) {
      runWake()
      return
    }
    resumeFingerprint()
    armBlankTimer()
  }

  // This session is on screen again after someone switched to another
  // console or another person's desktop (karchy-session-lock-watch). Hyprland
  // shows the last frame it drew before the switch, which is the desktop
  // when the session locked while away, until something redraws: so the lock
  // screen comes up, the screen on, and Hyprland draws everything again
  // (D-198).
  property bool redrawAfterWake: false
  function returnToSession() {
    if (!currentlyLocked()) return
    logEvent("session-on-screen-again")
    // The redraw follows the screen coming on (wakeProcess).
    redrawAfterWake = true
    runWake()
  }

  function runWake() {
    // A wake can come before the sleep watch's next tick has seen the resume
    // (the lid opening does): it is the resume all the same, with its longer
    // time before the screen turns off and the reader's fresh start.
    if (lockRequested && sleepWatchTimer.running
        && FingerprintModel.spannedSleep(Date.now() - sleepWatchTimer.lastTickMs, sleepWatchTimer.interval)) {
      sleepWatchTimer.stop()
      markResumed()
    }
    hideSaver()
    screenDark = false
    if (!wakeProcess.running) wakeProcess.running = true
    if (lockRequested) armBlankTimer()
    resumeFingerprint()
    nudgeFingerprint()
  }

  // An attempt already running is left to finish under its own timeouts, so
  // a slow claim still completes; only the next one waits for a wake.
  function pauseFingerprint() {
    if (fingerprintPaused) return
    fingerprintPaused = true
    fingerprintRetryTimer.stop()
  }

  // The retry keeps whatever backoff was armed, counting the time spent blank,
  // so a failing reader still gets its idle window; after a sleep it recovers
  // at once, as the sleep watch does.
  function resumeFingerprint() {
    if (!fingerprintPaused) return
    fingerprintPaused = false
    if (fingerprintSleptWhilePaused) {
      fingerprintSleptWhilePaused = false
      noteFingerprintResumed()
      fingerprintRetryBackoffMs = FingerprintModel.MATCH_RETRY_MS
      fingerprintRetryTimer.interval = FingerprintModel.MATCH_RETRY_MS
    } else {
      fingerprintRetryTimer.interval = Math.max(FingerprintModel.MATCH_RETRY_MS, fingerprintRetryDueMs - Date.now())
    }
    if (lockRequested && fingerprintConfigured && !fingerprintAuthenticating) fingerprintRetryTimer.restart()
  }

  // karchy-system-sleep-lock asks for the lock before every suspend and
  // hibernation, so a lock request starts a short watch for one: a resume can
  // light the panel with no input to wake the lock, and the screen should stay
  // on for a while after it (resumeBlankMs), with the reader back. The idle
  // service makes the same request without sleeping, so the sleep has to be
  // seen.
  function watchForSleep() {
    if (!lockRequested) return
    // logind holds a suspend for its inhibitor delay, at most 15 seconds here.
    sleepWatchTimer.ticksLeft = 20
    sleepWatchTimer.lastTickMs = Date.now()
    sleepWatchTimer.restart()
  }

  // User activity advances retries without recreating a busy retry loop.
  function nudgeFingerprint() {
    if (!lockRequested) return
    if (!fingerprintConfigured && fingerprintRecheckTimer.running) {
      var now = Date.now()
      if (FingerprintModel.shouldNudge(now, fingerprintLastNudgeMs, now - FingerprintModel.IDLE_CLEAR_MS, fingerprintRecheckTimer.interval)) {
        fingerprintLastNudgeMs = now
        fingerprintRecheckTimer.interval = FingerprintModel.MATCH_RETRY_MS
        fingerprintRecheckTimer.restart()
      }
      return
    }
    if (!fingerprintConfigured) return
    if (fingerprintPam.active || fingerprintAuthenticating) return
    if (!fingerprintRetryTimer.running) return
    var now = Date.now()
    if (!FingerprintModel.shouldNudge(now, fingerprintLastNudgeMs, fingerprintLastSettleMs, fingerprintRetryBackoffMs)) return
    fingerprintLastNudgeMs = now
    armFingerprintRetry(FingerprintModel.MATCH_RETRY_MS)
  }


  function armFingerprintRetry(delayMs) {
    fingerprintRetryTimer.interval = delayMs
    fingerprintRetryBackoffMs = delayMs
    fingerprintRetryDueMs = Date.now() + delayMs
    if (!fingerprintPaused) fingerprintRetryTimer.restart()
  }

  // Reset pre-sleep failures while the resume hook restarts fprintd.
  function noteFingerprintResumed() {
    var now = Date.now()
    if (FingerprintModel.inResumeGrace(now, fingerprintResumedAtMs)) return
    logEvent("fingerprint-resume: streak=" + fingerprintUnreachedStreak)
    fingerprintResumedAtMs = now
    fingerprintUnreachedStreak = 0
  }

  // A suspended PAM conversation may be orphaned by the daemon restart.
  function restartFingerprintAfterSleep() {
    noteFingerprintResumed()
    if (fingerprintAuthenticating || fingerprintPam.active) {
      if (fingerprintPam.active) fingerprintPam.abort()
      settleFingerprintAttempt()
      return
    }
    if (!fingerprintRetryTimer.running) return
    armFingerprintRetry(FingerprintModel.MATCH_RETRY_MS)
  }

  function runBlank() {
    hideSaver()
    screenDark = true
    pauseFingerprint()
    if (!blankProcess.running) blankProcess.running = true
  }

  // The power key pressed while locked (shell.qml): the power menu can't
  // open over the lock, so the lock says so for a few seconds.
  property bool powerMenuNotice: false
  function showPowerMenuNotice() {
    runWake()
    powerMenuNotice = true
    powerMenuNoticeTimer.restart()
  }

  Timer {
    id: powerMenuNoticeTimer
    interval: 5000
    onTriggered: root.powerMenuNotice = false
  }

  function submitPassword(value) {
    var password = String(value || "")
    if (!lockRequested || authenticatingPassword || password.length === 0) return

    runWake()
    pendingPassword = password
    failureMessage = ""
    lockoutMinutes = 0
    authenticatingPassword = true

    if (!passwordPam.start()) {
      handlePasswordFailure()
      return
    }

    Qt.callLater(respondToPasswordPrompt)
  }

  function respondToPasswordPrompt() {
    if (!authenticatingPassword || !passwordPam.active || !passwordPam.responseRequired) return
    passwordPam.respond(pendingPassword)
  }

  // PAM can end one attempt through both onError and onCompleted: an attempt
  // is settled once, and the password it held is dropped even when the lock
  // is already gone.
  function handlePasswordFailure() {
    if (!authenticatingPassword) return

    authenticatingPassword = false
    pendingPassword = ""
    if (!lockRequested) return

    enteredPassword = ""
    failedAttempts += 1
    failureMessage = lockoutMinutes > 0
      ? I18n.tn("password.lockedOut", lockoutMinutes).arg(I18n.formatNumber(lockoutMinutes))
      : I18n.t("password.wrong")
    lockoutMinutes = 0
    runWake()
  }

  // pam_faillock's preauth, while too many wrong passwords hold the account,
  // says so before any prompt: "The account is locked due to 10 failed
  // logins." then "(2 minutes left to unlock)": the wait in whole minutes is
  // the number in parentheses, which PAM's translations keep.
  property int lockoutMinutes: 0
  function notePasswordPamMessage() {
    if (!authenticatingPassword || passwordPam.responseRequired) return
    var wait = String(passwordPam.message || "").match(/\(\D*(\d+)/)
    if (wait) lockoutMinutes = Math.max(1, parseInt(wait[1], 10))
  }

  function startFingerprint() {
    if (!lockRequested || !sessionLock.secure || !fingerprintConfigured || fingerprintPaused) return
    if (fingerprintPam.active || fingerprintAuthenticating) return

    fingerprintAuthenticating = true
    fingerprintAttemptReachedDevice = false
    fingerprintAttemptFastError = false
    fingerprintAttemptPromptedAtMs = 0
    if (!fingerprintPam.start()) {
      // Pace a failed start while checking whether its PAM configuration was
      // removed; a definitive "no" stops retries and hides the indicator.
      settleFingerprintAttempt()
      refreshFingerprintStatus()
      return
    }
    // Bound claims that never prompt; a normal verify waits for a finger
    // under pam_fprintd's own timeout after reaching the reader.
    fingerprintReachTimer.restart()
  }

  // A prompt proves the claim landed, so stop waiting for reachability.
  function noteFingerprintReachedDevice() {
    if (fingerprintAttemptReachedDevice) return
    fingerprintAttemptReachedDevice = true
    fingerprintAttemptPromptedAtMs = Date.now()
    fingerprintReachTimer.stop()
  }

  // abort() gives no completion signal; settle the attempt here.
  function timeoutFingerprintReach() {
    logEvent("fingerprint-reach-timeout")
    if (fingerprintPam.active) fingerprintPam.abort()
    settleFingerprintAttempt()
  }

  // onError and onCompleted can both fire; settle each attempt once.
  function settleFingerprintAttempt(deviceError) {
    if (!fingerprintAuthenticating) return
    fingerprintAuthenticating = false
    fingerprintReachTimer.stop()
    if (!lockRequested || !fingerprintConfigured) return

    // An error can arrive before the sleep watcher notices the wall-clock gap.
    var now = Date.now()
    fingerprintAttemptFastError = !!deviceError && fingerprintAttemptReachedDevice && now - fingerprintAttemptPromptedAtMs < FingerprintModel.FAST_ERROR_MS
    var usableAttempt = fingerprintAttemptReachedDevice && !fingerprintAttemptFastError
    if (!usableAttempt && fingerprintSleepWatch.running
        && FingerprintModel.spannedSleep(now - fingerprintSleepWatch.lastTickMs, fingerprintSleepWatch.interval)) {
      noteFingerprintResumed()
    }

    // Reached attempts are the steady state (one per swipe window), so only
    // the misses and the recovery from them leave a trace.
    var previousStreak = fingerprintUnreachedStreak
    var inGrace = FingerprintModel.inResumeGrace(now, fingerprintResumedAtMs)
    fingerprintUnreachedStreak = FingerprintModel.nextStreak(previousStreak, usableAttempt, inGrace)
    if (!usableAttempt) {
      var crossed = !FingerprintModel.isUnavailable(previousStreak) && FingerprintModel.isUnavailable(fingerprintUnreachedStreak)
      logEvent((crossed ? "fingerprint-unavailable" : "fingerprint-unreached") + ": streak=" + fingerprintUnreachedStreak)
    } else if (previousStreak > 0) {
      logEvent("fingerprint-recovered: streak=" + previousStreak)
    }
    fingerprintLastSettleMs = now
    armFingerprintRetry(FingerprintModel.retryDelayMs(fingerprintUnreachedStreak))
  }

  function handleFingerprintFinished(result) {
    if (result === PamResult.Success && lockRequested) {
      // A match after a run of misses is the recovery too; the unlock resets
      // the streak without settling, so log it here or it leaves no trace.
      if (fingerprintUnreachedStreak > 0) logEvent("fingerprint-recovered: streak=" + fingerprintUnreachedStreak)
      finishUnlock()
    } else {
      settleFingerprintAttempt(result === PamResult.Error)
    }
  }

  WlSessionLock {
    id: sessionLock

    locked: false

    onSecureStateChanged: {
      root.logEvent("secure=" + secure)
      if (secure) {
        // Every screen shows the lock now: the overlay it locked under can go.
        if (root.screensaver) root.screensaver.end("locked")
        root.pendingSessionLock = false
        sessionLockStabilizeTimer.stop()
        pendingSessionLockTimer.stop()
        root.setLockedHint(true)
        root.startFingerprint()
      }
    }

    onLockStateChanged: {
      root.logEvent("session-locked=" + locked)

      if (locked) {
        root.pendingSessionLock = false
        sessionLockStabilizeTimer.stop()
        pendingSessionLockTimer.stop()
      }

      if (!locked && root.lockRequested) {
        root.hideSaver()
        root.lockRequested = false
        root.pendingSessionLock = false
        sessionLockStabilizeTimer.stop()
        pendingSessionLockTimer.stop()
        root.resetAuthenticationState()
        root.setLockedHint(false)
        root.runWake()
      }
    }

    WlSessionLockSurface {
      id: lockSurface
      color: Commons.Color.background

      LockView {
        id: lockView
        anchors.fill: parent
        // Right-to-left languages read this window mirrored. Set here, on the
        // surface's only child: the surface's contentItem can't be bound to.
        LayoutMirroring.enabled: Commons.I18n.rightToLeft
        LayoutMirroring.childrenInherit: true
        backgroundPath: root.backgroundPath
        videoPosterPath: root.videoPosterPath
        backgroundVersion: root.backgroundVersion
        fingerprintConfigured: root.fingerprintConfigured || root.fingerprintUnavailable
        fingerprintUnavailable: root.fingerprintUnavailable
        showClock: root.showClock
        clockTwelveHour: root.clockTwelveHour
        picturePath: root.picturePath
        layouts: keyboardLayouts.layouts
        activeLayout: keyboardLayouts.active
        hasBattery: root.hasBattery
        batteryPercent: root.batteryPercent
        batteryCharging: root.batteryCharging
        onNextLayoutRequested: keyboardLayouts.next()
        authenticatingPassword: root.authenticatingPassword
        failureMessage: root.failureMessage
        failedAttempts: root.failedAttempts
        powerMenuNotice: root.powerMenuNotice
        inputEnabled: root.lockRequested
        loadBackground: root.locked
        passwordText: root.enteredPassword
        onPasswordTextEdited: function(password) { root.enteredPassword = password }
        onSubmitPassword: function(password) { root.submitPassword(password) }
        onClearFailureRequested: root.failureMessage = ""
        onWakeRequested: root.runWake()
      }

      // Over the lock screen while it rests; input still reaches the lock
      // view under it, which wakes it.
      Loader {
        anchors.fill: parent
        active: root.saverShown
        sourceComponent: ScreensaverView { saver: root.screensaver }
      }

      MouseArea {
        anchors.fill: parent
        visible: root.saverShown
        acceptedButtons: Qt.NoButton
        cursorShape: Qt.BlankCursor
      }

      // The volume and brightness keys work while locked, and the lock hides
      // the OSD's own overlay: its card shows here instead.
      Loader {
        anchors.fill: parent
        active: !!root.osd && root.osd.opened
        sourceComponent: Item {
          OsdCard {
            osd: root.osd
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.bottom
            anchors.bottomMargin: Style.spacing.osdBottomMargin
          }
        }
      }
    }
  }

  PanelWindow {
    id: previewWindow
    // Right-to-left languages read this window mirrored.
    Binding { target: previewWindow.contentItem; property: "LayoutMirroring.enabled"; value: Commons.I18n.rightToLeft }
    Binding { target: previewWindow.contentItem; property: "LayoutMirroring.childrenInherit"; value: true }

    visible: root.previewVisible
    anchors { top: true; bottom: true; left: true; right: true }
    color: "transparent"
    WlrLayershell.namespace: "karchy-lock-preview"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive
    exclusionMode: ExclusionMode.Ignore

    LockView {
      anchors.fill: parent
      backgroundPath: root.backgroundPath
      videoPosterPath: root.videoPosterPath
      backgroundVersion: root.backgroundVersion
      fingerprintConfigured: root.fingerprintConfigured || root.fingerprintUnavailable
      fingerprintUnavailable: root.fingerprintUnavailable
      showClock: root.showClock
      clockTwelveHour: root.clockTwelveHour
      picturePath: root.picturePath
      layouts: keyboardLayouts.layouts
      activeLayout: keyboardLayouts.active
      hasBattery: root.hasBattery
      batteryPercent: root.batteryPercent
      batteryCharging: root.batteryCharging
      authenticatingPassword: false
      failureMessage: ""
      failedAttempts: 0
      inputEnabled: false
      loadBackground: root.previewVisible
      passwordText: ""
    }

    MouseArea {
      anchors.fill: parent
      acceptedButtons: Qt.LeftButton | Qt.RightButton
      onClicked: root.previewVisible = false
    }
  }

  PamContext {
    id: passwordPam
    config: "karchy-lock-password"
    user: root.userName

    onResponseRequiredChanged: root.respondToPasswordPrompt()
    onPamMessage: {
      root.notePasswordPamMessage()
      root.respondToPasswordPrompt()
    }

    onCompleted: function(result) {
      if (!root.authenticatingPassword) return
      if (result !== PamResult.Success) {
        root.handlePasswordFailure()
        return
      }

      root.authenticatingPassword = false
      root.pendingPassword = ""
      if (root.lockRequested) root.finishUnlock()
    }

    onError: function(error) {
      root.handlePasswordFailure()
    }
  }

  PamContext {
    id: fingerprintPam
    config: "karchy-lock-fingerprint"
    user: root.userName

    onPamMessage: {
      if (!messageIsError) root.noteFingerprintReachedDevice()
    }

    onCompleted: function(result) {
      root.handleFingerprintFinished(result)
    }

    onError: function(error) {
      root.settleFingerprintAttempt(true)
    }
  }

  // The lock only starts decoding its wallpaper once locked, and a machine
  // suspending right after locking froze that decode partway: waking showed
  // the password field on a bare background, then the wallpaper popped in.
  // Keep each screen's lock wallpaper decoded in the image cache ahead of
  // time, as the lock view requests it (same URL, the screen's logical size,
  // PreserveAspectCrop), so the lock draws it on its first frame.
  readonly property string lockWallpaperPath: videoBackground ? videoPosterPath : backgroundPath
  readonly property string lockWallpaperUrl: lockWallpaperPath && !Util.isVideoPath(lockWallpaperPath)
    ? Util.fileUrl(lockWallpaperPath) + (backgroundVersion ? "?v=" + backgroundVersion : "")
    : ""

  Variants {
    model: Quickshell.screens

    Image {
      required property var modelData
      visible: false
      source: root.lockWallpaperUrl
      sourceSize.width: modelData.width
      sourceSize.height: modelData.height
      fillMode: Image.PreserveAspectCrop
      asynchronous: true
      cache: true
    }
  }

  Timer {
    id: fingerprintRetryTimer
    interval: FingerprintModel.MATCH_RETRY_MS
    repeat: false
    onTriggered: root.startFingerprint()
  }

  // Detect resume both during an active attempt and during backoff.
  Timer {
    id: fingerprintSleepWatch
    interval: 1000
    repeat: true
    running: root.lockRequested && root.fingerprintConfigured && (!root.fingerprintPaused || root.fingerprintAuthenticating)
    property double lastTickMs: 0
    onRunningChanged: lastTickMs = Date.now()
    onTriggered: {
      var now = Date.now()
      var slept = FingerprintModel.spannedSleep(now - lastTickMs, interval)
      lastTickMs = now
      if (slept) root.restartFingerprintAfterSleep()
    }
  }

  // Timers stand still through a suspend, so the first tick after a resume
  // sees the wall clock jump. Runs only for the seconds after a lock request
  // that a suspend can take to begin.
  Timer {
    id: sleepWatchTimer
    interval: 1000
    repeat: true
    property int ticksLeft: 0
    property double lastTickMs: 0
    onTriggered: {
      var now = Date.now()
      var slept = FingerprintModel.spannedSleep(now - lastTickMs, interval)
      lastTickMs = now
      if (slept) {
        stop()
        if (root.lockRequested) root.noteResumed()
      } else if (--ticksLeft <= 0) {
        stop()
      }
    }
  }

  Timer {
    id: fingerprintReachTimer
    interval: FingerprintModel.REACH_TIMEOUT_MS
    repeat: false
    onTriggered: root.timeoutFingerprintReach()
  }

  Process {
    id: readlinkProc
    command: ["bash", "-c", "path=$(readlink -f -- \"$1\") && printf '%s\\n%s\\n' \"$path\" \"$(stat -Lc %Y:%s -- \"$path\" 2>/dev/null)\"", "_", root.currentBackgroundLink]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var lines = String(text || "").split("\n")
        var next = String(lines[0] || "").trim()
        var signature = String(lines[1] || "").trim()
        if (next !== root.backgroundPath) {
          root.videoPosterPath = ""
          root.backgroundPath = next
          root.backgroundSignature = signature
          root.backgroundVersion += 1
        } else if (signature !== root.backgroundSignature) {
          root.backgroundSignature = signature
          root.backgroundVersion += 1
        }
        root.refreshPoster()
      }
    }
  }

  Process {
    id: posterProc
    property string sourcePath: ""
    command: ["bash", Quickshell.env("KARCHY_PATH") + "/shell/plugins/lock/poster.sh", sourcePath]
    stdout: StdioCollector { id: posterOutput; waitForEnd: true }
    onExited: function(exitCode) {
      if (sourcePath !== root.backgroundPath) {
        root.refreshPoster()
      } else {
        root.videoPosterPath = exitCode === 0 ? String(posterOutput.text || "").trim() : ""
      }
    }
  }

  // Keep fprintd errors distinguishable from an explicit empty enrollment.
  Process {
    id: fingerprintCheckProc
    command: ["bash", "-c", "if [[ -f /etc/pam.d/karchy-lock-fingerprint ]] && command -v fprintd-list >/dev/null 2>&1; then LC_ALL=C fprintd-list \"$USER\" 2>&1; else echo no; fi"]
    stdout: StdioCollector { id: fingerprintCheckStdout; waitForEnd: true }
    onExited: root.applyFingerprintProbe(fingerprintCheckStdout.text)
  }

  // Retries a probe that could not reach fprintd, paced like the attempt
  // retries so a daemon that stays unreachable is asked about ever less often.
  Timer {
    id: fingerprintRecheckTimer
    interval: FingerprintModel.ERROR_RETRY_BASE_MS
    repeat: false
    onTriggered: root.refreshFingerprintStatus()
  }

  Process {
    id: strandedLockCheckProc
    // $PPID is this shell: a crash re-execs in place, so its pid is the one to skip.
    command: ["bash", "-c", "karchy-hyprland-session-lock-stranded \"$PPID\""]
    onExited: function(exitCode) {
      // No output to read the lock off yet.
      if (exitCode === 2) return

      root.strandedLockResolved = true

      // A lock taken while this was in flight is this shell's own.
      root.strandedLock = exitCode === 0 && !root.currentlyLocked()
      root.recoverStrandedLock()
    }
  }

  Process {
    id: lockedHintProc
    property bool value: false
    command: ["karchy-session-lock-watch", "--locked-hint", value ? "true" : "false"]
    onExited: function(exitCode) {
      if (exitCode !== 0) return
      root.lockedHintSent = value
      if (root.lockedHintWanted !== value) root.setLockedHint(root.lockedHintWanted)
    }
  }

  Process {
    id: wakeProcess
    command: ["bash", "-c", "karchy-system-wake"]
    onExited: if (root.redrawAfterWake) redrawProcess.running = true
  }

  Process {
    id: redrawProcess
    command: ["hyprctl", "dispatch", "hl.dsp.force_renderer_reload()"]
    onRunningChanged: if (running) root.redrawAfterWake = false
  }

  Process {
    id: blankProcess
    command: ["bash", "-c", "karchy-brightness-keyboard off; karchy-brightness-display off"]
  }

  Timer {
    id: idleBlankTimer
    readonly property int idleMs: 5000
    // A resume reaches this as soon as the kernel thaws, seconds before the
    // panel lights (on NVIDIA it waits out a VT switch and a modeset), so the
    // idle run-up blanked the lock just as it appeared.
    readonly property int resumeMs: 15000
    interval: idleMs
    repeat: false
    property double armedAt: 0
    onTriggered: {
      // A countdown frozen by suspend fires right after resume, which would
      // blank the freshly woken unlock screen under the user. Wall-clock time
      // exposes the gap: take a fresh run-up instead of blanking.
      if (Date.now() - armedAt > interval + 2000) {
        root.resumedAtMs = Date.now()
        root.armBlankTimer()
        return
      }
      // The lock rests only once input is quiet, so the next input, even a
      // key bound in Hyprland that never reaches the lock screen, is one
      // lockIdleMonitor reports. It rests the lock when the quiet time ends.
      if (lockIdleMonitor.enabled && !lockIdleMonitor.isIdle) return
      // Only a password check in flight should hold the display up. The
      // fingerprint PAM stays armed for the whole lock, so gating on
      // `authenticating` here would keep the panel lit until unlock.
      if (root.lockRequested && !root.authenticatingPassword) root.rest()
    }
  }

  // Whether the screensaver may start now (karchy-launch-screensaver check).
  // A lock screen used meanwhile has armed the timer again and stays as it is.
  Process {
    id: saverCheck
    command: ["karchy-launch-screensaver", "check"]
    onExited: function(exitCode) {
      if (!root.lockRequested || root.authenticatingPassword || idleBlankTimer.running) return
      if (exitCode === 0) root.showSaver("left alone")
      else if (root.blankWhenLocked) root.runBlank()
    }
  }

  // Hyprland turns the screen on for any key, and a key bound there (volume,
  // brightness, the power key) never reaches the lock screen: nothing counted
  // down again or brought the rested fingerprint reader back. So the lock
  // follows the compositor's own idle time. Input with the screen off wakes
  // the lock as a key on it does. Once input has been quiet for the usual few
  // seconds with no countdown pending, a screen meant to be off goes off
  // again, and a lock screen whose countdown ended under that input rests.
  IdleMonitor {
    id: lockIdleMonitor
    enabled: root.lockRequested
    timeout: idleBlankTimer.idleMs / 1000
    respectInhibitors: false
    onIsIdleChanged: {
      if (!root.lockRequested) return
      if (isIdle) {
        if (root.authenticatingPassword || idleBlankTimer.running) return
        if (root.screenDark) root.runBlank()
        else if (!root.saverShown) root.rest()
      } else if (root.screenDark) {
        root.runWake()
      }
    }
  }

  Timer {
    id: sessionLockStabilizeTimer
    interval: 500
    repeat: false
    onTriggered: root.requestSessionLock()
  }

  Timer {
    id: pendingSessionLockTimer
    interval: 100
    repeat: true
    onTriggered: root.requestSessionLock()
  }

  Timer {
    id: strandedLockRetryTimer
    interval: 500
    repeat: true
    // Covers the compositor settling; screens coming back re-arm it.
    readonly property int budget: 20
    property int remaining: 20
    running: !root.strandedLockResolved && remaining > 0

    function rearm() {
      if (!root.strandedLockResolved) remaining = budget
    }

    onTriggered: {
      remaining -= 1
      root.checkStrandedLock()
    }
  }

  Connections {
    target: Quickshell
    function onScreensChanged() {
      var screens = root.realScreenCount()
      if (screens > root.knownScreenCount) {
        root.resumeFingerprint()
        if (root.lockRequested) root.armBlankTimer()
      }
      root.knownScreenCount = screens
      root.requestSessionLock()

      // A monitor still coming up has no workspace, so cannot answer yet.
      strandedLockRetryTimer.rearm()
      root.checkStrandedLock()
    }
  }

  onAuthenticatingPasswordChanged: {
    if (!lockRequested) return
    if (authenticatingPassword) idleBlankTimer.stop()
    else armBlankTimer()
  }

  // The screen-off time changed while locked: Settings, or the charger pulled
  // or plugged in. A screen already off stays off until it is used.
  // The screensaver's time changed while locked (the charger, or Settings):
  // one the source no longer has gives way to the lock screen.
  onSaverWantedChanged: {
    if (!lockRequested) return
    if (!saverWanted && saverShown) {
      hideSaver()
      armBlankTimer()
    } else if (saverWanted && !saverShown && !screenDark && !authenticatingPassword && !idleBlankTimer.running) {
      armBlankTimer()
    }
  }

  onBlankWhenLockedChanged: {
    if (!lockRequested) return
    if ((blankWhenLocked || saverWanted) && !authenticatingPassword) armBlankTimer()
    else if (!blankWhenLocked && !saverWanted) idleBlankTimer.stop()
  }

  FileView {
    path: "/etc/pam.d/karchy-lock-password"
    watchChanges: true
    printErrors: false
    onLoaded: root.passwordPamConfigured = true
    onLoadFailed: root.passwordPamConfigured = false
    onFileChanged: reload()
  }

  // No lock before PAM is known good. An answer from before then may be stale --
  // the failsafe can be cleared from a TTY -- so re-ask rather than act on it.
  onPasswordPamConfiguredChanged: {
    if (!passwordPamConfigured) return

    strandedLock = false
    strandedLockResolved = false
    strandedLockRetryTimer.rearm()
    checkStrandedLock()
  }

  Component.onCompleted: {
    readPicture()
    knownScreenCount = realScreenCount()
    refreshBackground()
    refreshFingerprintStatus()
    checkStrandedLock()
  }

  ShellIpc {
    target: "lock"

    function lock(): string {
      if (!root.passwordPamConfigured) return "missing-pam"
      if (!root.currentlyLocked() && !root.beginLock()) return "failed"
      // karchy-system-sleep-lock asks for the lock before every suspend.
      root.watchForSleep()
      return "ok"
    }

    // karchy-session-lock-watch: this session is the active one again.
    function returned(): string {
      root.returnToSession()
      return "ok"
    }

    // karchy-system-lid-open: the lid opened. Unlocked, the caller turns the
    // screen on itself.
    function wake(): string {
      if (!root.currentlyLocked()) return "unlocked"
      root.runWake()
      return "ok"
    }

    function isLocked(): string {
      return root.currentlyLocked() ? "true" : "false"
    }

    function status(): string {
      return JSON.stringify({
        locked: root.currentlyLocked(),
        requested: root.lockRequested,
        pending: root.pendingSessionLock,
        sessionLocked: sessionLock.locked,
        secure: sessionLock.secure,
        realScreens: root.realScreenCount(),
        passwordPam: root.passwordPamConfigured,
        blankWhenLocked: root.blankWhenLocked,
        blankTimer: idleBlankTimer.running,
        screensaver: root.saverShown,
        fingerprint: root.fingerprintConfigured,
        fingerprintUnavailable: root.fingerprintUnavailable,
        authenticating: root.authenticating,
        lastEvent: root.lastEvent,
        lastEventAt: root.lastEventAt
      })
    }

    function preview(): string {
      root.refreshBackground()
      root.refreshFingerprintStatus()
      root.previewVisible = true
      return "ok"
    }

    function hidePreview(): string {
      root.previewVisible = false
      return "ok"
    }
  }
}
