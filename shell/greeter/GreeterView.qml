import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// The sign-in screen as one display shows it. It continues the boot splash
// (system/plymouth/karchy, D-122): the same mark in the same place, the same
// password box with its lock and one dot per character, and one line under
// the box that says what is going on. The sizes below are that theme's
// (tools/plymouth-theme), so the two screens line up when one follows the
// other.
//
// Several people are listed at the bottom left, as Windows' sign-in screen
// lists its accounts (D-292): a click picks one, and so do Up and Down in the
// password. One person is never listed: their name is above the box. A
// picture chosen in Settings › Users shows beside the name and in the list
// (D-290). The keyboard layout is at the bottom right beside the power
// buttons; with two layouts or more a click goes to the next (D-291). On a
// laptop the battery's charge comes first in that row, as on the lock screen
// and Windows' sign-in screen (D-321).
//
// Keyboard: typing goes to the password; Enter signs in; Tab walks to the
// people, the layout and the power buttons and back; the power key is Shut
// down. A power button
// pressed while someone else is signed in asks in their place, naming them:
// "… anyway" or Cancel (Esc). While a password is
// being tried the box still takes typing, so a retry begun before "Wrong
// password" shows is not lost. Under the line that says what is going on,
// "Caps Lock is on" while it is (D-249). This view only shows state and
// reports intent; shell/greeter.qml talks to greetd.
Item {
  id: root

  // [{ name, label, picture }], and which one signs in. picture is the path
  // of their account picture, which may not be there.
  property var users: []
  property int userIndex: 0
  // "idle", "checking" (the password is being tried) or "starting".
  property string phase: "idle"
  // Why the last try or power action failed; empty when nothing did.
  property string failure: ""
  // The layouts the chosen person types in ({ id, name, short }) and the one
  // in use. One layout that is plain US isn't shown.
  property var layouts: []
  property int activeLayout: 0
  property bool canSuspend: true
  // The battery on a machine that has one (D-321): its charge in percent and
  // whether it charges.
  property bool hasBattery: false
  property int batteryPercent: 0
  property bool batteryCharging: false
  property string passwordText: ""
  // "reboot", "poweroff" or "suspend" waiting for "… anyway" while the
  // people in othersSignedIn are signed in; empty when nothing waits.
  property string powerPending: ""
  property var othersSignedIn: []

  signal passwordEdited(string password)
  signal submitted(string password)
  signal userStepped(int delta)
  signal userChosen(int index)
  signal nextLayoutRequested()
  signal powerRequested(string action)
  signal powerConfirmed()
  signal powerCancelled()

  readonly property bool severalUsers: users.length > 1
  readonly property var user: users.length > 0 ? users[Math.min(userIndex, users.length - 1)] : null
  readonly property bool busy: phase !== "idle"
  // Signed in and on the way to the desktop: nothing more is typed.
  readonly property bool leaving: phase === "starting"
  readonly property bool wrong: failure.length > 0 && !busy
  readonly property var currentLayout: layouts.length > 0 ? layouts[Math.min(activeLayout, layouts.length - 1)] : null

  // The default theme's colours by role (themes/nulifyer; a user's own theme
  // never applies before login, D-121).
  readonly property color fieldColor: Commons.Color.paletteValues["dark_background"] || Qt.darker(Commons.Color.background, 1.2)
  readonly property color softText: Commons.Color.paletteValues["light_foreground"] || Commons.Color.textSecondary
  readonly property color quietText: Commons.Color.textSecondary
  readonly property color boxBorder: wrong ? Commons.Color.status.error : busy ? Commons.Color.muted : Commons.Color.accent

  readonly property int markSize: 96
  readonly property int entryWidth: 320
  readonly property int entryHeight: 48
  readonly property int markToEntry: 56
  readonly property int captionSize: 15
  // The box's corners and its lock, and how far the lock, the typing and
  // the corners' rows stand from an edge.
  readonly property int boxRadius: 6
  readonly property int lockSize: 16
  readonly property int edge: 16
  readonly property int pictureSize: 32
  readonly property int personHeight: 48

  readonly property string caption: failure.length > 0 && !busy ? failure
    : phase === "checking" ? Commons.I18n.t("greeter.checking")
    : phase === "starting" ? Commons.I18n.t("greeter.starting")
    : Commons.I18n.t("password.enter")

  readonly property bool asking: powerPending !== "" && othersSignedIn.length > 0
  // "kid", "kid and Alex Adult", "kid and 2 others".
  readonly property string othersPhrase: {
    var n = othersSignedIn.length
    if (n === 0) return ""
    if (n === 1) return othersSignedIn[0]
    if (n === 2) return Commons.I18n.t("greeter.namesTwo").arg(othersSignedIn[0]).arg(othersSignedIn[1])
    return Commons.I18n.tn("greeter.namesMore", n - 1).arg(othersSignedIn[0]).arg(Commons.I18n.formatNumber(n - 1))
  }

  onAskingChanged: if (asking) Qt.callLater(function() { anywayButton.forceActiveFocus() })

  function cancelPower() {
    powerCancelled()
    focusPassword()
  }

  function focusPassword() {
    if (passwordInput.enabled) passwordInput.forceActiveFocus()
  }

  function syncPassword() {
    if (passwordInput.text !== passwordText) passwordInput.text = passwordText
  }

  onPasswordTextChanged: syncPassword()
  // The field is disabled while the desktop starts, which drops its focus.
  onLeavingChanged: if (!leaving) Qt.callLater(focusPassword)
  Component.onCompleted: { syncPassword(); Qt.callLater(focusPassword) }

  // A character typed while a button has the keyboard is still the password:
  // it goes to the field, and so does the keyboard. Otherwise a password
  // typed blind after a stray Tab is lost, and its Enter presses Restart.
  Keys.onPressed: function(event) {
    // The power key shuts down, as logind would with nobody signed in
    // (karchy has logind ignore the key for the desktop's power menu), and
    // asks first as the Shut down button does.
    if (event.key === Qt.Key_PowerOff) {
      event.accepted = true
      if (!root.leaving) root.powerRequested("poweroff")
      return
    }
    if (root.leaving || event.text.length !== 1 || event.text < " " || event.text === " " || event.text === "\x7f") return
    if (event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier)) return
    Commons.CapsLock.observe(event)
    root.focusPassword()
    passwordInput.insert(passwordInput.length, event.text)
    event.accepted = true
  }

  Rectangle {
    anchors.fill: parent
    color: Commons.Color.background

    MouseArea {
      anchors.fill: parent
      onClicked: root.focusPassword()
    }
  }

  // The mark, where the boot splash draws it.
  KarchyMark {
    id: mark
    x: Math.round(root.width / 2 - width / 2)
    y: Math.round(root.height * 0.42 - height)
    size: root.markSize
  }

  // Who signs in, between the mark and the box: their picture, when they
  // chose one, and their name.
  Row {
    id: userRow
    anchors.horizontalCenter: parent.horizontalCenter
    y: mark.y + mark.height + Math.round((root.markToEntry - height) / 2)
    spacing: Style.spacing.lg

    AccountPicture {
      id: userPicture
      anchors.verticalCenter: parent.verticalCenter
      visible: hasPicture
      size: root.pictureSize
      source: root.user ? root.user.picture || "" : ""
      iconColor: root.softText
    }

    Text {
      anchors.verticalCenter: parent.verticalCenter
      textFormat: Text.PlainText
      text: root.user ? root.user.label : ""
      color: Commons.Color.foreground
      font.family: Style.font.family
      font.pixelSize: root.captionSize
      horizontalAlignment: Text.AlignHCenter
      elide: Text.ElideRight
      width: Math.min(implicitWidth, root.entryWidth - (userPicture.visible ? userPicture.width + userRow.spacing : 0))
      Accessible.role: Accessible.StaticText
      Accessible.name: Commons.I18n.t("greeter.signingInAs").arg(text)
    }
  }

  BorderSurface {
    id: entry
    x: Math.round(root.width / 2 - width / 2)
    y: mark.y + mark.height + root.markToEntry
    width: root.entryWidth
    height: root.entryHeight
    radius: root.boxRadius
    color: root.fieldColor
    borderSpec: Border.flat(root.boxBorder, 2)

    Text {
      id: lockIcon
      x: root.edge
      anchors.verticalCenter: parent.verticalCenter
      textFormat: Text.PlainText
      text: Icons.glyph("system.lock")
      color: root.busy ? Commons.Color.muted : root.softText
      font.family: Icons.family
      font.pixelSize: root.lockSize
    }

    PasswordInput {
      id: passwordInput
      anchors.fill: parent
      anchors.leftMargin: root.edge + root.lockSize + Style.spacing.xxl
      anchors.rightMargin: root.edge
      focus: true
      // Usable while a password is tried: what is typed then is the next
      // try (shell/greeter.qml keeps an Enter until the answer is in).
      enabled: !root.leaving && root.user !== null
      checking: root.leaving
      textColor: root.busy ? Commons.Color.muted : Commons.Color.foreground
      selectionTint: Util.alpha(Commons.Color.accent, Style.opacity.mark)
      // The box holds no text of its own; its caption is the text beside it.
      textSize: root.captionSize
      Accessible.name: root.user
        ? Commons.I18n.t("greeter.passwordFor").arg(root.user.label)
        : Commons.I18n.t("password.enter")
      Accessible.description: root.caption

      onTextChanged: root.passwordEdited(text)
      onAccepted: if (text.length > 0) root.submitted(text)

      Keys.onUpPressed: if (root.severalUsers) root.userStepped(-1)
      Keys.onDownPressed: if (root.severalUsers) root.userStepped(1)
    }
  }

  // What is going on, in one line under the box (two when PAM has more to
  // say, such as how long an account stays locked).
  Text {
    id: captionText
    anchors.horizontalCenter: parent.horizontalCenter
    y: entry.y + entry.height + 12
    width: Math.min(root.width - 32, 560)
    textFormat: Text.PlainText
    text: root.caption
    color: root.wrong ? Commons.Color.status.error : root.softText
    font.family: Style.font.family
    font.pixelSize: root.captionSize
    horizontalAlignment: Text.AlignHCenter
    wrapMode: Text.WordWrap
    maximumLineCount: 3
    elide: Text.ElideRight
  }

  // Caps Lock, while it is on, under that line: below it nothing moves.
  PasswordNotice {
    anchors.horizontalCenter: parent.horizontalCenter
    y: captionText.y + captionText.height + Style.spacing.lg
    fields: [passwordInput]
    font.pixelSize: root.captionSize
    horizontalAlignment: Text.AlignHCenter
    wrapMode: Text.NoWrap
  }

  // Everyone who can sign in, at the bottom left as on Windows, when there
  // is more than one: the one chosen is marked. A click, Enter or Space
  // picks another, and the keyboard goes back to the password.
  ListView {
    id: people
    objectName: "greeterPeople"
    visible: root.severalUsers
    anchors.left: parent.left
    anchors.bottom: parent.bottom
    anchors.margins: root.edge
    width: Math.min(280, Math.round(root.width / 3))
    height: Math.min(contentHeight, Math.round(root.height * 0.4))
    interactive: contentHeight > height
    clip: interactive
    spacing: Style.spacing.xs
    model: root.users
    currentIndex: root.userIndex
    keyNavigationEnabled: false
    Accessible.role: Accessible.List
    Accessible.name: Commons.I18n.t("greeter.people")

    WheelScroll { line: 48 + Style.spacing.xs }

    delegate: Rectangle {
      id: person
      required property var modelData
      required property int index
      readonly property bool chosen: index === root.userIndex
      readonly property bool hot: personMouse.containsMouse && !root.busy

      function choose() {
        if (!root.busy) root.userChosen(index)
        root.focusPassword()
      }

      width: people.width
      height: root.personHeight
      radius: root.boxRadius
      color: chosen ? Style.selectedFill
        : hot || activeFocus ? Style.controlFill(activeFocus, hot, Commons.Color.foreground, Commons.Color.accent)
        : "transparent"
      activeFocusOnTab: true
      Keys.onReturnPressed: choose()
      Keys.onEnterPressed: choose()
      Keys.onSpacePressed: choose()
      Accessible.role: Accessible.Button
      Accessible.name: Commons.I18n.t("greeter.signInAs").arg(modelData.label)
      Accessible.checkable: true
      Accessible.checked: chosen

      FocusRing { shown: person.activeFocus }

      Row {
        anchors.left: parent.left
        anchors.leftMargin: Style.spacing.lg
        anchors.verticalCenter: parent.verticalCenter
        spacing: Style.spacing.xxl

        AccountPicture {
          anchors.verticalCenter: parent.verticalCenter
          size: root.pictureSize
          source: person.modelData.picture || ""
          iconColor: root.softText
        }

        Text {
          anchors.verticalCenter: parent.verticalCenter
          width: person.width - root.pictureSize - Style.spacing.lg * 2 - Style.spacing.xxl
          textFormat: Text.PlainText
          text: person.modelData.label
          color: person.chosen ? Commons.Color.foreground : root.softText
          font.family: Style.font.family
          font.pixelSize: root.captionSize
          elide: Text.ElideRight
        }
      }

      MouseArea {
        id: personMouse
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: person.choose()
      }
    }
  }

  // Power, apart from signing in and quiet until wanted.
  Row {
    id: powerRow
    anchors.right: parent.right
    anchors.bottom: parent.bottom
    anchors.margins: root.edge
    spacing: Style.spacing.md

    // Lined up with the buttons' text, as the one layout's name is.
    BatteryLevel {
      objectName: "greeterBattery"
      anchors.verticalCenter: parent.verticalCenter
      visible: root.hasBattery
      percent: root.batteryPercent
      charging: root.batteryCharging
      color: root.softText
      rightPadding: Style.spacing.lg
    }

    // The layout the password is typed in. With two or more, its short name
    // (EN, DE) and a click goes to the next, as Left Alt + Left Shift does.
    Button {
      objectName: "greeterLayout"
      visible: root.layouts.length > 1
      iconText: Icons.glyph("input.keyboard")
      text: root.currentLayout ? String(root.currentLayout.short).toUpperCase() : ""
      tooltipText: root.currentLayout ? root.currentLayout.name : ""
      accessibleName: Commons.I18n.t("greeter.keyboardLayout").arg(root.currentLayout ? root.currentLayout.name : "")
      foreground: root.softText
      focusable: true
      enabled: !root.leaving
      onClicked: { root.nextLayoutRequested(); root.focusPassword() }
    }

    // One layout that isn't plain US: named, with nothing to switch to.
    Row {
      anchors.verticalCenter: parent.verticalCenter
      visible: root.layouts.length === 1 && root.layouts[0].id !== "us"
      spacing: Style.spacing.md
      rightPadding: Style.spacing.lg
      Text {
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: Icons.glyph("input.keyboard")
        color: root.quietText
        font.family: Icons.family
        font.pixelSize: Style.font.body
      }
      Text {
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: root.layouts.length > 0 ? root.layouts[0].name : ""
        color: root.quietText
        font.family: Style.font.family
        font.pixelSize: Style.font.body
        Accessible.role: Accessible.StaticText
        Accessible.name: Commons.I18n.t("greeter.keyboardLayout").arg(text)
      }
    }

    Button {
      visible: root.canSuspend
      text: Commons.I18n.t("greeter.suspend")
      iconText: Icons.glyph("system.suspend")
      foreground: root.softText
      focusable: true
      enabled: root.phase !== "starting"
      onClicked: root.powerRequested("suspend")
    }

    Button {
      text: Commons.I18n.t("greeter.restart")
      iconText: Icons.glyph("system.reboot")
      foreground: root.softText
      focusable: true
      enabled: root.phase !== "starting"
      onClicked: root.powerRequested("reboot")
    }

    Button {
      text: Commons.I18n.t("greeter.shutDown")
      iconText: Icons.glyph("system.power")
      foreground: root.softText
      focusable: true
      enabled: root.phase !== "starting"
      onClicked: root.powerRequested("poweroff")
    }
  }

  // Above the power buttons while someone else is signed in: who, what
  // they could lose, and the two answers, as Windows' sign-in screen asks.
  // Not in the buttons' place: a double click on Restart would land on
  // "Restart anyway".
  Column {
    anchors.right: parent.right
    anchors.rightMargin: root.edge
    anchors.bottom: powerRow.top
    anchors.bottomMargin: Style.spacing.huge
    spacing: Style.spacing.md
    visible: root.asking

    // Lined up with the button labels' text, not their edges.
    Text {
      anchors.right: parent.right
      anchors.rightMargin: Style.spacing.controlPaddingX
      width: Math.min(root.width - 32, 480)
      textFormat: Text.PlainText
      text: root.asking
        ? Commons.I18n.tn("greeter.signedIn", root.othersSignedIn.length).arg(root.othersPhrase)
          + "\n" + Commons.I18n.t("greeter.signedInDetail." + root.powerPending)
        : ""
      color: root.softText
      font.family: Style.font.family
      font.pixelSize: root.captionSize
      horizontalAlignment: Text.AlignRight
      wrapMode: Text.WordWrap
    }

    Row {
      anchors.right: parent.right
      spacing: Style.spacing.md

      Button {
        id: anywayButton
        text: root.asking ? Commons.I18n.t("greeter.anyway." + root.powerPending) : ""
        iconText: Icons.glyph(root.powerPending === "suspend" ? "system.suspend"
          : root.powerPending === "reboot" ? "system.reboot" : "system.power")
        foreground: root.softText
        bordered: true
        focusable: true
        enabled: root.phase !== "starting"
        onClicked: root.powerConfirmed()
        Keys.onEscapePressed: root.cancelPower()
      }

      Button {
        text: Commons.I18n.t("common.cancel")
        foreground: root.softText
        focusable: true
        onClicked: root.cancelPower()
        Keys.onEscapePressed: root.cancelPower()
      }
    }
  }
}
