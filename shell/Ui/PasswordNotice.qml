import QtQuick
import qs.Commons
import qs.Commons as Commons

// The line under a password field: what went wrong, else "Caps Lock is on"
// while Caps Lock is on and one of `fields` has the keyboard (D-249), as
// Windows says it under its password box. One line for both, so a warning
// shown after a wrong password takes the error's place instead of adding a
// line. Hidden while there is nothing to say; a screen that places it on
// its own (the lock screen, the sign-in screen) leaves nothing below it to
// move, and a card keeps its place with reserveSpace.
//
//   PasswordNotice {
//     problem: root.failed ? I18n.t("password.wrong") : ""
//     fields: [passwordInput]
//     errorColor: Commons.Color.polkit.textError
//   }
//
// The fields are PasswordInput or password TextFields, which tell
// Commons.CapsLock what they see.
Text {
  id: root

  property string problem: ""
  property var fields: []
  property color errorColor: Commons.Color.status.error
  property color warningColor: Commons.Color.status.warning
  // Keep the line's height while it is empty, for a card whose buttons sit
  // under it: a wrong password then moves nothing.
  property bool reserveSpace: false

  readonly property bool capsLock: {
    if (!Commons.CapsLock.active) return false
    for (var i = 0; i < fields.length; i++)
      if (fields[i] && fields[i].visible && fields[i].activeFocus) return true
    return false
  }

  visible: reserveSpace || problem !== "" || capsLock
  textFormat: Text.PlainText
  text: problem !== "" ? problem : capsLock ? Commons.I18n.t("password.capsLock") : ""
  color: problem !== "" ? errorColor : warningColor
  font.family: Style.font.family
  font.pixelSize: Style.font.body
  wrapMode: Text.Wrap
  Accessible.role: Accessible.AlertMessage
  Accessible.name: text
}
