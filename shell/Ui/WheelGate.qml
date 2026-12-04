pragma Singleton
import QtQuick
import Quickshell
import "ScrollModel.js" as ScrollModel

// Whether a control under the pointer takes the wheel or leaves it to the
// page around it (D-322, ScrollModel.controlTakesWheel). WheelScroll marks
// every movement of a page, by wheel, touchpad or glide; a slider, spin box
// or dropdown asks before it takes a wheel event and, told no, leaves it
// unaccepted for the page's WheelScroll.
Singleton {
  // When a page last moved (ms since the epoch).
  property real lastScroll: 0

  function scrolled() {
    lastScroll = Date.now()
  }

  function controlTakes(focused) {
    return ScrollModel.controlTakesWheel(focused, Date.now() - lastScroll)
  }

  // The nearest Flickable around an item that has more to show than fits, a
  // page around a list that fits included; null when nothing around it
  // scrolls, and a control then always takes the wheel.
  function scrollingView(item) {
    for (var p = item ? item.parent : null; p; p = p.parent) {
      if (p instanceof Flickable && p.contentHeight > p.height + 1) return p
    }
    return null
  }

  function controlTakesIn(item, focused) {
    return !scrollingView(item) || controlTakes(focused)
  }
}
