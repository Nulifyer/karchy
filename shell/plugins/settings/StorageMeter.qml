import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons

// One horizontal bar on Settings › Storage and in Files' Drives: how much of
// a volume is used, as a share (0 to 1) of the row's width, in its outline.
//
//   StorageMeter { value: 0.35 }
Item {
  id: root

  property real value: 0

  readonly property real share: Math.max(0, Math.min(1, isFinite(value) ? value : 0))

  Layout.fillWidth: true
  implicitWidth: Style.space(160)
  implicitHeight: Style.space(12)

  Rectangle {
    anchors.fill: parent
    color: "transparent"
    border.width: Style.border.control
    border.color: Style.normalBorderColor

    Rectangle {
      anchors.left: parent.left
      anchors.top: parent.top
      anchors.bottom: parent.bottom
      // A hair of fill for anything above nothing, so "a little" shows.
      width: root.share <= 0 ? 0 : Math.max(Style.space(2), Math.round(parent.width * root.share))
      color: Commons.Color.accent
    }
  }
}
