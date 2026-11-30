import QtQuick
import Karchy.Files

// Dragging a file: the selection, or the file itself when it isn't part of
// one, as a list of URIs every app takes (a browser's upload, a chat, another
// file manager, a folder here). The pointer has to travel a little first, so
// a click stays a click.
Item {
  id: root

  required property FolderModel folder
  required property int row
  property var locations: []

  Drag.dragType: Drag.Automatic
  Drag.supportedActions: Qt.CopyAction | Qt.MoveAction | Qt.LinkAction
  Drag.proposedAction: Qt.MoveAction
  Drag.mimeData: ({ "text/uri-list": FileOps.urisText(root.locations) })
  Drag.hotSpot.x: handler.centroid.pressPosition.x
  Drag.hotSpot.y: handler.centroid.pressPosition.y

  DragHandler {
    id: handler
    target: null
    enabled: root.enabled
    acceptedButtons: Qt.LeftButton
    onActiveChanged: {
      // The system drag takes the pointer from this handler as it starts;
      // it ends by itself, on a drop or Escape.
      if (!active) return
      if (!root.folder.isSelected(root.row)) root.folder.selectOnly(root.row)
      root.locations = root.folder.selectedLocations()
      root.Drag.active = true
    }
  }
}
