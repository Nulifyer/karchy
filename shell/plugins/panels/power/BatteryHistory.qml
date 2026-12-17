import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Model.js" as Model

// The battery's last 24 hours as a chart, for the bar's power panel and
// Settings › Power: a column an hour, oldest first in every language. Each
// is the battery's level as a bar, faint where nothing read it (asleep or
// switched off) and it is the line between two readings, over a strip that
// fills with the part of the hour spent on external power. The pointer on an
// hour says what the battery lost or gained in it.
//
//   BatteryHistory {
//     usage: Model.usageChart(service.usage, nowSeconds)
//     label: "Last 24 hours"      // what a screen reader calls the chart
//     axis: true                   // the time under every sixth hour
//   }
Item {
  id: root

  property var usage: Model.usageChart(null, 0)
  property string label: ""
  property bool axis: false
  property color foreground: Commons.Color.foreground
  property color surface: Commons.Color.background
  property string fontFamily: Style.font.family
  property int levelHeight: Style.size(36)

  readonly property int stripHeight: Style.size(3)
  readonly property int chartHeight: levelHeight + Style.spacing.xs + stripHeight
  readonly property real slot: width / 24
  readonly property int hoveredIndex: pointer.containsMouse
    ? Math.max(0, Math.min(23, Math.floor(pointer.mouseX / slot))) : -1
  readonly property var hovered: hoveredIndex >= 0 ? usage.columns[hoveredIndex] : null

  function clock(seconds) {
    return Commons.I18n.formatTime(new Date(seconds * 1000), Locale.ShortFormat)
  }

  implicitWidth: Style.size(240)
  implicitHeight: chartHeight + (axis ? axisRow.height + Style.spacing.labelGap : 0)

  Accessible.role: Accessible.Graphic
  Accessible.name: label

  Repeater {
    model: root.usage.columns

    Item {
      id: column
      required property var modelData
      required property int index

      x: Math.round(index * root.slot)
      width: Math.max(1, Math.round((index + 1) * root.slot) - x - 1)
      height: root.chartHeight

      // The hour under the pointer.
      Rectangle {
        visible: root.hoveredIndex === column.index
        x: -1
        y: -Style.spacing.xxs
        width: parent.width + 2
        height: parent.height + Style.spacing.sm
        color: Util.alpha(root.foreground, Style.opacity.line)
      }

      Rectangle {
        visible: column.modelData.level >= 0
        width: parent.width
        height: Math.max(1, Math.round(root.levelHeight * column.modelData.level / 100))
        y: root.levelHeight - height
        color: root.foreground
        opacity: column.modelData.measured ? 0.9 : 0.3
      }

      Rectangle {
        y: root.chartHeight - height
        width: parent.width
        height: root.stripHeight
        color: Util.alpha(root.foreground, Style.opacity.line)

        Rectangle {
          width: Math.round(parent.width * column.modelData.plugged / 3600)
          height: parent.height
          color: Commons.Color.accentMark
        }
      }
    }
  }

  MouseArea {
    id: pointer
    width: parent.width
    height: root.chartHeight
    hoverEnabled: true
    acceptedButtons: Qt.NoButton
  }

  PanelToolTip {
    visible: root.hovered !== null
    delay: 0
    fontFamily: root.fontFamily
    x: Math.max(0, Math.min(root.width - width, (root.hoveredIndex + 0.5) * root.slot - width / 2))
    y: -height - Style.spacing.md
    text: root.hovered
      ? Model.hourChange(root.hovered, root.clock(root.hovered.start), root.clock(root.hovered.start + 3600), Commons.I18n.t, Commons.I18n.formatNumber)
      : ""
  }

  // The time every sixth hour starts, under its column.
  Item {
    id: axisRow
    visible: root.axis
    y: root.chartHeight + Style.spacing.labelGap
    width: parent.width
    height: visible ? axisMetrics.height : 0

    FontMetrics {
      id: axisMetrics
      font.family: root.fontFamily
      font.pixelSize: Style.font.caption
    }

    Repeater {
      model: root.axis ? [0, 6, 12, 18] : []

      Text {
        required property int modelData
        x: Math.round(modelData * root.slot)
        textFormat: Text.PlainText
        text: root.usage.columns[modelData].start > 0 ? root.clock(root.usage.columns[modelData].start) : ""
        color: Commons.Color.secondaryText(root.foreground, root.surface)
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
        font.features: { "tnum": 1 }
      }
    }
  }
}
