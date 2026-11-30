pragma Singleton
import QtQuick

// When a popup of a window last closed: a dropdown's list, an (i) tip, a
// page's explanation, the narrow page list. A window that closes on Escape
// asks `justClosed()` first, so the Escape that closed the popup, held a
// moment too long or repeated by the keyboard, doesn't also close the window
// under it: Escape closes a popup first, and only another one the window.
QtObject {
  property real closedAt: 0

  function closed() { closedAt = Date.now() }
  function justClosed() { return Date.now() - closedAt < 500 }
}
