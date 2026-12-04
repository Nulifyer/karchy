import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland
import QtQuick
import QtQuick.Effects
import QtQuick.Shapes
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "BackgroundModel.js" as Model

Item {
  id: root

  property var shell: null
  property bool suspended: false
  readonly property string home: Quickshell.env("HOME")
  readonly property string stateHome: home + "/.local/state"
  readonly property string currentBackgroundLink: stateHome + "/karchy/current/background"
  readonly property string currentThemeBackgrounds: stateHome + "/karchy/current/theme/backgrounds"

  property string currentBackground: ""
  property string displayedBackground: ""
  property string incomingBackground: ""
  property string oldBackground: ""
  // A theme switch names its next background before it has staged the rest of
  // the theme, so the incoming frame can decode while that work runs. A large
  // WebP takes ~130ms to decode at any sourceSize, which the reveal would
  // otherwise wait out after the transition arrives.
  property string preparedBackground: ""
  // The prepare and transition calls travel as separate IPC clients, so a
  // prepare can land after its transition. The path it names then must not be
  // decoded again.
  property string lastTransitionPath: ""
  // Native pixel size per wallpaper path, read from the file header before
  // the image loads. Decoding at screen size only saves memory for wallpapers
  // at least as large as the screen: with PreserveAspectCrop Qt scales the
  // decode up to cover sourceSize, so a smaller wallpaper would cost the
  // screen's worth of pixels instead of its own.
  property var nativeSizes: ({})
  property var sizeQueue: []
  property bool finishingTransition: false
  property int backgroundVersion: 0
  property int reloadVersion: 0
  property int revealStartedVersion: -1
  property int pendingThemeVersion: -1
  property string pendingColorsRaw: ""
  property string pendingShellRaw: ""
  property real revealProgress: 1
  readonly property bool ready: {
    if (isVideo(displayedBackground)) return true
    if (backgrounds.instances.length === 0) return false
    for (var panel of backgrounds.instances) {
      if (!panel.backgroundReady) return false
    }
    return true
  }

  function isVideo(path) {
    return Util.isVideoPath(path)
  }

  // ------------------------------------------- per display and slideshow
  //
  // Windows' Personalize › Background (D-299): every display shows the
  // background above (the theme's, through the background link) unless it
  // has a picture of its own, or the slideshow gives each display a picture
  // of its album. ~/.config/karchy/background.json holds the choice
  // (karchy-settings-background) and is watched; a display is keyed by
  // Hyprland's description of the monitor, as Settings › Displays keys it,
  // with its port where two monitors describe themselves alike.
  property var bgSettings: Model.parse("")

  // { <connector>: <key> } from every monitor Hyprland knows, on or off
  // (`hyprctl monitors all`; Quickshell lists only those on), read again
  // when one comes, goes or the config reloads. Until then, from the ones on.
  property var allMonitorKeys: null
  readonly property var monitorKeys: allMonitorKeys || Model.monitorKeys(Hyprland.monitors.values.map(function(m) {
    return { name: String(m.name || ""), description: String(m.description || "") }
  }))

  function refreshMonitorKeys() {
    if (monitorKeysProc.running) { monitorKeysAgain = true; return }
    monitorKeysProc.running = true
  }
  property bool monitorKeysAgain: false

  Process {
    id: monitorKeysProc
    command: ["hyprctl", "monitors", "all", "-j"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        try {
          var listed = JSON.parse(text)
          if (Array.isArray(listed)) root.allMonitorKeys = Model.monitorKeys(listed)
        } catch (e) {}
        if (root.monitorKeysAgain) { root.monitorKeysAgain = false; root.refreshMonitorKeys() }
      }
    }
  }

  Connections {
    target: Hyprland
    function onRawEvent(event) {
      var name = event ? String(event.name) : ""
      if (name.indexOf("monitoradded") === 0 || name.indexOf("monitorremoved") === 0 || name === "configreloaded")
        root.refreshMonitorKeys()
    }
  }
  readonly property bool slideshow: bgSettings.mode === "slideshow"
  property var albumPictures: []
  property int slideIndex: 0
  // Pictures that failed to load: a display's own gives way to every
  // display's background, and a slideshow goes on without it.
  property var brokenPictures: ({})
  readonly property var slidePictures: Model.usable(albumPictures, brokenPictures)

  // Each display's place in the slideshow: the main display first.
  readonly property var slideRanks: Model.ranks(Quickshell.screens.map(function(screen) { return String(screen.name) }),
                                                Commons.MainDisplay.name)

  function slideFor(screenName) {
    if (!slideshow) return ""
    return Model.slide(slidePictures, slideIndex, slideRanks[screenName] || 0)
  }

  // Whether any display shows every display's background now: a change of
  // it is drawn only there, and with none it is taken at once.
  function anyFollows() {
    var list = backgrounds.instances
    for (var i = 0; i < list.length; i++) if (list[i] && list[i].follows) return true
    return list.length === 0
  }

  function noteBroken(path) {
    if (!path || brokenPictures[path]) return
    var next = Object.assign({}, brokenPictures)
    next[path] = true
    brokenPictures = next
  }

  // The album, read when the choice or the theme changes and at each new
  // picture, so pictures added to the folder join it.
  function refreshAlbum() {
    if (!slideshow) { albumPictures = []; return }
    if (albumProc.running) { albumAgain = true; return }
    albumProc.command = bgSettings.album !== ""
      ? ["find", "-L", bgSettings.album, "-maxdepth", "1", "-type", "f"]
      : ["bash", "-c", 'find -L "$1" "$HOME/.config/karchy/backgrounds/$(cat "$HOME/.local/state/karchy/current/theme.name" 2>/dev/null)" -maxdepth 1 -type f 2>/dev/null',
         "album", currentThemeBackgrounds]
    albumProc.running = true
  }
  property bool albumAgain: false

  function takeAlbum(text) {
    var pictures = Model.album(text)
    albumPictures = pictures
    if (pictures.length > 0) slideIndex = slideIndex % pictures.length
    if (albumAgain) { albumAgain = false; refreshAlbum() }
  }

  // ------------------------------------------------ the slideshow's clock
  //
  // Where the slideshow is stays across sessions, in
  // ~/.local/state/karchy/background-slideshow.json: its album, its picture
  // and when that came. The interval is counted on the wall clock, as
  // Windows counts it: at start, and when logind says the computer woke,
  // the time left is worked out again and one timer is set for it (a timer
  // stands still through a sleep). A shuffled order goes on from where it
  // was. Turned on again within a session, it keeps its picture and counts
  // from then.
  property bool settingsRead: false
  property bool placeRead: false
  property var savedPlace: null
  property double slideChangedAt: 0
  property bool resumeFromClock: true

  function startSlideshow() {
    if (!settingsRead || !placeRead) return
    var fromClock = resumeFromClock
    resumeFromClock = false
    slideTimer.stop()
    if (!slideshow) {
      refreshAlbum()
      return
    }
    var now = Date.now()
    var place = Model.placeFor(savedPlace, bgSettings.album, now)
    if (place) {
      slideIndex = place.index
      slideChangedAt = fromClock ? place.changedAt : now
    } else {
      slideIndex = bgSettings.shuffle ? Math.floor(Math.random() * 1000) : 0
      slideChangedAt = now
    }
    saveSlidePlace()
    refreshAlbum()
    armSlideTimer()
  }

  // The next picture when it is due, or a timer for the time left.
  function armSlideTimer() {
    slideTimer.stop()
    if (!settingsRead || !placeRead || !slideshow || slidePictures.length < 2 || suspended) return
    var wait = Model.untilNext(slideChangedAt, bgSettings.every, Date.now())
    if (wait <= 0) {
      nextSlide()
      return
    }
    slideTimer.interval = wait
    slideTimer.start()
  }

  function nextSlide() {
    slideIndex = Model.nextIndex(slideIndex, slidePictures.length, bgSettings.shuffle, Math.random())
    slideChangedAt = Date.now()
    saveSlidePlace()
    refreshAlbum()
    armSlideTimer()
  }

  // Written once the current call is done: a write from inside the file's
  // own load would be dropped.
  property string placeToWrite: ""
  function saveSlidePlace() {
    placeToWrite = Model.placeText(bgSettings.album, slideIndex, slideChangedAt)
    savedPlace = Model.parsePlace(placeToWrite)
    Qt.callLater(writeSlidePlace)
  }
  function writeSlidePlace() {
    if (placeToWrite === "") return
    placeFile.setText(placeToWrite)
    placeToWrite = ""
  }

  // The album read again, or the picture of one that failed dropped: the
  // timer is set for the pictures there are.
  onSlidePicturesChanged: armSlideTimer()
  onSuspendedChanged: armSlideTimer()
  onSlideshowChanged: sleepWatch.running = slideshow

  Timer {
    id: slideTimer
    repeat: false
    // Checked against the wall clock again, so a clock set back waits on.
    onTriggered: root.armSlideTimer()
  }

  FileView {
    id: placeFile
    path: root.stateHome + "/karchy/background-slideshow.json"
    atomicWrites: true
    printErrors: false
    onLoaded: {
      root.savedPlace = Model.parsePlace(text())
      if (root.placeRead) return
      root.placeRead = true
      root.startSlideshow()
    }
    onLoadFailed: {
      if (root.placeRead) return
      root.placeRead = true
      root.startSlideshow()
    }
  }

  // logind's PrepareForSleep (false): the computer woke.
  Process {
    id: sleepWatch
    command: ["gdbus", "monitor", "--system", "--dest", "org.freedesktop.login1", "--object-path", "/org/freedesktop/login1"]
    stdout: SplitParser {
      onRead: function(line) {
        if (String(line).indexOf(".PrepareForSleep (false") !== -1) root.armSlideTimer()
      }
    }
    onExited: if (root.slideshow) sleepWatchRetry.restart()
  }
  Timer {
    id: sleepWatchRetry
    interval: 30000
    onTriggered: if (root.slideshow && !sleepWatch.running) sleepWatch.running = true
  }

  Process {
    id: albumProc
    stdout: StdioCollector { waitForEnd: true; onStreamFinished: root.takeAlbum(text) }
  }

  FileView {
    path: root.home + "/.config/karchy/background.json"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: {
      var before = root.bgSettings
      var first = !root.settingsRead
      root.bgSettings = Model.parse(text())
      root.settingsRead = true
      root.brokenPictures = ({})
      if (first || before.album !== root.bgSettings.album || before.mode !== root.bgSettings.mode) root.startSlideshow()
      else root.armSlideTimer()
    }
    onLoadFailed: {
      var first = !root.settingsRead
      var before = root.bgSettings
      root.bgSettings = Model.parse("")
      root.settingsRead = true
      if (first || before.mode !== root.bgSettings.mode) root.startSlideshow()
    }
  }

  function imageUrl(path) {
    return Util.fileUrl(path)
  }

  function refreshBackground() {
    if (!readlinkProc.running) readlinkProc.running = true
  }

  // The desktop must never be left without a wallpaper. A path that stops
  // loading, say one that ran through a theme since replaced, is resolved
  // again from the background link, which a theme switch always repoints.
  // Only a different path is taken, so a file that is there but unreadable
  // cannot loop. Resolving runs out of process, so a background chosen in the
  // meantime wins over what it finds; if that one fails too, it is resolved
  // in turn once the running lookup is done.
  property string failedBackground: ""
  property int recoverVersion: -1

  function recoverBackground(failedPath) {
    if (!failedPath || failedPath !== displayedBackground) return
    failedBackground = failedPath
    if (recoverProc.running) return
    recoverVersion = backgroundVersion
    recoverProc.running = true
  }

  function finishRecovery(path) {
    path = String(path || "").trim()
    var failedPath = failedBackground
    failedBackground = ""
    if (recoverVersion !== backgroundVersion) {
      recoverBackground(failedPath)
      return
    }
    if (!path || path === failedPath) return
    setBackground(path, true)
  }

  function setBackground(path, instant) {
    if (instant) reloadVersion += 1
    transitionBackground("", path, path, instant, instant)
  }

  function transitionBackground(fromPath, path, finalPath, instant, force) {
    path = String(path || "").trim()
    finalPath = String(finalPath || path).trim()
    fromPath = String(fromPath || "").trim()
    if (!path || (!force && finalPath === currentBackground)) return
    if (path !== preparedBackground) preparedBackground = ""
    preparedBackgroundTimer.stop()
    lastTransitionPath = path
    // The incoming frame gates the reveal, so its size is read first.
    requestNativeSize(path)
    requestNativeSize(fromPath || displayedBackground)
    requestNativeSize(finalPath)
    currentBackground = finalPath
    backgroundVersion += 1
    failedBackground = ""
    revealStartedVersion = -1

    // OWE draws a video background and fades the last still into it. That
    // still stays on screen until OWE has the first frame and suspends this
    // layer, so the desktop does not show an empty background meanwhile. A
    // running reveal finishes on its incoming still, which OWE fades from.
    if (!instant && !root.suspended && displayedBackground && isVideo(path) && !isVideo(displayedBackground)) return

    revealAnimation.stop()
    finishingTransition = false

    // Video frames are not fed through the image-only reveal stack. Switching
    // instantly also avoids decoding two full videos during a transition.
    // With every display showing a picture of its own, nothing would draw it.
    if (instant || !displayedBackground || isVideo(path) || isVideo(displayedBackground) || !anyFollows()) {
      oldBackground = ""
      incomingBackground = ""
      preparedBackground = ""
      displayedBackground = finalPath
      revealProgress = 1
      return
    }

    oldBackground = fromPath || displayedBackground
    incomingBackground = path
    revealProgress = 0
  }

  function setPendingTheme(colorsB64, shellB64) {
    pendingColorsRaw = Util.decodeBase64(colorsB64)
    pendingShellRaw = Util.decodeBase64(shellB64)
    pendingThemeVersion = backgroundVersion
    pendingThemeFallbackTimer.restart()
  }

  function applyPendingTheme() {
    // Background polling can advance backgroundVersion while a theme switch is
    // pending; the latest theme payload should still apply.
    if (pendingThemeVersion < 0) return
    pendingThemeFallbackTimer.stop()
    Commons.Color.loadColors(pendingColorsRaw)
    // Commons.Color.loadShell also refreshes Style so the type scale flips with the
    // background reveal instead of waiting for a separate reload path.
    Commons.Color.loadShell(pendingShellRaw)
    Style.scheduleRefresh()
    pendingThemeVersion = -1
    pendingColorsRaw = ""
    pendingShellRaw = ""
  }

  function transitionBackgroundWithTheme(fromPath, path, finalPath, colorsB64, shellB64) {
    // A slideshow of the theme's backgrounds moves to the new theme's.
    if (slideshow && bgSettings.album === "") refreshAlbum()
    transitionBackground(fromPath, path, finalPath, false, true)
    setPendingTheme(colorsB64, shellB64)
    if (!incomingBackground || revealProgress >= 1) applyPendingTheme()
  }

  function startReveal(panel) {
    if (!incomingBackground) return
    panel.maskReady = true
    if (revealStartedVersion === backgroundVersion) return
    revealStartedVersion = backgroundVersion
    applyPendingTheme()
    revealAnimation.restart()
  }

  function prepareBackground(path) {
    path = String(path || "").trim()
    // Only a still that is not already on screen is worth decoding ahead.
    if (!path || isVideo(path) || path === lastTransitionPath || path === displayedBackground) return
    requestNativeSize(path)
    preparedBackground = path
    preparedBackgroundTimer.restart()
  }

  function requestNativeSize(path) {
    if (!path || isVideo(path) || nativeSizes[path] !== undefined || sizeQueue.indexOf(path) !== -1) return
    sizeQueue = sizeQueue.concat([path])
    probeNextSize()
  }

  function probeNextSize() {
    if (sizeProbe.running || sizeQueue.length === 0) return
    sizeProbe.path = sizeQueue[0]
    sizeProbe.command = ["magick", "identify", "-ping", "-format", "%w %h", sizeProbe.path]
    sizeProbe.running = true
  }

  // Each theme switch names fresh snapshot paths, so keep only the sizes of
  // the wallpapers still in play.
  function pruneNativeSizes() {
    var kept = {}
    var paths = [displayedBackground, incomingBackground, oldBackground, preparedBackground]
    // And what each display with a picture of its own draws.
    var list = backgrounds.instances
    for (var p = 0; p < list.length; p++)
      if (list[p]) paths.push(list[p].ownDisplayed, list[p].ownIncoming, list[p].ownOld)
    for (var i = 0; i < paths.length; i++) {
      if (paths[i] && nativeSizes[paths[i]] !== undefined) kept[paths[i]] = nativeSizes[paths[i]]
    }
    nativeSizes = kept
  }

  function openSelector() {
    if (!bgSwitchProc.running) bgSwitchProc.running = true
  }

  function openThemeSwitcher() {
    var payload = JSON.stringify({ source: "themes" })

    // A cloned background may not summon the picker in-process, so it takes
    // the IPC route instead.
    if (!root.shell || !root.shell.summon("karchy.image-picker", payload))
      Util.execArgv(["karchy-shell", "shell", "summon", "karchy.image-picker", payload])
  }

  Process {
    id: bgSwitchProc
    command: ["bash", "-c", "background=$(karchy-theme-bg-switcher); [[ -n $background ]] && karchy-theme-bg-set \"$background\""]
    onExited: root.refreshBackground()
  }

  Process {
    id: sizeProbe
    property string path: ""
    stdout: StdioCollector { id: sizeProbeOut }
    onExited: function(exitCode) {
      var parts = String(sizeProbeOut.text || "").trim().split(/\s+/)
      var width = exitCode === 0 ? parseInt(parts[0], 10) : 0
      var height = exitCode === 0 ? parseInt(parts[1], 10) : 0
      var known = Object.assign({}, root.nativeSizes)
      // An unreadable header records 0x0, which decodes at screen size.
      known[path] = { width: width > 0 ? width : 0, height: height > 0 ? height : 0 }
      root.nativeSizes = known
      root.sizeQueue = root.sizeQueue.filter(function(queued) { return queued !== sizeProbe.path })
      root.probeNextSize()
    }
  }

  Process {
    id: readlinkProc
    command: ["readlink", "-f", root.currentBackgroundLink]
    stdout: StdioCollector {
      onStreamFinished: root.setBackground(String(text || "").trim(), false)
    }
  }

  // The link's target when it exists, or else the theme's first background,
  // so a link left dangling still finds a wallpaper.
  Process {
    id: recoverProc
    command: [
      "bash", "-c",
      'target=$(readlink -f "$1"); if [[ -e $target ]]; then echo "$target"; else ' +
      'find "$2" -maxdepth 1 -type f \\( -iname "*.jpg" -o -iname "*.jpeg" -o -iname "*.png" -o -iname "*.webp" \\) | sort | head -n 1; fi',
      "resolve", root.currentBackgroundLink, root.currentThemeBackgrounds
    ]
    stdout: StdioCollector {
      onStreamFinished: root.finishRecovery(text)
    }
  }

  ShellIpc {
    target: "background"

    function refresh(): void {
      root.refreshBackground()
    }

    function set(path: string): void {
      root.setBackground(path, false)
    }

    function setInstant(path: string): void {
      root.setBackground(path, true)
    }

    function setSuspended(value: string): void {
      root.suspended = value === "true"
    }

    function transition(fromPath: string, path: string): void {
      root.transitionBackground(fromPath, path, path, false, false)
    }

    function themeTransition(fromPath: string, path: string, finalPath: string, colorsB64: string, shellB64: string): void {
      root.transitionBackgroundWithTheme(fromPath, path, finalPath, colorsB64, shellB64)
    }

    function prepare(path: string): void {
      root.prepareBackground(path)
    }
  }

  // A prepared frame that no transition claims, say from a theme switch that
  // failed after naming it, must not hold its decoded texture indefinitely.
  Timer {
    id: preparedBackgroundTimer
    interval: 5000
    repeat: false
    onTriggered: root.preparedBackground = ""
  }

  Timer {
    id: pendingThemeFallbackTimer
    interval: 300
    repeat: false
    onTriggered: root.applyPendingTheme()
  }

  NumberAnimation {
    id: revealAnimation
    target: root
    property: "revealProgress"
    from: 0
    to: 1
    duration: Style.duration(840)
    easing.type: Easing.OutCubic
    onFinished: {
      if (root.incomingBackground) {
        // After a video was chosen during the reveal, the incoming still
        // stays until OWE takes the background.
        root.displayedBackground = root.currentBackground && !root.isVideo(root.currentBackground)
          ? root.currentBackground : root.incomingBackground
        root.finishingTransition = true
        // No display draws it any more (each shows its own): nothing will
        // report the new one drawn, so the reveal ends here.
        if (!root.anyFollows()) {
          root.incomingBackground = ""
          root.oldBackground = ""
          root.preparedBackground = ""
          root.finishingTransition = false
        }
      }
      root.revealProgress = 1
    }
  }

  Component.onCompleted: {
    refreshBackground()
    refreshMonitorKeys()
  }

  Variants {
    id: backgrounds
    model: Quickshell.screens

    PanelWindow {
      id: panel
      required property var modelData

      screen: modelData
      visible: !remapGuard.remapping && !root.suspended
      anchors { top: true; bottom: true; left: true; right: true }

      ScreenMoveRemap {
        id: remapGuard
        window: panel
      }
      color: "transparent"
      // Keep render updates enabled. The background layer has been observed to
      // lose its committed buffer while parked with updatesEnabled=false,
      // leaving a black desktop until karchy-shell is restarted. A still
      // wallpaper costs nothing to keep enabled. OWE manages video layers.
      updatesEnabled: true

      property bool maskReady: false
      property int readyFrames: 0

      // What this display shows instead of every display's background (a
      // picture of its own, or its slide), "" for that one. While it does,
      // or while it is on its way back, the display runs its own reveal,
      // the same one, from what it shows to what it is to show.
      readonly property string displayKey: root.monitorKeys[String(modelData.name)] || ""
      readonly property string ownTarget: Model.ownPath(root.bgSettings, displayKey, root.slideFor(String(modelData.name)), root.brokenPictures)
      property string ownDisplayed: ""
      property string ownIncoming: ""
      property string ownOld: ""
      property real ownProgress: 1
      property bool ownFinishing: false
      // On the way back to every display's background.
      property bool returning: false
      readonly property bool follows: ownTarget === "" && !returning && ownDisplayed === ""

      // What the layers draw: every display's background and its reveal, or
      // this display's own.
      readonly property string shownPath: follows ? root.displayedBackground : ownDisplayed
      readonly property string incomingPath: follows ? root.incomingBackground : ownIncoming
      readonly property string oldPath: follows ? root.oldBackground : ownOld
      readonly property real progress: follows ? root.revealProgress : ownProgress
      readonly property string preparedPath: follows ? root.preparedBackground : ""

      onOwnTargetChanged: Qt.callLater(applyOwn)
      Component.onCompleted: if (ownTarget !== "") Qt.callLater(applyOwn)

      function applyOwn() {
        var target = ownTarget
        var to = target !== "" ? target : root.displayedBackground
        // A picture that never loaded is not shown: the reveal starts from
        // what is on screen.
        var incoming = ownIncoming && !root.brokenPictures[ownIncoming] ? ownIncoming : ""
        var from = follows ? root.displayedBackground : (incoming || ownDisplayed)
        ownRevealAnimation.stop()
        ownFinishing = false
        if (to === from) {
          ownIncoming = ""
          ownOld = ""
          ownProgress = 1
          ownDisplayed = target !== "" ? to : ""
          returning = false
          return
        }
        returning = target === ""
        ownDisplayed = from
        root.requestNativeSize(to)
        root.requestNativeSize(from)
        // Straight there with nothing to reveal from, for a video, and while
        // a video background has this layer put away.
        if (!from || !to || root.isVideo(to) || root.isVideo(from) || root.suspended || root.brokenPictures[from]) {
          ownIncoming = ""
          ownOld = ""
          ownProgress = 1
          ownDisplayed = returning ? "" : to
          returning = false
          return
        }
        ownOld = from
        ownIncoming = to
        maskReady = false
        ownProgress = 0
        maybeStartReveal()
      }

      // Its reveal is over and the new picture drawn by the base layer.
      function finishOwn() {
        ownFinishing = false
        ownIncoming = ""
        ownOld = ""
        if (returning) {
          returning = false
          ownDisplayed = ""
        }
        root.pruneNativeSizes()
      }

      NumberAnimation {
        id: ownRevealAnimation
        target: panel
        property: "ownProgress"
        from: 0
        to: 1
        duration: Style.duration(840)
        easing.type: Easing.OutCubic
        onFinished: {
          if (panel.ownIncoming) {
            panel.ownDisplayed = panel.ownIncoming
            panel.ownFinishing = true
            // The same picture already drawn: nothing to wait for.
            if (base.ready && base.path === panel.ownDisplayed) panel.finishOwn()
          }
          panel.ownProgress = 1
        }
      }
      readonly property bool backgroundReady: base.ready && readyFrames >= 2

      FrameAnimation {
        running: base.ready && panel.readyFrames < 2
        onTriggered: panel.readyFrames += 1
      }

      // Decode the wallpaper at the size this screen can show, not the size
      // it was shipped at. With PreserveAspectCrop Qt takes sourceSize as the
      // area to cover, so this is the smallest decode that still fills the
      // screen. Stock wallpapers go up to 10456x3455 (144 MB as RGBA); a
      // 1080p laptop paid all of that for the 8 MB it can display, and paid
      // it up to three times over during a transition. The images wait for
      // the window's size and the wallpaper's native size so nothing is ever
      // decoded at native size first, and a wallpaper smaller than the screen
      // is decoded at its own size rather than scaled up to cover the screen.
      readonly property bool sized: width > 0 && height > 0
      readonly property int decodeWidth: sized ? Math.ceil(width * screen.devicePixelRatio) : 0
      readonly property int decodeHeight: sized ? Math.ceil(height * screen.devicePixelRatio) : 0

      function decodeSize(path) {
        if (!sized || !path) return Qt.size(0, 0)
        var native = root.nativeSizes[path]
        if (native === undefined) return Qt.size(0, 0)
        if (native.width > 0 && (native.width < decodeWidth || native.height < decodeHeight)) return Qt.size(native.width, native.height)
        return Qt.size(decodeWidth, decodeHeight)
      }

      function maybeStartReveal() {
        if (!panel.incomingPath || panel.progress !== 0 || maskReady) return
        if (incomingFrame.status !== Image.Ready) return
        Qt.callLater(function() {
          if (!panel.incomingPath || panel.progress !== 0 || maskReady) return
          if (incomingFrame.status !== Image.Ready) return
          if (panel.follows) {
            root.startReveal(panel)
          } else {
            maskReady = true
            ownRevealAnimation.restart()
          }
        })
      }

      WlrLayershell.namespace: "karchy-background"
      WlrLayershell.layer: WlrLayer.Background
      WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
      exclusionMode: ExclusionMode.Ignore

      // OWE owns video backgrounds. This layer draws stills, and stays empty
      // behind a video so OWE's own layer shows through.
      BackgroundMedia {
        id: base
        anchors.fill: parent
        path: panel.shownPath
        version: root.reloadVersion
        cached: true
        constrainDecode: true
        decodeSize: panel.decodeSize(panel.shownPath)
        onFailedChanged: {
          if (!failed) return
          if (panel.follows) root.recoverBackground(path)
          else root.noteBroken(path)
        }
        onReadyChanged: {
          panel.readyFrames = 0
          if (ready && panel.ownFinishing && path === panel.ownDisplayed) panel.finishOwn()
          if (ready && panel.follows && root.finishingTransition) {
            root.incomingBackground = ""
            root.oldBackground = ""
            root.preparedBackground = ""
            root.finishingTransition = false
            root.pruneNativeSizes()
          }
        }
      }

      Image {
        id: oldFrame
        anchors.fill: parent
        readonly property size decode: panel.decodeSize(panel.oldPath)
        source: decode.width > 0 ? root.imageUrl(panel.oldPath) : ""
        sourceSize.width: decode.width
        sourceSize.height: decode.height
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
        cache: false
        smooth: true
        mipmap: true
        visible: panel.oldPath !== "" && panel.progress < 1
        onStatusChanged: panel.maybeStartReveal()
      }

      Item {
        id: incomingLayer
        anchors.fill: parent
        visible: panel.incomingPath !== "" && incomingFrame.status === Image.Ready && (panel.progress >= 1 || panel.maskReady)
        layer.enabled: panel.incomingPath !== "" && panel.progress < 1
        layer.smooth: true
        layer.effect: MultiEffect {
          maskEnabled: true
          maskSource: revealMask
          maskThresholdMin: 0.5
          maskSpreadAtMin: 0.02
        }

        Image {
          id: incomingFrame
          anchors.fill: parent
          // The same URL and size as a prepared frame keeps its decoded
          // image, so a transition to it can reveal at once.
          readonly property string framePath: panel.incomingPath || panel.preparedPath
          readonly property size decode: panel.decodeSize(framePath)
          source: decode.width > 0 ? root.imageUrl(framePath) : ""
          sourceSize.width: decode.width
          sourceSize.height: decode.height
          fillMode: Image.PreserveAspectCrop
          asynchronous: true
          cache: false
          smooth: true
          mipmap: true
          onStatusChanged: {
            // A display's own picture or slide that can't be read: the
            // display goes on to the next one rather than wait on it.
            if (status === Image.Error && !panel.follows && framePath !== "" && framePath === panel.ownIncoming)
              root.noteBroken(framePath)
            panel.maybeStartReveal()
          }
        }
      }

      Item {
        id: revealMask
        anchors.fill: parent
        visible: false
        layer.enabled: true

        readonly property real slant: -0.18
        readonly property real centerTop: width / 2 - slant * height / 2
        readonly property real centerBottom: width / 2 + slant * height / 2
        readonly property real reach: width / 2 + Math.abs(slant) * height / 2 + 4
        readonly property real spread: reach * panel.progress

        Shape {
          anchors.fill: parent
          antialiasing: true
          preferredRendererType: Shape.CurveRenderer
          ShapePath {
            fillColor: "white"
            strokeColor: "transparent"
            startX: revealMask.centerTop - revealMask.spread; startY: 0
            PathLine { x: revealMask.centerTop + revealMask.spread; y: 0 }
            PathLine { x: revealMask.centerBottom + revealMask.spread; y: revealMask.height }
            PathLine { x: revealMask.centerBottom - revealMask.spread; y: revealMask.height }
            PathLine { x: revealMask.centerTop - revealMask.spread; y: 0 }
          }
        }
      }

      onIncomingPathChanged: {
        panel.maskReady = false
        panel.maybeStartReveal()
      }

      MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        onDoubleClicked: function(mouse) {
          if (mouse.button === Qt.RightButton) root.openThemeSwitcher()
          else root.openSelector()
          mouse.accepted = true
        }
      }
    }
  }
}
