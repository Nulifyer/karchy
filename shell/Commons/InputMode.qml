pragma Singleton
import QtQuick

// Whether the person is driving the shell with the keyboard or the pointer
// right now. The panels and the menu move one cursor with both, so the cursor
// alone can't say whether to draw the focus ring: FocusRing shows it only
// while `keyboard` is true, so a row under the pointer gets the hover look and
// a row reached with j/k gets the ring.
//
// PanelKeyCatcher, the menu and ConfirmDialog call keyPressed() on every key;
// PanelKeyCatcher and PointerMoveGate call pointerMoved() when the pointer
// really moves (not when a list scrolls under a still pointer). A row that
// follows the pointer by itself calls pointerAt(), because Qt also tells it
// where a still pointer is, as when a menu over it opens or closes.
//
// Qt focus in windows (Settings, Containers, VMs) doesn't need this: there
// FocusRing reads the focus reason, so a click focuses without a ring and Tab
// shows it.
QtObject {
  property bool keyboard: true

  function keyPressed() { keyboard = true }
  function pointerMoved() { keyboard = false }

  // The pointer is at `point` in its window (a HoverHandler's
  // point.scenePosition). Whether it moved there.
  property point last: Qt.point(-1, -1)
  function pointerAt(point) {
    if (Math.abs(point.x - last.x) < 1 && Math.abs(point.y - last.y) < 1) return false
    last = Qt.point(point.x, point.y)
    pointerMoved()
    return true
  }
}
