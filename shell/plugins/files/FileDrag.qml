import QtQuick
import qs.Commons
import qs.Commons as Commons
import Karchy.Files
import "Model.js" as Model

// Dragging files out of a view: the selection, or the file itself when it
// isn't part of one, as a list of URIs every app takes (a browser's upload, a
// chat, another file manager, a folder here). One for the whole view, not one
// for each row: the list reuses its rows while it scrolls under a drag. The
// pointer carries a picture of what is dragged, its icon and name, or how
// many items there are.
Item {
  id: root

  required property FolderModel folder
  // The system's drag is under way; it ends by itself, on a drop or Escape.
  readonly property bool dragging: root.Drag.active
  property var locations: []
  // Held from the press that moved until the drag starts: the picture takes a
  // frame to make, and a button let go by then starts nothing.
  property bool held: false
  // The picture's image lives as long as this does.
  property var picture: null

  function start(row) {
    const entry = root.folder.get(row)
    if (!root.folder.isSelected(row)) root.folder.selectOnly(row)
    root.locations = root.folder.selectedLocations()
    icon.kind = entry.kind
    label.text = root.locations.length === 1 ? entry.name : Model.countText(root.locations.length)
    root.held = true
    if (!chip.grabToImage(function(result) {
      root.picture = result
      // Emptied first: Qt asks for the next picture at the last one's size.
      root.Drag.imageSource = ""
      root.Drag.imageSource = result.url
      root.begin()
    })) root.begin()
  }

  function letGo() { root.held = false }

  function begin() {
    if (!root.held) return
    root.held = false
    root.Drag.active = true
  }

  Drag.dragType: Drag.Automatic
  Drag.supportedActions: Qt.CopyAction | Qt.MoveAction | Qt.LinkAction
  Drag.proposedAction: Qt.MoveAction
  Drag.mimeData: ({ "text/uri-list": FileOps.urisText(root.locations) })

  // Never shown itself: only its picture is, beside the pointer, clear of the
  // row it points at (the empty corner is the pointer's).
  Item {
    opacity: 0
    Item {
      id: chip
      width: Style.spacing.xxl + card.width
      height: Style.spacing.xxl + card.height

      Rectangle {
        id: card
        x: Style.spacing.xxl
        y: Style.spacing.xxl
        width: content.implicitWidth + Style.spacing.lg * 2
        height: Style.spacing.popupRowHeight
        radius: Style.radius.control
        color: Commons.Color.popups.background
        border.width: Style.border.control
        border.color: Commons.Color.accent

        Row {
          id: content
          anchors.centerIn: parent
          spacing: Style.spacing.md
          FileIcon {
            id: icon
            anchors.verticalCenter: parent.verticalCenter
            size: Style.font.iconLarge
          }
          Text {
            id: label
            anchors.verticalCenter: parent.verticalCenter
            width: Math.min(implicitWidth, Style.size(240))
            textFormat: Text.PlainText
            color: Commons.Color.foreground
            font.family: Style.font.family
            font.pixelSize: Style.font.body
            elide: Text.ElideMiddle
          }
        }
      }
    }
  }
}
