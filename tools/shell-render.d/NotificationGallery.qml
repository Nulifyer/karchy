import Quickshell
import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "../../shell/plugins/notifications"
import "../../shell/plugins/notifications/Store.js" as Store
import "../../shell/plugins/notifications/Delivery.js" as Delivery
import "../../shell/plugins/notifications/Layout.js" as Layout

// The bell's panel (shell/plugins/notifications/PanelView.qml) and the popup
// cards (NotificationCard.qml) in a window, since their real places are layer-shell
// surfaces. A made-up service stands in for Service.qml: it keeps the
// entries, answers what the panel asks and prints what the panel tells it
// ("RENDER open", "RENDER deed", "RENDER settings <app>").
//
//   tools/shell-render --payload '{"scene":"mixed"}' \
//     ../tools/shell-render.d/NotificationGallery.qml panel:0x0 \
//     'opened:0x0:Down Down Right Return'
//
// Scenes: "empty"; "mixed" (a site in a browser with its sender's picture,
// three from one app, a critical one, a sign-in code, an ongoing one, a
// Silent section); "history" (the mixed scene's answered ones); "toasts"
// (the popup cards one under another: buttons, critical, karchy's own one
// line, a one-word one, an app's one line, a line too long for one, a
// sign-in code, a site's with a picture, a long one); "deck" (popup cards
// as the service stacks them, placed by Layout.js: an app's three shut
// behind a one-line card, a one-line card of its own, an app's two behind a wide
// card; `"open": "signal"` or "mail" opens that app's).
// `"dnd": true` draws Do not disturb on. For the popup scenes `"side":
// "left"` hangs the cards from the left side and `"rtl": true` lays them
// out right to left; each card's place is printed ("RENDER card <key> <x>
// <y> <width> <height>"), and for "deck" each strip that takes the pointer
// ("RENDER reach <x> <y> <width> <height>"). App icons come from this
// host's icon theme (QS_ICON_THEME names another), so a picture has the
// icons it finds.
Item {
  id: root

  property var shell: null
  property var manifest: null
  property string karchyPath: ""
  property bool opened: false
  property string scene: "mixed"
  readonly property bool popups: scene === "toasts" || scene === "deck"
  property bool fromLeft: false
  property bool rtl: false
  property string openDeck: ""

  readonly property real now: Date.now() / 1000
  readonly property string picture: Qt.resolvedUrl("notification-picture.svg").toString().replace(/^file:\/\//, "")

  function open(payload) {
    var asked = {}
    try { asked = typeof payload === "string" ? JSON.parse(payload || "{}") : (payload || {}) } catch (e) {}
    scene = String(asked.scene || "mixed")
    fromLeft = asked.side === "left"
    rtl = asked.rtl === true
    openDeck = asked.open ? "app:" + String(asked.open) : ""
    service.doNotDisturb = asked.dnd === true
    service.load(scene === "empty" || popups ? [] : root.arrivals())
    opened = true
    if (popups) places.start()
  }

  // Where each popup card is drawn, once they have been measured and placed.
  Timer {
    id: places
    interval: 600
    onTriggered: {
      var cards = scene === "deck" ? stack.children : deck.children
      for (var i = 0; i < cards.length; i++) {
        var card = cards[i]
        if (!card.row || !card.row.key) continue
        var at = card.mapToItem(card.parent, 0, 0)
        console.log("RENDER card", card.row.key, Math.round(at.x), Math.round(card.y), Math.round(card.width), Math.round(card.height))
      }
      if (scene !== "deck") return
      var reach = stackScene.layout.reach
      for (var r = 0; r < reach.length; r++)
        console.log("RENDER reach", Math.round(root.fromLeft ? 0 : stack.width - reach[r].width), Math.round(reach[r].y),
                    Math.round(reach[r].width), Math.round(reach[r].height))
    }
  }

  // What arrived, newest last: a row as a sender would hand it over, how long
  // ago, where the panel puts it, and what its sender still offers.
  function arrivals() {
    return [
      { row: { app: "Mail", appIcon: "thunderbird", summary: "Invoice 2026-118", body: "Your invoice for November is attached." },
        ago: 5 * 3600, waiting: false },
      { row: { app: "Syncthing", appIcon: "syncthing", summary: "Folder \"Photos\" is up to date", body: "214 files synchronised from the laptop.", urgency: 0 },
        ago: 3 * 3600, silent: true },
      { row: { app: "Transmission", appIcon: "transmission", summary: "archlinux-2026.12.01-x86_64.iso", body: "62% of 1.3 GB, 4 minutes left", resident: true },
        ago: 1500, ongoing: true, actions: [{ id: "pause", text: "Pause" }] },
      { row: { app: "Signal", appIcon: "signal-desktop", summary: "Ana", body: "are you on tonight?" }, ago: 2400 },
      { row: { app: "Bank", appIcon: "bank", summary: "Your sign-in code", body: "Use 482913 to sign in. It expires in 10 minutes." }, ago: 1300 },
      { row: { app: "Signal", appIcon: "signal-desktop", summary: "Jonas", body: "The build is green again. I rebased the branch on main and pushed; the two flaky tests are skipped until Monday, when Mira is back and can look at the runner." },
        ago: 840, actions: [{ id: "reply", text: "Reply" }, { id: "read", text: "Mark as read" }] },
      { row: { app: "karchy-storage", summary: "Disk almost full", body: "System has 310 MB free.", urgency: 2,
               execArgv: JSON.stringify(["karchy-settings", "storage"]) }, ago: 420 },
      { row: { app: "Signal", appIcon: "signal-desktop", summary: "Ana", body: "ok, 9 then" }, ago: 130,
        actions: [{ id: "reply", text: "Reply" }, { id: "read", text: "Mark as read" }] },
      { row: { app: "Brave Origin", appIcon: "brave-origin", summary: "Mira in #design",
               body: "<a href=\"https://discord.com/\">discord.com</a>\n\nThe new shade looks good. Can you check the stacked group on the light theme before we merge? I only looked at it on the laptop, where the panel is narrower, and the count sat a little close to the name there." },
        ago: 40, image: root.picture, actions: [{ id: "default", text: "Open" }] }
    ]
  }

  // The popup cards, front to back as a deck would draw them apart.
  readonly property var toastRows: [
    { row: { app: "Signal", appIcon: "signal-desktop", summary: "Jonas", body: "The build is green again. I rebased the branch on main and pushed." },
      actions: [{ id: "reply", text: "Reply" }, { id: "read", text: "Mark as read" }] },
    { row: { app: "karchy-storage", summary: "Disk almost full", body: "System has 310 MB free.", urgency: 2 } },
    { row: { app: "karchy-action", summary: "Screenshot copied", glyph: Icons.glyph("ui.check") } },
    { row: { app: "karchy-action", summary: "Copied" } },
    { row: { app: "Signal", appIcon: "signal-desktop", summary: "Ana is calling" } },
    { row: { app: "karchy-action", summary: "The recording was saved to Videos as screenrecording-2026-12-16_21-40-02.mp4" } },
    { row: { app: "Bank", appIcon: "bank", summary: "Your sign-in code", body: "Use 482913 to sign in. It expires in 10 minutes.", code: "482913", codes: "482913" } },
    { row: { app: "Brave Origin", appIcon: "brave-origin", summary: "Mira in #design",
             body: "<a href=\"https://discord.com/\">discord.com</a>\n\nThe new shade looks good. Can you check the stacked group on the light theme before we merge?",
             image: root.picture }, ago: 400 },
    { row: { app: "notify-send", summary: "Backup finished", body: "42 GB written to the external drive in 18 minutes." } }
  ]

  // The same cards as they arrive, newest first: Layout.js groups them by app.
  readonly property var deckRows: [
    { row: { app: "Signal", appIcon: "signal-desktop", summary: "Ana is calling" } },
    { row: { app: "Signal", appIcon: "signal-desktop", summary: "Jonas", body: "The build is green again. I rebased the branch on main and pushed." } },
    { row: { app: "Signal", appIcon: "signal-desktop", summary: "Ana", body: "ok, 9 then" } },
    { row: { app: "karchy-action", summary: "Screenshot copied", glyph: Icons.glyph("ui.check") } },
    { row: { app: "Mail", appIcon: "thunderbird", summary: "Invoice 2026-118", body: "Your invoice for November is attached." } },
    { row: { app: "Mail", appIcon: "thunderbird", summary: "Welcome" } }
  ]

  // One of the popup rows as a card takes it: it stays (no time to run out).
  function popup(item, index) {
    var row = root.taken(item.row, "t" + index, root.now - (item.ago || 0))
    row.duration = 0
    return row
  }

  // A sender's row as the service would have taken it in.
  function taken(row, key, ts) {
    var id = Store.snapshot({ appName: row.app, summary: row.summary, body: row.body, appIcon: row.appIcon || "",
      image: row.image || "", urgency: row.urgency === undefined ? 1 : row.urgency, resident: row.resident === true,
      hints: {} }, key, { Normal: 1 })
    id.ts = ts
    id.execArgv = row.execArgv || ""
    id.glyph = row.glyph || ""
    if (row.code) { id.code = row.code; id.codes = row.codes }
    return Store.normalise(id)
  }

  // Service.qml's part, as far as the panel asks.
  QtObject {
    id: service

    property var historyEntries: []
    property int refsRevision: 0
    property bool doNotDisturb: false
    property var appRules: ({})
    readonly property int unseenCount: Store.unseenCount(historyEntries)
    // By key, while the sender is still there: its buttons, its picture,
    // and whether it keeps the notification (ongoing).
    property var senders: ({})

    function load(list) {
      var entries = [], live = {}
      for (var i = 0; i < list.length; i++) {
        var item = list[i]
        var key = "n" + i
        var ts = root.now - item.ago
        entries.unshift(Store.closedEntry(root.taken(item.row, key, ts), item.waiting === false ? "dismissed" : "expired",
          ts + 8, { waiting: item.waiting !== false, silent: item.silent === true, seen: i < list.length - 2 }))
        if (item.waiting !== false)
          live[key] = { actions: item.actions || [], image: item.image || "", ongoing: item.ongoing === true }
      }
      senders = live
      historyEntries = entries
    }

    function setDoNotDisturb(value) { doNotDisturb = value }
    function currentHistory() { return historyEntries }
    function markHistorySeen() { historyEntries = Store.markSeen(historyEntries) }
    function isOngoing(entry, revision) { return !!entry && !!senders[entry.key] && senders[entry.key].ongoing }
    function entryDeeds(entry, revision) {
      var from = senders[entry.key]
      var buttons = (from ? from.actions : []).filter(function(a) { return a.id !== "default" })
      return Delivery.deeds(entry, buttons).filter(function(deed) { return deed.kind !== "code" })
    }
    function entryImage(entry, revision) { return senders[entry.key] ? Store.imageUrl(senders[entry.key].image) : "" }
    function entryOpens(entry, revision) { return !Store.redacted(entry) }
    function settle(entry) {
      if (isOngoing(entry)) return
      dismissEntry(entry.key, entry.closed_ts)
    }
    function openEntry(entry) { console.log("RENDER open", entry.summary); settle(entry) }
    function runEntryDeed(entry, deed) { console.log("RENDER deed", entry.summary, deed ? deed.label : ""); settle(entry) }
    function dismissEntry(key, closedTs) { dismissEntries([{ key: key, closed_ts: closedTs }]) }
    function dismissEntries(list) {
      historyEntries = Store.patchHistory(historyEntries, function(entry) {
        for (var i = 0; i < list.length; i++)
          if (Store.sameEntry(entry, String(list[i].key), Number(list[i].closed_ts))) return true
        return false
      }, { waiting: false, seen: true })
    }
    function clearWaiting() {
      historyEntries = Store.patchHistory(historyEntries, function(entry) {
        return entry.waiting && !service.isOngoing(entry)
      }, { waiting: false, seen: true })
    }
    function clearHistory() { historyEntries = historyEntries.filter(function(entry) { return entry.waiting }) }
    function showAppSettings(groupKey) { console.log("RENDER settings", groupKey) }
  }

  // Service.qml's part for the "deck" scene: the sizes the cards report and
  // Layout.js's places for them. Nothing moves: every card is where it is
  // going.
  QtObject {
    id: stackScene
    property var shell: null
    property bool jumping: false
    property var heights: ({})
    property var widths: ({})
    property int revision: 0
    readonly property var rows: root.scene === "deck"
      ? root.deckRows.map(function(item, index) { return root.popup(item, index) }) : []
    readonly property var layout: {
      revision
      return Layout.compute(rows, {
        expanded: root.openDeck !== "", openDeck: root.openDeck,
        gap: Style.spacing.md, deckGap: Style.spacing.xxl,
        heightOf: function(key) { return stackScene.heights[key] || Style.size(58) },
        widthOf: function(key) { return stackScene.widths[key] || Style.spacing.panelWidth }
      })
    }
    readonly property real deckHeight: layout.height
    function at(key, what) {
      var place = layout.placements[key]
      return place ? place[what] : 0
    }
    // Not from inside the card's own measuring: the places depend on it.
    function note(key, width, height) {
      widths[key] = width
      heights[key] = height
      Qt.callLater(moved)
    }
    function moved() { revision += 1 }
  }

  // Panel.qml's part: what the panel asks of the bar widget that holds it.
  QtObject {
    id: host
    function close() { console.log("RENDER close") }
    function showSettings() { console.log("RENDER settings") }
    function switchPanel(direction) {}
  }

  FloatingWindow {
    visible: root.opened
    title: "Notifications"
    color: Commons.Color.background
    implicitWidth: (root.popups ? deck.width : card.width) + Style.spacing.lg3 * 2
    implicitHeight: (root.scene === "toasts" ? deck.height : root.scene === "deck" ? stack.height : card.height)
                    + Style.spacing.lg3 * 2

    // The popup's card, as KeyboardPanel draws it.
    BorderSurface {
      id: card
      visible: !root.popups
      x: Style.spacing.lg3
      y: Style.spacing.lg3
      width: Style.spacing.panelWidth + (Style.spacing.popupPadding + borderLeft) * 2
      height: view.implicitHeight + (Style.spacing.popupPadding + borderTop) * 2
      radius: Style.radius.surface
      color: Commons.Color.popups.background
      borderSpec: Border.surfaceSpec("popups", "border", Commons.Color.popups.border, Style.border.surface)

      PanelView {
        id: view
        anchors.fill: parent
        anchors.margins: Style.spacing.popupPadding + card.borderLeft
        focus: true
        host: host
        service: service
        opened: root.opened && !root.popups
        startInHistory: root.scene === "history"
      }
    }

    Column {
      id: deck
      visible: root.scene === "toasts"
      x: Style.spacing.lg3
      y: Style.spacing.lg3
      width: Style.spacing.panelWidth
      spacing: Style.spacing.xxl

      Repeater {
        model: root.scene === "toasts" ? root.toastRows : []
        NotificationCard {
          required property var modelData
          required property int index
          row: root.popup(modelData, index)
          actions: modelData.actions || []
          cardWidth: deck.width
          hangsLeft: root.fromLeft
          x: root.fromLeft ? 0 : deck.width - width
          place: ({ y: 0, scale: 1, opacity: 1, z: 1, front: true, hidden: false })
          LayoutMirroring.enabled: root.rtl || Commons.I18n.rightToLeft
        }
      }
    }

    // The cards as the service's deck holds them.
    Item {
      id: stack
      visible: root.scene === "deck"
      x: Style.spacing.lg3
      y: Style.spacing.lg3
      width: Style.spacing.panelWidth
      height: stackScene.deckHeight

      Repeater {
        model: stackScene.rows
        NotificationCard {
          required property var modelData
          row: modelData
          scene: stackScene
          cardWidth: stack.width
          hangsLeft: root.fromLeft
          x: root.fromLeft ? 0 : stack.width - width
          place: stackScene.layout.placements[modelData.key]
                 || ({ y: 0, scale: 1, opacity: 0, z: 1, front: false, hidden: true })
          expanded: root.openDeck !== "" && root.openDeck === Layout.groupKeyFor(modelData)
          drawnHeight: stackScene.at(modelData.key, "height")
          drawnWidth: stackScene.at(modelData.key, "width")
          onTargetHeightChanged: stackScene.note(modelData.key, targetWidth, targetHeight)
          onTargetWidthChanged: stackScene.note(modelData.key, targetWidth, targetHeight)
          Component.onCompleted: stackScene.note(modelData.key, targetWidth, targetHeight)
          LayoutMirroring.enabled: root.rtl || Commons.I18n.rightToLeft
        }
      }
    }
  }
}
