import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Services.Polkit
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "PolkitModel.js" as PolkitModel

// The password prompt for actions that need an administrator (polkit's
// authentication agent). One request is asked at a time, in a card that names
// the action; the others wait their turn (D-193).
Item {
  id: root

  property string fontFamily: Style.font.menuFamily
  // Bound to the central [polkit] section in shell.toml via Commons.Color.qml.
  property color accent: Commons.Color.polkit.accent
  property color background: Commons.Color.polkit.background
  property color foreground: Commons.Color.polkit.text
  property color border: Commons.Color.polkit.border
  property color borderError: Commons.Color.polkit.borderError
  property var borderSpec: Border.surfaceSpec("polkit", failed ? "border-error" : "border", failed ? borderError : border, Style.border.surface, "border-alpha")
  property color scrim: Commons.Color.polkit.scrim
  readonly property int cornerRadius: Style.cornerRadius

  // Every request that has not been answered or cancelled, oldest first. The
  // last one is the one asked (`shown`).
  //
  // Quickshell 0.3.2 has a queue, but starts each request the moment it
  // arrives (agentimpl.cpp, initiateAuthentication: the running request is
  // not in the queue it counts), so `polkitAgent.flow` becomes the newest and
  // the older flows are left running with nobody holding them. Each flow has
  // its own PAM conversation and answers on its own, so they are kept here.
  // The newest has to be finished first: a flow that completes while a newer
  // one is Quickshell's active flow makes Quickshell drop the newer one
  // unanswered (finishAuthenticationRequest ends whichever is active).
  property var requests: []
  property var shown: null
  readonly property int waiting: Math.max(0, requests.length - 1)

  property bool closing: false
  property bool submitted: false
  property string currentMessage: ""
  property string currentPrompt: ""
  // Whose password is asked for (polkit's identity): the person's own when
  // they are an administrator, an administrator's when they are not.
  // polkit offers every administrator and selects the first in the group's
  // order, so the person's own is selected here (D-198).
  property string currentIdentity: ""
  // Who wrote the action asked for, as polkit lists it (pkaction's vendor),
  // as Windows names the publisher. polkit's agent API, as Quickshell gives
  // it, doesn't say which program asked.
  property string currentVendor: ""
  readonly property string userName: Quickshell.env("USER") || Quickshell.env("LOGNAME") || ""
  // A standard user chooses which administrator approves, as Windows' UAC
  // lists the administrator accounts: { index, name, label } in polkit's
  // order, and the one chosen. Empty when there is nothing to choose.
  property var choices: []
  property int chosen: -1
  readonly property bool choosing: choices.length > 1
  // Quickshell restarts the PAM conversation when the identity changes, and
  // reports the one it ended as a failed attempt; nothing was typed, so that
  // is not shown.
  property bool switchingIdentity: false
  property bool responseRequired: false
  property bool responseVisible: false
  // The last answer was refused. Stays until the person types again.
  property bool failed: false
  // A request that arrives while another is being answered is asked first
  // (see `requests`). For a moment after it takes the prompt nothing typed
  // counts, so the end of a password meant for the request before is not
  // sent as this one's.
  property bool settling: false
  // pam_fprintd appears in the polkit PAM stack (a sensor is enrolled).
  property bool fingerprintConfigured: false
  // Lid shut right now — the reader is physically unreachable, so we fall back
  // to the password even when a sensor is enrolled. Refreshed per request.
  property bool laptopClosed: false
  property int shakeOffset: 0

  readonly property bool dialogVisible: shown !== null || closing
  // We show one method at a time. Fingerprint owns the dialog while PAM is
  // waiting on the reader (lid open, sensor enrolled); the moment PAM asks for
  // a password — including immediately when the lid is shut and the clamshell
  // gate skips pam_fprintd — we switch to the password field instead.
  readonly property bool fingerprintMode: fingerprintConfigured && !laptopClosed && dialogVisible && !responseRequired && !submitted

  function authorizationLabel(message) {
    return message ? PolkitModel.authorizationLabel(message, I18n.t) : I18n.t("polkit.authenticationNeeded")
  }

  function loadPamConfig(raw) {
    fingerprintConfigured = PolkitModel.fingerprintConfiguredFromPamConfig(raw)
  }

  function refreshLidState() {
    if (!laptopClosedProc.running) laptopClosedProc.running = true
  }

  function resetSnapshot() {
    currentMessage = ""
    currentPrompt = ""
    currentIdentity = ""
    currentVendor = ""
    choices = []
    chosen = -1
    responseRequired = false
    responseVisible = false
    failed = false
    submitted = false
    passwordInput.text = ""
  }

  function syncFromFlow() {
    var flow = root.shown
    if (!flow) return

    currentMessage = String(flow.message || "")
    currentPrompt = String(flow.inputPrompt || "")
    currentIdentity = PolkitModel.identityName(flow.selectedIdentity)
    choices = PolkitModel.administratorChoices(flow.identities, userName)
    chosen = -1
    for (var i = 0; i < choices.length; i++)
      if (flow.identities[choices[i].index] === flow.selectedIdentity) chosen = i
    responseRequired = !!flow.isResponseRequired
    responseVisible = !!flow.responseVisible

    if (responseRequired) submitted = false
  }

  function setIdentity(flow, identity) {
    if (!flow || !identity || flow.selectedIdentity === identity) return
    switchingIdentity = true
    try {
      flow.selectedIdentity = identity
    } finally {
      switchingIdentity = false
    }
  }

  // A standard user picked another administrator: the field starts again.
  function chooseAdministrator(i) {
    var flow = root.shown
    if (!flow || submitted || i < 0 || i >= choices.length || i === chosen) return
    setIdentity(flow, flow.identities[choices[i].index])
    failed = false
    passwordInput.text = ""
    syncFromFlow()
    Qt.callLater(refocus)
  }

  function stepAdministrator(delta) {
    if (!choosing) return
    chooseAdministrator((Math.max(0, chosen) + delta + choices.length) % choices.length)
  }

  // A request arrived. It is asked now; the one that was being asked waits.
  function addRequest(flow) {
    if (!flow || requests.indexOf(flow) !== -1) return
    var own = PolkitModel.ownIdentityIndex(flow.identities, userName)
    if (own !== -1) setIdentity(flow, flow.identities[own])
    var interrupted = shown !== null
    requests = PolkitModel.withRequest(requests, flow)
    show(flow)
    if (interrupted) {
      settling = true
      settleTimer.restart()
    }
  }

  // A request was answered or cancelled: the newest of those still waiting
  // comes back (see `requests`).
  function removeRequest(flow) {
    requests = PolkitModel.withoutRequest(requests, flow)
    if (flow !== shown) return
    var next = PolkitModel.current(requests)
    if (next) {
      show(next)
    } else {
      shown = null
      closing = true
      closeTimer.restart()
    }
  }

  // A request polkit withdrew (the program that asked gave up waiting, its
  // D-Bus call timed out after about 25 seconds for most, or went away) is
  // deleted under us with no signal: its entry reads null. Answered and
  // cancelled ones were taken out before.
  function pruneWithdrawn() {
    if (requests.length === 0) return
    var alive = requests.filter(function(flow) { return !!flow })
    var lostShown = !shown || alive.indexOf(shown) === -1
    if (alive.length === requests.length && !lostShown) return
    requests = alive
    if (!lostShown) return
    noteWithdrawn()
    var next = PolkitModel.current(requests)
    if (next) {
      show(next)
    } else {
      shown = null
      closing = true
      closeTimer.restart()
    }
  }

  function show(flow) {
    closeTimer.stop()
    closing = false
    shown = flow
    failed = false
    submitted = false
    passwordInput.text = ""
    refreshLidState()
    syncFromFlow()
    currentVendor = ""
    vendorProc.running = false
    vendorProc.command = ["pkaction", "--action-id", String(flow.actionId || ""), "--verbose"]
    if (flow.actionId) vendorProc.running = true
    Qt.callLater(refocus)
  }

  function refocus() {
    if (!dialogVisible) return
    // In fingerprint mode there is no field to type into: the card holds the
    // keyboard, so Escape cancels and Tab reaches Cancel.
    if (fingerprintMode) keys.forceActiveFocus()
    else passwordInput.forceActiveFocus()
  }

  function submitResponse() {
    var flow = root.shown
    if (!flow || !flow.isResponseRequired || settling || submitted) return
    // An empty password is checked and counted as a failed login; Enter on
    // an empty field does nothing, as on the lock and login screens.
    if (passwordInput.text.length === 0) {
      refocus()
      return
    }
    submitted = true
    failed = false
    var answer = passwordInput.text
    passwordInput.text = ""
    flow.submit(answer)
  }

  // Cancels the request that is asked, and only that one.
  function cancelRequest() {
    var flow = root.shown
    if (!flow) return
    removeRequest(flow)
    flow.cancelAuthenticationRequest()
  }

  function triggerFailureFeedback() {
    submitted = false
    failed = true
    passwordInput.text = ""
    shakeAnimation.restart()
    Qt.callLater(refocus)
  }

  Timer {
    id: closeTimer
    interval: 300
    repeat: false
    onTriggered: {
      closing = false
      resetSnapshot()
    }
  }

  Timer {
    id: settleTimer
    interval: 800
    repeat: false
    onTriggered: {
      root.settling = false
      passwordInput.text = ""
    }
  }

  SequentialAnimation {
    id: shakeAnimation
    NumberAnimation { target: root; property: "shakeOffset"; to: -8; duration: Style.duration(35); easing.type: Easing.OutQuad }
    NumberAnimation { target: root; property: "shakeOffset"; to: 8; duration: Style.duration(50); easing.type: Easing.InOutQuad }
    NumberAnimation { target: root; property: "shakeOffset"; to: 0; duration: Style.duration(55); easing.type: Easing.OutQuad }
  }
  FileView {
    path: "/etc/pam.d/polkit-1"
    watchChanges: true
    printErrors: false
    onLoaded: root.loadPamConfig(text())
    onLoadFailed: root.fingerprintConfigured = false
    onFileChanged: reload()
  }

  Process {
    id: vendorProc
    stdout: StdioCollector { id: vendorOut; waitForEnd: true }
    onExited: function(exitCode) {
      if (exitCode === 0) root.currentVendor = PolkitModel.vendorFromPkaction(vendorOut.text)
    }
  }

  // The program that asked gave up waiting (its D-Bus call timed out, after
  // about 25 seconds for most) or went away: the card closes, and says why.
  function noteWithdrawn() {
    Util.execArgv(["karchy-notification-send", "-g", "security.password",
      I18n.t("polkit.withdrawnTitle"), I18n.t("polkit.withdrawnBody")])
  }

  Process {
    id: laptopClosedProc
    command: ["bash", "-c", "karchy-hw-laptop-closed && echo closed || echo open"]
    stdout: StdioCollector { id: laptopClosedOut; waitForEnd: true }
    onExited: root.laptopClosed = String(laptopClosedOut.text || "").trim() === "closed"
  }

  PolkitAgent {
    id: polkitAgent
    path: "/org/karchy/PolkitAgent"

    onAuthenticationRequestStarted: root.addRequest(polkitAgent.flow)
    onFlowChanged: root.pruneWithdrawn()
    onIsActiveChanged: root.pruneWithdrawn()
    onIsRegisteredChanged: {
      if (isRegistered) console.log("karchy polkit agent registered")
      else console.warn("karchy polkit agent is not registered; another agent may be running")
    }
  }

  Connections {
    target: root.shown

    function onIsResponseRequiredChanged() {
      root.syncFromFlow()
      Qt.callLater(root.refocus)
    }

    function onInputPromptChanged() { root.syncFromFlow() }
    function onResponseVisibleChanged() { root.syncFromFlow() }

    function onSelectedIdentityChanged() { root.syncFromFlow() }

    function onAuthenticationFailed() {
      if (root.switchingIdentity) return
      root.syncFromFlow()
      root.triggerFailureFeedback()
    }

    function onAuthenticationSucceeded() { root.removeRequest(root.shown) }

    // The program that asked went away, or polkit withdrew the request.
    function onAuthenticationRequestCancelled() {
      root.removeRequest(root.shown)
      root.noteWithdrawn()
    }
  }

  PanelWindow {
    id: panel
    // Right-to-left languages read this window mirrored.
    Binding { target: panel.contentItem; property: "LayoutMirroring.enabled"; value: Commons.I18n.rightToLeft }
    Binding { target: panel.contentItem; property: "LayoutMirroring.childrenInherit"; value: true }

    visible: root.dialogVisible
    anchors { top: true; bottom: true; left: true; right: true }
    color: "transparent"
    WlrLayershell.namespace: "karchy-polkit"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive
    exclusionMode: ExclusionMode.Ignore

    Rectangle {
      anchors.fill: parent
      color: root.scrim
    }

    MouseArea {
      anchors.fill: parent
      onClicked: root.refocus()
    }

    BorderSurface {
      id: card
      width: Math.min(Style.spacing.dialogWidth, panel.width - Style.gapsOut * 2)
      height: card.contentTopInset + card.contentBottomInset + column.implicitHeight
      radius: root.cornerRadius
      anchors.centerIn: parent
      anchors.horizontalCenterOffset: root.shakeOffset
      color: root.background
      borderSpec: root.borderSpec
      padding: Style.spacing.huge

      MouseArea { anchors.fill: parent; onClicked: root.refocus() }

      // Escape cancels from wherever the keyboard is in the card. Enter is
      // the field's (OK) or the focused button's.
      FocusScope {
        id: keys
        anchors.fill: parent
        anchors.topMargin: card.contentTopInset
        anchors.rightMargin: card.contentRightInset
        anchors.bottomMargin: card.contentBottomInset
        anchors.leftMargin: card.contentLeftInset
        focus: true

        Keys.onPressed: function(event) {
          if (event.key === Qt.Key_Escape) {
            root.cancelRequest()
            event.accepted = true
          }
        }

        ColumnLayout {
          id: column
          width: parent.width
          spacing: Style.spacing.xl

          // What the password approves, whole: a long request wraps instead
          // of losing its middle. Under it, what to do when that isn't
          // typing a password: choose an administrator, or touch the reader.
          // Whose password it is, the field's placeholder says.
          ColumnLayout {
            Layout.fillWidth: true
            spacing: Style.spacing.xxs

            // Windows' question over an administrator's approval.
            Text {
              textFormat: Text.PlainText
              Layout.fillWidth: true
              text: I18n.t("polkit.title")
              color: root.foreground
              font.family: root.fontFamily
              font.pixelSize: Style.font.subtitle
              wrapMode: Text.Wrap
              Accessible.role: Accessible.Heading
              Accessible.name: text
            }

            Text {
              textFormat: Text.PlainText
              Layout.fillWidth: true
              Layout.topMargin: Style.spacing.sm
              text: PolkitModel.breakable(root.authorizationLabel(root.currentMessage))
              color: root.foreground
              font.family: root.fontFamily
              font.pixelSize: Style.font.body
              wrapMode: Text.Wrap
              maximumLineCount: 6
              elide: Text.ElideRight
              Accessible.name: root.authorizationLabel(root.currentMessage)
            }

            Text {
              visible: root.currentVendor !== ""
              textFormat: Text.PlainText
              Layout.fillWidth: true
              text: I18n.t("polkit.publisher").arg(root.currentVendor)
              color: Commons.Color.secondaryText(root.foreground, root.background)
              font.family: root.fontFamily
              font.pixelSize: Style.font.body
              wrapMode: Text.Wrap
            }

            Text {
              visible: text !== ""
              textFormat: Text.PlainText
              Layout.fillWidth: true
              text: root.choosing ? I18n.t("polkit.chooseAdministrator")
                : root.fingerprintMode ? I18n.t("polkit.touchFingerprint") : ""
              color: Commons.Color.secondaryText(root.foreground, root.background)
              font.family: root.fontFamily
              font.pixelSize: Style.font.body
              wrapMode: Text.Wrap
            }
          }

          // The administrators, one row each: the full name, and the
          // account name where it differs. Up and Down in the field change
          // the choice, as on the login screen.
          Column {
            id: chooser
            visible: root.choosing
            Layout.fillWidth: true
            spacing: Style.spacing.xxs
            Accessible.role: Accessible.List
            Accessible.name: I18n.t("polkit.chooseAdministrator")

            Repeater {
              model: root.choosing ? root.choices : []

              delegate: Rectangle {
                id: choiceRow
                required property var modelData
                required property int index
                readonly property bool selected: index === root.chosen
                width: chooser.width
                height: Math.max(Style.size(36), labelText.implicitHeight + Style.spacing.md * 2)
                radius: Math.max(0, root.cornerRadius - Style.spacing.sm)
                color: selected ? Style.selectionFillFor(root.foreground, root.accent)
                  : choiceMouse.containsMouse ? Style.hoverFillFor(root.foreground, root.accent) : "transparent"
                Accessible.role: Accessible.RadioButton
                Accessible.name: modelData.label
                Accessible.checked: selected
                Accessible.onPressAction: root.chooseAdministrator(index)

                Rectangle {
                  id: radio
                  x: Style.spacing.md
                  anchors.verticalCenter: parent.verticalCenter
                  width: Style.size(16)
                  height: width
                  radius: width / 2
                  color: "transparent"
                  border.width: Style.border.surface
                  border.color: choiceRow.selected ? root.accent : Commons.Color.secondaryText(root.foreground, root.background)

                  Rectangle {
                    anchors.centerIn: parent
                    visible: choiceRow.selected
                    width: parent.width / 2
                    height: width
                    radius: width / 2
                    color: root.accent
                  }
                }

                Row {
                  anchors.left: radio.right
                  anchors.leftMargin: Style.spacing.md
                  anchors.right: parent.right
                  anchors.rightMargin: Style.spacing.md
                  anchors.verticalCenter: parent.verticalCenter
                  spacing: Style.spacing.md

                  Text {
                    id: labelText
                    textFormat: Text.PlainText
                    text: choiceRow.modelData.label
                    color: root.foreground
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.body
                    elide: Text.ElideRight
                    width: Math.min(implicitWidth, parent.width - (nameText.visible ? nameText.implicitWidth + parent.spacing : 0))
                  }

                  Text {
                    id: nameText
                    visible: choiceRow.modelData.name !== choiceRow.modelData.label
                    textFormat: Text.PlainText
                    text: choiceRow.modelData.name
                    color: Commons.Color.secondaryText(root.foreground, root.background)
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.body
                  }
                }

                MouseArea {
                  id: choiceMouse
                  anchors.fill: parent
                  hoverEnabled: true
                  enabled: !root.submitted
                  cursorShape: Qt.PointingHandCursor
                  onClicked: root.chooseAdministrator(choiceRow.index)
                }
              }
            }
          }

          OpticalGlyph {
            Layout.alignment: Qt.AlignHCenter
            Layout.preferredWidth: Style.size(40)
            Layout.preferredHeight: Style.size(40)
            visible: root.fingerprintMode
            text: Icons.glyph("security.fingerprint")
            fontFamily: Icons.family
            fontSize: Style.size(40)
            color: root.failed ? Commons.Color.polkit.textError : root.accent
          }

          TextField {
            id: passwordInput
            visible: !root.fingerprintMode
            Layout.fillWidth: true
            password: !root.responseVisible
            foreground: root.foreground
            accent: root.accent
            // A question that isn't for a password (a code from a key or an
            // app) is PAM's own; a password is asked in karchy's words.
            // Another person's password is named: an administrator's, for a
            // standard user.
            placeholderText: root.responseVisible && root.currentPrompt !== "" ? root.currentPrompt
              : root.choosing && root.chosen >= 0 ? I18n.t("polkit.passwordFor").arg(root.choices[root.chosen].label)
              : root.currentIdentity !== "" && root.currentIdentity !== root.userName ? I18n.t("polkit.passwordFor").arg(root.currentIdentity)
              : I18n.t("password.enter")
            readOnly: root.submitted || root.settling
            enabled: root.dialogVisible
            Accessible.name: placeholderText
            onTextEdited: if (text.length > 0) root.failed = false
            onAccepted: root.submitResponse()
            Keys.onUpPressed: root.stepAdministrator(-1)
            Keys.onDownPressed: root.stepAdministrator(1)
          }

          // A wrong password stays until the person types again; then the
          // line says "Caps Lock is on" while it is (D-249).
          PasswordNotice {
            Layout.fillWidth: true
            Layout.topMargin: -Style.spacing.xl + Style.spacing.sm
            reserveSpace: !root.fingerprintMode
            problem: root.failed ? I18n.t("password.wrong") : ""
            fields: [passwordInput]
            errorColor: Commons.Color.polkit.textError
            font.family: root.fontFamily
          }

          Item {
            Layout.fillWidth: true
            implicitHeight: buttons.implicitHeight

            // The requests that come back when this one is answered or
            // cancelled.
            Text {
              visible: root.waiting > 0
              textFormat: Text.PlainText
              anchors.left: parent.left
              anchors.right: buttons.left
              anchors.rightMargin: Style.spacing.md
              anchors.verticalCenter: parent.verticalCenter
              text: I18n.tn("polkit.waiting", root.waiting).arg(I18n.formatNumber(root.waiting))
              color: Commons.Color.secondaryText(root.foreground, root.background)
              font.family: root.fontFamily
              font.pixelSize: Style.font.body
              wrapMode: Text.Wrap
            }

            Row {
              id: buttons
              anchors.right: parent.right
              spacing: Style.spacing.controlGap

              Button {
                text: I18n.t("common.cancel")
                width: Math.max(implicitWidth, Style.spacing.dialogButtonWidth)
                fontFamily: root.fontFamily
                foreground: root.foreground
                accent: root.accent
                bordered: true
                focusable: true
                onClicked: root.cancelRequest()
              }

              Button {
                visible: !root.fingerprintMode
                text: I18n.t("polkit.allow")
                width: Math.max(implicitWidth, Style.spacing.dialogButtonWidth)
                fontFamily: root.fontFamily
                foreground: root.foreground
                accent: root.accent
                variant: "primary"
                focusable: true
                busy: root.submitted
                onClicked: root.submitResponse()
              }
            }
          }
        }
      }
    }
  }
}
