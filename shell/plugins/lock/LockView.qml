import QtQuick
import QtQuick.Effects
import qs.Commons
import qs.Commons as Commons
import qs.Ui

Item {
  id: root

  property string backgroundPath: ""
  property string videoPosterPath: ""
  property int backgroundVersion: 0
  property bool fingerprintConfigured: false
  property bool fingerprintUnavailable: false
  property bool authenticatingPassword: false
  property string failureMessage: ""
  property int failedAttempts: 0
  // The power key was pressed: the power menu needs the lock gone.
  property bool powerMenuNotice: false
  property bool inputEnabled: true
  property bool loadBackground: true
  property string passwordText: ""
  property bool syncingPasswordText: false
  // The view is built: a count that is already above 0 then (a screen plugged
  // in while locked) is no new wrong password.
  property bool viewReady: false
  property bool showClock: true
  property bool clockTwelveHour: false
  property date now: new Date()
  // The person's account picture (D-290); the lock shows it above the field
  // when there is one.
  property string picturePath: ""
  // The person's keyboard layouts ({ id, name, short }) and the one in use
  // (D-291): shown, and switched with a click, while there are two or more.
  property var layouts: []
  property int activeLayout: 0
  // The battery on a machine that has one (D-291): its charge in percent and
  // whether it charges.
  property bool hasBattery: false
  property int batteryPercent: 0
  property bool batteryCharging: false

  readonly property string placeholderText: Commons.I18n.t("password.enter")
  readonly property int fieldWidth: 381
  readonly property int fieldHeight: 67
  readonly property int outlineThickness: 3
  readonly property int fieldFontSize: Math.round(Style.font.heading * 1.125)
  // Space to keep clear on each side of the field for the fingerprint icon
  // (icon width plus a gap) so the centered dots never run under it.
  readonly property real fingerprintReserve: fingerprintConfigured ? Math.round(fingerprintIcon.implicitWidth + 12) : 0
  readonly property bool showPasswordCursor: inputEnabled && !authenticatingPassword && failureMessage.length === 0
  readonly property bool errorState: failureMessage.length > 0
  readonly property var inputBorderSpec: errorState
    ? Border.surfaceSpec("lock", "border-error", Commons.Color.lock.borderError, root.outlineThickness, "border-alpha")
    : Border.surfaceSpec("lock", "border-active", Commons.Color.lock.borderActive, root.outlineThickness, "border-alpha")

  // A video wallpaper shows its still poster: nothing plays behind the lock.
  readonly property bool video: Util.isVideoPath(root.backgroundPath)

  signal submitPassword(string password)
  signal passwordTextEdited(string password)
  signal clearFailureRequested()
  signal wakeRequested()
  signal nextLayoutRequested()

  readonly property var currentLayout: layouts.length > 0 ? layouts[Math.min(activeLayout, layouts.length - 1)] : null

  function forcePasswordFocus() {
    passwordInput.forceActiveFocus()
  }

  function clearPassword() {
    passwordTextEdited("")
  }

  function syncPasswordText() {
    if (passwordInput.text === passwordText) return
    syncingPasswordText = true
    passwordInput.text = passwordText
    syncingPasswordText = false
  }

  // The field loses focus while a password is checked (it is disabled then),
  // and forcing focus onto it would not stick until the check ends.
  function restorePasswordFocus() {
    if (inputEnabled && passwordInput.enabled && !passwordInput.activeFocus) forcePasswordFocus()
  }

  onPasswordTextChanged: syncPasswordText()
  // A wrong password shakes the field, as macOS' does. Not with animations
  // off (Settings › Accessibility), and a new lock, which starts the count
  // at 0 again, puts a field caught mid-shake back in its place.
  onFailedAttemptsChanged: {
    if (!viewReady) return
    if (failedAttempts > 0 && !Style.reduceMotion) {
      shakeAnimation.restart()
    } else {
      shakeAnimation.stop()
      shakeTransform.x = 0
    }
  }
  onInputEnabledChanged: {
    if (inputEnabled) Qt.callLater(forcePasswordFocus)
  }

  // A VT switch, which the NVIDIA driver forces around every suspend, takes the
  // keyboard away and Qt drops the field's focus with it. Nothing gives it back
  // when the keyboard returns, so typing went nowhere until the field was clicked.
  Window.onActiveFocusItemChanged: Qt.callLater(restorePasswordFocus)
  Component.onCompleted: {
    viewReady = true
    syncPasswordText()
    if (inputEnabled) Qt.callLater(forcePasswordFocus)
  }

  // Ticks on the minute from epoch time, which never repeats when daylight
  // saving ends (see the bar's WallClock).
  Timer {
    id: clockTimer
    running: root.showClock && root.visible
    onRunningChanged: if (running) { root.now = new Date(); interval = 60000 - Date.now() % 60000 }
    onTriggered: { root.now = new Date(); interval = 60000 - Date.now() % 60000; restart() }
  }

  Rectangle {
    anchors.fill: parent
    color: Commons.Color.background

    BackgroundMedia {
      id: wallpaper
      objectName: "lockWallpaper"
      anchors.fill: parent
      path: root.loadBackground ? (root.video ? root.videoPosterPath : root.backgroundPath) : ""
      version: root.backgroundVersion
      // Decode only once sized, at the lock's own size: an unsized first
      // request decoded the file at its native resolution, then again once
      // sized. That size is what the lock service keeps decoded ahead of the
      // lock, so the first frame has the wallpaper.
      cached: true
      constrainDecode: true
      decodeSize: Qt.size(width, height)
    }

    MultiEffect {
      anchors.fill: wallpaper
      source: wallpaper
      autoPaddingEnabled: false
      blurEnabled: root.loadBackground && wallpaper.ready
      blur: 1.0
      blurMax: 128
      blurMultiplier: 1.25
      contrast: -0.08
    }

    // The lock appearing under a resting pointer reports a position as well.
    // Only a pointer that then moves is the user: the first report must not
    // light a screen the idle time had already turned off.
    PointerMoveGate { id: pointerGate }

    MouseArea {
      id: wakeArea
      anchors.fill: parent
      hoverEnabled: true
      onClicked: { root.wakeRequested(); root.forcePasswordFocus() }
      onPositionChanged: function(mouse) {
        if (pointerGate.moved(wakeArea, mouse)) root.wakeRequested()
      }
    }

    // The time and date above the field (Settings › Appearance › Lock screen),
    // with a soft shadow so they read over any wallpaper.
    Column {
      id: clock
      objectName: "lockClock"
      visible: root.showClock
      anchors.bottom: picture.visible ? picture.top : inputField.top
      anchors.bottomMargin: Style.spacing.huge * 2
      anchors.horizontalCenter: inputField.horizontalCenter
      spacing: Style.spacing.sm
      layer.enabled: visible
      layer.effect: MultiEffect {
        shadowEnabled: true
        shadowColor: Commons.Color.lock.background
        shadowBlur: 0.6
        shadowOpacity: 0.8
      }

      Text {
        anchors.horizontalCenter: parent.horizontalCenter
        textFormat: Text.PlainText
        text: Commons.I18n.formatTime(root.now, root.clockTwelveHour ? "h:mm AP" : "HH:mm")
        color: Commons.Color.lock.text
        font.family: Style.font.family
        font.pixelSize: Style.font.displayLarge * 3
        font.weight: Font.Light
        font.features: { "tnum": 1 }
      }

      Text {
        anchors.horizontalCenter: parent.horizontalCenter
        textFormat: Text.PlainText
        text: Commons.I18n.dayDate(root.now)
        color: Commons.Color.lock.text
        font.family: Style.font.family
        font.pixelSize: Style.font.display
      }
    }

    // Whose computer this is, above the field, as Windows' lock shows it.
    AccountPicture {
      id: picture
      objectName: "lockPicture"
      visible: root.picturePath !== "" && hasPicture
      anchors.bottom: inputField.top
      anchors.bottomMargin: Style.spacing.huge * 2
      anchors.horizontalCenter: inputField.horizontalCenter
      size: Math.round(root.fieldHeight * 1.5)
      source: root.picturePath
    }

    BorderSurface {
      id: inputField
      objectName: "lockField"
      width: root.fieldWidth
      height: root.fieldHeight
      anchors.centerIn: parent
      color: Commons.Color.lock.background
      borderSpec: root.inputBorderSpec
      radius: Style.cornerRadius
      clip: true

      // The shake moves the field alone: the clock, the picture and the
      // lines under it are placed by its anchors, which a transform leaves
      // where they are.
      transform: Translate {
        id: shakeTransform

        // A head shaking no: four swings that die down, 250 ms in all.
        SequentialAnimation on x {
          id: shakeAnimation
          running: false
          NumberAnimation { to: -14; duration: Style.duration(45); easing.type: Easing.OutQuad }
          NumberAnimation { to: 12; duration: Style.duration(65); easing.type: Easing.InOutSine }
          NumberAnimation { to: -8; duration: Style.duration(55); easing.type: Easing.InOutSine }
          NumberAnimation { to: 4; duration: Style.duration(45); easing.type: Easing.InOutSine }
          NumberAnimation { to: 0; duration: Style.duration(40); easing.type: Easing.OutQuad }
        }
      }

      // The entry itself is the shared one (Ui/PasswordInput), as on the
      // sign-in screen.
      PasswordInput {
        id: passwordInput
        anchors.fill: parent
        anchors.topMargin: inputField.borderTop
        // Reserve the fingerprint icon's width on both sides so the centered
        // dots stay symmetric and never slide under the icon as they grow.
        anchors.rightMargin: inputField.borderRight + 18 + root.fingerprintReserve
        anchors.bottomMargin: inputField.borderBottom
        anchors.leftMargin: inputField.borderLeft + 18 + root.fingerprintReserve
        horizontalAlignment: TextInput.AlignHCenter
        enabled: root.inputEnabled && !root.authenticatingPassword
        checking: root.authenticatingPassword
        cursorShown: root.showPasswordCursor
        textColor: Commons.Color.lock.text
        selectionTint: Commons.Color.lock.selection
        textSize: root.fieldFontSize

        onKeyPressed: root.wakeRequested()

        onTextChanged: {
          if (!root.syncingPasswordText) root.passwordTextEdited(text)
          if (text.length > 0) {
            root.wakeRequested()
          }
          if (text.length > 0 && root.failureMessage.length > 0) root.clearFailureRequested()
        }

        onAccepted: {
          var submitted = root.passwordText
          root.passwordTextEdited("")
          if (submitted.length > 0) root.submitPassword(submitted)
        }
      }

      Text {
        textFormat: Text.PlainText
        anchors.fill: passwordInput
        text: root.authenticatingPassword ? Commons.I18n.t("lock.checking") : (root.failureMessage.length > 0 ? root.failureMessage : root.placeholderText)
        visible: passwordInput.text.length === 0
        color: root.authenticatingPassword ? Commons.Color.lock.text : (root.failureMessage.length > 0 ? Commons.Color.lock.textError : Commons.Color.lock.placeholder)
        font.family: Style.font.family
        font.pixelSize: root.fieldFontSize
        horizontalAlignment: Text.AlignHCenter
        verticalAlignment: Text.AlignVCenter
        elide: Text.ElideRight
      }

      // Fingerprint hint pinned inside the field's right edge when a sensor is
      // enrolled, so the user knows they can touch to unlock instead of typing.
      // Matches hyprlock, which draws its fingerprint icon in the same spot.
      // A reader the shell cannot reach crosses out rather than disappears, so
      // it stops inviting touches that can never unlock.
      Text {
        id: fingerprintIcon
        objectName: "fingerprintIndicator"
        textFormat: Text.PlainText
        anchors.right: parent.right
        anchors.rightMargin: inputField.borderRight + 18
        anchors.verticalCenter: parent.verticalCenter
        visible: root.fingerprintConfigured
        text: Icons.glyph(root.fingerprintUnavailable ? "security.fingerprint.off" : "security.fingerprint")
        color: root.fingerprintUnavailable ? Commons.Color.lock.textError : Commons.Color.lock.placeholder
        font.family: Icons.family
        font.pixelSize: Style.font.iconLarge
        horizontalAlignment: Text.AlignHCenter
        verticalAlignment: Text.AlignVCenter
      }
    }

    // Under the field, where nothing else moves when a line comes or goes:
    // the broken reader, which stays, the layout to check after a wrong
    // password, the power key's note for a few seconds, then Caps Lock
    // while it is on. A wrong password shows in the field itself.
    Column {
      anchors.top: inputField.bottom
      anchors.topMargin: Style.spacing.huge
      anchors.horizontalCenter: inputField.horizontalCenter
      spacing: Style.spacing.lg

      // The crossed-out icon has no meaning to a user who has never seen it —
      // it is not intuitive that it signals a broken reader — so the words
      // carry the explanation and the icon only reinforces it.
      Text {
        objectName: "fingerprintUnavailableNotice"
        textFormat: Text.PlainText
        anchors.horizontalCenter: parent.horizontalCenter
        visible: root.fingerprintConfigured && root.fingerprintUnavailable
        text: Commons.I18n.t("lock.fingerprintUnavailable")
        color: Commons.Color.lock.textError
        font.family: Style.font.family
        font.pixelSize: Style.font.heading
        font.italic: true
        horizontalAlignment: Text.AlignHCenter
      }

      // A wrong password with several layouts: perhaps typed in the wrong
      // one (D-291). The field says the password was wrong.
      Text {
        objectName: "layoutNotice"
        textFormat: Text.PlainText
        anchors.horizontalCenter: parent.horizontalCenter
        visible: root.layouts.length > 1 && root.failureMessage === Commons.I18n.t("password.wrong")
        text: Commons.I18n.t("lock.checkLayout")
        color: Commons.Color.lock.text
        font.family: Style.font.family
        font.pixelSize: Style.font.heading
        horizontalAlignment: Text.AlignHCenter
      }

      Text {
        objectName: "powerMenuNotice"
        textFormat: Text.PlainText
        anchors.horizontalCenter: parent.horizontalCenter
        visible: root.powerMenuNotice
        text: Commons.I18n.t("lock.powerMenuUnlock")
        color: Commons.Color.lock.text
        font.family: Style.font.family
        font.pixelSize: Style.font.heading
        horizontalAlignment: Text.AlignHCenter
      }

      PasswordNotice {
        objectName: "capsLockNotice"
        anchors.horizontalCenter: parent.horizontalCenter
        fields: [passwordInput]
        font.pixelSize: Style.font.heading
        horizontalAlignment: Text.AlignHCenter
        wrapMode: Text.NoWrap
      }
    }

    // In the corner, as on Windows' lock screen: the battery and the
    // keyboard layout, so a password typed in the wrong layout can be fixed
    // without unlocking. The same shadow as the clock.
    Row {
      objectName: "lockStatus"
      anchors.right: parent.right
      anchors.bottom: parent.bottom
      anchors.margins: Style.spacing.huge * 2
      spacing: Style.spacing.xxl
      visible: root.hasBattery || root.layouts.length > 1
      layer.enabled: visible
      layer.effect: MultiEffect {
        shadowEnabled: true
        shadowColor: Commons.Color.lock.background
        shadowBlur: 0.6
        shadowOpacity: 0.8
      }

      BatteryLevel {
        objectName: "lockBattery"
        anchors.verticalCenter: parent.verticalCenter
        visible: root.hasBattery
        percent: root.batteryPercent
        charging: root.batteryCharging
        color: Commons.Color.lock.text
        fontSize: Style.font.heading
        iconSize: Style.font.iconLarge
      }

      // The layout's short name (EN, DE); a click goes to the next one, as
      // the switch key does. The field keeps the keyboard.
      Button {
        objectName: "lockLayout"
        anchors.verticalCenter: parent.verticalCenter
        visible: root.layouts.length > 1
        iconText: Icons.glyph("input.keyboard")
        text: root.currentLayout ? String(root.currentLayout.short).toUpperCase() : ""
        tooltipText: root.currentLayout ? root.currentLayout.name : ""
        accessibleName: Commons.I18n.t("greeter.keyboardLayout").arg(root.currentLayout ? root.currentLayout.name : "")
        foreground: Commons.Color.lock.text
        fontSize: Style.font.heading
        iconSize: Style.font.iconLarge
        onClicked: {
          root.nextLayoutRequested()
          root.wakeRequested()
          root.forcePasswordFocus()
        }
      }
    }
  }
}
