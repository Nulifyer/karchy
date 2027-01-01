import Quickshell
import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// A window's list with the states of its rows (shell/Ui/RowHighlight.qml).
// Up and Down move the keyboard and the selection, n moves the keyboard
// alone, a click selects. p prints "RENDER row <number> <states>" for each row
// that shows any of selected, hovered and ring.
//
//   tools/shell-render ../tools/shell-render.d/RowStatesGallery.qml \
//     "both:0x0:click=120,50 Down"
Item {
  id: root

  property var shell: null
  property var manifest: null
  property string karchyPath: ""
  property bool opened: false
  property int selected: -1

  function open(payload) { root.opened = true; Qt.callLater(function() { list.forceActiveFocus(Qt.TabFocusReason) }) }
  function close() { root.opened = false }

  FloatingWindow {
    visible: root.opened
    implicitWidth: 320
    implicitHeight: 200
    color: Commons.Color.background

    ListView {
      id: list
      anchors.fill: parent
      anchors.margins: 20
      focus: true
      model: 4
      keyNavigationEnabled: false
      onActiveFocusChanged: InputMode.focusCame(list)
      Keys.onPressed: function(event) {
        if (event.text === "p") {
          for (var i = 0; i < count; i++) {
            var look = itemAtIndex(i).look
            var states = [look.selected ? "selected" : "", look.hovered ? "hovered" : "", look.ringed ? "ring" : ""].filter(function(s) { return s !== "" })
            if (states.length > 0) console.log("RENDER row", i + 1, states.join("+"))
          }
          return
        }
        InputMode.keyPressed()
        if (event.key === Qt.Key_Down || event.text === "n") list.currentIndex = Math.min(count - 1, list.currentIndex + 1)
        else if (event.key === Qt.Key_Up) list.currentIndex = Math.max(0, list.currentIndex - 1)
        if (event.key === Qt.Key_Down || event.key === Qt.Key_Up) root.selected = list.currentIndex
      }
      delegate: Item {
        id: row
        required property int index
        readonly property alias look: highlight
        width: list.width
        height: 40
        RowHighlight {
          id: highlight
          selected: root.selected === row.index
          hovered: hover.hovered
          cursor: list.activeFocus && list.currentIndex === row.index
          control: list
        }
        Text {
          x: Style.spacing.rowPaddingX
          anchors.verticalCenter: parent.verticalCenter
          text: "Row " + (row.index + 1) // i18n: ignore
          color: Commons.Color.foreground
          font.family: Style.font.family
          font.pixelSize: Style.font.body
        }
        HoverHandler { id: hover; onPointChanged: if (hovered) InputMode.pointerAt(point.scenePosition) }
        TapHandler {
          onTapped: {
            InputMode.pointerMoved()
            list.currentIndex = row.index
            root.selected = row.index
            list.forceActiveFocus(Qt.MouseFocusReason)
          }
        }
      }
    }
  }
}
