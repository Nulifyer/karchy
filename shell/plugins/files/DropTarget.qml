import QtQuick
import Karchy.Files

// One place dragged files can be dropped on: a place in the sidebar, or a
// folder with nothing in it. `test` says what a drop would do there ("move",
// "copy", or "" when it can't take them), the pointer shows which, and
// `marked` is when to draw the DropMark. (A folder with files is FolderView's
// own area, which finds the folder under the pointer.)
DropArea {
  id: root

  property string location: ""
  property var test: function(locations, target, modifiers) { return "" }
  property var locations: []
  property string action: ""
  readonly property bool marked: containsDrag && action !== ""

  signal filesDropped(var locations, int modifiers)

  function follow(drag) {
    root.action = root.test(root.locations, root.location, FileOps.modifiers())
    if (root.action === "") drag.accepted = false
    else drag.accept(root.action === "copy" ? Qt.CopyAction : Qt.MoveAction)
  }

  onEntered: function(drag) {
    root.locations = FileOps.fromUris(drag.urls)
    root.follow(drag)
    // Taken in either way, or it isn't heard of again; each move then says
    // whether it can be dropped.
    drag.accepted = true
  }
  onPositionChanged: function(drag) { root.follow(drag) }
  onDropped: function(drop) {
    root.follow(drop)
    if (root.action === "") return
    drop.accept(Qt.CopyAction)
    root.filesDropped(root.locations, FileOps.modifiers())
  }
}
