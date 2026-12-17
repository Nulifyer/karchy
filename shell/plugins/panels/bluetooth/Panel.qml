import QtQuick
import QtQuick.Controls
import Quickshell
import Quickshell.Io
import qs.Ui
import qs.Commons
import qs.Commons as Commons
import "../../../Commons/BluetoothControlModel.js" as Model

Panel {
  id: root
  moduleName: "karchy.bluetooth"
  ipcTarget: "karchy.bluetooth"
  settingsSection: "bluetooth"
  // manageIpc: false so this panel can own the single IpcHandler the target
  // permits — needed for the toggleBluetooth method below.
  manageIpc: false

  // The adapter, its devices, what is being done to them, the pairing in
  // progress and the scan are BluetoothControl's (qs.Commons), which
  // Settings › Bluetooth uses too. The panel adds its cursor, its rows' looks
  // and the keys.
  readonly property var pendingActions: BluetoothControl.pendingActions
  readonly property string pairingAddress: BluetoothControl.pairingAddress
  readonly property string pairingName: BluetoothControl.pairingName
  readonly property bool pairingPaired: BluetoothControl.pairingPaired
  readonly property var pairingQuestion: BluetoothControl.pairingQuestion
  readonly property string pairingAnswerText: BluetoothControl.pairingAnswerText
  readonly property string pairFailureAddress: BluetoothControl.pairFailureAddress
  readonly property string pairFailureText: BluetoothControl.pairFailureText

  readonly property var adapter: BluetoothControl.adapter
  readonly property var devices: BluetoothControl.devices

  // While this panel is open the scan runs and it shows the pairing question
  // (BluetoothControl.scan, attend). A question nobody is showing opens one
  // panel: the first of the per-monitor instances.
  readonly property string viewKey: "bluetooth-panel-" + Math.random().toString(36).slice(2)
  Connections {
    target: BluetoothControl
    function onQuestionAsked() {
      if (BluetoothControl.attended) return
      var items = root.bar && typeof root.bar.moduleWidgets === "function" ? root.bar.moduleWidgets(root.moduleName) : []
      if (items.length === 0 || items[0] === root) root.open()
    }
  }
  Component.onDestruction: {
    BluetoothControl.stopScan(viewKey)
    BluetoothControl.leave(viewKey)
  }

  function deviceLabel(device) {
    return Model.deviceLabel(device)
  }

  function isUuidLike(value) {
    return Model.isUuidLike(value)
  }

  function isAddressLike(value) {
    return Model.isAddressLike(value)
  }

  function hasHumanName(device) {
    return Model.hasHumanName(device)
  }

  readonly property var deviceGroups: BluetoothControl.deviceGroups
  readonly property var connectedDevices: BluetoothControl.connectedDevices
  readonly property var knownDevices: BluetoothControl.knownDevices
  readonly property var discoveredDevices: BluetoothControl.discoveredDevices

  readonly property string icon: {
    // No adapter reads like switched off, so the header keeps its shape.
    if (!adapter || !adapter.enabled) return Icons.glyph("bluetooth.off")
    if (connectedDevices.length > 0) return Icons.glyph("bluetooth.connected")
    return Icons.glyph("bluetooth")
  }

  // The real state, not a rotating phrase (the network panel says the same
  // kind of thing): what's connected, or simply on. With no adapter the
  // empty state below says so and what to do, so the hero adds nothing.
  readonly property string heroStatusText: {
    if (!adapter) return ""
    if (!adapter.enabled) return Commons.I18n.t("bluetooth.turnedOff")
    if (connectedDevices.length === 1) {
      var only = connectedDevices[0]
      return only.name || only.deviceName || only.address || Commons.I18n.t("bluetooth.aDevice")
    }
    if (connectedDevices.length > 1)
      return Commons.I18n.tn("bluetooth.deviceCount", connectedDevices.length).arg(Commons.I18n.formatNumber(connectedDevices.length))
    return Commons.I18n.t("bluetooth.on")
  }

  // Switched off: the hero says so and its switch turns it on, so nothing
  // below it repeats that.
  readonly property bool adapterOff: !!adapter && !adapter.enabled

  // Single cursor model shared by keyboard and mouse. Sections:
  //   "connected"  — currently connected devices; Enter disconnects.
  //   "known"      — remembered devices; Enter connects.
  //   "discovered" — unremembered devices visible while scanning; Enter connects.
  //   "settings"   — the "Bluetooth settings…" link at the foot.
  // Visuals always come from CursorSurface (hasCursor / current),
  // never from containsMouse. Mouse hover updates root cursor state too,
  // guaranteeing one highlight on screen.
  property string focusSection: "connected"
  property int selectedIndex: 0
  property bool actionFocused: false
  property bool cursorActive: false

  // Stable identity for the focused row (Model.rowKey). Devices move between
  // sections as they connect, disconnect, pair, or get forgotten, so follow
  // the BlueZ address across section changes instead of preserving a stale
  // row index; a group of nearby devices is followed by its name.
  property string focusedDeviceKey: ""

  // Nearby devices that give the same name are one row, which opens to each
  // of them (Model.discoveryRows). The groups the person opened, by key;
  // every panel visit starts with them closed.
  property var expandedGroups: ({})
  readonly property var discoveredRows: Model.discoveryRows(discoveredDevices, expandedGroups, focusedDeviceKey)

  function toggleGroup(row) {
    var next = Model.cloneMap(expandedGroups)
    if (row.expanded) delete next[row.groupKey]
    else next[row.groupKey] = true
    // Closing a group the cursor is inside puts the cursor on the group, or
    // it would stay open for the device under the cursor.
    if (row.expanded && focusSection === "discovered") {
      var at = Model.sectionRowIndex(discoveredRows, row.groupKey)
      if (at >= 0) selectedIndex = at
    }
    expandedGroups = next
  }

  // "header" is a virtual section for the hero Bluetooth on/off toggle; it
  // sits above the device sections so the adapter can be toggled by keyboard
  // even when it is off and no device rows exist.
  readonly property bool headerHasCursor: cursorActive && focusSection === "header"
  readonly property string toggleHint: root.adapter && root.adapter.enabled ? Commons.I18n.t("bluetooth.turnOff") : Commons.I18n.t("bluetooth.turnOn")

  readonly property color hoverFill: bar
    ? Style.hoverFillFor(panelText, Commons.Color.accent)
    : "transparent"
  readonly property color selectedFill: bar
    ? Style.selectedFillFor(panelText, Commons.Color.accent)
    : "transparent"

  function sectionCount(section) {
    if (section === "connected") return connectedDevices.length
    if (section === "known") return knownDevices.length
    if (section === "discovered") return discoveredRows.length
    if (section === "settings") return 1
    return 0
  }

  function sectionVisible(section) {
    if (section === "connected") return connectedDevices.length > 0
    if (section === "known") return knownDevices.length > 0
    if (section === "discovered") return adapter && adapter.discovering && discoveredDevices.length > 0
    if (section === "settings") return true
    return false
  }

  readonly property var visibleSections: {
    return Model.visibleSections(deviceGroups, adapter && adapter.discovering).concat(["settings"])
  }

  // A section's rows: the devices themselves, or for the nearby ones their
  // rows, a group among them standing for several.
  function rowsForSection(section) {
    return section === "discovered" ? discoveredRows : Model.sectionDevices(deviceGroups, section)
  }

  // The scrollable half of the panel — remembered devices, then whatever the
  // scan turned up — flattened into one model so a ListView can own the
  // viewport. Each entry carries the section it came from, which is what lets
  // the delegate and the cursor keep working in section-relative terms.
  readonly property var scrollRows: {
    var rows = []
    for (var k = 0; k < knownDevices.length; k++)
      rows.push({ dev: Model.deviceRow(knownDevices[k]), section: "known", indexInSection: k })
    if (sectionVisible("discovered"))
      for (var d = 0; d < discoveredRows.length; d++)
        rows.push({ dev: discoveredRows[d], section: "discovered", indexInSection: d })
    return rows
  }

  // Connected devices render above the scroll area; same primitives-only
  // projection so those delegates never hold Device QObject wrappers either.
  readonly property var connectedRows: {
    var rows = []
    for (var i = 0; i < connectedDevices.length; i++)
      rows.push(Model.deviceRow(connectedDevices[i]))
    return rows
  }

  // The same rows by device, for the list view: its model holds one entry
  // per device (Model.syncKeyModel), so a row that stays is not drawn again
  // each time the scan reports, and the list keeps its place.
  readonly property var scrollRowKeys: scrollRows.map(function(entry) { return Model.rowKey(entry.dev) })
  readonly property var scrollRowsByKey: {
    var rows = ({})
    for (var i = 0; i < scrollRows.length; i++) rows[Model.rowKey(scrollRows[i].dev)] = scrollRows[i]
    return rows
  }

  // Live BlueZ device behind a row. Rows carry primitives only, so actions
  // resolve the backend object here rather than holding a wrapper that can
  // dangle mid-incubation. It is looked up in the lists, which hold one record
  // for each address (Model.deviceLists), so a row acts on the record it shows.
  // A group's row is no device.
  function deviceFor(row) {
    var key = row && row.dev && !row.dev.groupKey ? Model.rowKey(row.dev) : ""
    if (key === "") return null
    var lists = [connectedDevices, knownDevices, discoveredDevices]
    for (var s = 0; s < lists.length; s++) {
      for (var i = 0; i < lists[s].length; i++) {
        if (Model.rowKey(lists[s][i]) === key) return lists[s][i]
      }
    }
    return null
  }

  // Flat position of the keyboard cursor, or -1 while it sits on the hero or
  // in the connected list (both of which live outside the scroll area).
  readonly property int scrollRowIndex: {
    if (focusSection !== "known" && focusSection !== "discovered") return -1
    for (var i = 0; i < scrollRows.length; i++)
      if (scrollRows[i].section === focusSection && scrollRows[i].indexInSection === selectedIndex) return i
    return -1
  }

  // A row opens a section when it is the first of its kind in the flat list.
  function scrollSectionTitle(index) {
    var rows = scrollRows
    if (index < 0 || index >= rows.length) return ""
    if (index > 0 && rows[index - 1].section === rows[index].section) return ""
    return rows[index].section === "known" ? Commons.I18n.t("bluetooth.paired") : Commons.I18n.t("bluetooth.available")
  }

  function rowAt(section, index) {
    var list = rowsForSection(section)
    return index >= 0 && index < list.length ? list[index] : null
  }

  // The device a row stands for; none for a group's row.
  function deviceAt(section, index) {
    var entry = rowAt(section, index)
    if (!entry || section !== "discovered") return entry
    return deviceFor({ dev: entry })
  }

  function pendingAction(address) { return BluetoothControl.pendingAction(address) }
  function connectDevice(device) { BluetoothControl.connectDevice(device) }
  function disconnectDevice(device) { BluetoothControl.disconnectDevice(device) }
  function forgetDevice(device) { BluetoothControl.forgetDevice(device) }
  function answerPairing(text) { BluetoothControl.answerPairing(text) }
  function submitPairingText() { BluetoothControl.submitPairingText() }
  function acceptPairingQuestion() { BluetoothControl.acceptPairingQuestion() }
  function declinePairingQuestion() { BluetoothControl.declinePairingQuestion() }
  function toggleBluetooth() { BluetoothControl.togglePower() }

  // j/k navigates the hero toggle ("header") and the device sections
  // row-by-row.
  function moveCursor(delta) {
    var sections = visibleSections
    if (focusSection === "header") {
      if (delta > 0 && sections && sections.length > 0) {
        focusSection = sections[0]; selectedIndex = 0; actionFocused = false
      }
      return
    }
    if (!sections || sections.length === 0) { focusSection = "header"; actionFocused = false; return }
    var sIdx = sections.indexOf(focusSection)
    if (sIdx < 0) { focusSection = sections[0]; selectedIndex = 0; actionFocused = false; return }

    var idx = selectedIndex
    var max = sectionCount(focusSection) - 1

    if (delta > 0) {
      if (idx < max) { selectedIndex = idx + 1; actionFocused = false; return }
      if (sIdx < sections.length - 1) {
        focusSection = sections[sIdx + 1]
        selectedIndex = 0
        actionFocused = false
      }
    } else {
      if (idx > 0) { selectedIndex = idx - 1; actionFocused = false; return }
      if (sIdx > 0) {
        focusSection = sections[sIdx - 1]
        selectedIndex = sectionCount(focusSection) - 1
        actionFocused = false
      } else {
        focusSection = "header"; actionFocused = false
      }
    }
  }

  function setHeaderCursor() {
    cursorActive = true
    focusSection = "header"
    actionFocused = false
  }

  // The pointer puts the cursor on a row only when it moves. A row that
  // slides under a pointer at rest, as the scan adds and drops devices, gets
  // hover events too, and would take the cursor from the row the keys chose.
  property point lastPointerPosition: Qt.point(-1, -1)
  function hoverRow(row, position, action) {
    if (position.x === lastPointerPosition.x && position.y === lastPointerPosition.y) return
    lastPointerPosition = position
    cursorActive = true
    focusSection = row.sectionName
    selectedIndex = row.rowIndex
    actionFocused = action
  }

  function moveCursorH(delta) {
    if (!cursorActive) { cursorActive = true; return }
    if (focusSection !== "known" && focusSection !== "connected") return
    var dev = deviceAt(focusSection, selectedIndex)
    if (!dev || !dev.address) return
    if (delta > 0) actionFocused = true
    else if (delta < 0) actionFocused = false
  }

  function activateCursor() {
    if (!reselectFocusedDevice()) return
    if (focusSection === "header") {
      toggleBluetooth()
      return
    }
    if (focusSection === "settings") {
      showSettings()
      return
    }
    if (actionFocused) {
      deleteSelected()
      return
    }

    if (focusSection === "connected" || focusSection === "known") {
      var dev = deviceAt(focusSection, selectedIndex)
      if (!dev) return
      if (dev.connected) disconnectDevice(dev)
      else connectDevice(dev)
      return
    }
    if (focusSection === "discovered") {
      var entry = rowAt("discovered", selectedIndex)
      if (entry && entry.groupKey) {
        toggleGroup(entry)
        return
      }
      var d = deviceAt("discovered", selectedIndex)
      if (!d) return
      connectDevice(d)
    }
  }

  // 'x' forgets remembered devices. For connected devices this first
  // disconnects, then removes the BlueZ pairing record via karchy-bluetooth-device.
  function deleteSelected() {
    if (!reselectFocusedDevice()) return
    if (focusSection !== "known" && focusSection !== "connected") return
    var dev = deviceAt(focusSection, selectedIndex)
    if (!dev) return
    forgetDevice(dev)
  }

  onOpenedChanged: {
    if (!opened) {
      BluetoothControl.stopScan(viewKey)
      BluetoothControl.leave(viewKey)
      return
    }
    BluetoothControl.scan(viewKey)
    BluetoothControl.attend(viewKey)
    expandedGroups = ({})
    lastPointerPosition = Qt.point(-1, -1)
    if (connectedDevices.length > 0) { focusSection = "connected"; selectedIndex = 0 }
    else if (knownDevices.length > 0) { focusSection = "known"; selectedIndex = 0 }
    else if (discoveredDevices.length > 0) { focusSection = "discovered"; selectedIndex = 0 }
    else { focusSection = "header" }
    actionFocused = false
    cursorActive = false
  }

  function updateFocusedKey() {
    focusedDeviceKey = Model.rowKey(rowAt(focusSection, selectedIndex))
  }

  // Puts the cursor back on the device it was on, wherever the lists have
  // it now; false when that device is gone.
  function reselectFocusedDevice() {
    if (focusedDeviceKey === "") {
      clampCursor()
      return true
    }

    var sections = ["connected", "known", "discovered"]
    for (var s = 0; s < sections.length; s++) {
      var section = sections[s]
      if (!sectionVisible(section)) continue
      var list = rowsForSection(section)
      for (var i = 0; i < list.length; i++) {
        if (Model.rowKey(list[i]) === focusedDeviceKey) {
          focusSection = section
          selectedIndex = i
          clampCursor()
          return true
        }
      }
    }

    // The device left the lists (the scan dropped it). The cursor falls back
    // to a row nearby for the arrow keys, and goes quiet: an Enter or Delete
    // meant for the device must not reach the row that took its place.
    cursorActive = false
    actionFocused = false
    clampCursor()
    updateFocusedKey()
    return false
  }

  onSelectedIndexChanged: updateFocusedKey()
  onFocusSectionChanged: updateFocusedKey()
  onConnectedDevicesChanged: reselectFocusedDevice()
  onKnownDevicesChanged: reselectFocusedDevice()
  // The rows, not the devices: a group opening or closing moves them too.
  onDiscoveredRowsChanged: reselectFocusedDevice()
  // Not only a clamp: when the scan stops, its section goes with the lists
  // unchanged, and a cursor that stood there must go quiet as well.
  onVisibleSectionsChanged: reselectFocusedDevice()

  function clampCursor() {
    var sections = visibleSections
    // "header" is virtual and never appears in visibleSections, so it has to
    // be let through: toggling the adapter empties and refills the device
    // lists, and clamping would knock the cursor off the hero switch every
    // time it is used.
    if (focusSection === "header") return
    if (!sections || !sections.length) {
      selectedIndex = 0
      return
    }
    if (sections.indexOf(focusSection) < 0) {
      focusSection = sections[0]
      selectedIndex = 0
      return
    }
    var count = sectionCount(focusSection)
    if (count === 0) {
      // Section emptied out — bounce to the previous visible one.
      var sIdx = sections.indexOf(focusSection)
      focusSection = sIdx > 0 ? sections[sIdx - 1] : sections[0]
      selectedIndex = Math.max(0, sectionCount(focusSection) - 1)
      return
    }
    if (selectedIndex > count - 1) selectedIndex = count - 1
    if (selectedIndex < 0) selectedIndex = 0
  }

  visible: adapter !== null
  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  ShellIpc {
    target: "karchy.bluetooth"

    function open() { root.open() }
    function close() { root.close() }
    function show() { root.open() }
    function hide() { root.close() }
    function toggle() { root.toggle() }
    function toggleBluetooth() { root.toggleBluetooth() }
  }

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: root.icon
    onPressed: function(b) {
      if (b === Qt.RightButton) root.toggleBluetooth()
      else root.toggle()
    }
  }

  KeyboardPanel {
    id: panel
    anchorItem: button
    owner: root
    bar: root.bar
    open: root.opened
    focusTarget: panel.loadedContent
    contentWidth: panel.fittedContentWidth(Style.spacing.panelWidth)
    contentHeight: panel.fittedContentHeight(panel.loadedContentHeight)

    content: PanelKeyCatcher {
      id: keyCatcher
      property alias heroStatus: hero
      implicitHeight: column.implicitHeight
      anchors.fill: parent
      // The list follows the cursor when the keys move it, and at no other
      // time: not when the scan reorders the rows, nor under the pointer.
      function revealDeviceCursor() { Qt.callLater(deviceListView.revealCursor) }
      onMoveRequested: function(dx, dy) {
        if (!root.cursorActive) {
          root.cursorActive = true
          revealDeviceCursor()
          return
        }
        if (dy !== 0) {
          root.moveCursor(dy)
          revealDeviceCursor()
        }
        else if (dx !== 0) root.moveCursorH(dx)
      }
      // A typed answer (a PIN) takes the keys. Otherwise an open question
      // owns Enter and Escape: yes and no, or giving the pairing up.
      blocked: pairAnswer.activeFocus
      onActivateRequested: {
        if (root.pairingQuestion) root.acceptPairingQuestion()
        else if (root.cursorActive) root.activateCursor()
      }
      onCloseRequested: {
        if (root.pairingQuestion) root.declinePairingQuestion()
        else root.close()
      }
      onTabRequested: function(direction) { root.switchPanel(direction) }
      onDeleteRequested: if (root.cursorActive && !root.pairingQuestion) root.deleteSelected()
      onTextKey: function(t) {
        if (root.pairingQuestion) {
          if (root.pairingQuestion.kind !== "confirm") return
          if (t === "y" || t === "Y") root.answerPairing("yes")
          else if (t === "n" || t === "N") root.answerPairing("no")
          return
        }
        if (t === "b" || t === "B") root.toggleBluetooth()
      }

      Column {
        id: column
        anchors.fill: parent
        spacing: Style.spacing.panelGap

        // ---------- Hero: Bluetooth icon · status · power switch ----------
        // Status only on the left; the switch owns toggling, mouse and
        // keyboard alike, and is the header's only cursor target.
        PanelHero {
          id: hero
          iconText: root.icon
          iconColor: root.adapter && root.adapter.enabled ? root.panelText : Commons.Color.secondaryText(root.panelText, root.panelSurface)
          title: Commons.I18n.t("bluetooth.title")
          meta: root.heroStatusText
          fontFamily: root.bar.fontFamily
          trailingControl: Component {
            ToggleSwitch {
              id: powerSwitch
              flush: true
              visible: !!root.adapter
              checked: !!root.adapter && root.adapter.enabled
              hasCursor: root.headerHasCursor
              foreground: root.panelText
              accessibleName: Commons.I18n.t("bluetooth.title")
              onHovered: function(on) { if (on) root.setHeaderCursor() }
              onToggled: root.toggleBluetooth()

              PanelToolTip {
                visible: powerSwitch.containsMouse
                text: root.toggleHint
                fontFamily: root.bar.fontFamily
              }
            }
          }
        }

        // Scrollable device list — capped so a noisy neighborhood doesn't
        // grow the popup past the screen. While switched off with nothing
        // remembered, nothing sits below the hero, so neither does this.
        PanelSeparator {
          visible: !root.adapterOff || root.pairingQuestion !== null
            || root.connectedDevices.length > 0 || root.scrollRows.length > 0
          foreground: root.panelText
        }

        // ---------- The code a device wants checked, shown or entered ----------
        Column {
          id: pairCard
          readonly property string kind: root.pairingQuestion ? root.pairingQuestion.kind : ""
          readonly property bool typed: Model.pairQuestionTyped(kind)

          visible: root.pairingQuestion !== null
          width: parent.width
          spacing: Style.spacing.xl

          // The field takes the keyboard for a typed answer and hands it
          // back to the panel when the question is over. A question can also
          // be what opened the panel, which focuses the panel itself.
          function placeFocus() {
            Qt.callLater(function() {
              if (pairCard.typed) pairAnswer.forceActiveFocus()
              else keyCatcher.forceActiveFocus()
            })
          }
          onTypedChanged: placeFocus()
          Component.onCompleted: if (typed) placeFocus()
          Connections {
            target: root
            function onOpenedChanged() { if (root.opened && pairCard.typed) pairCard.placeFocus() }
          }

          Text {
            width: parent.width
            textFormat: Text.PlainText
            wrapMode: Text.Wrap
            text: Model.pairQuestionText(pairCard.kind, root.pairingName || Commons.I18n.t("bluetooth.device"), Commons.I18n.t)
            color: root.panelText
            font.family: root.bar.fontFamily
            font.pixelSize: Style.font.body
          }

          Text {
            visible: !pairCard.typed
            width: parent.width
            textFormat: Text.PlainText
            horizontalAlignment: Text.AlignHCenter
            text: root.pairingQuestion ? root.pairingQuestion.code : ""
            color: root.panelText
            font.family: root.bar.fontFamily
            font.pixelSize: Style.font.display
            font.letterSpacing: Style.spacing.sm
          }

          TextField {
            id: pairAnswer
            visible: pairCard.typed
            width: parent.width
            foreground: root.panelText
            font.family: root.bar.fontFamily
            inputMethodHints: pairCard.kind === "enter-passkey" ? Qt.ImhDigitsOnly : Qt.ImhNone
            text: root.pairingAnswerText
            onTextChanged: if (text !== root.pairingAnswerText) BluetoothControl.pairingAnswerText = text
            onAccepted: root.submitPairingText()
            Keys.onEscapePressed: root.declinePairingQuestion()
          }

          Text {
            visible: pairCard.kind === "enter-pin"
            width: parent.width
            textFormat: Text.PlainText
            wrapMode: Text.Wrap
            text: Commons.I18n.t("bluetooth.pairEnterPinHint")
            color: Commons.Color.secondaryText(root.panelText, root.panelSurface)
            font.family: root.bar.fontFamily
            font.pixelSize: Style.font.caption
          }

          Row {
            spacing: Style.spacing.lg

            Button {
              visible: pairCard.kind === "confirm" || pairCard.typed
              enabled: !pairCard.typed || Model.pairTypedAnswer(pairCard.kind, root.pairingAnswerText) !== ""
              text: pairCard.typed ? Commons.I18n.t("bluetooth.pairSubmit") : Commons.I18n.t("bluetooth.pairConfirmYes")
              variant: "primary"
              bordered: true
              foreground: root.panelText
              fontFamily: root.bar.fontFamily
              onClicked: root.acceptPairingQuestion()
            }

            Button {
              text: pairCard.kind === "confirm" ? Commons.I18n.t("bluetooth.pairConfirmNo") : Commons.I18n.t("bluetooth.pairCancel")
              bordered: true
              foreground: root.panelText
              fontFamily: root.bar.fontFamily
              onClicked: root.declinePairingQuestion()
            }
          }

          PanelSeparator {
            foreground: root.panelText
          }
        }

        Column {
          id: connectedList
          visible: root.connectedDevices.length > 0
          width: parent.width
          spacing: Style.spacing.sm

          PanelSectionHeader {
            text: Commons.I18n.t("bluetooth.connected")
            foreground: root.panelText
            fontFamily: root.bar.fontFamily
          }

          Repeater {
            model: root.connectedRows
            DeviceRow {
              required property var modelData
              required property int index
              width: connectedList.width
              dev: modelData
              rowIndex: index
              sectionName: "connected"
              isDiscovered: false
            }
          }
        }

        PanelSeparator {
          visible: root.connectedDevices.length > 0 && root.scrollRows.length > 0
          foreground: root.panelText
        }

        // ListView, not a Flickable: it owns the scroll position and
        // re-clamps itself when discovery shortens the list. Its model holds
        // one entry per device, kept in step with scrollRows, so the rows
        // already drawn and the scroll position stay as the scan reports.
        ListView {
          id: deviceListView
          WheelScroll {}
          // Empty, it would still take the column's gap above the foot.
          visible: root.scrollRows.length > 0
          width: parent.width
          height: Math.min(contentHeight, Style.size(400))
          spacing: Style.spacing.sm
          clip: true
          boundsBehavior: Flickable.StopAtBounds
          interactive: contentHeight > height

          ScrollBar.vertical: ListScrollBar {}

          model: ListModel { id: scrollModel }
          currentIndex: -1
          function revealCursor() {
            var index = root.scrollRowIndex
            if (index >= 0) positionViewAtIndex(index, ListView.Contain)
          }

          function refreshRows() { Model.syncKeyModel(scrollModel, root.scrollRowKeys) }
          Component.onCompleted: refreshRows()
          Connections {
            target: root
            function onScrollRowKeysChanged() { deviceListView.refreshRows() }
          }

          delegate: Item {
            required property string deviceKey
            required property int index
            // Undefined for a moment when its device leaves the rows, until
            // refreshRows takes this entry out.
            readonly property var rowData: root.scrollRowsByKey[deviceKey]
            readonly property string sectionTitle: root.scrollSectionTitle(index)

            width: ListView.view.width
            height: delegateColumn.implicitHeight

            Column {
              id: delegateColumn
              width: parent.width
              spacing: Style.spacing.sm

              // Rows sit 4 px apart; a new section keeps the panel's gap
              // above and below its separator.
              Item {
                visible: index > 0 && sectionTitle !== ""
                width: parent.width
                height: visible ? 2 * (Style.spacing.panelGap - delegateColumn.spacing) + 1 : 0

                PanelSeparator {
                  anchors.verticalCenter: parent.verticalCenter
                  foreground: root.panelText
                }
              }

              PanelSectionHeader {
                visible: sectionTitle !== ""
                height: visible ? implicitHeight : 0
                text: sectionTitle
                foreground: root.panelText
                fontFamily: root.bar.fontFamily
              }

              DeviceRow {
                width: parent.width
                dev: rowData ? rowData.dev : null
                rowIndex: rowData ? rowData.indexInSection : -1
                sectionName: rowData ? rowData.section : ""
                isDiscovered: sectionName === "discovered"
              }
            }
          }
        }

        // Why the list is empty, and the next step: no adapter, or on with
        // nothing found yet. Switched off, the hero and its switch say it.
        EmptyState {
          visible: !root.adapterOff && root.connectedDevices.length === 0 && root.scrollRows.length === 0
          width: parent.width
          iconName: !root.adapter ? "bluetooth.off" : "bluetooth"
          // On with nothing found yet: it keeps looking while the panel is open.
          busy: !!root.adapter
          title: !root.adapter ? Commons.I18n.t("bluetooth.noBluetoothAdapter") : Commons.I18n.t("bluetooth.scanning")
          body: !root.adapter ? Commons.I18n.t("bluetooth.noAdapterHint") : ""
          foreground: root.panelText
          surface: root.panelSurface
          fontFamily: root.bar.fontFamily
        }

        PanelSettingsLink {
          owner: root
          text: Commons.I18n.t("bluetooth.settings")
          hasCursor: root.cursorActive && root.focusSection === "settings"
          foreground: root.panelText
          surface: root.panelSurface
          fontFamily: root.bar.fontFamily
          onHovered: function(on) {
            if (!on) return
            root.cursorActive = true
            root.focusSection = "settings"
            root.selectedIndex = 0
            root.actionFocused = false
          }
        }
      }
    }
  }

  // Two-line device row showing name + live status. Pending state is owned
  // by the panel so it survives rows moving between sections.
  component DeviceRow: CursorSurface {
    id: row
    required property var dev
    required property int rowIndex
    required property string sectionName
    required property bool isDiscovered

    // Several nearby devices under one name (Model.discoveryRows): the row
    // opens and closes them, and is none of them.
    readonly property bool isGroup: !!(dev && dev.groupKey)
    readonly property bool isConnected: !!(dev && dev.connected)
    readonly property int devState: dev && dev.state !== undefined ? dev.state : -1
    readonly property string action: root.pendingAction(dev ? dev.address : "")
    readonly property string actionTooltip: {
      if (!dev || isGroup) return ""
      if (isConnected) return Commons.I18n.t("bluetooth.disconnect")
      if (isDiscovered) return Commons.I18n.t("bluetooth.pair")
      return Commons.I18n.t("bluetooth.connect")
    }

    readonly property bool rowSelected: root.cursorActive && root.focusSection === sectionName && root.selectedIndex === rowIndex
    readonly property bool forgetAvailable: (sectionName === "known" || sectionName === "connected") && !isDiscovered
    readonly property bool showForgetButton: forgetAvailable && (rowMouse.containsMouse || rowSelected)

    hasCursor: rowSelected && !root.actionFocused
    current: isConnected
    foreground: root.panelText
    fill: root.hoverFill
    currentFill: root.selectedFill

    // The link is up, and the device counts as connected, while its code is
    // still being checked. Once paired, a connected device is done, though the
    // pairing command can take longer to hear that every profile is up.
    readonly property bool isPairing: !!dev && root.pairingAddress !== "" && root.pairingAddress === dev.address
      && !(root.pairingPaired && dev.connected)
    readonly property bool pairFailed: !!dev && root.pairFailureText !== "" && root.pairFailureAddress === dev.address

    readonly property string statusText: {
      if (!dev) return ""
      if (isGroup) return Commons.I18n.tn("bluetooth.deviceCount", dev.groupCount).arg(Commons.I18n.formatNumber(dev.groupCount))
      if (isPairing) return root.pairingPaired ? Commons.I18n.t("bluetooth.connecting") : Commons.I18n.t("bluetooth.pairing")
      if (pairFailed && !isConnected) return root.pairFailureText
      if (action === "forgetting") return Commons.I18n.t("bluetooth.forgetting")
      if (action === "disconnecting" || devState === 2) return Commons.I18n.t("bluetooth.disconnecting")
      if (isConnected) {
        if (dev.batteryAvailable) return Commons.I18n.formatNumber(Math.round(dev.battery * 100)) + "%"
        return sectionName === "connected" ? "" : Commons.I18n.t("bluetooth.connectedStatus")
      }
      if (action === "connecting" || devState === 3 || dev.pairing === true) return Commons.I18n.t("bluetooth.connecting")
      return ""
    }

    readonly property color statusColor: {
      if (isConnected) return root.panelText
      if (isPairing) return root.panelText
      if (pairFailed) return Commons.Color.status.error
      if (action !== "" || devState === 3 || (dev && dev.pairing === true)) return root.panelText
      return Commons.Color.secondaryText(root.panelText, Commons.Color.popups.background)
    }

    implicitHeight: rowContent.implicitHeight + Style.spacing.rowPaddingX

    MouseArea {
      id: rowMouse
      anchors.fill: parent
      hoverEnabled: true
      acceptedButtons: Qt.LeftButton | Qt.RightButton
      cursorShape: row.dev ? Qt.PointingHandCursor : Qt.ArrowCursor

      onPositionChanged: function(mouse) {
        root.hoverRow(row, mapToGlobal(mouse.x, mouse.y), false)
      }

      onClicked: function(mouse) {
        if (row.isGroup) {
          root.cursorActive = true
          root.focusSection = row.sectionName
          root.selectedIndex = row.rowIndex
          root.actionFocused = false
          if (mouse.button === Qt.LeftButton) root.toggleGroup(row.dev)
          return
        }
        var dev = root.deviceFor(row)
        if (!dev) return
        root.cursorActive = true
        root.focusSection = row.sectionName
        root.selectedIndex = row.rowIndex
        root.actionFocused = false
        if (mouse.button === Qt.RightButton) {
          if (row.isConnected) root.disconnectDevice(dev)
          else if (!row.isDiscovered) root.forgetDevice(dev)
          return
        }
        if (row.isConnected) root.disconnectDevice(dev)
        else root.connectDevice(dev)
      }
    }

    PanelToolTip {
      visible: row.actionTooltip !== "" && rowMouse.containsMouse && !root.actionFocused
      text: row.actionTooltip
      fontFamily: root.bar.fontFamily
    }

    Item {
      id: rowContent
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      // A group's devices sit a step in, under its name.
      anchors.leftMargin: Style.spacing.xl + (row.dev && row.dev.showAddress ? Style.spacing.xl : 0)
      anchors.rightMargin: Style.spacing.xl
      implicitHeight: Math.max(deviceIcon.implicitHeight, info.implicitHeight, forgetBtn.implicitHeight)

      Text {
        id: deviceIcon
        textFormat: Text.PlainText
        // A group's chevron points the way it moves, as an ExpanderRow's.
        text: Icons.glyph(row.isGroup ? (row.dev.expanded ? "ui.chevron.up" : "ui.chevron.down")
          : row.isConnected ? "bluetooth.connected" : "bluetooth")
        color: row.statusColor
        font.family: Icons.family
        font.pixelSize: Style.font.icon
        anchors.left: parent.left
        anchors.verticalCenter: parent.verticalCenter
      }

      Column {
        id: info
        spacing: Style.spacing.hairline
        anchors.left: deviceIcon.right
        anchors.leftMargin: Style.spacing.xl
        anchors.right: forgetBtn.visible ? forgetBtn.left : parent.right
        anchors.rightMargin: forgetBtn.visible ? Style.spacing.lg : 0
        anchors.verticalCenter: parent.verticalCenter

        Text {
          textFormat: Text.PlainText
          // Under its group's name, the address is what tells a device apart.
          text: row.dev && row.dev.showAddress ? row.dev.address
            : root.deviceLabel(row.dev) || Commons.I18n.t("bluetooth.device")
          color: root.panelText
          font.family: root.bar.fontFamily
          font.pixelSize: Style.font.body
          elide: Text.ElideRight
          width: parent.width
        }
        Text {
          textFormat: Text.PlainText
          visible: row.statusText !== ""
          text: row.statusText
          color: row.statusColor
          font.family: root.bar.fontFamily
          font.pixelSize: Style.font.caption
          elide: Text.ElideRight
          width: parent.width
        }
      }

      PanelActionButton {
        id: forgetBtn
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        visible: row.showForgetButton
        iconText: Icons.glyph("ui.close.circle")
        tooltipText: Commons.I18n.t("bluetooth.forget")
        foreground: root.panelText
        hoverColor: Commons.Color.status.error
        fontFamily: root.bar.fontFamily
        hasCursor: row.rowSelected && root.actionFocused
        HoverHandler {
          onPointChanged: if (hovered) root.hoverRow(row, forgetBtn.mapToGlobal(point.position.x, point.position.y), true)
        }
        onClicked: {
          var dev = root.deviceFor(row)
          if (!dev) return
          root.cursorActive = true
          root.focusSection = row.sectionName
          root.selectedIndex = row.rowIndex
          root.actionFocused = true
          root.forgetDevice(dev)
        }
      }
    }
  }
}
