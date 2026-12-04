import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons

// A line of quiet text on a window page: what a list has when it is empty
// ("No saved networks yet."), what a choice costs, why a setting has no
// effect. It wraps, and grows no longer than a line of running text. Every
// note has the font's own line height: a page doesn't set one (D-332).
//
//   Note { visible: root.keys.length === 0; text: "No SSH key yet." }
//   Note { kind: "warning"; text: "Sleep still uses the battery." }
//
// `kind` is "" (quiet), "warning" or "error": a consequence the person must
// see, or what is wrong with what they typed. A failure of a command is an
// `InlineMessage`, the line under a form field a `FieldNote`, and the note of
// a switch is `SettingRow.note`.
Text {
  id: root

  property string kind: ""

  Layout.fillWidth: true
  Layout.maximumWidth: Style.spacing.textMaxWidth
  textFormat: Text.PlainText
  wrapMode: Text.Wrap
  color: kind === "error" ? Commons.Color.status.error
    : kind === "warning" ? Commons.Color.status.warning
    : Commons.Color.textSecondary
  font.family: Style.font.family
  font.pixelSize: Style.font.body
  Accessible.role: kind === "error" ? Accessible.AlertMessage : Accessible.StaticText
  Accessible.name: text
}
