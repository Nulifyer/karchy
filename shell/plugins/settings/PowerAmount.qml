import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Ui

// An amount on Settings › Power, a time or a percentage, in a spin box: typed
// ("7", "90 seconds", "1 hour 30 minutes", "never") or stepped with its
// arrows, the wheel or Up and Down, as KDE's Power Management and Windows'
// advanced power settings set them. 0 is the value with a name of its own
// (Never, Don't change) and sits under the lowest amount, so stepping down
// past it reaches Never.
//
// It shows the value in effect, read back from the system after every change.
// A change is sent once the stepping stops, not at each step. A value outside
// the range (set by hand in a file) widens the range to hold it, so the page
// never shows something that isn't so.
Item {
  id: root

  // The Power page: `values`, `set(setting, value)` and the `loaded` signal.
  property var page: null
  property string setting: ""
  property int from: 0
  property int to: 100
  property int stepSize: 1
  // The lowest amount other than 0: a value typed between the two is raised to it.
  property int least: 1
  property var format: function(value) { return String(value) }
  property var parse: function(text) { return Number(text) }

  readonly property string current: page && page.values[setting] !== undefined ? String(page.values[setting]) : ""
  readonly property int currentValue: Number(current) || 0

  function sync() {
    if (!save.running) number.field.value = root.currentValue
  }

  implicitWidth: Style.spacing.dropdownWidth
  implicitHeight: number.implicitHeight
  Layout.fillWidth: true
  // Two of them share a narrow page's width (On battery, Plugged in).
  Layout.minimumWidth: page && page.wide === false ? 0 : implicitWidth * 0.6
  enabled: current !== ""

  NumberField {
    id: number
    width: root.width
    fieldWidth: root.width
    from: Math.min(root.from, root.currentValue)
    to: Math.max(root.to, root.currentValue)
    stepSize: root.stepSize
    horizontalAlignment: Qt.AlignLeft
    format: root.format
    parse: root.parse
    onModified: function(value) {
      if (value > 0 && value < root.least) {
        value = root.least
        number.field.value = value
      }
      save.value = value
      save.restart()
    }
  }

  Timer {
    id: save
    property int value: 0
    interval: 600
    onTriggered: if (root.page && String(value) !== root.current) root.page.set(root.setting, String(value))
  }

  onCurrentValueChanged: sync()
  Component.onCompleted: sync()

  // A change that didn't take (refused, or decided elsewhere) goes back to
  // the value in effect.
  Connections {
    target: root.page
    function onLoaded() { root.sync() }
  }
}
