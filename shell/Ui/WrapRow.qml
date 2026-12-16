import QtQuick
import QtQuick.Layouts
import qs.Commons

// A row of controls that wraps: one line where they fit in `available`, and
// where they don't, as many to a line as fit, in columns. It is what holds
// the trailing controls of a PageHeader and a Section, so three buttons
// under a title in a narrow window go onto two lines instead of past the
// window's edge.
//
//   WrapRow {
//     available: stacked ? page.width : 0     // 0: always one line
//     Button { text: "Restart" }
//     Button { text: "Shut down" }
//     Button { variant: "primary"; text: "Show screen" }
//   }
//
// A layout, so its children keep their `Layout.` hints: one that may fill
// (a field) gives way before anything wraps onto a line by itself. On more
// than one line the buttons fill their columns, so the lines start and end
// together instead of leaving a gap after each shorter button.
// `rowWidth` is what the controls need on one line, whether or not they
// have it: what a parent compares with its own width to decide where the
// row goes (the row's implicit width is smaller once it has wrapped).
GridLayout {
  id: root

  property real spacing: Style.spacing.controlGap
  property real available: 0

  // Each visible control's width on one line.
  readonly property var _widths: {
    var out = []
    for (var i = 0; i < children.length; i++) {
      var c = children[i]
      if (!c.visible) continue
      var w = c.implicitWidth
      if (c.Layout.preferredWidth >= 0) w = c.Layout.preferredWidth
      out.push(Math.ceil(Math.max(w, c.Layout.minimumWidth)))
    }
    return out
  }
  readonly property real rowWidth: {
    var total = 0
    for (var i = 0; i < _widths.length; i++) total += _widths[i] + (i > 0 ? spacing : 0)
    return total
  }

  readonly property bool wrapped: columns < _widths.length

  // The buttons this row made fill, to give back their own width on one line.
  property var _stretched: []
  function _stretch() {
    var i
    for (i = 0; i < _stretched.length; i++)
      if (_stretched[i]) _stretched[i].Layout.fillWidth = false
    var now = []
    for (i = 0; wrapped && i < children.length; i++) {
      var c = children[i]
      if (!(c instanceof Button) || c.Layout.fillWidth) continue
      c.Layout.fillWidth = true
      now.push(c)
    }
    _stretched = now
  }
  onWrappedChanged: _stretch()
  onChildrenChanged: if (wrapped) _stretch()

  // The most columns whose widest members fit side by side.
  columns: {
    var count = _widths.length
    if (!(available > 0) || rowWidth <= available) return Math.max(1, count)
    for (var n = count - 1; n > 1; n--) {
      var total = (n - 1) * spacing
      for (var col = 0; col < n; col++) {
        var widest = 0
        for (var i = col; i < count; i += n) widest = Math.max(widest, _widths[i])
        total += widest
      }
      if (total <= available) return n
    }
    return 1
  }
  columnSpacing: spacing
  rowSpacing: spacing
}
