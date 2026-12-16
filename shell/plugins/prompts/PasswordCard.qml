import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "PromptModel.js" as Model

// The card of a password another program asks for (D-246): the login
// keyring, an SSH key's passphrase, a GPG key's. Any program of the person
// can ask through the prompt socket, so the card is never the administrator
// card (plugins/polkit/PolkitAgent.qml): the menu's neutral palette, not
// polkit's, the shell's own heading saying an app is asking, and under it
// the program's words set apart in an inset, plainly the app's. Then the
// field (twice for a new password), the program's choice, what went wrong,
// Cancel and OK. The oldest request is asked and the others wait their
// turn, so the card being typed into is never swapped for another. A new
// card ignores typing for its first moment (Model.settleMs), as the
// administrator card does, so the end of a password typed for something
// else is not taken. After OK the card waits, busy, until the program asks
// again (the password was wrong: the card shakes and says so) or is done
// with it. PasswordPrompt puts it over the dimmed screen.
BorderSurface {
  id: root

  property var service: null
  // { id, request, busy } of every password asked, oldest first.
  property var requests: []

  readonly property var shown: Model.currentPassword(requests)
  readonly property var req: shown ? shown.request : null
  readonly property int waiting: Math.max(0, requests.length - 1)
  readonly property bool busy: !!shown && shown.busy

  property string fontFamily: Style.font.menuFamily
  property color accent: Commons.Color.accent
  property color background: Commons.Color.menu.background
  property color foreground: Commons.Color.menu.text
  readonly property color errorColor: Commons.Color.status.error
  // A new card's first moment: what is typed is dropped (see settleTimer).
  property bool settling: false
  property bool mismatch: false
  // The person typed since the program last spoke: its warning goes, as
  // the password dialog's does.
  property bool typed: false
  property bool choice: false
  property string shownId: ""
  property int shakeOffset: 0
  readonly property string problem: !req ? "" : mismatch ? I18n.t("prompts.passwordsDiffer")
    : typed ? "" : Model.passwordProblem(req, I18n.t("password.wrong"))
  readonly property var stateBorderSpec: Border.surfaceSpec("menu", problem !== "" ? "border-error" : "border",
    problem !== "" ? root.errorColor : Commons.Color.menu.border, Style.border.surface, "border-alpha")

  // A new question, or the same one asked again.
  onShownChanged: {
    if (!shown) return
    var again = shown.id === shownId
    shownId = shown.id
    if (shown.busy) return
    passwordInput.text = ""
    confirmInput.text = ""
    mismatch = false
    typed = false
    var asked = shown.request
    if (!again) {
      choice = !!(asked.choice && asked.choice.checked)
      settling = true
      settleTimer.restart()
    }
    if (again && asked.wrong) shakeAnimation.restart()
    Qt.callLater(refocus)
  }
  // The overlay takes the keyboard when it shows.
  onVisibleChanged: if (visible) Qt.callLater(refocus)
  Connections {
    target: root.Window.window
    function onVisibleChanged() { if (root.Window.window && root.Window.window.visible) Qt.callLater(root.refocus) }
  }

  function refocus() {
    if (!shown) return
    if (confirmInput.visible && passwordInput.text !== "" && confirmInput.text === "") confirmInput.forceActiveFocus()
    else passwordInput.forceActiveFocus()
  }

  function submit() {
    if (!shown || busy || settling) return
    // Enter on an empty field does nothing, as in the password dialog.
    if (passwordInput.text.length === 0) { refocus(); return }
    if (req.confirm) {
      if (confirmInput.text.length === 0) { confirmInput.forceActiveFocus(); return }
      if (confirmInput.text !== passwordInput.text) {
        mismatch = true
        confirmInput.text = ""
        shakeAnimation.restart()
        confirmInput.forceActiveFocus()
        return
      }
    }
    var line = Model.passwordAnswer(passwordInput.text, choice)
    passwordInput.text = ""
    confirmInput.text = ""
    service.answer(shown.id, line)
  }

  function cancel() {
    if (!shown) return
    service.answer(shown.id, Model.cancelAnswer([]))
  }

  Timer {
    id: settleTimer
    interval: Model.settleMs
    repeat: false
    onTriggered: {
      root.settling = false
      passwordInput.text = ""
      confirmInput.text = ""
    }
  }

  SequentialAnimation {
    id: shakeAnimation
    NumberAnimation { target: root; property: "shakeOffset"; to: -8; duration: Style.duration(35); easing.type: Easing.OutQuad }
    NumberAnimation { target: root; property: "shakeOffset"; to: 8; duration: Style.duration(50); easing.type: Easing.InOutQuad }
    NumberAnimation { target: root; property: "shakeOffset"; to: 0; duration: Style.duration(55); easing.type: Easing.OutQuad }
  }

  implicitHeight: root.contentTopInset + root.contentBottomInset + column.implicitHeight
  radius: Style.cornerRadius
  color: root.background
  borderSpec: root.stateBorderSpec
  padding: Style.spacing.huge
  transform: Translate { x: root.shakeOffset }

  MouseArea { anchors.fill: parent; onClicked: root.refocus() }

  FocusScope {
    id: keys
    anchors.fill: parent
    anchors.topMargin: root.contentTopInset
    anchors.rightMargin: root.contentRightInset
    anchors.bottomMargin: root.contentBottomInset
    anchors.leftMargin: root.contentLeftInset
    focus: true

    Keys.onPressed: function(event) {
      if (event.key === Qt.Key_Escape) {
        root.cancel()
        event.accepted = true
      }
    }

    ColumnLayout {
      id: column
      width: parent.width
      spacing: Style.spacing.xl

      // The shell's words over the card, then the program's own, set apart
      // so they read as the app's and not the system's.
      ColumnLayout {
        Layout.fillWidth: true
        spacing: Style.spacing.md

        Text {
          textFormat: Text.PlainText
          Layout.fillWidth: true
          text: I18n.t("prompts.passwordHeading")
          color: root.foreground
          font.family: root.fontFamily
          font.pixelSize: Style.font.subtitle
          wrapMode: Text.Wrap
          Accessible.role: Accessible.Heading
          Accessible.name: text
        }

        Rectangle {
          visible: appWords.text !== "" || appDetail.text !== ""
          Layout.fillWidth: true
          implicitHeight: appText.implicitHeight + Style.spacing.lg * 2
          radius: Math.max(0, Style.cornerRadius - Style.spacing.xs)
          color: Commons.Color.menu.selectedBackground

          ColumnLayout {
            id: appText
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            anchors.margins: Style.spacing.lg
            spacing: Style.spacing.xxs

            Text {
              id: appWords
              visible: text !== ""
              textFormat: Text.PlainText
              Layout.fillWidth: true
              text: !root.req ? "" : root.req.text !== "" ? root.req.text : root.req.title
              color: root.foreground
              font.family: root.fontFamily
              font.pixelSize: Style.font.body
              wrapMode: Text.Wrap
              maximumLineCount: 6
              elide: Text.ElideRight
            }

            Text {
              id: appDetail
              visible: text !== ""
              textFormat: Text.PlainText
              Layout.fillWidth: true
              text: root.req ? root.req.detail : ""
              color: Commons.Color.secondaryText(root.foreground, Commons.Color.menu.background)
              font.family: root.fontFamily
              font.pixelSize: Style.font.body
              wrapMode: Text.Wrap
              maximumLineCount: 12
              elide: Text.ElideRight
            }
          }
        }
      }

      TextField {
        id: passwordInput
        Layout.fillWidth: true
        password: true
        foreground: root.foreground
        accent: root.accent
        placeholderText: root.req && root.req.prompt !== "" ? root.req.prompt
          : root.req && root.req.confirm ? I18n.t("prompts.newPassword") : I18n.t("password.enter")
        readOnly: root.busy || root.settling
        enabled: root.shown !== null
        Accessible.name: placeholderText
        onTextEdited: { root.mismatch = false; if (text.length > 0) root.typed = true }
        onAccepted: {
          if (confirmInput.visible && confirmInput.text === "") confirmInput.forceActiveFocus()
          else root.submit()
        }
      }

      TextField {
        id: confirmInput
        visible: !!root.req && root.req.confirm
        Layout.fillWidth: true
        password: true
        foreground: root.foreground
        accent: root.accent
        placeholderText: I18n.t("prompts.confirmPassword")
        readOnly: root.busy || root.settling
        enabled: visible
        Accessible.name: placeholderText
        onTextEdited: { root.mismatch = false; if (text.length > 0) root.typed = true }
        onAccepted: root.submit()
      }

      // Stays until the program asks again or the person types; then the
      // line says "Caps Lock is on" while it is (D-249).
      PasswordNotice {
        Layout.fillWidth: true
        Layout.topMargin: -Style.spacing.xl + Style.spacing.sm
        reserveSpace: true
        problem: root.problem
        fields: [passwordInput, confirmInput]
        errorColor: root.errorColor
        font.family: root.fontFamily
      }

      CheckBox {
        visible: !!root.req && root.req.choice !== null
        Layout.fillWidth: true
        text: root.req && root.req.choice ? root.req.choice.label : ""
        checked: root.choice
        enabled: !root.busy
        onToggled: root.choice = !root.choice
      }

      Item {
        Layout.fillWidth: true
        implicitHeight: buttons.implicitHeight

        // The requests that come back when this one is answered.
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
            text: root.req && root.req.cancel !== "" ? root.req.cancel : I18n.t("common.cancel")
            width: Math.max(implicitWidth, Style.spacing.dialogButtonWidth)
            fontFamily: root.fontFamily
            foreground: root.foreground
            accent: root.accent
            bordered: true
            focusable: true
            onClicked: root.cancel()
          }

          Button {
            text: root.req && root.req.accept !== "" ? root.req.accept : I18n.t("common.ok")
            width: Math.max(implicitWidth, Style.spacing.dialogButtonWidth)
            fontFamily: root.fontFamily
            foreground: root.foreground
            accent: root.accent
            variant: "primary"
            focusable: true
            busy: root.busy
            onClicked: root.submit()
          }
        }
      }
    }
  }
}
