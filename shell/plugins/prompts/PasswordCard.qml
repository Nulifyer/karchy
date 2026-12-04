import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "PromptModel.js" as Model

// The card of a password another program asks for (D-246): the login
// keyring, an SSH key's passphrase, a GPG key's. The password dialog's card
// for administrator actions (plugins/polkit/PolkitAgent.qml): what the
// password is for, the program's words about it, the field (twice for a new
// password), the program's choice, what went wrong, Cancel and OK. The
// newest request is asked, the others wait their turn (D-193). After OK the
// card waits, busy, until the program asks again (the password was wrong:
// the card shakes and says so) or is done with it. PasswordPrompt puts it
// over the dimmed screen.
BorderSurface {
  id: root

  property var service: null
  // { id, request, busy } of every password asked, oldest first.
  property var requests: []

  readonly property var shown: requests.length ? requests[requests.length - 1] : null
  readonly property var req: shown ? shown.request : null
  readonly property int waiting: Math.max(0, requests.length - 1)
  readonly property bool busy: !!shown && shown.busy

  property string fontFamily: Style.font.menuFamily
  property color accent: Commons.Color.polkit.accent
  property color background: Commons.Color.polkit.background
  property color foreground: Commons.Color.polkit.text
  property bool mismatch: false
  // The person typed since the program last spoke: its warning goes, as
  // the password dialog's does.
  property bool typed: false
  property bool choice: false
  property string shownId: ""
  property int shakeOffset: 0
  readonly property string problem: !req ? "" : mismatch ? I18n.t("prompts.passwordsDiffer")
    : typed ? "" : Model.passwordProblem(req, I18n.t("password.wrong"))
  readonly property var stateBorderSpec: Border.surfaceSpec("polkit", problem !== "" ? "border-error" : "border",
    problem !== "" ? Commons.Color.polkit.borderError : Commons.Color.polkit.border, Style.border.surface, "border-alpha")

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
    if (!again) choice = !!(asked.choice && asked.choice.checked)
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
    if (!shown || busy) return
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

      // What the password is for, whole, then the program's own words
      // about it.
      ColumnLayout {
        Layout.fillWidth: true
        spacing: Style.spacing.xxs

        Text {
          textFormat: Text.PlainText
          Layout.fillWidth: true
          text: !root.req ? "" : root.req.text !== "" ? root.req.text : root.req.title !== "" ? root.req.title
            : I18n.t("polkit.authenticationNeeded")
          color: root.foreground
          font.family: root.fontFamily
          font.pixelSize: Style.font.subtitle
          wrapMode: Text.Wrap
          maximumLineCount: 6
          elide: Text.ElideRight
          Accessible.role: Accessible.Heading
          Accessible.name: text
        }

        Text {
          visible: text !== ""
          textFormat: Text.PlainText
          Layout.fillWidth: true
          text: root.req ? root.req.detail : ""
          color: Commons.Color.secondaryText(root.foreground, root.background)
          font.family: root.fontFamily
          font.pixelSize: Style.font.body
          wrapMode: Text.Wrap
          maximumLineCount: 12
          elide: Text.ElideRight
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
        readOnly: root.busy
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
        readOnly: root.busy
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
        errorColor: Commons.Color.polkit.textError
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
