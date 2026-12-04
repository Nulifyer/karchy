import QtQuick
import qs.Commons
import "ScrollModel.js" as ScrollModel

// How every list and page of the shell answers a touchpad and a mouse wheel
// (D-215). One inside each view that scrolls up and down:
//   Flickable { WheelScroll {} ... }
//   ListView { WheelScroll { line: rowHeight } ... }
//   ScrollView { id: scroll; WheelScroll { view: scroll.contentItem } ... }
// Two fingers move the content as far as they do in the browser and it glides
// on after a flick; a wheel notch moves three lines. Qt's Flickable alone moved
// a twelfth as far for the same swipe and stopped when the fingers lifted
// (ScrollModel.js has the numbers). At the end of the view the event is left
// for a view around it. Each wheel event and each glide's movement is marked
// in WheelGate, so a slider or spin box passing under the pointer leaves the
// rest of the scroll to the page (D-322).
WheelHandler {
  id: root

  // The view to scroll: the Flickable this sits in, unless named.
  property Flickable view: parent instanceof Flickable ? parent
    : parent && parent.parent instanceof Flickable ? parent.parent : null
  // The height of a line, for a wheel: a list gives its row height. Three of
  // these are the 120 px a notch moves a page in the browser.
  property real line: 40

  target: null
  acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad

  readonly property real minY: view ? view.originY - view.topMargin : 0
  readonly property real maxY: view ? Math.max(minY, view.originY + view.contentHeight + view.bottomMargin - view.height) : 0

  // The current swipe's events, for the speed at lift-off.
  property var samples: []
  // The glide after a flick: seconds since lift-off, and how far it had gone
  // at the last frame.
  property real flingVelocity: 0
  property real flingTime: 0
  property real flingMoved: 0

  // Moves the content by `delta` px (positive is back, towards the start);
  // false when it was already at that end.
  function moveBy(delta) {
    const from = view.contentY
    const to = ScrollModel.clamp(from - delta, minY, maxY)
    if (to === from) return false
    view.contentY = to
    WheelGate.scrolled()
    return true
  }

  onWheel: function(event) {
    if (!view || !view.visible) {
      event.accepted = false
      return
    }
    // Every wheel event the page gets is marked, also one at its end that it
    // leaves unaccepted: a scroll that goes on past the end isn't a pause,
    // and a slider passing under the pointer still leaves it alone.
    WheelGate.scrolled()
    const now = Date.now()
    if (event.phase === Qt.ScrollEnd) {
      const velocity = Style.reduceMotion ? 0 : ScrollModel.flingVelocity(samples, now)
      samples = []
      if (velocity !== 0) {
        flingVelocity = velocity
        flingMoved = 0
        fling.duration = ScrollModel.flingDuration(velocity) * 1000
        fling.to = fling.duration / 1000
        fling.restart()
      }
      return
    }
    const angle = event.angleDelta.y
    if (angle === 0) {
      event.accepted = false
      return
    }
    fling.stop()
    if (event.phase === Qt.NoScrollPhase) {
      // A wheel: glide to three lines on, from where the last notch was going.
      const from = step.running ? step.to : view.contentY
      const to = ScrollModel.clamp(from - ScrollModel.wheel(angle, line), minY, maxY)
      if (to === from) {
        event.accepted = false
        return
      }
      step.to = to
      step.restart()
    } else {
      step.stop()
      const delta = ScrollModel.touchpad(angle)
      if (!moveBy(delta)) {
        samples = []
        event.accepted = false
        return
      }
      const kept = samples.slice(-ScrollModel.SAMPLE_COUNT)
      kept.push({ t: now, d: delta })
      samples = kept
    }
    event.accepted = true
  }

  onFlingTimeChanged: {
    if (!fling.running) return
    const moved = ScrollModel.flingDistance(flingVelocity, flingTime)
    const delta = moved - flingMoved
    flingMoved = moved
    // The end of the view ends the glide.
    if (delta !== 0 && !moveBy(delta)) fling.stop()
  }

  property NumberAnimation fling: NumberAnimation {
    target: root
    property: "flingTime"
    from: 0
  }

  property NumberAnimation step: NumberAnimation {
    target: root.view
    property: "contentY"
    duration: Style.duration(Style.motion.fast)
    easing.type: Easing.OutCubic
  }
}
