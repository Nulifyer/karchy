import QtQuick
import Quickshell
import Quickshell.Hyprland
import qs.Commons
import qs.Commons as Commons
import "PromptModel.js" as Model

// An app's question (D-245) in a window of its own: a dialog, as the app's
// own would be. It is as large as what it says, can't be resized, floats in
// front of the windows on its workspace until it is answered
// (default/hypr/apps/system.lua matches the title it opens under), and its
// title bar shows the app's title for it. Closing the window, or Escape,
// answers as Escape in the app's own dialog does.
FloatingWindow {
  id: window

  // { id, request } from the service.
  required property var modelData
  // The service: answer(id, line) sends the answer and closes this.
  property var service: null

  readonly property var req: modelData.request
  property var checked: req.checks.map(function(c) { return c.checked })
  property bool answered: false

  // Opens under a title Hyprland's rule knows; once placed it shows the
  // app's.
  readonly property string mark: "karchy prompt " + modelData.id
  property bool placed: false
  title: placed ? Model.windowTitle(req) : mark

  color: Commons.Color.polkit.background
  readonly property var fitScreen: Hyprland.focusedMonitor && Hyprland.focusedMonitor.lastIpcObject
    ? Hyprland.focusedMonitor.lastIpcObject : null
  readonly property real screenWidth: fitScreen ? fitScreen.width / fitScreen.scale : 1280
  readonly property real padding: Style.spacing.huge
  implicitWidth: Math.round(Math.min(screenWidth * 0.9,
    Math.max(Style.spacing.dialogWidth, card.buttonsWidth + padding * 2)))
  implicitHeight: Math.round(card.implicitHeight + padding * 2)
  minimumSize: Qt.size(implicitWidth, implicitHeight)
  maximumSize: Qt.size(implicitWidth, implicitHeight)

  function checksNow() {
    return req.checks.map(function(c, i) { return { id: c.id, checked: !!window.checked[i] } })
  }

  function press(i) {
    if (answered || i < 0 || i >= req.buttons.length || !req.buttons[i].enabled) return
    answered = true
    service.answer(modelData.id, Model.answer(req.buttons[i].id, checksNow()))
  }

  function cancel() {
    if (answered) return
    answered = true
    service.answer(modelData.id, Model.cancelAnswer(checksNow()))
  }

  onVisibleChanged: if (!visible) cancel()

  Connections {
    target: Hyprland
    enabled: !window.placed
    function onRawEvent(event) {
      if (String(event.name) !== "openwindow") return
      const ours = "," + Quickshell.appId + "," + window.mark
      if (String(event.data).slice(-ours.length) === ours) window.placed = true
    }
  }
  // Once, if that event never comes: the app's title all the same.
  Timer {
    running: !window.placed
    interval: 2000
    onTriggered: window.placed = true
  }

  Item {
    id: frame
    anchors.fill: parent
    // Right-to-left languages read the card mirrored.
    LayoutMirroring.enabled: Commons.I18n.rightToLeft
    LayoutMirroring.childrenInherit: true
    focus: true

    Keys.onPressed: function(event) {
      if (event.key === Qt.Key_Escape) {
        window.cancel()
        event.accepted = true
        return
      }
      if (event.key === Qt.Key_Left || event.key === Qt.Key_Right) {
        var from = card.focusedButton()
        if (from < 0) return
        var forward = (event.key === Qt.Key_Right) !== Commons.I18n.rightToLeft
        card.focusButton(Model.step(window.req.buttons, from, forward ? 1 : -1))
        event.accepted = true
        return
      }
      // Alt and a button's underlined letter, as in the app's own dialog.
      if (event.modifiers & Qt.AltModifier) {
        var letter = event.key >= Qt.Key_A && event.key <= Qt.Key_Z ? String.fromCharCode(event.key) : event.text
        var i = Model.mnemonicIndex(window.req.buttons, letter)
        if (i >= 0) {
          window.press(i)
          event.accepted = true
        }
      }
    }

    PromptCard {
      id: card
      x: window.padding
      y: window.padding
      width: parent.width - window.padding * 2
      heading: Model.heading(window.req)
      detail: window.req.detail
      checks: window.req.checks
      checked: window.checked
      buttons: window.req.buttons
      onPressed: function(i) { window.press(i) }
      onToggled: function(i) {
        var next = window.checked.slice()
        next[i] = !next[i]
        window.checked = next
      }
    }
  }

  Component.onCompleted: Qt.callLater(function() { card.focusButton(Model.initialIndex(window.req.buttons)) })
}
