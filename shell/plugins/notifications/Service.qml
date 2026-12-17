// The notification daemon: Quickshell's NotificationServer owns
// org.freedesktop.Notifications.
//
// The engine began as Omapager, Copyright (c) 2026 Neil Jagdish Patel, under
// the MIT License (https://github.com/omacom/omapager).

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland
import Quickshell.Services.Notifications
import qs.Commons
import qs.Commons as Commons

import "Store.js" as Store
import "Security.js" as Security
import "Layout.js" as Layout
import "Markup.js" as Markup
import "Delivery.js" as Delivery
import "PanelModel.js" as PanelModel
import "Icons.js" as AppIcons

Item {
  id: service

  // Injected by karchy-shell (the first-party service loader).
  property var shell: null
  readonly property var screensaver: shell && shell.services ? shell.serviceFor("karchy.screensaver") : null
  readonly property bool screensaverShown: !!(screensaver && screensaver.overlayShown)

  // ------------------------------------------------------------- displays
  //
  // Notifications show on the main display, as Windows shows them (D-251):
  // the one chosen in Settings › Displays, or the one standing in for it.
  readonly property var displayNames: Quickshell.screens.map(function(screen) { return screen.name })
  readonly property string focusedDisplayName: {
    var name = Hyprland.focusedMonitor ? Hyprland.focusedMonitor.name : ""
    return displayNames.indexOf(name) >= 0 ? name : ""
  }
  readonly property string targetDisplayName: {
    var main = Commons.MainDisplay.name
    return displayNames.indexOf(main) >= 0 ? main : (displayNames[0] || "")
  }

  function showsOn(name) {
    return name === targetDisplayName
  }

  // For the bar, whose tooltips open where the deck hangs: how far in from
  // the screen's side (deckSide) popups are on that screen now, 0 with none.
  // That is as far as the widest card drawn, so less for a one-line card
  // alone.
  // A tooltip there would draw over them (a popup is above every layer).
  function deckReach(name) {
    if (toasts.count === 0 || !showsOn(name)) return 0
    return (layout.width || notificationWidth) + marginsFor(name)[deckSide]
  }

  // ------------------------------------------------------------- quiet
  //
  // Do not disturb as the person set it, kept across restarts, and as it is
  // now: Windows' "Turn on do not disturb automatically" also turns it on
  // while a game is played or an app is in full screen (D-295). Turned off
  // by hand while that lasts, it stays off until the game or the full screen
  // is over, as Windows' switch does.
  property bool doNotDisturbChosen: false
  // The reason the switch was turned off under, "" when it wasn't: it stays
  // off for that reason only, and any change of reason forgets it.
  property string autoQuietLiftedFor: ""
  readonly property bool autoQuietOn: Delivery.autoQuietHolds(autoQuietReason, autoQuietLiftedFor)
  readonly property bool doNotDisturb: doNotDisturbChosen || autoQuietOn
  // Forgotten once the reason has settled on another: closing a panel hands
  // the keyboard back through an empty activewindowv2 and then the game, and
  // that moment without a window must not end the person's choice.
  onAutoQuietReasonChanged: liftSettle.restart()
  Timer {
    id: liftSettle
    interval: 250
    onTriggered: if (service.autoQuietReason !== service.autoQuietLiftedFor) service.autoQuietLiftedFor = ""
  }
  function setDoNotDisturb(value) {
    var on = !!value
    if (on === doNotDisturb) return
    if (!on && autoQuietOn) autoQuietLiftedFor = autoQuietReason
    if (on !== doNotDisturbChosen) {
      doNotDisturbChosen = on
      saveQuiet()
    }
  }

  // notifications.json's settings beside the apps' (Store.parseOptions).
  property var options: Store.parseOptions("")
  // "game", "fullscreen" or "": why Do not disturb is on by itself.
  readonly property string autoQuietReason: {
    var revision = hyprRevision
    var active = noWindowFocused ? null : Hyprland.activeToplevel
    var ipc = active ? (active.lastIpcObject || {}) : {}
    return Delivery.autoQuiet(options.automatic, {
      activeGame: !!active && Delivery.isGame(ipc),
      activeFullscreen: !!active && (Number(ipc.fullscreen) & 2) !== 0,
      mainFullscreen: fullscreenOn(targetDisplayName)
    })
  }

  // Persisted: nothing on screen says the desktop is quiet, so a reload must not lift it.
  function saveQuiet() { saveSoon("quiet") }

  readonly property int gap: Style.spacing.md

  // ------------------------------------------------------------- the bar
  //
  // The deck hangs from a corner (D-296), so it clears the bar only when the
  // bar is on one of the two edges that corner touches and visible.
  readonly property var barRef: shell && shell.bar ? shell.bar : null
  readonly property string barPosition: barRef ? String(barRef.position || "top") : "top"
  readonly property bool barVertical: barPosition === "left" || barPosition === "right"
  readonly property int defaultBarSize: barVertical ? Style.bar.sizeVertical : Style.bar.sizeHorizontal
  readonly property string corner: Delivery.corner(options.position)
  readonly property string deckEdge: corner.indexOf("bottom") === 0 ? "bottom" : "top"
  readonly property string deckSide: corner.indexOf("left") >= 0 ? "left" : "right"
  function marginsFor(screenName) {
    return Delivery.deckMargins(barPosition, Delivery.barThickness(barRef, screenName, defaultBarSize), Style.gapsOut)
  }
  // The widest a card is. One that is a single line is as wide as its words
  // (Layout.cardWidth), and keeps to the side of the screen the deck hangs
  // from.
  readonly property int notificationWidth: Style.spacing.panelWidth
  // A bar panel open on the deck's display may cover the cards: their time
  // waits until it closes, so a toast doesn't run out unseen behind it.
  readonly property bool panelOverDeck: {
    if (!barRef || !barRef.activePopout) return false
    var card = barRef.popoutCard
    return !card || !card.screen || card.screen === Commons.MainDisplay.name
  }

  // ---------------------------------------------------- fullscreen windows
  //
  // Hyprland refuses direct scanout while any overlay-layer surface exists on
  // a monitor, so an idle canvas makes fullscreen games composite each frame.
  // It steps aside under a fullscreen window until a card arrives.
  // Bumped after Hyprland's window snapshot refreshes, so fullscreenOn() re-evaluates.
  property int hyprRevision: 0

  // Per output, for `probe`: is the canvas mapped, stepping aside, showing cards?
  function surfaceStates() {
    var out = []
    var list = surfaceVariants.instances
    for (var i = 0; i < list.length; i++) {
      var s = list[i]
      out.push({ display: s.modelData ? String(s.modelData.name) : "", mapped: s.visible === true,
                 stepAside: s.stepAside === true, showing: s.showingNotifications === true })
    }
    return out
  }

  function fullscreenOn(name) {
    var revision = hyprRevision
    if (!name) return false
    var screen = null
    for (var s = 0; s < Quickshell.screens.length; s++)
      if (String(Quickshell.screens[s].name) === name) screen = Quickshell.screens[s]
    var monitor = screen ? Hyprland.monitorFor(screen) : null
    var workspace = monitor ? monitor.activeWorkspace : null
    if (!workspace || !workspace.hasFullscreen) return false
    var windows = workspace.toplevels ? workspace.toplevels.values : []
    for (var i = 0; i < windows.length; i++) {
      var ipc = windows[i].lastIpcObject || {}
      // A workspace also reports maximized windows as fullscreen. Only a real
      // fullscreen (mode bit 2) can be scanned out.
      if ((Number(ipc.fullscreen) & 2) !== 0) return true
    }
    return false
  }

  // No window has the keyboard: Hyprland says so with an empty
  // activewindowv2 (a switch to an empty workspace), which Quickshell's
  // activeToplevel doesn't follow; it keeps the window that had it, a game
  // left on another workspace. It is cleared only when that window closes.
  property bool noWindowFocused: false

  Connections {
    target: Hyprland
    function onRawEvent(event) {
      if (event.name === "activewindowv2") service.noWindowFocused = String(event.data || "").trim() === ""
      switch (event.name) {
      case "fullscreen": case "openwindow": case "closewindow": case "movewindowv2":
      case "activewindowv2": case "workspacev2": case "focusedmonv2": case "changefloatingmode":
        hyprRefresh.restart()
      }
    }
  }
  // Debounce a fullscreen burst, then let the IPC answer land before re-reading.
  Timer {
    id: hyprRefresh
    interval: 100
    onTriggered: { Hyprland.refreshToplevels(); hyprSettle.restart() }
  }
  Timer {
    id: hyprSettle
    interval: 250
    onTriggered: service.hyprRevision++
  }

  // ------------------------------------------------------------- lifetime
  readonly property int lowDuration: 5000
  readonly property int normalDuration: 8000
  readonly property int maxDuration: 30000

  // Critical waits for you. Everything else gets at least its urgency's
  // minimum, stretched up to 30s when the sender asks for longer.
  // `requested` is the sender's expire timeout as sent: -1 for the server's
  // choice, 0 for never. karchy's own and notify-send's "never" (a reminder)
  // stays until dismissed; an app's is capped as any long request is.
  function durationFor(urgency, requested, row) {
    if (urgency === NotificationUrgency.Critical) return 0
    if (requested === 0 && Delivery.isSystem(row)) return 0
    var base = urgency === NotificationUrgency.Low ? lowDuration : normalDuration
    return Math.min(maxDuration, Math.max(base, requested > 0 ? requested : 0))
  }

  // ------------------------------------------------------------- state
  //
  // Live Notification objects stay in a JS map, never the model: a QObject in a
  // ListModel role dangles once the server destroys it and crashes the next read.
  property var refs: ({})
  property int refsRevision: 0
  property int keySeed: 0

  ListModel {
    id: toasts
    onCountChanged: {
      if (service.keyboardMode) Qt.callLater(function() { service.keepSelection(0) })
    }
  }

  // ------------------------------------------------------ live capacity
  //
  // One reservation per row across held, deferred and visible states. Callbacks
  // compare reservation identity, so a closed row cannot come back on key reuse.
  readonly property int maxLiveNotifications: 100
  property var liveKeys: Object.create(null)

  function liveCount() { return Object.keys(liveKeys).length }

  function reserveLive(key) {
    if (!key) return false
    if (liveKeys[key]) return true
    if (liveCount() >= maxLiveNotifications) return false
    liveKeys[key] = { originalId: 0, row: null, scheduled: false, held: false }
    return true
  }

  function releaseLive(key) {
    if (!liveKeys[key]) return
    delete liveKeys[key]
    held = held.filter(function(heldKey) { return heldKey !== key })
  }

  // One clock the cards' relative times hang off, rather than a timer per card.
  // It stops with no cards on screen, so it catches up as soon as one shows:
  // replayed history would otherwise read against the hour it last ticked.
  property double nowTick: Date.now()
  Timer {
    interval: 20000
    repeat: true
    triggeredOnStart: true
    running: toasts.count > 0
    onTriggered: service.nowTick = Date.now()
  }

  // ------------------------------------------------------------- the deck
  //
  // Expansion follows the pointer, with a grace period for crossing gaps.
  property bool pointerIn: false
  property bool expanded: false
  property string openDeck: ""
  property string hoverKey: ""     // the card under the pointer, when open
  property real hoverX: -1         // where it is, in the deck's coordinates
  property real hoverY: -1

  property var heights: ({})       // key -> measured card height
  property var widths: ({})        // key -> the width the card takes
  property int layoutRevision: 0
  // Cards that arrived since the deck last opened or closed. Once still, they
  // settle into their measured height at once (a late icon, a re-wrap) instead
  // of growing; while they are still dropping in, the move takes it up.
  property var fresh: ({})
  onExpandedChanged: fresh = ({})
  property string arriving: ""

  Timer {
    id: collapseGrace
    interval: 120
    onTriggered: {
      // The keyboard holds the deck open while the pointer passes through.
      if (service.keyboardMode) return
      service.commit(function() { service.expanded = false; service.openDeck = "" })
      service.releaseHeld()
    }
  }

  // New cards wait while the deck is held open, so nothing moves mid-read.
  property var held: []

  function holding() { return (pointerIn || keyboardMode) && expanded }

  function releaseHeld() {
    if (!held.length) return
    var queue = held
    held = []
    for (var i = 0; i < queue.length; i++) {
      var pending = liveKeys[queue[i]]
      if (!pending || !pending.row) continue
      pending.held = false
      service.showRow(pending.row)
    }
  }

  // Nothing waits forever: a pointer parked over the deck must not silence
  // the machine.
  Timer {
    id: heldTooLong
    interval: 30000
    running: service.held.length > 0
    onTriggered: service.releaseHeld()
  }

  function pointerEntered(deckKey) {
    collapseGrace.stop()
    if (expanded && (deckKey === undefined || openDeck === deckKey)) return
    commit(function() {
      service.expanded = true
      if (deckKey !== undefined) service.openDeck = deckKey
    })
  }
  function pointerLeft() { collapseGrace.restart() }

  // Which card has its buttons out: in an open deck the one under the pointer
  // or the keyboard, otherwise the front one. The deck stays open a moment
  // after the pointer leaves it (collapseGrace); for that moment the front
  // card has them already, as it will once the deck has closed. Going by the
  // pointer until then took them away and brought them back, and the card's
  // bottom edge went up and came down again under a pointer that had only
  // just crossed it.
  function showActions(front, deckOpen, hovered) {
    return deckOpen && (pointerIn || keyboardMode) ? hovered : front
  }

  // ------------------------------------------------------------- keyboard
  //
  // Notifications never take the keyboard on their own: a card grabbing focus
  // as it arrived would swallow whatever you were typing. A keybinding starts
  // this instead. The newest card is selected and its deck opened; arrows move
  // between cards, number keys press a button, Enter clicks the card, Delete
  // dismisses it, and Escape, any choice, or a few idle seconds give the
  // keyboard back.
  property bool keyboardMode: false
  property string keyboardKey: ""
  // Cards that fit only until selection showed their buttons, skipped for the
  // rest of this session so Down does not keep landing on them.
  property var keyboardRejected: ({})

  Timer { id: keyboardIdle; interval: 10000; onTriggered: service.stopKeyboard() }

  // Cards in the order they stand: deck by deck, front to back.
  function keyboardOrder() {
    var out = [], decks = layout.decks
    for (var i = 0; i < decks.length; i++)
      for (var j = 0; j < decks[i].rows.length; j++) out.push(String(decks[i].rows[j].key))
    return out
  }

  function selectCard(key) {
    var at = rowIndexFor(key)
    if (at < 0) return false
    keyboardKey = key
    hoverKey = key
    pointerEntered(Layout.groupKeyFor(toasts.get(at)))
    return true
  }

  function startKeyboard(key) {
    var order = keyboardOrder()
    if (!order.length) return false
    keyboardMode = true
    keyboardRejected = ({})
    selectCard(order.indexOf(key) >= 0 ? key : order[0])
    keyboardIdle.restart()
    return true
  }

  function stopKeyboard() {
    if (!keyboardMode) return
    keyboardIdle.stop()
    keyboardMode = false
    keyboardKey = ""
    // With the pointer over the deck, hover stays where the pointer put it.
    if (!pointerIn) {
      hoverKey = ""
      collapseGrace.restart()
    }
  }

  // The selected card went away: select the one that took its place, or the
  // nearest one above it on screen, or stop.
  function keepSelection(fromIndex) {
    if (!keyboardMode || rowIndexFor(keyboardKey) >= 0 && !leaving[keyboardKey]) return
    var order = keyboardOrder()
    for (var i = Math.min(Math.max(0, fromIndex), order.length - 1); i >= 0; i--) {
      if (!keyboardRejected[order[i]] && reachable(order[i])) { selectCard(order[i]); return }
    }
    stopKeyboard()
  }

  // The deck does not scroll, so a card that would open below the bottom of
  // the screen is out of reach, for the keyboard as for the pointer.
  function reachable(key) {
    var at = rowIndexFor(key)
    if (at < 0) return false
    var place = layoutWith(true, Layout.groupKeyFor(toasts.get(at))).placements[key]
    if (!place || place.hidden) return false
    var screen = null
    for (var s = 0; s < Quickshell.screens.length; s++)
      if (String(Quickshell.screens[s].name) === targetDisplayName) screen = Quickshell.screens[s]
    if (!screen) return true
    var room = screen.height - marginsFor(targetDisplayName).top - gap
    return place.y + (place.height || Style.size(58)) <= room
  }

  // Past cards that do not fit: the rest of a long deck can be out of reach
  // while the next deck, opened in its place, is not.
  function moveSelection(step) {
    var order = keyboardOrder()
    for (var next = order.indexOf(keyboardKey) + step; next >= 0 && next < order.length; next += step) {
      if (!keyboardRejected[order[next]] && reachable(order[next])) { selectCard(order[next]); return }
    }
  }

  // Selecting a card shows its buttons and opening its deck can open its body,
  // so it grows after reachable() said yes. Once it has, step back if it no
  // longer fits.
  function keepSelectionInReach() {
    if (!keyboardMode || reachable(keyboardKey)) return
    keyboardRejected[keyboardKey] = true
    var order = keyboardOrder()
    for (var i = order.indexOf(keyboardKey) - 1; i >= 0; i--) {
      if (!keyboardRejected[order[i]] && reachable(order[i])) { selectCard(order[i]); return }
    }
  }

  // The card's buttons in Delivery.deeds' order, which the card draws and
  // numbers in the same order.
  function deedsFor(key) {
    var at = rowIndexFor(key)
    return at < 0 ? [] : Delivery.deeds(toasts.get(at), actionsOf(key, refsRevision))
  }

  function runDeed(key, index) {
    var deed = deedsFor(key)[index]
    if (!deed) return false
    if (deed.kind === "code") copyCode(deed.value, key)
    else if (deed.kind === "exec") runExecAction(key, Number(deed.value))
    else invokeAction(key, String(deed.value))
    return true
  }

  // True when the key was ours.
  function keyboardPressed(key, text) {
    if (!keyboardMode) return false
    keyboardIdle.restart()
    var selected = keyboardKey
    if (key === Qt.Key_Escape) {
      stopKeyboard()
    } else if (key === Qt.Key_Down || key === Qt.Key_J || key === Qt.Key_Tab) {
      moveSelection(1)
    } else if (key === Qt.Key_Up || key === Qt.Key_K || key === Qt.Key_Backtab) {
      moveSelection(-1)
    } else if (key === Qt.Key_Return || key === Qt.Key_Enter) {
      stopKeyboard()
      activate(selected)
    } else if (key === Qt.Key_Delete || key === Qt.Key_Backspace) {
      var at = keyboardOrder().indexOf(selected)
      closeToast(selected, "dismissed")
      keepSelection(at)
    } else if (/^[1-9]$/.test(text)) {
      if (Number(text) <= deedsFor(selected).length) {
        stopKeyboard()
        runDeed(selected, Number(text) - 1)
      }
    } else {
      return false
    }
    return true
  }

  // Fed target sizes, never mid-animation ones, so layout moves on events.
  function noteHeight(key, h) { noteSize(heights, pendingHeights, key, h) }
  function noteWidth(key, w) { noteSize(widths, pendingWidths, key, w) }

  function noteSize(known, pending, key, size) {
    if (Math.abs((known[key] || 0) - size) < 0.5) return
    // Measured while it is being inserted: the arrival's own move follows.
    if (key === arriving) {
      known[key] = size
      return
    }
    // A card's height can change because its placement did (the front card
    // shows its buttons), so this is often called while `placements` is still
    // being evaluated. Moving the layout from in there re-enters that binding
    // ("Binding loop detected for property placements"); the move waits until
    // the evaluation has finished, and takes every size noted meanwhile.
    pending[key] = size
    Qt.callLater(applySizes)
  }

  property var pendingHeights: ({})
  property var pendingWidths: ({})
  function applySizes() {
    var tall = pendingHeights, wide = pendingWidths
    pendingHeights = ({})
    pendingWidths = ({})
    var noted = {}
    for (var t in tall) noted[t] = true
    for (var w in wide) noted[w] = true
    for (var key in noted) {
      // Closed since it was noted.
      if (rowIndexFor(key) < 0) continue
      // One move for a card whose height and width changed together; a size
      // measured again as it was is none.
      var size = {}
      if (tall[key] !== undefined && Math.abs((heights[key] || 0) - tall[key]) >= 0.5) size.height = tall[key]
      if (wide[key] !== undefined && Math.abs((widths[key] || 0) - wide[key]) >= 0.5) size.width = wide[key]
      if (size.height === undefined && size.width === undefined) continue
      if (fresh[key] && !expanded && !sceneRun.running) {
        setSize(key, size)
        land()
      } else {
        commitSize(key, size)
      }
      if (key === keyboardKey) keepSelectionInReach()
    }
  }

  function setSize(key, size) {
    if (size.height !== undefined) heights[key] = size.height
    if (size.width !== undefined) widths[key] = size.width
  }

  function commitSize(key, size) {
    commit(function() { service.setSize(key, size) })
  }

  // ------------------------------------------------------- the scene clock
  //
  // One clock for the whole deck: each card interpolates from `was` to its
  // placement by t. A Behavior per card would restart on every retarget.
  // Style's strong ease-out, with no overshoot: the cards answer at once and settle
  // without a bounce. Whatever leaves (a card, an open deck) goes quicker than
  // it came, since nobody is waiting on it.
  readonly property var sceneCurve: Style.easeOut
  readonly property int arriveDuration: 250
  readonly property int leaveDuration: 200
  property int sceneDuration: arriveDuration
  // How far a card drops in from, and rises by on its way out.
  readonly property real travel: Style.size(24)

  property real t: 1                 // 0..1, eased, shared by every card
  property var was: ({})             // where each card was when the target moved
  property real deckWas: 0
  // Set while a change lands without the clock, so the cards' text jumps too.
  property bool jumping: false

  NumberAnimation {
    id: sceneRun
    target: service; property: "t"; from: 0; to: 1
    duration: Math.max(1, Style.duration(service.sceneDuration))
    easing.type: Easing.Bezier
    easing.bezierCurve: service.sceneCurve
    onFinished: {
      service.finishLeaving()
      service.settled()
    }
  }

  function at(key, what) {
    var target = placements[key]
    if (!target) return 0
    var to = target[what]
    if (t >= 1) return to
    var from = was[key]
    if (!from || from[what] === undefined) return to
    return from[what] + (to - from[what]) * t
  }

  readonly property real deckHeight: t >= 1 ? layout.height
                                            : deckWas + (layout.height - deckWas) * t

  // Taken *before* a change: afterwards the layout binding already points at
  // the new target, so "was" and "to" would match and nothing would move.
  function snapshot() {
    var snap = {}
    for (var key in placements)
      snap[key] = { y: at(key, "y"), scale: at(key, "scale"), opacity: at(key, "opacity"),
                    height: at(key, "height"), width: at(key, "width") }
    return snap
  }

  // Snapshot, change, then one move for everything from the same instant.
  function commit(change) {
    var snap = snapshot(), deckNow = deckHeight
    change()
    retarget(snap, deckNow, expanded ? arriveDuration : leaveDuration)
  }

  function retarget(snap, deckNow, duration) {
    if (!snap) { snap = snapshot(); deckNow = deckHeight }
    deckWas = deckNow
    was = snap
    sceneDuration = duration || arriveDuration
    layoutRevision += 1
    t = 0
    sceneRun.restart()
  }

  // Keyboard dismissals skip the clock: everything jumps to its place.
  function land() {
    sceneRun.stop()
    jumping = true
    layoutRevision += 1
    t = 1
    jumping = false
    Qt.callLater(landed)
  }

  // Cards come to rest when the clock finishes or a jump has been drawn.
  signal settled()
  // A move started after the jump settles on its own finish instead.
  function landed() { if (t >= 1) settled() }

  readonly property var layout: { layoutRevision; return layoutWith(expanded, openDeck) }

  // The deck as it would stand with this deck open; the keyboard asks before
  // it moves.
  function layoutWith(isExpanded, deckKey) {
    var rows = []
    for (var i = 0; i < toasts.count; i++) {
      var row = toasts.get(i)
      if (!leaving[row.key]) rows.push(row)   // a card on its way out takes no space
    }
    return Layout.compute(rows, {
      expanded: isExpanded,
      openDeck: deckKey,
      gap: gap,
      deckGap: Style.spacing.xxl,
      heightOf: function(key) { return service.heights[key] || Style.size(58) },
      widthOf: function(key) { return service.widths[key] || service.notificationWidth }
    })
  }

  // A leaving card takes no room in the layout but keeps a placement of its
  // own, rising out of where it was while the others close over it.
  // Copied, not borrowed: writing it into layout.placements would mutate this
  // binding's own input while reading it.
  property var departures: ({})
  readonly property var placements: {
    var out = {}
    var base = layout.placements
    for (var k in base) out[k] = base[k]
    for (var key in leaving) if (departures[key]) out[key] = departures[key]
    return out
  }

  // Our own identity: the sender's id is reused by replaces_id.
  function nextKey() {
    var key
    do {
      keySeed += 1
      key = "n" + Date.now().toString(36) + keySeed.toString(36)
    } while (liveKeys[key])
    return key
  }

  function rowIndexFor(key) {
    for (var i = 0; i < toasts.count; i++)
      if (toasts.get(i).key === key) return i
    return -1
  }

  // id 0 means "a new notification", not "replace the one with id 0".
  function keyForOriginal(id) {
    if (!id) return ""
    for (var key in liveKeys)
      if (liveKeys[key].originalId === id && refs[key]) return key
    return ""
  }

  // The card a new notification repeats word for word (Store.isDuplicate),
  // shown or still waiting to be, offering the same buttons: Reply and Join
  // under the same words are two cards. One on its way out is left to go.
  function keyForDuplicate(row, notification) {
    var buttons = JSON.stringify(senderActions(notification))
    for (var key in liveKeys) {
      if (leaving[key]) continue
      var at = rowIndexFor(key)
      var shown = liveKeys[key].row || (at >= 0 ? toasts.get(at) : null)
      if (Store.isDuplicate(row, shown) && JSON.stringify(actionsOf(key)) === buttons) return key
    }
    return ""
  }

  // ------------------------------------------------------------- arrival
  function handleNotification(notification) {
    // Replacements reuse the same slot, including before its first insertion.
    var known = keyForOriginal(notification.id) || parkedKeyFor(notification)
    var row = Store.snapshot(notification, known, NotificationUrgency)
    // So does an identical copy under a new id: it takes over the card it
    // repeats, and the copy it supersedes is closed at its sender.
    var key = known || keyForDuplicate(row, notification) || nextKey()
    row.key = key
    // An unnamed sender's toast is grouped by its own key, known only now.
    row.groupKey = Markup.regroup(row)

    if (!reserveLive(key)) {
      notification.tracked = false
      return
    }
    liveKeys[key].originalId = notification.id || 0
    // Otherwise the object is destroyed when this handler returns.
    notification.tracked = true

    row.duration = durationFor(notification.urgency, notification.expireTimeout, row)

    var previous = refs[key]
    refs[key] = notification
    refsRevision += 1
    if (previous !== notification) watchNotification(notification, key)
    if (previous && previous !== notification) {
      try { previous.tracked = false } catch (e) {}
    }

    // An update to one waiting in the panel takes that entry's place.
    if (parked[key]) unpark(key, true)
    noteSender(row)

    // No popup: it goes straight to history (unless nobody looks back at it),
    // and waits in the panel with its sender still listening when it is one
    // to answer. A blocked app's is dropped.
    var muted = Delivery.verdict(row, doNotDisturb, appRules[row.groupKey])
    // Nobody is looking while the screensaver shows (D-184), and what would
    // pop up over it could be read by anybody passing: every one waits in
    // the panel, sign-in codes and alerts too, and so does one of karchy's
    // own that stays until dismissed (a due reminder), which quiet otherwise
    // drops.
    var away = muted !== "blocked" && screensaverShown
    if (away) muted = "silenced"
    // Held while a game or a full-screen app had Do not disturb on (D-295):
    // the person is busy, not gone, so what stays until dismissed waits in the
    // panel for afterwards, as for the screensaver.
    var busy = muted === "silenced" && autoQuietOn && !doNotDisturbChosen
    if (muted) {
      var recorded = muted !== "blocked" && Delivery.recorded(row, away || busy, row.duration === 0)
      if (recorded && rowIndexFor(key) < 0 && Delivery.waits(row, muted)) parked[key] = true
      if (recorded) storeRecord(row, muted)
      if (!parked[key]) release(key)
      // A replacement for a card already on screen leaves that card as it was;
      // one still waiting to be shown is gone, and so is its saved row.
      if (rowIndexFor(key) < 0) {
        releaseLive(key)
        storeDrop(key)
      } else {
        liveKeys[key].row = null
      }
      return
    }

    storePut(row)

    // Only a new card waits while the deck is held; an update changes a card in place.
    if (service.holding() && service.rowIndexFor(key) < 0) {
      var pending = liveKeys[key]
      pending.row = row
      if (!pending.held) {
        pending.held = true
        service.held = service.held.concat([key])
      }
      return
    }

    service.showRow(row)
  }

  function watchNotification(notification, key) {
    notification.closed.connect(function() {
      if (service.refs[key] !== notification) return
      delete service.refs[key]
      service.refsRevision += 1
      // Its sender took back one that was waiting in the panel.
      if (service.parked[key]) { service.unpark(key, false); return }
      // Visible snapshots outlive their sender; pending rows must not appear
      // after the sender withdraws them.
      if (service.rowIndexFor(key) < 0) service.finishClose(key, "closed")
    })
    // NotificationServer emits onNotification only for new objects. A
    // replaces_id update mutates this QObject and emits its property signals,
    // so snapshot once after the whole update rather than once per field.
    // A notification waiting in the panel has no reservation, and gets a
    // new one when its sender updates it, so the current one is looked up.
    var queued = false
    var refresh = function() {
      if (!queued) return
      queued = false
      var held = service.liveKeys[key]
      if (held && held.refresh === refresh) held.refresh = null
      if (service.refs[key] !== notification || (!held && !service.parked[key])) return
      service.handleNotification(notification)
    }
    var schedule = function() {
      var held = service.liveKeys[key]
      if (queued || service.refs[key] !== notification || (!held && !service.parked[key])) return
      queued = true
      if (held) held.refresh = refresh
      Qt.callLater(refresh)
    }
    var signals = [notification.summaryChanged, notification.bodyChanged,
                   notification.appNameChanged, notification.appIconChanged,
                   notification.imageChanged, notification.urgencyChanged,
                   notification.expireTimeoutChanged, notification.hintsChanged,
                   notification.actionsChanged]
    for (var i = 0; i < signals.length; i++) signals[i].connect(schedule)
  }

  // Qt.callLater: mutating the model while a Repeater is mid-incubation
  // crashes in QV4::Object::insertMember.
  function showRow(row) {
    var key = String(row.key || "")
    if (!reserveLive(key)) return
    var pending = liveKeys[key]
    pending.row = row
    pending.originalId = row.originalId || 0
    if (pending.held) {
      pending.held = false
      held = held.filter(function(heldKey) { return heldKey !== key })
    }
    if (pending.scheduled) return
    pending.scheduled = true
    Qt.callLater(function() {
      if (service.liveKeys[key] !== pending) return
      // This insertion may have been queued before a replaces_id update.
      // Consume that update first, including its quiet decision.
      if (pending.refresh) pending.refresh()
      pending.scheduled = false
      if (service.liveKeys[key] !== pending || pending.held || !pending.row) return
      var row = pending.row
      pending.row = null
      var at = service.rowIndexFor(key)
      var snap = service.snapshot(), deckNow = service.deckHeight
      if (at >= 0) {
        // A sender replacing a card on its way out gives it a fresh life:
        // it comes back, rather than leaving with the new words on it.
        if (service.leaving[key]) service.unmarkLeaving(key)
        Store.applyTo(toasts, at, row)      // an update, in place
        service.retarget(snap, deckNow)
      } else {
        // Before the insert: the delegate measures itself while it is built.
        service.fresh[key] = true
        service.arriving = key
        toasts.insert(0, row)
        service.arriving = ""
        // It drops in from just above where it lands, from under the bar for
        // the top card, and fades in on the way. At the width it measured as
        // it was built: the newest card is the front of its deck, so that is
        // the width it lands at, and it never arrives wide and narrows.
        var landing = service.layout.placements[key]
        snap[key] = { y: (landing ? landing.y : 0) - service.travel,
                      scale: landing ? landing.scale : 1, opacity: 0,
                      height: landing ? landing.height : 0,
                      width: service.widths[key] || (landing ? landing.width : service.notificationWidth) }
        service.retarget(snap, deckNow, service.arriveDuration)
      }
    })
  }

  // Let go of the sender's object. Untracking tells it the notification
  // closed, which is when Chromium deletes the avatar it handed us.
  function release(key, reason) {
    var ref = refs[key]
    if (!ref) return
    // Clear identity before invoking the QObject: its close signal can run
    // synchronously and must not cancel a row or release a newer sender.
    delete refs[key]
    refsRevision += 1
    try {
      if (reason === "expired") ref.expire()
      else if (reason) ref.dismiss()
      else ref.tracked = false
    } catch (e) {}
  }

  // ------------------------------------------------------------- departure
  //
  // A leaving row loses its layout room at once but keeps its model slot until
  // it has risen out of sight. Dismissed from the keyboard, it vanishes and
  // goes on the next tick instead: removing it from inside the delegate
  // handler that dismissed it would destroy that delegate mid-call.
  property var leaving: ({})

  function closeToast(key, reason, instant) { closeToasts([key], reason, instant) }

  // One move, or one jump, for the lot, however many cards leave together.
  function closeToasts(keys, reason, instant) {
    var next = {}, marked = false
    for (var k in leaving) next[k] = leaving[k]
    for (var i = 0; i < keys.length; i++) {
      var key = keys[i]
      if (next[key]) continue
      if (rowIndexFor(key) < 0) {
        finishClose(key, reason || "dismissed")
        continue
      }
      next[key] = reason || "dismissed"
      marked = true
    }
    if (!marked) return
    if (instant) {
      jumping = true
      leaving = next
      jumping = false
      land()
      Qt.callLater(finishLeaving)
      return
    }
    var snap = snapshot(), deckNow = deckHeight
    var staying = 0
    for (var r = 0; r < toasts.count; r++) if (!next[toasts.get(r).key]) staying++
    var gone = {}
    for (var d in departures) gone[d] = departures[d]
    for (var j = 0; j < keys.length; j++) {
      var from = snap[keys[j]], place = placements[keys[j]]
      if (!next[keys[j]] || gone[keys[j]] || !from) continue
      // Under the cards closing in, so the one taking its place covers it on
      // the way up. Its text goes first, or it would read through them; the
      // last card keeps its words, with nothing to cover it.
      gone[keys[j]] = { y: from.y - travel, scale: from.scale, opacity: 0, height: from.height,
                        width: from.width, z: 0, front: staying === 0, hidden: place ? place.hidden === true : true,
                        leaving: true, until: Date.now() + Style.duration(leaveDuration) }
    }
    departures = gone
    leaving = next
    retarget(snap, deckNow, leaveDuration)
    if (!departureDeadline.running) departureDeadline.start()
  }

  // A departure ends on its own clock, not the scene's: arrivals and updates
  // restart that, and a card updating every tick would otherwise keep every
  // closed card on screen, and counted against the limit, for good.
  Timer {
    id: departureDeadline
    interval: Math.max(1, Style.duration(service.leaveDuration))
    onTriggered: service.finishDeparted(Date.now())
  }

  function finishDeparted(now) {
    var keys = Object.keys(departures), waiting = false
    for (var i = 0; i < keys.length; i++) {
      if (departures[keys[i]].until <= now) finishClose(keys[i], leaving[keys[i]])
      else waiting = true
    }
    if (waiting) departureDeadline.restart()
  }

  function finishLeaving() {
    var keys = Object.keys(leaving)
    for (var i = 0; i < keys.length; i++) finishClose(keys[i], leaving[keys[i]])
  }

  function unmarkLeaving(key) {
    var rest = {}, stay = {}
    for (var k in leaving) if (k !== key) rest[k] = leaving[k]
    for (var g in departures) if (g !== key) stay[g] = departures[g]
    leaving = rest
    departures = stay
  }

  function finishClose(key, reason) {
    unmarkLeaving(key)
    var at = rowIndexFor(key)
    if (!liveKeys[key]) return
    releaseLive(key)
    // One whose popup timed out waits in the panel, its sender still
    // listening, so its buttons work there.
    var live = Store.liveEntry(liveEntries, key)
    if (reason === "expired" && refs[key] && live && Delivery.waits(live, reason)) parked[key] = true
    else release(key, reason)
    if (at >= 0) toasts.remove(at)
    delete heights[key]
    delete widths[key]
    delete fresh[key]
    // A placeholder (the empty-history notice) was never recorded.
    if (key.indexOf("placeholder") !== 0) storeClose(key, reason)
    layoutRevision += 1
  }

  // Over a snapshot of the keys, never over the model's count: closeToast marks
  // a row leaving rather than removing it, so a count loop never progresses.
  function clearAll(reason, instant) {
    var keys = Object.keys(liveKeys)
    closeToasts(keys, reason, instant)
    return keys.length
  }

  // The newest card still on screen, past any on their way out.
  function newestLive() {
    for (var i = 0; i < toasts.count; i++) {
      var key = String(toasts.get(i).key)
      if (!leaving[key]) return key
    }
    return ""
  }

  function dismissNewest(instant) {
    var key = newestLive()
    if (!key) return false
    closeToast(key, "dismissed", instant)
    return true
  }

  // The newest card, by what it offers, its click counting as one: with
  // nothing it is dismissed, with one thing that is done, and with more it
  // takes the keyboard so you can pick.
  function actOnNewest() {
    var key = newestLive()
    if (!key) return false
    var deeds = deedsFor(key).length
    var click = clickable(key)
    if (deeds + (click ? 1 : 0) > 1) startKeyboard(key)
    else if (click) activate(key, true)
    else if (deeds) runDeed(key, 0)
    else closeToast(key, "dismissed", true)
    return true
  }

  // Whether a click does something of the card's own: Karchy's --exec
  // command, the sender's default action, the sender's own window, or a site
  // to go to. Focusing an app by its name alone does not count.
  function clickable(key) {
    var at = rowIndexFor(key)
    if (at < 0) return false
    var row = toasts.get(at)
    if (Security.parseExecArgv(row.execArgv)) return true
    var ref = refs[key]
    var actions = (ref && ref.actions) || []
    for (var i = 0; i < Math.min(actions.length, Security.MAX_ACTIONS); i++)
      if (String(actions[i].identifier) === "default") return true
    return !!(windowForPid(row.senderPid) || Markup.hostname(row.source) || String(row.link || ""))
  }

  // What the sender said can be done with this notification. A restored row
  // has no live sender, so it has none of these.
  function actionsOf(key, revision) { return senderActions(refs[key]) }

  function senderActions(ref) {
    var out = []
    if (!ref || !ref.actions) return out
    for (var i = 0; i < Math.min(ref.actions.length, Security.MAX_ACTIONS); i++) {
      var a = ref.actions[i]
      var identifier = String(a.identifier || "")
      if (identifier.length > Security.MAX_ACTION_ID || !identifier) continue
      if (identifier === "default") {
        // The card click already runs it.
        continue
      }
      var label = Security.bounded(String(a.text || identifier), Security.MAX_ACTION_LABEL)
      if (/^settings$/i.test(label) || /^settings$/i.test(identifier))
        continue
      out.push({ id: identifier, text: label })
    }
    return out
  }

  function invokeAction(key, identifier) {
    if (typeof identifier !== "string" || identifier.length > Security.MAX_ACTION_ID) return
    invokeSenderAction(key, identifier)
    closeToast(key, "activated")
  }

  // An --action button: its argv runs like the click command does.
  function runExecAction(key, index) {
    var at = rowIndexFor(key)
    var actions = Security.parseExecActions(at >= 0 ? toasts.get(at).execActions : "")
    if (!actions || index < 0 || index >= actions.length) return
    Util.execArgv(actions[index].argv)
    closeToast(key, "activated")
  }

  function invokeSenderAction(key, identifier) {
    var ref = refs[key]
    if (!ref || !ref.actions) return false
    for (var i = 0; i < Math.min(ref.actions.length, Security.MAX_ACTIONS); i++) {
      if (String(ref.actions[i].identifier) === identifier) {
        try { ref.actions[i].invoke(); return true } catch (e) { return false }
      }
    }
    return false
  }

  // ------------------------------------------------------- source routing
  //
  // Which open window already shows the source: web apps carry their host in
  // the class (exact); a browser tab only in its title (cautious).

  // Whole words only: "slack" must not match "slackline".
  function wordIn(text, word) {
    var at = text.indexOf(word)
    while (at >= 0) {
      var before = at === 0 ? "" : text.charAt(at - 1)
      var after = text.charAt(at + word.length)
      if (!/[a-z0-9]/.test(before) && !/[a-z0-9]/.test(after)) return true
      at = text.indexOf(word, at + 1)
    }
    return false
  }

  function openWindows() {
    var list = Hyprland.toplevels ? Hyprland.toplevels.values : []
    var out = []
    for (var i = 0; i < list.length; i++) {
      var ipc = list[i].lastIpcObject
      var wmClass = String((ipc && ipc["class"]) || "")
      if (wmClass) out.push({ wmClass: wmClass,
                              title: String((ipc && ipc.title) || ""),
                              address: String((ipc && ipc.address) || ""),
                              pid: Number((ipc && ipc.pid) || 0),
                              // 0 is the window you are in, 1 the one before it.
                              focusOrder: Number(ipc && ipc.focusHistoryID !== undefined
                                                 ? ipc.focusHistoryID : 9999) })
    }
    return out
  }

  readonly property var browserClasses: /^(chrome|chromium|firefox|zen|brave|edge|vivaldi|helium)/

  // Every Chrome window title ends "- Google Chrome"; left on, a google.com
  // notification would match every Chrome window.
  readonly property var browserSuffix:
    /\s*[-–—|]\s*(google chrome|chromium|mozilla firefox|firefox|zen browser|brave origin|brave|microsoft edge|vivaldi|helium)\s*$/

  // Labels that name nobody: common subdomains and public suffixes.
  readonly property var genericLabels: ({ www: 1, app: 1, web: 1, my: 1, m: 1,
                                          mail: 1, com: 1, org: 1, net: 1,
                                          io: 1, co: 1, dev: 1, ai: 1, so: 1,
                                          site: 1, uk: 1 })

  // What to look for in a title, most telling first: "app.slack.com" gives
  // ["slack"], "news.ycombinator.com" gives ["news", "ycombinator"].
  function brandsOf(host) {
    var labels = String(host || "").toLowerCase().split(".")
    var out = []
    for (var i = 0; i < labels.length; i++) {
      if (labels[i].length >= 4 && !genericLabels[labels[i]]) { out.push(labels[i]); break }
    }
    var registered = labels.length >= 2 ? labels[labels.length - 2] : ""
    if (registered.length >= 4 && !genericLabels[registered] && out.indexOf(registered) < 0)
      out.push(registered)
    return out
  }

  // The sender process's own window: the one identity that is never a guess.
  function windowForPid(pid) {
    var want = Number(pid || 0)
    if (!want) return null
    var windows = openWindows()
    for (var i = 0; i < windows.length; i++)
      if (windows[i].pid === want) return windows[i]
    return null
  }

  // Of several windows that all match, the one you were in most recently.
  function mostRecent(candidates) {
    if (!candidates.length) return null
    var best = candidates[0]
    for (var i = 1; i < candidates.length; i++)
      if (candidates[i].focusOrder < best.focusOrder) best = candidates[i]
    return best
  }

  function windowForSource(source) {
    var name = String(source || "").toLowerCase()
    if (!name) return null
    var windows = openWindows()
    var i

    var found = []
    if (name.indexOf(".") > 0) {
      for (i = 0; i < windows.length; i++)
        if (windows[i].wmClass.toLowerCase().indexOf(name) >= 0) found.push(windows[i])
      if (found.length) return mostRecent(found)

      // A browser tab, then. Browsers only: "slack" in an editor's title is a filename.
      var brands = brandsOf(name)
      for (var b = 0; b < brands.length; b++) {
        found = []
        for (i = 0; i < windows.length; i++) {
          if (!browserClasses.test(windows[i].wmClass.toLowerCase())) continue
          var title = windows[i].title.toLowerCase().replace(browserSuffix, "")
          if (wordIn(title, brands[b])) found.push(windows[i])
        }
        if (found.length) return mostRecent(found)
      }
      return null
    }

    // Not a host (an app name, say "Signal"): match whole web-app host
    // labels and native classes, never shorter than four characters.
    var slug = name.replace(/[^a-z0-9]+/g, "")
    if (slug.length < 4) return null
    // Several words also match a class ending in them: "Telegram Desktop" is
    // org.telegram.desktop, "Brave Browser" brave-browser.
    var words = name.split(/[^a-z0-9]+/).filter(function(w) { return w })
    var tail = words.length > 1 ? "." + words.join(".") : ""
    found = []
    for (i = 0; i < windows.length; i++) {
      var lower = windows[i].wmClass.toLowerCase()
      if (lower === slug) { found.push(windows[i]); continue }
      var dotted = "." + lower.replace(/[^a-z0-9]+/g, ".")
      if (tail && dotted.slice(-tail.length) === tail) { found.push(windows[i]); continue }
      if (lower.indexOf("chrome-") !== 0) continue
      var labels = lower.substring(7).split("__")[0].split(".")
      for (var l = 0; l < labels.length; l++)
        if (labels[l] === slug) { found.push(windows[i]); break }
    }
    return mostRecent(found)
  }

  // By address, because a class is not an identity.
  function focusWindow(win) {
    if (!win) return
    if (!/^0x[0-9a-f]+$/i.test(String(win.address || ""))) return
    Hyprland.dispatch('hl.dsp.focus({window = hl.get_window("address:' + win.address + '")})')
  }

  // A click: Karchy's own --exec command first, then the sender's default
  // action, then its window, then its site.
  function activate(key, instant) {
    var at = rowIndexFor(key)
    var row = at >= 0 ? toasts.get(at) : null
    var argv = Security.parseExecArgv(row ? row.execArgv : "")
    if (argv) {
      // Detached through bash positional parameters, never a shell string, and
      // outliving the shell, which installer toasts restart on their first act.
      Util.execArgv(argv)
      closeToast(key, "activated", instant)
      return
    }

    var handled = invokeSenderAction(key, "default")
    if (!handled && row) openSource(row)
    closeToast(key, "activated", instant)
  }

  // Where a notification came from, with no sender left to ask: its window,
  // then its site, then a link in its text, then the app by name.
  function openSource(row) {
    // Source first, link last: a Slack message quoting a link is still a
    // Slack notification, and that link is clickable in its text.
    var win = windowForPid(row.senderPid) || windowForSource(row.source)
    if (win) focusWindow(win)
    else if (Markup.hostname(row.source))
      Security.openExternalUrl("https://" + Markup.hostname(row.source) + "/")
    else if (String(row.link || "")) Security.openExternalUrl(String(row.link))
    else if (String(row.app || "")) Util.execArgv(["karchy-hyprland-focus-app", String(row.app)])
  }

  // ------------------------------------------------------------- panel
  //
  // What the notifications panel (Panel.qml) lists and changes. A history
  // entry marked `waiting` is one nobody answered: the panel lists it until
  // it is dismissed, opened or cleared, and it stays in history after that.
  // While the shell that received it runs, its sender is kept (`parked`), so
  // its buttons and its click still reach the app; after a restart it can do
  // what a restored card can: Karchy's click command, its window, its site.
  //
  // Invariant: parked[key] means refs[key] is alive, the key is not on
  // screen, and history holds a waiting entry with that key. setHistory()
  // lets go of a sender whose entry stopped waiting.
  property var parked: ({})
  readonly property int unseenCount: Store.unseenCount(historyEntries)

  function setHistory(next, releaseReason) {
    if (next !== historyEntries) {
      historyEntries = next
      saveSoon("history")
    }
    var waiting = Store.waitingKeys(historyEntries)
    for (var key in parked) {
      if (waiting[key]) continue
      delete parked[key]
      release(key, releaseReason || "dismissed")
    }
  }

  function parkedKeyFor(notification) {
    for (var key in parked) if (refs[key] === notification) return key
    return ""
  }

  // Its entry stops waiting (its sender took it back), or goes altogether
  // (it is coming back on screen). The sender is kept either way: it is
  // gone already, or about to be shown.
  function unpark(key, drop) {
    delete parked[key]
    var mine = function(entry) { return entry.waiting && entry.key === key }
    setHistory(drop ? historyEntries.filter(function(entry) { return !mine(entry) })
                    : Store.patchHistory(historyEntries, mine, { waiting: false }))
  }

  function markHistorySeen() {
    setHistory(Store.markSeen(historyEntries))
  }

  // Ongoing: its sender marked it resident ("stays until I take it back")
  // and is still there to do so. Clear all leaves these.
  function isOngoing(entry, revision) {
    return !!entry && entry.resident === true && !!parked[entry.key] && !!refs[entry.key]
  }

  // The buttons it still has: Karchy's --action commands, and its sender's
  // own while the sender is there. Codes are never stored, so none of those.
  function entryDeeds(entry, revision) {
    var all = Delivery.deeds(entry, parked[entry.key] ? senderActions(refs[entry.key]) : [])
    return all.filter(function(deed) { return deed.kind !== "code" })
  }

  // The picture its sender handed over, as a URL, while the sender is there:
  // a stored entry keeps none.
  function entryImage(entry, revision) {
    var sender = entry && parked[entry.key] ? refs[entry.key] : null
    return sender ? Store.imageUrl(Store.sentImage(sender).image) : ""
  }

  // Answered: it leaves the panel, unless it is ongoing.
  function settleEntry(entry, reason) {
    if (isOngoing(entry)) return
    setHistory(Store.patchHistory(historyEntries, function(e) {
      return Store.sameEntry(e, entry.key, entry.closed_ts)
    }, { waiting: false, seen: true }), reason)
  }

  function runEntryDeed(entry, deed) {
    if (!entry || !deed) return
    if (deed.kind === "exec") {
      var actions = Security.parseExecActions(entry.execActions)
      if (!actions || deed.value < 0 || deed.value >= actions.length) return
      Util.execArgv(actions[deed.value].argv)
    } else if (deed.kind === "action") {
      if (!parked[entry.key] || !invokeSenderAction(entry.key, String(deed.value))) return
    } else return
    settleEntry(entry, "activated")
  }

  // Whether a click does something of its own, as clickable() asks of a card.
  function entryOpens(entry, revision) {
    var row = Store.restored(entry)
    if (!row) return false
    if (Security.parseExecArgv(row.execArgv)) return true
    if (parked[entry.key]) {
      var actions = (refs[entry.key] && refs[entry.key].actions) || []
      for (var i = 0; i < Math.min(actions.length, Security.MAX_ACTIONS); i++)
        if (String(actions[i].identifier) === "default") return true
    }
    return !!(windowForPid(row.senderPid) || windowForSource(row.source)
              || Markup.hostname(row.source) || String(row.link || ""))
  }

  // A click: as activate() does for a card.
  function openEntry(entry) {
    var row = Store.restored(entry)
    if (!row) return
    var argv = Security.parseExecArgv(row.execArgv)
    if (argv) Util.execArgv(argv)
    else if (!(parked[entry.key] && invokeSenderAction(entry.key, "default"))) openSource(row)
    settleEntry(entry, "activated")
  }

  function dismissEntry(key, closedTs) {
    dismissEntries([{ key: key, closed_ts: closedTs }])
  }

  // Several at once (a closed stack), in one write.
  function dismissEntries(list) {
    setHistory(Store.patchHistory(historyEntries, function(entry) {
      for (var i = 0; i < list.length; i++)
        if (Store.sameEntry(entry, String(list[i].key), Number(list[i].closed_ts))) return true
      return false
    }, { waiting: false, seen: true }))
  }

  // Everything but the ongoing ones.
  function clearWaiting() {
    setHistory(Store.patchHistory(historyEntries, function(entry) {
      return entry.waiting && !service.isOngoing(entry)
    }, { waiting: false, seen: true }))
  }

  // What is no longer waiting; the rest is still in the panel.
  function clearHistory() {
    setHistory(historyEntries.filter(function(entry) { return entry.waiting }))
  }

  // ------------------------------------------------------------- per app
  //
  // Priority, Allow, Silent or Off for an app or a site, by its group key
  // (an app on Allow is not listed). The file is
  // karchy-settings-notifications' (D-56): this reads it and asks that
  // command to change it. `senders` is who has sent anything, for Settings.
  property var appRules: Store.parseRules("")
  property var senders: ({})
  property bool sendersLoaded: false
  // senders.json was written: what karchy-settings-notifications reads,
  // some time after `senders` changed (saves are batched).
  signal sendersSaved()

  // What already waits follows the choice: Silent moves an app's to the
  // Silent section, Off takes them out of the panel.
  onAppRulesChanged: {
    var rules = appRules
    var next = Store.patchHistory(historyEntries, function(entry) {
      return entry.waiting && rules[entry.groupKey] === "silent"
    }, { silent: true, seen: true })
    setHistory(Store.patchHistory(next, function(entry) {
      return entry.waiting && rules[entry.groupKey] === "off"
    }, { waiting: false, seen: true }))
  }

  // Settings › Notifications at one app or site, where its choice is made
  // (D-336): the panel's way there from one of its notifications.
  function showAppSettings(groupKey) {
    Quickshell.execDetached(["karchy-settings", "notifications", String(groupKey)])
  }

  function noteSender(row) {
    var key = String(row.groupKey || "")
    var name = key.indexOf("web:") === 0 ? key.slice(4) : PanelModel.appLabel(row.app)
    var next = Store.noteSender(senders, key, name, Date.now() / 1000)
    if (next === senders) return
    senders = next
    saveSoon("senders")
  }

  // -------------------------------------------------------------- codes
  //
  // Copying the code Detect.js found in a card.
  Process { id: clipProc; running: false }

  function runClip(args) {
    clipProc.running = false
    clipProc.command = args
    clipProc.running = true
  }

  // A code is kept out of clipboard history (--sensitive) and cleared after a
  // while, but only if it is still what is on the clipboard.
  property string secretHeld: ""

  function copySecret(text) {
    var value = String(text || "")
    if (!value || value.length > 64) return
    runClip(["wl-copy", "--sensitive", "--", value])
    secretHeld = value
    secretLife.restart()
  }

  Timer {
    id: secretLife
    interval: 60000
    onTriggered: clipReader.running = true
  }

  Process {
    id: clipReader
    running: false
    command: ["wl-paste", "--no-newline"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        if (String(text) === service.secretHeld && service.secretHeld)
          service.runClip(["wl-copy", "--clear"])
        service.secretHeld = ""
      }
    }
  }

  function copyCode(value, key) {
    var at = rowIndexFor(String(key || ""))
    var codes = at >= 0 ? String(toasts.get(at).codes) : ""
    if (at < 0 || codes.split(" ").indexOf(String(value)) < 0) return
    copySecret(value)
    // A copied code finishes its card unless it carried several, a moment
    // after the press so the button's tick is seen.
    if (codes.indexOf(" ") <= 0) codeTaken.keys = codeTaken.keys.concat([String(key)])
  }

  Timer {
    id: codeTaken
    property var keys: []
    interval: 900
    repeat: true
    running: keys.length > 0
    onTriggered: {
      var pending = keys
      keys = []
      for (var i = 0; i < pending.length; i++) service.closeToast(pending[i], "activated")
    }
  }

  // ------------------------------------------------------------- store
  //
  // State, not cache, in ~/.local/state/karchy/notifications/: live.json (on
  // screen), history.json, quiet.json and senders.json, formats in Store.js. Each file is
  // read once at startup and rewritten whole a moment after it changes, so a
  // burst of arrivals writes it once.
  readonly property string stateDir: Quickshell.env("HOME") + "/.local/state/karchy/notifications"
  property bool storeReady: false
  property bool liveLoaded: false
  property bool historyLoaded: false
  property bool quietLoaded: false
  // Persisted rows: on screen oldest first, history newest first.
  property var liveEntries: []
  property var historyEntries: []
  property var unsaved: ({})
  // A file whose last write failed ("failed"), and one being read again
  // before it is written once more ("reading"): flushFile() has why.
  property var storeReloads: ({})

  function storePut(row) {
    // The transient hint asks to by-pass persistence: such a card is not
    // restored after a restart or kept in history, and its sender sends it
    // again when it still applies. An update that turns a card transient takes
    // its stored row out.
    if (row.transient) {
      storeDrop(row.key)
      return
    }
    liveEntries = Store.putLive(liveEntries, Store.persistable(row))
    saveSoon("live")
  }

  // A row that closes moves from live to history.
  function storeClose(key, reason) {
    var entry = Store.liveEntry(liveEntries, key)
    if (!entry) return
    storeDrop(key)
    storeRecord(entry, reason)
  }

  function storeDrop(key) {
    if (!Store.liveEntry(liveEntries, key)) return
    liveEntries = Store.dropLive(liveEntries, key)
    saveSoon("live")
  }

  // Straight to history: a row that closed, or one quiet kept off the screen.
  function storeRecord(row, reason) {
    var now = Date.now() / 1000
    var waiting = Delivery.waits(row, reason), silent = Delivery.silent(reason)
    var entry = Store.closedEntry(row, reason, now, { waiting: waiting, silent: silent, seen: !waiting || silent })
    // One key waits once: an update replaces what it updates.
    var rest = waiting ? historyEntries.filter(function(e) { return !(e.waiting && e.key === entry.key) }) : historyEntries
    setHistory(Store.addHistory(rest, entry, now), "expired")
  }

  // History as of now: rows past their retention go, from disk too.
  function currentHistory() {
    var kept = Store.retain(historyEntries, Date.now() / 1000)
    if (kept.length !== historyEntries.length) setHistory(kept, "expired")
    return kept
  }

  function saveSoon(file) {
    unsaved[file] = true
    if (!saveTimer.running) saveTimer.start()
  }

  // Started, never restarted, so a flood still writes every quarter second.
  Timer {
    id: saveTimer
    interval: 250
    onTriggered: service.flushStore()
  }

  // A file is written only once it has been read, so startup never
  // overwrites what the last session left; its loader saves again.
  // `closing`: the shell is going, and nothing started now would finish.
  function flushStore(closing) {
    if (unsaved.live && liveLoaded) flushFile("live", liveFile, Store.serialise(liveEntries), closing)
    if (unsaved.history && historyLoaded) flushFile("history", historyFile, Store.serialise(historyEntries), closing)
    if (unsaved.quiet && quietLoaded) flushFile("quiet", quietFile, Store.serialiseQuiet({ dnd: doNotDisturbChosen }), closing)
    if (unsaved.senders && sendersLoaded) flushFile("senders", sendersFile, Store.serialiseSenders(senders), closing)
  }

  // A write that failed (a full disk, a folder that could not be written) is
  // tried again with the next save. FileView keeps the text it was last
  // given, written or not, and does nothing when given the same text again,
  // so the file is first read back: that puts what is on disk in its place.
  // The file stays unsaved until a write is under way again.
  function flushFile(file, view, contents, closing) {
    if (storeReloads[file] === "reading") return
    if (storeReloads[file] === "failed") {
      if (closing) return
      storeReloads[file] = "reading"
      view.reload()
      return
    }
    delete unsaved[file]
    view.setText(contents)
  }

  function storeSaveFailed(file, error) {
    unsaved[file] = true
    storeReloads[file] = "failed"
    console.warn("Could not save notification " + file + " state (FileView error " + error + ")")
  }

  // A file was read: the first time it is loaded, after a failed write it is
  // only FileView catching up with the disk, and the state here is newer.
  function storeRead(file, load, text) {
    if (storeReloads[file] === "reading") storeResumed(file)
    else load(text)
  }

  // Read back, or a newer write went through meanwhile: write what is unsaved.
  function storeResumed(file) {
    if (!storeReloads[file]) return
    delete storeReloads[file]
    saveSoon(file)
  }

  // Summaries dismissed (ipc dismiss) before the saved cards were read: a
  // login check that replaces its own card runs that early. They apply to
  // what is read back, never to what arrives meanwhile.
  property var dismissedEarly: []

  function dismissedEarlyMatch(entry) {
    var summary = String((entry && entry.summary) || "")
    return dismissedEarly.some(function(needle) { return summary.indexOf(needle) !== -1 })
  }

  function forgetDismissedEarly() {
    if (liveLoaded && historyLoaded) dismissedEarly = []
  }

  function loadLive(text) {
    if (liveLoaded) return
    var stored = Store.parseLive(text)
    var gone = stored.filter(function(entry) { return service.dismissedEarlyMatch(entry) })
    if (gone.length > 0) stored = stored.filter(function(entry) { return !service.dismissedEarlyMatch(entry) })
    liveLoaded = true
    for (var g = 0; g < gone.length; g++) storeRecord(gone[g], "dismissed")
    forgetDismissedEarly()
    restoreRows(stored, false)
    // A row with no room to come back is not on screen to close later, and
    // anything that arrived while the file was being read is newer.
    liveEntries = Store.mergeLive(stored.filter(function(entry) { return !!service.liveKeys[entry.key] }), liveEntries)
    if (unsaved.live || Store.serialise(liveEntries) !== String(text)) saveSoon("live")
  }

  function loadHistory(text) {
    if (historyLoaded) return
    historyEntries = Store.retain(historyEntries.concat(Store.parseHistory(text)), Date.now() / 1000)
    if (dismissedEarly.length > 0)
      historyEntries = Store.patchHistory(historyEntries, function(entry) {
        return entry.waiting && service.dismissedEarlyMatch(entry)
      }, { waiting: false, seen: true })
    historyLoaded = true
    forgetDismissedEarly()
    if (unsaved.history || Store.serialise(historyEntries) !== String(text)) saveSoon("history")
  }

  function loadQuiet(text) {
    if (quietLoaded) return
    applyQuiet(Store.parseQuiet(text))
  }

  function applyQuiet(read) {
    if (quietLoaded) return
    if (read) {
      doNotDisturbChosen = read.dnd
    }
    quietLoaded = true
    if (unsaved.quiet) saveSoon("quiet")
  }

  // The files exist before anything writes them, at 0600; an atomic write
  // keeps the mode of the file it replaces.
  FileView {
    id: liveFile
    path: service.storeReady ? service.stateDir + "/live.json" : ""
    atomicWrites: true
    printErrors: false
    onLoaded: service.storeRead("live", service.loadLive, text())
    onLoadFailed: service.storeRead("live", service.loadLive, "")
    onSaveFailed: function(error) { service.storeSaveFailed("live", error) }
    onSaved: service.storeResumed("live")
  }

  FileView {
    id: historyFile
    path: service.storeReady ? service.stateDir + "/history.json" : ""
    atomicWrites: true
    printErrors: false
    onLoaded: service.storeRead("history", service.loadHistory, text())
    onLoadFailed: service.storeRead("history", service.loadHistory, "")
    onSaveFailed: function(error) { service.storeSaveFailed("history", error) }
    onSaved: service.storeResumed("history")
  }

  FileView {
    id: quietFile
    path: service.storeReady ? service.stateDir + "/quiet.json" : ""
    atomicWrites: true
    printErrors: false
    onLoaded: service.storeRead("quiet", service.loadQuiet, text())
    onLoadFailed: service.storeRead("quiet", service.loadQuiet, "")
    onSaveFailed: function(error) { service.storeSaveFailed("quiet", error) }
    onSaved: service.storeResumed("quiet")
  }

  FileView {
    id: sendersFile
    path: service.storeReady ? service.stateDir + "/senders.json" : ""
    atomicWrites: true
    printErrors: false
    function take(text) {
      if (service.sendersLoaded) return
      // Senders seen while the file was being read are newer.
      var read = Store.parseSenders(text), now = service.senders
      for (var key in now) read = Store.noteSender(read, key, now[key].name, now[key].ts)
      service.senders = read
      service.sendersLoaded = true
      if (service.unsaved.senders) service.saveSoon("senders")
    }
    onLoaded: service.storeRead("senders", take, text())
    onLoadFailed: service.storeRead("senders", take, "")
    onSaveFailed: function(error) { service.storeSaveFailed("senders", error) }
    onSaved: {
      service.storeResumed("senders")
      service.sendersSaved()
    }
  }

  // The user's per-app choices; karchy-settings-notifications writes it.
  FileView {
    path: Quickshell.env("HOME") + "/.config/karchy/notifications.json"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: {
      service.appRules = Store.parseRules(text())
      service.options = Store.parseOptions(text())
    }
    onLoadFailed: {
      service.appRules = Store.parseRules("")
      service.options = Store.parseOptions("")
    }
  }

  // Once at startup: the private directory and its files. Older layouts'
  // leftovers are removed by a migration.
  Process {
    id: storePrepare
    command: ["bash", "-c",
      "umask 077\n" +
      "dir=$1\n" +
      "mkdir -p -- \"$dir\" && chmod 700 -- \"$dir\" || exit 1\n" +
      "for name in live.json history.json quiet.json senders.json; do\n" +
      "  file=$dir/$name\n" +
      "  if [[ -L $file ]]; then rm -f -- \"$file\"; fi\n" +
      "  if [[ -f $file ]]; then chmod 600 -- \"$file\"; elif [[ ! -e $file ]]; then : >\"$file\"; fi\n" +
      "done\n",
      "karchy-notifications-state", service.stateDir]
    onExited: function(code) { service.storeReady = code === 0 }
  }

  Component.onCompleted: storePrepare.running = true
  // A reload or a clean exit inside the save delay still writes.
  Component.onDestruction: flushStore(true)

  // The keys it put on screen.
  function restoreRows(rows, replay) {
    var shown = []
    // Restore is oldest first; history is newest first. Both insert at zero.
    for (var i = replay ? rows.length - 1 : 0;
         replay ? i >= 0 : i < rows.length; i += replay ? -1 : 1) {
      var row = Store.restored(rows[i])
      if (!row) continue
      // Startup must not overwrite a newer live arrival, and a replay must
      // not show a second copy of a card that is on screen already: keys
      // are unique, so a live one is the same notification.
      if (liveKeys[row.key]) continue
      if (!reserveLive(row.key)) break
      showRow(row)
      shown.push(row.key)
    }
    return shown
  }

  // ------------------------------------------------------------- server
  NotificationServer {
    id: server
    keepOnReload: false
    imageSupported: true
    actionsSupported: true
    bodyMarkupSupported: true
    bodyHyperlinksSupported: true
    persistenceSupported: true

    onNotification: function(notification) { service.handleNotification(notification) }
  }

  // ------------------------------------------------------------- history replay
  //
  // The last few come back as restored rows: no live sender, a short grace.
  readonly property int replayCount: 6
  // The cards the last replay put on screen. The key is a toggle, as
  // Windows' Win+N is: pressed again while any of them is still there, it
  // takes them away instead of adding the history a second time.
  property var replayed: []

  function replayHistory() {
    var still = replayed.filter(function(key) { return !!service.liveKeys[key] && !service.leaving[key] })
    replayed = []
    if (still.length > 0) {
      closeToasts(still, "dismissed")
      return
    }
    var rows = currentHistory().slice(0, replayCount)
    // Replaying nothing at all looks like a dead keybinding, so say so.
    if (rows.length === 0) {
      var key = showPlaceholder(I18n.t("notifications.noneRecent"))
      replayed = key ? [key] : []
    } else replayed = restoreRows(rows, true)
  }

  function showPlaceholder(summary) {
    var key = "placeholder" + nextKey()
    if (!reserveLive(key)) return ""
    var row = Store.normalise({ key: key, app: "karchy-action", summary: summary, glyph: Icons.glyph("notify.bell"),
                                urgency: NotificationUrgency.Low, ts: Date.now() / 1000 })
    row.duration = lowDuration
    row.restored = true
    showRow(row)
    return key
  }

  // ------------------------------------------------------------- IPC
  //
  // Keybindings run these handlers directly as global shortcuts, with no client to spawn.
  function runShortcut(method) {
    if (typeof ipcHandler[method] !== "function") return false
    ipcHandler[method]()
    return true
  }

  ShellIpc {
    id: ipcHandler
    target: "notifications"

    function ping(): string { return "ok" }

    function isDnd(): string { return service.doNotDisturb ? "on" : "off" }

    function toggleDnd(): string {
      service.setDoNotDisturb(!service.doNotDisturb)
      return isDnd()
    }

    function setDnd(value: string): string {
      var v = String(value || "").toLowerCase()
      service.setDoNotDisturb(v === "true" || v === "1" || v === "on" || v === "yes")
      return isDnd()
    }

    // Dismiss, press the one button on, or focus the newest card on screen.
    // These are what the keybindings run, and a keypress is answered at once,
    // without motion.
    function act(): string { return service.actOnNewest() ? "ok" : "none" }

    // Dismiss the newest card on screen.
    function dismissOne(): string { return service.dismissNewest(true) ? "ok" : "none" }

    // Every card, every stack.
    function dismissAll(): string { service.clearAll("dismissed", true); return "ok" }

    // Click the newest card, as the pointer would.
    function invokeLast(): string {
      var key = service.newestLive()
      if (!key) return "none"
      service.activate(key, true)
      return "ok"
    }

    // Press button n (from 1) on the newest card still on screen.
    function invokeAction(n: int): string {
      var key = service.newestLive()
      if (!key) return "none"
      return service.runDeed(key, n - 1) ? "ok" : "none"
    }

    // Hand the keyboard to the notifications until Escape or a choice.
    function keyboard(): string {
      if (service.keyboardMode) { service.stopKeyboard(); return "off" }
      return service.startKeyboard() ? "on" : "none"
    }

    // Put the last few back on screen, or take them away again.
    function showHistory(): string { service.replayHistory(); return "ok" }

    // Take notifications away by summary substring: the cards on screen,
    // and the ones waiting in the panel. Used by the first-run notifications
    // once their action has been clicked, and by a sender about to say the
    // same thing again, so it doesn't pile up.
    function dismiss(summary: string): string {
      var needle = String(summary || "")
      if (!needle) return "none"
      if (!service.liveLoaded || !service.historyLoaded)
        service.dismissedEarly = service.dismissedEarly.concat([needle])
      var keys = []
      for (var i = 0; i < toasts.count; i++)
        if (String(toasts.get(i).summary || "").indexOf(needle) !== -1)
          keys.push(String(toasts.get(i).key))
      service.closeToasts(keys, "dismissed")
      var before = service.historyEntries
      service.setHistory(Store.patchHistory(before, function(entry) {
        return entry.waiting && !service.isOngoing(entry) && String(entry.summary || "").indexOf(needle) !== -1
      }, { waiting: false, seen: true }))
      return keys.length || service.historyEntries !== before ? "ok" : "none"
    }

    // Take back what is no longer true, by summary substring: the cards on
    // screen and the entries in the panel and the history, so it doesn't
    // come back with the history key or after a restart. karchy-update-check
    // withdraws "karchy … is available" once that release is installed.
    function withdraw(summary: string): string {
      var needle = String(summary || "")
      if (!needle) return "none"
      var found = dismiss(needle) === "ok"
      var kept = service.historyEntries.filter(function(entry) {
        return String(entry.summary || "").indexOf(needle) === -1
      })
      if (kept.length !== service.historyEntries.length) {
        service.setHistory(kept)
        found = true
      }
      return found ? "ok" : "none"
    }

    function count(): string { return String(toasts.count) }

    // Open the deck as hovering would, or close it again. A headless session
    // has no pointer.
    function expand(): string {
      if (service.expanded) {
        service.commit(function() {
          service.expanded = false; service.openDeck = ""; service.hoverKey = ""
        })
      } else if (toasts.count > 0) {
        var front = toasts.get(0)
        service.pointerEntered(Layout.groupKeyFor(front))
        service.hoverKey = String(front.key)
      } else {
        service.pointerEntered(undefined)
      }
      return service.expanded ? "expanded" : "collapsed"
    }


    // What the daemon thinks is true, for scripts to check.
    function probe(): string {
      return JSON.stringify({ toasts: toasts.count,
        doNotDisturb: service.doNotDisturb, autoQuiet: service.autoQuietOn ? service.autoQuietReason : "",
        corner: service.corner, expanded: service.expanded,
        keyboardMode: service.keyboardMode, keyboardKey: service.keyboardKey,
        displays: service.displayNames, focusedDisplay: service.focusedDisplayName,
        targetDisplay: service.targetDisplayName,
        notificationDisplays: service.displayNames.filter(function(name) { return service.showsOn(name) }),
        surfaces: service.surfaceStates() })
    }
  }

  // ------------------------------------------------------------- surface
  //
  // One fixed-size layer per output, so the compositor never scales a stale
  // buffer; the mask makes everything outside the cards click-through. It
  // stays mapped while idle (remapping re-evaluates focus and drags a
  // scrolling layout's viewport), except where it steps aside for a
  // fullscreen window.
  Variants {
    id: surfaceVariants
    model: Quickshell.screens

    PanelWindow {
      id: surface
      required property var modelData
      screen: modelData
      readonly property bool showingNotifications: service.showsOn(String(modelData.name))
      readonly property var margins: service.marginsFor(String(modelData.name))
      readonly property bool stepAside: service.fullscreenOn(String(modelData.name))
      readonly property bool hasSomethingToShow: showingNotifications && toasts.count > 0
      visible: !stepAside || hasSomethingToShow
      color: "transparent"

      WlrLayershell.namespace: "karchy-notifications"
      WlrLayershell.layer: WlrLayer.Overlay
      readonly property bool takesKeyboard: service.keyboardMode && service.targetDisplayName === String(modelData.name)
      WlrLayershell.keyboardFocus: takesKeyboard ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
      exclusionMode: ExclusionMode.Ignore

      // Constant width and full height, so the buffer is allocated once.
      anchors { top: true; bottom: true; right: service.deckSide === "right"; left: service.deckSide === "left" }
      implicitWidth: clipper.width + Style.spacing.xl

      // What takes the pointer: Layout's reach, the strip of each deck as
      // wide as its cards, so a click beside a one-line card lands on the
      // window under it. The strips are where the cards are going, not where
      // they are drawn on the way, so the region changes once for a change of
      // the layout and not on every frame of the move.
      mask: Region { id: reachMask }

      readonly property var reachRects: {
        if (!surface.showingNotifications) return []
        var out = [], strips = service.layout.reach
        var left = clipper.x + deck.x
        for (var i = 0; i < strips.length; i++) {
          var strip = strips[i]
          var x = clipper.fromLeft ? left : left + deck.width - strip.width
          var y = clipper.fromBottom ? clipper.parent.height - surface.margins.bottom - strip.y - strip.height
                                     : surface.margins.top + strip.y
          out.push({ x: Math.floor(x), y: Math.floor(y),
                     width: Math.ceil(x + strip.width) - Math.floor(x),
                     height: Math.ceil(y + strip.height) - Math.floor(y) })
        }
        return out
      }
      onReachRectsChanged: applyReach()
      Component.onCompleted: applyReach()

      // One Region for each strip, kept for the surface's life and emptied
      // when there are fewer strips, so the mask never holds a Region that
      // has been destroyed.
      property var reachRegions: []
      Component { id: reachRegion; Region {} }
      function applyReach() {
        var rects = reachRects, pool = reachRegions
        if (rects.length > pool.length) {
          pool = pool.slice()
          while (pool.length < rects.length) pool.push(reachRegion.createObject(surface))
          reachRegions = pool
          reachMask.regions = pool
        }
        for (var i = 0; i < pool.length; i++) {
          var rect = rects[i] || { x: 0, y: 0, width: 0, height: 0 }
          pool[i].x = rect.x
          pool[i].y = rect.y
          pool[i].width = rect.width
          pool[i].height = rect.height
        }
      }

      Item {
        focus: surface.takesKeyboard
        Keys.onPressed: function(event) {
          event.accepted = service.keyboardPressed(event.key, event.text)
        }
      }

      Item {
        id: clipper
        visible: surface.showingNotifications
        readonly property bool fromBottom: service.deckEdge === "bottom"
        readonly property bool fromLeft: service.deckSide === "left"
        x: fromLeft ? 0 : parent.width - width
        y: fromBottom ? parent.height - surface.margins.bottom - height : surface.margins.top
        // Room for the arrival's scale animation, and the gap from the edge.
        readonly property int motionInset: Style.spacing.sm
        width: service.notificationWidth + motionInset + surface.margins[service.deckSide]
        height: deck.height + motionInset
        clip: true

        Item {
          id: deck
          x: clipper.fromLeft ? surface.margins.left : clipper.motionInset
          y: clipper.fromBottom ? clipper.motionInset : 0
          width: service.notificationWidth
          height: service.deckHeight
          // In a bottom corner the deck grows upwards: the layout's y, which
          // runs down from the corner, is measured up from the deck's foot.
          function layoutY(y) { return clipper.fromBottom ? height - y : y }
          // And its x runs in from the side of the screen the deck hangs from.
          function layoutX(x) { return clipper.fromLeft ? x : width - x }

          // One hover region over the whole deck, so crossing between cards does
          // not flicker it shut. It accepts no buttons; clicks reach the cards.
          // Exactly the deck's size, so its coordinates are the deck's: the
          // cards place themselves and find their buttons in those. Offset,
          // the bottom edge of a card would hit no card, its buttons would go,
          // the card would shrink from under the pointer and the deck would
          // close and open again for as long as the pointer stayed there.
          MouseArea {
            id: hoverArea
            z: 5000
            anchors.fill: parent
            hoverEnabled: true
            acceptedButtons: Qt.NoButton
            propagateComposedEvents: true
            // This region lies over the cards, and a MouseArea always has a
            // cursor of its own (the arrow), so the pointing hand the cards
            // and their buttons ask for never showed. It is set here: the
            // hand over a card, since a click there does something.
            cursorShape: containsMouse && !service.keyboardMode && service.hoverKey !== "" ? Qt.PointingHandCursor : Qt.ArrowCursor

            // The cards cannot see hover under this region, so they are told.
            function hoverAt(x, y) {
              service.hoverX = x
              service.hoverY = y
              service.hoverKey = Layout.cardAt(service.placements, deck.layoutX(x), deck.layoutY(y), Style.size(58))
            }

            // Cards move under a still pointer after a dismissal: re-hit-test
            // once settled, or a second click invokes a stale card.
            Connections {
              target: service
              function onSettled() {
                Qt.callLater(function() {
                  if (hoverArea.containsMouse)
                    hoverArea.hoverAt(hoverArea.mouseX, hoverArea.mouseY)
                })
              }
            }

            onContainsMouseChanged: {
              service.pointerIn = containsMouse
              if (containsMouse) {
                service.pointerEntered(undefined)
                hoverAt(mouseX, mouseY)
              } else {
                service.hoverKey = ""
                service.pointerLeft()
              }
            }
            onPositionChanged: function(mouse) {
              hoverAt(mouse.x, mouse.y)

              // Which deck you are over decides which opens.
              var ly = deck.layoutY(mouse.y)
              var decks = service.layout.decks
              for (var i = 0; i < decks.length; i++) {
                var first = decks[i].rows[0]
                var place = service.layout.placements[first.key]
                if (!place) continue
                var top = place.y
                var bottom = top + (service.heights[first.key] || Style.size(58))
                if (ly >= top - Style.spacing.md && ly <= bottom + Style.spacing.md) {
                  // Opening another deck would hide the keyboard's card.
                  if (service.keyboardMode && decks[i].key !== service.openDeck) service.stopKeyboard()
                  service.pointerEntered(decks[i].key)
                  return
                }
              }
            }
          }

          Repeater {
            model: toasts

            Toast {
              required property var model
              row: model
              scene: service
              fromBottom: clipper.fromBottom
              hangsLeft: clipper.fromLeft
              cardWidth: deck.width
              x: clipper.fromLeft ? 0 : deck.width - width
              place: service.placements[model.key]
                     || ({ y: 0, scale: 1, opacity: 0, z: 1, front: false, hidden: true })
              hovered: service.keyboardMode ? service.keyboardKey === model.key : service.hoverKey === model.key
              showActions: service.showActions(place.front, expanded, hovered)
              selected: service.keyboardMode && service.keyboardKey === model.key
              actions: service.actionsOf(model.key, service.refsRevision)
              hoverX: service.hoverX
              hoverY: service.hoverY
              // A click is the mouse taking over: it ends keyboard mode, which
              // would otherwise keep the keyboard from the app it opened.
              onActionInvoked: function(identifier) { service.stopKeyboard(); service.invokeAction(model.key, identifier) }
              onExecInvoked: function(index) { service.stopKeyboard(); service.runExecAction(model.key, index) }
              onCodeCopied: function(code) { service.stopKeyboard(); service.copyCode(code, model.key) }
              onLinkOpened: service.stopKeyboard()
              now: service.nowTick
              expanded: service.expanded
                        && service.openDeck === Layout.groupKeyFor(model)
              // Hover opens the body only when there is nothing else to open.
              sole: toasts.count === 1
              paused: service.expanded || service.panelOverDeck

              drawnHeight: service.at(model.key, "height")
              drawnWidth: service.at(model.key, "width")
              // A hidden output collapses child visibility; its measurements
              // must not overwrite the visible deck's sizes.
              onTargetHeightChanged: if (surface.showingNotifications) service.noteHeight(model.key, targetHeight)
              onTargetWidthChanged: if (surface.showingNotifications) service.noteWidth(model.key, targetWidth)
              Component.onCompleted: {
                if (!surface.showingNotifications) return
                service.noteWidth(model.key, targetWidth)
                service.noteHeight(model.key, targetHeight)
              }

              onExpired: service.closeToast(model.key, "expired")
              onActivated: { service.stopKeyboard(); service.activate(model.key) }
              onDismissed: { service.stopKeyboard(); service.closeToast(model.key, "dismissed") }
            }
          }
        }
      }
    }
  }
}
