import QtQuick
import QtQuick.Controls
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "PanelModel.js" as Model

// What the bell's panel shows (D-112): the notifications nobody answered,
// and under History the ones dismissed or answered in the last day. It
// behaves and is laid out as Android's shade, in karchy's colours and type
// (D-336): ongoing ones first, then the rest, then a Silent section
// (PanelModel.js), each notification a card (NotificationRow.qml); several
// from one app stack under the newest and open under a head
// (GroupHead.qml); the first of the list starts with its text and buttons
// out, the others get theirs from their chevron. What an app's notifications
// do is chosen in Settings › Notifications, which a notification's gear (or
// a right click) opens at its app. Do not disturb is switched here.
//
// Panel.qml holds this in its popup; it is its own component so that
// tools/shell-render can draw it without a bar (NotificationGallery.qml).
// The notifications, their senders and Do not disturb belong to the
// notification service (Service.qml), which this reads and calls; `host` is
// the Panel (close, showSettings, switchPanel), or null where nothing hosts
// it. Opening marks everything seen.
//
// Keyboard: Up/Down (j/k) move through the switch, the notifications and the
// buttons under them; Left/Right (h/l) move through one notification's
// controls; Enter uses the one the cursor is on (on the notification itself
// it opens it, or shows all of it when there is nothing to open; on a stack
// it opens the group, on a group's head it closes it); x or Delete
// dismisses; d switches Do not disturb; Tab goes to the next panel; Escape
// closes the history, then the panel.
PanelKeyCatcher {
  id: root

  property var host: null
  property var service: null
  // The panel is open: what was unseen is marked seen, once per opening.
  property bool opened: false
  // Open at History (Super+Shift+Alt+Comma); `historyStarted` says it did.
  property bool startInHistory: false
  signal historyStarted()
  // The room the screen leaves the panel's card.
  property real availableHeight: Style.spacing.panelMaxHeight + Style.size(280)
  property color panelText: Commons.Color.popups.text
  property color panelSurface: Commons.Color.popups.background
  property string fontFamily: Style.font.family

  readonly property var entries: service ? service.historyEntries : []
  readonly property int unseenCount: service ? service.unseenCount : 0
  readonly property bool doNotDisturb: service ? service.doNotDisturb === true : false
  readonly property int senderRevision: service ? service.refsRevision : 0
  // For the badges: the icons of apps installed since the shell started.
  readonly property var appLibrary: service && service.shell ? service.shell.appLibrary || null : null

  // "list" (what waits) or "history" (what was dismissed or answered).
  property string view: "list"
  // Group ids opened; entry ids the person opened (true) or closed (false);
  // and the one the list opened with, which shows all of itself until they
  // close it (Model.expanded).
  property var openedGroups: ({})
  property var chosen: ({})
  property string firstId: ""
  // The entries that were new when the panel opened: they keep their mark
  // while it is open, though opening has already marked them seen.
  property var newIds: ({})
  // ...and how many of those are still listed.
  readonly property int newCount: {
    var n = 0
    for (var i = 0; i < entries.length; i++)
      if (entries[i].waiting && newIds[Model.entryId(entries[i])] === true) n++
    return n
  }
  property double now: Date.now()
  readonly property double midnight: { var d = new Date(now); d.setHours(0, 0, 0, 0); return d.getTime() }

  readonly property var ongoing: {
    var out = {}
    if (!service) return out
    for (var i = 0; i < entries.length; i++)
      if (entries[i].waiting && service.isOngoing(entries[i], senderRevision)) out[Model.entryId(entries[i])] = true
    return out
  }
  readonly property var listRows: Model.rows(entries, ongoing, openedGroups)
  readonly property var historyRows: view === "history" ? Model.historyRows(entries) : []
  readonly property var rows: view === "history" ? historyRows : listRows
  readonly property int waitingCount: { var n = 0; for (var i = 0; i < entries.length; i++) if (entries[i].waiting) n++; return n }
  readonly property int clearableCount: waitingCount - Object.keys(ongoing).length

  // "dnd", "back", a row id, "clear", "clearHistory", "settings", "history", or "" before
  // the keyboard has moved; and the control within a notification.
  property string cursorId: ""
  property string cursorControl: "main"
  onCursorIdChanged: cursorControl = "main"

  readonly property color dim: Commons.Color.secondaryText(panelText, panelSurface)


  function close() { if (host) host.close() }
  function showSettings() { if (host) host.showSettings() }

  function toggleDoNotDisturb() {
    if (service) service.setDoNotDisturb(!doNotDisturb)
  }

  function cursorOrder() {
    var order = [view === "history" ? "back" : "dnd"]
    for (var i = 0; i < rows.length; i++) if (rows[i].kind !== "header") order.push(rows[i].id)
    if (view === "history") {
      if (rows.length > 0) order.push("clearHistory")
      order.push("settings")
    } else {
      if (clearableCount > 0) order.push("clear")
      order.push("settings")
      order.push("history")
    }
    return order
  }

  function moveCursor(step) {
    var order = cursorOrder()
    var at = order.indexOf(cursorId)
    cursorId = order[at < 0 ? (step > 0 ? 0 : order.length - 1) : (at + step + order.length) % order.length]
  }

  function rowById(id) {
    var at = Model.indexOfId(rows, id)
    return at >= 0 ? rows[at] : null
  }

  // The controls of the notification the cursor is on, as its row lists them.
  function cursorControls() {
    var at = Model.indexOfId(rows, cursorId)
    var slot = at >= 0 ? rowRepeater.itemAt(at) : null
    return slot && slot.item && slot.item.controls ? slot.item.controls : ["main"]
  }

  function moveControl(step) {
    // The foot's row: the settings link, then History.
    if ((cursorId === "settings" || cursorId === "history") && view === "list") {
      cursorId = step > 0 ? "history" : "settings"
      return
    }
    var row = rowById(cursorId)
    if (!row || row.kind !== "entry") return
    var list = cursorControls()
    var at = Math.max(0, list.indexOf(cursorControl))
    cursorControl = list[Math.max(0, Math.min(list.length - 1, at + step))]
  }

  function isExpanded(id) {
    return Model.expanded(id, chosen, view === "list" ? firstId : "")
  }

  function toggleExpanded(id) {
    var next = Object.assign({}, chosen)
    next[id] = !isExpanded(id)
    chosen = next
  }

  // Closing a group leaves the cursor on the notification that stands for it.
  function setGroupOpen(group, on) {
    var at = rowById(cursorId)
    var inside = !on && !!at && at.group === group
    var next = Object.assign({}, openedGroups)
    if (on) next[group] = true
    else delete next[group]
    openedGroups = next
    if (inside) cursorId = Model.groupHead(rows, group)
  }

  // The cursor goes to the row that takes this one's place.
  function leaveRow(id) {
    if (cursorId !== id) return
    var at = Model.indexOfId(rows, id)
    cursorId = (at >= 0 ? Model.neighbour(rows, at) : "") || "dnd"
  }

  function dismiss(id) {
    var row = rowById(id)
    if (!row || row.kind !== "entry" || view !== "list" || !service) return
    leaveRow(id)
    // A closed stack is dismissed whole, as Android dismisses a swiped
    // group; one notification of an opened group goes alone.
    var gone = row.stack > 0 ? Model.groupEntries(entries, ongoing, row.group) : [row.entry]
    service.dismissEntries(gone)
  }

  // One control of one notification, from the pointer or the keyboard.
  function trigger(id, control) {
    var row = rowById(id)
    if (!row || row.kind !== "entry" || !service) return
    var entry = row.entry
    if (control === "main") {
      if (row.stack > 0) setGroupOpen(row.group, true)
      else if (view === "list" && service.entryOpens(entry, senderRevision)) {
        if (!root.ongoing[id]) leaveRow(id)
        close()
        service.openEntry(entry)
      } else toggleExpanded(id)
    } else if (control === "unfold") toggleExpanded(id)
    else if (control === "group") setGroupOpen(row.group, true)
    else if (control === "dismiss") dismiss(id)
    else if (control.indexOf("deed:") === 0) {
      var deed = service.entryDeeds(entry, senderRevision)[Number(control.slice(5))]
      if (!root.ongoing[id]) leaveRow(id)
      // An action that opens or does something elsewhere closes the panel, as
      // a click on the notification does; copying a code leaves it open.
      if (deed && deed.kind !== "code") close()
      service.runEntryDeed(entry, deed)
    } else if (control === "settings") {
      // Settings › Notifications at this app, where its choice is made.
      close()
      service.showAppSettings(row.app)
    }
  }

  function showHistory(on) {
    view = on ? "history" : "list"
    cursorId = on ? "back" : "history"
  }

  function activateCursor() {
    if (cursorId === "dnd") { toggleDoNotDisturb(); return }
    if (cursorId === "clear") { if (service) service.clearWaiting(); cursorId = "dnd"; return }
    if (cursorId === "history") { showHistory(true); return }
    if (cursorId === "settings") { showSettings(); return }
    if (cursorId === "back") { showHistory(false); return }
    if (cursorId === "clearHistory") { if (service) service.clearHistory(); cursorId = "back"; return }
    var row = rowById(cursorId)
    if (!row) return
    if (row.kind === "fold") setGroupOpen(row.group, false)
    else trigger(row.id, cursorControl)
  }

  function ageText(entry) {
    var age = Model.age(entry.ts, now, midnight)
    if (age.kind === "now") return I18n.t("notifications.now")
    if (age.kind === "minutes") return I18n.t("notifications.minutesAgo").arg(I18n.formatNumber(age.value))
    if (age.kind === "time") return I18n.formatTime(new Date(entry.ts * 1000), "HH:mm")
    if (age.kind === "yesterday") return I18n.t("notifications.yesterday")
    if (age.kind === "day") return I18n.formatDate(new Date(entry.ts * 1000), "ddd")
    return ""
  }

  function markSeen() {
    if (service) service.markHistorySeen()
  }

  function closeOneLayer() {
    if (view === "history") showHistory(false)
    else close()
  }

  // A new opening starts at the list with its groups closed. Entries past
  // their day go before the list is drawn.
  property bool wasOpen: false
  function syncOpened() {
    var opening = opened && !wasOpen
    wasOpen = opened
    if (!opening) return
    now = Date.now()
    view = "list"
    cursorId = ""
    openedGroups = ({})
    chosen = ({})
    var current = service ? service.currentHistory() : []
    var fresh = {}
    for (var i = 0; i < current.length; i++) {
      if (!current[i].waiting || current[i].seen !== false) continue
      fresh[Model.entryId(current[i])] = true
    }
    newIds = fresh
    markSeen()
    firstId = Model.firstEntryId(listRows)
    if (startInHistory) { showHistory(true); historyStarted() }
  }
  onOpenedChanged: syncOpened()
  Component.onCompleted: syncOpened()
  onStartInHistoryChanged: if (startInHistory && wasOpen) { showHistory(true); historyStarted() }

  // One that arrives while the panel is open is seen as it lands.
  onUnseenCountChanged: if (opened && unseenCount > 0) Qt.callLater(markSeen)

  Timer { interval: 30000; repeat: true; running: root.opened; onTriggered: root.now = Date.now() }

  implicitHeight: column.implicitHeight
  onMoveRequested: function(dx, dy) {
    if (dy !== 0) root.moveCursor(dy)
    else if (dx !== 0) root.moveControl(dx)
  }
  onActivateRequested: if (root.cursorId !== "") root.activateCursor()
  onDeleteRequested: root.dismiss(root.cursorId)
  onCloseRequested: root.closeOneLayer()
  onTabRequested: function(direction) { if (root.host) root.host.switchPanel(direction) }
  onTextKey: function(t) { if (t === "d" || t === "D") root.toggleDoNotDisturb() }

  Column {
    id: column
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.top: parent.top
    spacing: Style.spacing.panelGap

    PanelHero {
      iconText: Icons.glyph(root.doNotDisturb ? "notify.silenced" : "notify.bell")
      title: I18n.t(root.view === "history" ? "notifications.history" : "notifications.title")
      // How many are listed, and how many of them came since the panel
      // was last open (the ones the bell's dot was for, marked in the
      // list): "1 new of 3", "2 new" when all are, "3 waiting".
      meta: {
        if (root.view === "history") return I18n.t("notifications.historyMeta")
        if (root.newCount > 0 && root.waitingCount > root.newCount)
          return I18n.t("notifications.newOf").arg(I18n.formatNumber(root.newCount)).arg(I18n.formatNumber(root.waitingCount))
        if (root.newCount > 0) return I18n.tn("notifications.newShort", root.newCount).arg(I18n.formatNumber(root.newCount))
        if (root.waitingCount === 0) return ""
        return I18n.tn("notifications.waitingShort", root.waitingCount).arg(I18n.formatNumber(root.waitingCount))
      }
      metaColor: root.view === "history" || root.newCount === 0 ? root.dim : Commons.Color.accentAsText(Commons.Color.accent, root.panelSurface, root.panelText)
      fontFamily: root.fontFamily
      // Do not disturb, labelled beside its switch as Sound's Mute is,
      // the way the Wi-Fi panel puts its switch in the hero. The list's
      // only: the history has its way back there instead.
      trailingControl: Component {
        Row {
          visible: root.view === "list"
          spacing: Style.spacing.md

          Text {
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: I18n.t("notifications.doNotDisturb")
            color: root.panelText
            font.family: root.fontFamily
            font.pixelSize: Style.font.body

            MouseArea {
              anchors.fill: parent
              cursorShape: Qt.PointingHandCursor
              onClicked: dndSwitch.press()
            }
          }

          ToggleSwitch {
            id: dndSwitch
            anchors.verticalCenter: parent.verticalCenter
            flush: true
            checked: root.doNotDisturb
            hasCursor: root.cursorId === "dnd"
            foreground: root.panelText
            surface: root.panelSurface
            accessibleName: I18n.t("notifications.doNotDisturb")
            onHovered: function(on) { if (on) root.cursorId = "dnd" }
            onToggled: root.toggleDoNotDisturb()

            // What the choice costs, said only while it applies.
            PanelToolTip {
              visible: dndSwitch.containsMouse && root.doNotDisturb
              text: I18n.t("notifications.doNotDisturbOn")
              fontFamily: root.fontFamily
            }
          }
        }
      }
    }

    Button {
      visible: root.view === "history"
      leftAlign: true
      text: I18n.t("notifications.back")
      iconText: Icons.glyph(I18n.rightToLeft ? "ui.chevron.right" : "ui.chevron.left")
      foreground: root.panelText
      fontFamily: root.fontFamily
      hasCursor: root.cursorId === "back"
      onClicked: root.showHistory(false)
      onHovered: function(h) { if (h) root.cursorId = "back" }
    }

    PanelSeparator { foreground: root.panelText }

    // Nothing to list: one quiet line in the middle, no icon.
    Text {
      visible: root.rows.length === 0
      width: parent.width
      topPadding: Style.spacing.lg
      bottomPadding: Style.spacing.lg
      horizontalAlignment: Text.AlignHCenter
      wrapMode: Text.Wrap
      textFormat: Text.PlainText
      text: I18n.t(root.view === "history" ? "notifications.historyEmpty" : "notifications.empty")
      color: root.dim
      font.family: root.fontFamily
      font.pixelSize: Style.font.body
    }

    Flickable {
      id: list
      WheelScroll {}
      visible: root.rows.length > 0
      width: parent.width
      // As tall as the screen leaves room for, under the switch and over
      // the buttons, so those never scroll away.
      height: Math.min(contentHeight, Math.max(Style.size(200),
        Math.min(Style.spacing.panelMaxHeight, root.availableHeight - Style.size(280))))
      contentWidth: width
      contentHeight: listColumn.implicitHeight
      clip: true
      boundsBehavior: Flickable.StopAtBounds
      interactive: contentHeight > height

      ScrollBar.vertical: ListScrollBar {}

      // The keyboard's row stays on screen; the pointer's already is.
      function reveal(item) {
        if (!item || !InputMode.keyboard) return
        var top = item.y, bottom = item.y + item.height
        if (top < contentY) contentY = Math.max(0, top)
        else if (bottom > contentY + height) contentY = Math.max(0, Math.min(contentHeight - height, bottom - height))
      }

      Column {
        id: listColumn
        width: list.width

        Repeater {
          id: rowRepeater
          model: root.rows
          delegate: Item {
            id: slot
            required property var modelData
            required property int index
            readonly property bool hasCursor: root.cursorId === modelData.id
            readonly property alias item: loader.item
            // What stands above it: cards a small gap apart, the rows of an
            // opened group a hairline, so they read as one block.
            readonly property real gap: modelData.gap === "joined" ? Style.spacing.hairline
              : modelData.gap === "card" ? Style.spacing.sm : 0
            width: listColumn.width
            height: gap + loader.height
            onHasCursorChanged: if (hasCursor) list.reveal(slot)
            onHeightChanged: if (hasCursor) list.reveal(slot)

            Loader {
              id: loader
              y: slot.gap
              width: parent.width
              sourceComponent: slot.modelData.kind === "header" ? headerRow
                : slot.modelData.kind === "fold" ? foldRow : entryRow
            }

            Component {
              id: headerRow
              PanelSectionHeader {
                text: I18n.t("notifications.section." + slot.modelData.section)
                topPadding: slot.index > 0 ? Style.spacing.xxl : Math.ceil(fontSize * 0.15)
                bottomPadding: Style.spacing.xxs
                foreground: root.panelText
                surface: root.panelSurface
                fontFamily: root.fontFamily
              }
            }

            Component {
              id: foldRow
              GroupHead {
                entry: slot.modelData.entry
                library: root.appLibrary
                label: slot.modelData.label
                system: slot.modelData.system
                count: slot.modelData.count
                hasCursor: slot.hasCursor
                foreground: root.panelText
                surface: root.panelSurface
                fontFamily: root.fontFamily
                onPointerEntered: root.cursorId = slot.modelData.id
                onTriggered: root.setGroupOpen(slot.modelData.group, false)
              }
            }

            Component {
              id: entryRow
              NotificationRow {
                readonly property string entryId: slot.modelData.id
                entry: slot.modelData.entry
                library: root.appLibrary
                label: slot.modelData.label
                system: slot.modelData.system
                stack: slot.modelData.stack
                grouped: slot.modelData.grouped
                readOnly: root.view === "history"
                deeds: readOnly || !root.service ? [] : root.service.entryDeeds(entry, root.senderRevision)
                opens: !readOnly && root.opened && !!root.service && root.service.entryOpens(entry, root.senderRevision)
                picture: readOnly || !root.service ? "" : root.service.entryImage(entry, root.senderRevision)
                isNew: !readOnly && root.newIds[entryId] === true
                expanded: Model.expanded(entryId, root.chosen, root.view === "list" ? root.firstId : "")
                ageText: root.ageText(entry)
                hasCursor: slot.hasCursor
                // The pointer on a row hovers the row; only the keyboard
                // cursor marks which of its controls Enter would use.
                actionCursor: slot.hasCursor && InputMode.keyboard ? root.cursorControl : ""
                foreground: root.panelText
                surface: root.panelSurface
                fontFamily: root.fontFamily
                onPointerEntered: root.cursorId = entryId
                onControlHovered: function(control) { root.cursorId = entryId; root.cursorControl = control }
                onTriggered: function(control) { root.trigger(entryId, control) }
              }
            }
          }
        }
      }
    }

    // What waits is cleared, the ongoing ones stay; what was dismissed,
    // from the history. The list's own action, under it at its end.
    Item {
      visible: root.view === "list" ? root.clearableCount > 0 : root.rows.length > 0
      width: parent.width
      height: clearButton.implicitHeight

      Button {
        id: clearButton
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        text: I18n.t(root.view === "list" ? "notifications.clearAll" : "notifications.clearHistory")
        foreground: root.panelText
        fontFamily: root.fontFamily
        bordered: true
        hasCursor: root.cursorId === (root.view === "list" ? "clear" : "clearHistory")
        onClicked: {
          if (!root.service) return
          if (root.view === "list") root.service.clearWaiting()
          else root.service.clearHistory()
        }
        onHovered: function(h) { if (h) root.cursorId = root.view === "list" ? "clear" : "clearHistory" }
      }
    }

    // Settings › Notifications, and History, the quiet way to what was
    // dismissed, on one row at the foot.
    PanelSettingsLink {
      owner: root.host
      text: I18n.t("notifications.panelSettings")
      hasCursor: root.cursorId === "settings"
      foreground: root.panelText
      surface: root.panelSurface
      fontFamily: root.fontFamily
      onHovered: function(h) { if (h) root.cursorId = "settings" }

      Button {
        visible: root.view === "list"
        text: I18n.t("notifications.history")
        iconText: Icons.glyph("ui.history")
        foreground: root.dim
        fontFamily: root.fontFamily
        hasCursor: root.cursorId === "history"
        onClicked: root.showHistory(true)
        onHovered: function(h) { if (h) root.cursorId = "history" }
      }
    }
  }
}
