import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "StorageModel.js" as Model

// How a disk is divided, start to end: a box for each part, as wide as its
// share of the disk, and the unallocated space empty. What each part is and
// what can be done with it is in the rows under it.
//
//   StorageLayout { parts: Model.diskLayout(disk) }
Row {
  id: root

  property var parts: []

  // The smallest part stays a box that can be seen.
  readonly property real least: Style.size(6)
  readonly property var widths: {
    var room = width - Math.max(0, parts.length - 1) * spacing
    var total = parts.reduce(function(sum, part) { return sum + part.size }, 0)
    var small = 0, rest = 0
    parts.forEach(function(part) {
      if (part.size / total * room < least) small += least
      else rest += part.size
    })
    return parts.map(function(part) {
      return part.size / total * room < root.least ? root.least : Math.floor(part.size / rest * (room - small))
    })
  }

  visible: parts.length > 0
  Layout.fillWidth: true
  spacing: Style.spacing.xs

  Repeater {
    model: root.parts.length
    delegate: BorderSurface {
      id: part
      required property int index
      readonly property var info: root.parts[index] || ({ name: "", size: 0, free: true })
      // The last one takes what rounding left.
      width: index === root.parts.length - 1 ? Math.max(root.least, root.width - x) : (root.widths[index] || root.least)
      height: size.implicitHeight * 2 + Style.spacing.md * 2
      radius: Style.radius.control
      color: info.free ? "transparent" : Style.selectedFill
      borderSpec: Border.flat(Style.normalBorderColor, Style.border.control)
      Accessible.role: Accessible.StaticText
      Accessible.name: info.name + ", " + size.text

      Column {
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        anchors.margins: Style.spacing.lg
        // Only where the size fits in full: the row under it says both.
        visible: part.width >= size.implicitWidth + Style.spacing.lg * 2
        Text {
          width: parent.width
          textFormat: Text.PlainText
          text: part.info.name
          color: part.info.free ? Commons.Color.textSecondary : Commons.Color.foreground
          font.family: Style.font.family
          font.pixelSize: Style.font.bodySmall
          font.bold: !part.info.free
          elide: Text.ElideRight
        }
        Text {
          id: size
          textFormat: Text.PlainText
          text: Model.bytes(part.info.size)
          color: Commons.Color.textSecondary
          font.family: Style.font.family
          font.pixelSize: Style.font.bodySmall
          font.features: { "tnum": 1 }
        }
      }
    }
  }
}
