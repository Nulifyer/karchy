import QtQuick
import qs.Commons
import qs.Commons as Commons

// The battery's charge as the lock screen and the sign-in screen show it in
// their corner (D-291, D-290): the bar's battery icon by tenths, charging or
// not, and the percent. The screens feed it from PowerPanel.BatteryReading,
// as the power panel reads the battery, and hide it without one.
Row {
  id: root

  property int percent: 0
  property bool charging: false
  property color color: Commons.Color.text
  property real fontSize: Style.font.body
  property real iconSize: Style.font.icon

  // power.battery.10 .. power.battery.100 by tenths, as the bar's.
  readonly property string iconName: {
    var level = (Math.max(0, Math.min(9, Math.floor(percent / 10))) + 1) * 10
    return (charging ? "power.battery.charging." : "power.battery.") + level
  }

  spacing: Style.spacing.sm
  Accessible.role: Accessible.StaticText
  Accessible.name: Commons.I18n.t(charging ? "lock.batteryCharging" : "lock.battery").arg(percent)

  Text {
    anchors.verticalCenter: parent.verticalCenter
    textFormat: Text.PlainText
    text: Icons.glyph(root.iconName)
    color: root.color
    font.family: Icons.family
    font.pixelSize: root.iconSize
  }

  Text {
    anchors.verticalCenter: parent.verticalCenter
    textFormat: Text.PlainText
    text: Commons.I18n.t("lock.batteryPercent").arg(root.percent)
    color: root.color
    font.family: Style.font.family
    font.pixelSize: root.fontSize
    font.features: { "tnum": 1 }
  }
}
