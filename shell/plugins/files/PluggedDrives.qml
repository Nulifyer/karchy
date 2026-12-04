import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Karchy.Files
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Model.js" as Model

// Drives that are plugged in (D-208), as Windows handles a USB stick: it is
// opened when it is plugged in, a notification says so ("“PHOTOS” is
// connected", Open in Files, Eject), and an encrypted one asks for its
// password here, in the card karchy's password prompts use, not in a
// window of its own. AutoMount (Karchy.Files) does the mounting; this says
// what happened.
//
// karchy.drives over karchy-shell: `eject <disk> [name]` (the
// notification's Eject) and `unlock <device>` (Settings › Storage's
// Unlock…), each saying what happened.
Item {
  id: root

  Component.onCompleted: AutoMount.active = true

  function notify(notice) {
    if (notice) Quickshell.execDetached(Model.noticeArgv(notice))
  }

  Connections {
    target: AutoMount
    // Files' own Unlock… opens the drive itself (DrivesData); a drive that
    // was just plugged in, or one Settings unlocked, is said here.
    function onMounted(result) {
      if (result.plugged || root.unlocking === result.device) {
        root.unlocking = ""
        root.notify(Model.driveNotice(result))
      }
    }
    function onAsked(question) { prompt.ask(question) }
    function onQuestionClosed(request) { prompt.drop(request) }
  }

  // The device Settings asked to unlock, so its result is said.
  property string unlocking: ""

  ShellIpc {
    target: "karchy.drives"
    function eject(disk: string, name: string): void { root.eject(disk, name) }
    function unlock(device: string): void {
      root.unlocking = device
      AutoMount.unlock(device)
    }
  }

  // Ejects one at a time; a second asked while one runs waits its turn.
  property var ejectQueue: []
  function eject(disk, name) {
    root.ejectQueue = root.ejectQueue.concat([{ disk: disk, name: name }])
    if (!ejectProc.running) root.nextEject()
  }
  function nextEject() {
    if (root.ejectQueue.length === 0) return
    ejectProc.current = root.ejectQueue[0]
    root.ejectQueue = root.ejectQueue.slice(1)
    ejectProc.command = ["karchy-settings-storage", "eject", ejectProc.current.disk]
    ejectProc.running = true
  }
  Process {
    id: ejectProc
    property var current: null
    stderr: StdioCollector { id: ejectErr; waitForEnd: true }
    onExited: function(code) {
      root.notify(Model.ejectNotice(current.name, code === 0, ejectErr.text))
      root.nextEject()
    }
  }

  // ------------------------------------------------------------ the prompt

  QtObject {
    id: prompt
    // AutoMount's question: { request, device, name, retry, canRemember }.
    property var question: null
    readonly property var words: question ? Model.unlockWords(question) : ({})
    property bool remember: false
    // One at a time: a second drive's question waits its turn.
    property var waiting: []
    function ask(q) {
      if (prompt.question) { prompt.waiting = prompt.waiting.concat([q]); return }
      prompt.question = q
      field.text = ""
      if (q.retry) shake.restart()
      Qt.callLater(function() { field.forceActiveFocus() })
    }
    function next() {
      prompt.question = null
      field.text = ""
      if (prompt.waiting.length === 0) return
      const q = prompt.waiting[0]
      prompt.waiting = prompt.waiting.slice(1)
      prompt.ask(q)
    }
    function drop(request) {
      prompt.waiting = prompt.waiting.filter(function(q) { return q.request !== request })
      if (prompt.question && prompt.question.request === request) prompt.next()
    }
    function submit() {
      if (!prompt.question || field.text === "") return
      AutoMount.answer(prompt.question.request, field.text, prompt.remember)
      prompt.next()
    }
    function cancel() {
      if (!prompt.question) return
      AutoMount.abort(prompt.question.request)
      prompt.next()
    }
  }

  property int shakeOffset: 0
  SequentialAnimation {
    id: shake
    NumberAnimation { target: root; property: "shakeOffset"; to: -8; duration: Style.duration(35); easing.type: Easing.OutQuad }
    NumberAnimation { target: root; property: "shakeOffset"; to: 8; duration: Style.duration(50); easing.type: Easing.InOutQuad }
    NumberAnimation { target: root; property: "shakeOffset"; to: 0; duration: Style.duration(55); easing.type: Easing.OutQuad }
  }

  readonly property color accent: Commons.Color.polkit.accent
  readonly property color background: Commons.Color.polkit.background
  readonly property color foreground: Commons.Color.polkit.text
  readonly property bool failed: prompt.question !== null && prompt.question.retry && field.text === ""

  PanelWindow {
    id: panel
    Binding { target: panel.contentItem; property: "LayoutMirroring.enabled"; value: Commons.I18n.rightToLeft }
    Binding { target: panel.contentItem; property: "LayoutMirroring.childrenInherit"; value: true }

    visible: prompt.question !== null
    anchors { top: true; bottom: true; left: true; right: true }
    color: "transparent"
    WlrLayershell.namespace: "karchy-unlock"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive
    exclusionMode: ExclusionMode.Ignore

    Rectangle { anchors.fill: parent; color: Commons.Color.polkit.scrim }
    MouseArea { anchors.fill: parent; onClicked: field.forceActiveFocus() }

    BorderSurface {
      id: card
      width: Math.min(Style.spacing.dialogWidth, panel.width - Style.gapsOut * 2)
      height: card.contentTopInset + card.contentBottomInset + column.implicitHeight
      radius: Style.cornerRadius
      anchors.centerIn: parent
      anchors.horizontalCenterOffset: root.shakeOffset
      color: root.background
      borderSpec: Border.surfaceSpec("polkit", root.failed ? "border-error" : "border",
        root.failed ? Commons.Color.polkit.borderError : Commons.Color.polkit.border, Style.border.surface, "border-alpha")
      padding: Style.spacing.huge

      MouseArea { anchors.fill: parent; onClicked: field.forceActiveFocus() }

      FocusScope {
        anchors.fill: parent
        anchors.topMargin: card.contentTopInset
        anchors.rightMargin: card.contentRightInset
        anchors.bottomMargin: card.contentBottomInset
        anchors.leftMargin: card.contentLeftInset
        focus: true
        Keys.onPressed: function(event) {
          if (event.key === Qt.Key_Escape) { prompt.cancel(); event.accepted = true }
        }

        ColumnLayout {
          id: column
          width: parent.width
          spacing: Style.spacing.xl

          ColumnLayout {
            Layout.fillWidth: true
            spacing: Style.spacing.xxs
            Text {
              Layout.fillWidth: true
              textFormat: Text.PlainText
              text: prompt.words.title || ""
              color: root.foreground
              font.family: Style.font.menuFamily
              font.pixelSize: Style.font.subtitle
              wrapMode: Text.Wrap
              Accessible.role: Accessible.Heading
              Accessible.name: text
            }
            Text {
              Layout.fillWidth: true
              textFormat: Text.PlainText
              text: prompt.words.message || ""
              color: Commons.Color.secondaryText(root.foreground, root.background)
              font.family: Style.font.menuFamily
              font.pixelSize: Style.font.body
              wrapMode: Text.Wrap
            }
          }

          TextField {
            id: field
            Layout.fillWidth: true
            password: true
            foreground: root.foreground
            accent: root.accent
            placeholderText: Commons.I18n.t("network.passwordLabel")
            enabled: panel.visible
            Accessible.name: Commons.I18n.t("network.passwordLabel")
            onAccepted: prompt.submit()
          }

          // Stays until the person types again.
          Text {
            visible: root.failed
            Layout.fillWidth: true
            textFormat: Text.PlainText
            text: prompt.words.error || ""
            color: Commons.Color.polkit.textError
            font.family: Style.font.menuFamily
            font.pixelSize: Style.font.body
            wrapMode: Text.Wrap
            Accessible.role: Accessible.AlertMessage
            Accessible.name: text
          }

          CheckBox {
            visible: (prompt.words.remember || "") !== ""
            text: prompt.words.remember || ""
            checked: prompt.remember
            onToggled: prompt.remember = !prompt.remember
          }

          Row {
            Layout.alignment: Qt.AlignRight
            spacing: Style.spacing.controlGap
            Button {
              text: Commons.I18n.t("common.cancel")
              width: Math.max(implicitWidth, Style.spacing.dialogButtonWidth)
              fontFamily: Style.font.menuFamily
              foreground: root.foreground
              accent: root.accent
              bordered: true
              focusable: true
              onClicked: prompt.cancel()
            }
            Button {
              text: Commons.I18n.t("files.unlock")
              width: Math.max(implicitWidth, Style.spacing.dialogButtonWidth)
              fontFamily: Style.font.menuFamily
              foreground: root.foreground
              accent: root.accent
              variant: "primary"
              focusable: true
              enabled: field.text !== ""
              onClicked: prompt.submit()
            }
          }
        }
      }
    }
  }
}
