import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "StorageModel.js" as Model

// "Who can use it" on Settings › Storage (D-203), for a data disk karchy
// keeps mounted and for a kept network share: a dropdown that always shows
// what is in effect, as read back from the system, with the two choices
// ("Everyone on this computer", "Only me"). Someone who may not change it sees
// the value as text and who can. `choice` is StorageModel's diskAccess or
// shareAccess; `subject` names the disk or share for a screen reader.
ColumnLayout {
  id: root

  property var choice: null
  property string subject: ""
  // The change is being made: the dropdown shows it with a spinner.
  property bool busy: false
  // Another change of the page's is running.
  property bool blocked: false
  signal chosen(string value)

  readonly property string current: choice ? String(choice.value) : ""
  function sync() { if (picker.value !== root.current) picker.value = root.current }
  onCurrentChanged: sync()
  // A change that was refused or cancelled goes back to what is in effect.
  onBusyChanged: if (!busy) sync()

  visible: choice !== null
  Layout.fillWidth: true
  spacing: Style.spacing.xxs

  // The name at the row's start and the choice at its end, as LabelRow
  // lays them out; the choice goes under the name, the row's width, where
  // the two don't fit side by side (a narrow page at a large text size).
  GridLayout {
    id: row
    readonly property real controlWidth: picker.visible ? picker.implicitWidth
      : Math.min(readOnly.implicitWidth, Style.size(320))
    readonly property bool inline: width >= name.implicitWidth + columnSpacing + controlWidth

    Layout.fillWidth: true
    columns: inline ? 2 : 1
    columnSpacing: Style.spacing.lg
    rowSpacing: Style.spacing.xs

    Text {
      id: name
      Layout.fillWidth: true
      Layout.alignment: Qt.AlignVCenter
      textFormat: Text.PlainText
      text: Commons.I18n.t("storage.whoCanUse")
      color: root.enabled ? Commons.Color.foreground : Commons.Color.textDisabled
      font.family: Style.font.family
      font.pixelSize: Style.font.body
      wrapMode: Text.Wrap
    }

    Dropdown {
      id: picker
      visible: !!root.choice && root.choice.canChange === true
      Layout.fillWidth: !row.inline
      Layout.maximumWidth: implicitWidth
      Layout.alignment: row.inline ? Qt.AlignRight | Qt.AlignVCenter : Qt.AlignLeft
      showLabel: false
      label: Commons.I18n.t("storage.whoCanUseNamed").arg(root.subject)
      options: root.choice ? root.choice.options : []
      enabled: !root.blocked || root.busy
      busy: root.busy
      Component.onCompleted: root.sync()
      // The states that are only shown ("other", "read") can't be chosen.
      onChanged: function(value) {
        if (value === root.current) return
        if (value === "everyone" || value === "me") root.chosen(value)
        else root.sync()
      }
    }

    Text {
      id: readOnly
      visible: !!root.choice && root.choice.canChange !== true
      Layout.maximumWidth: Style.size(320)
      Layout.alignment: row.inline ? Qt.AlignRight | Qt.AlignVCenter : Qt.AlignLeft
      horizontalAlignment: row.inline ? Text.AlignRight : Text.AlignLeft
      textFormat: Text.PlainText
      text: root.choice ? Model.accessLabel(root.choice) : ""
      color: Commons.Color.foreground
      font.family: Style.font.family
      font.pixelSize: Style.font.body
      wrapMode: Text.Wrap
    }
  }

  Text {
    visible: text !== ""
    Layout.fillWidth: true
    textFormat: Text.PlainText
    text: root.choice ? String(root.choice.note || "") : ""
    color: Commons.Color.textSecondary
    font.family: Style.font.family
    font.pixelSize: Style.font.bodySmall
    wrapMode: Text.Wrap
  }
}
