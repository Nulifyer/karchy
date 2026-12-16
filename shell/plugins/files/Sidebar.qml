import QtQuick
import QtQuick.Controls as Controls
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import Karchy.Files

// The navigation pane, as Explorer's: Home, the pinned folders, Drives with
// each drive under it, the network locations, the Trash. Rows are
//   { kind: "heading", label } or
//   { label, icon, location, indent, place, pin }
// One Tab stop; Up and Down (or j and k) move, Enter opens. A pinned folder,
// a drive and the Trash take dropped files.
FocusScope {
  id: root

  property var rows: []
  property string current: ""
  property int cursor: -1

  signal chosen(var row)
  signal menuRequested(var row, Item item, real x, real y)
  // What dropping files on a place would do ("" when it can't take them).
  property var dropTest: function(locations, target, modifiers) { return "" }
  signal dropRequested(var locations, string target, int action)

  readonly property var usable: rows.map(function(r, i) { return r.kind === "heading" ? -1 : i }).filter(function(i) { return i >= 0 })

  function move(step) {
    const at = root.usable.indexOf(root.cursor)
    const next = at < 0 ? (step > 0 ? 0 : root.usable.length - 1) : Math.max(0, Math.min(root.usable.length - 1, at + step))
    root.cursor = root.usable[next]
    flick.reveal(root.cursor)
  }

  onActiveFocusChanged: if (activeFocus && cursor < 0) {
    for (let i = 0; i < rows.length; i++) if (rows[i].location === current) { cursor = i; break }
    if (cursor < 0 && usable.length) cursor = usable[0]
  }

  Keys.onPressed: function(event) {
    InputMode.keyPressed()
    if (event.key === Qt.Key_Down || event.text === "j") { root.move(1); event.accepted = true }
    else if (event.key === Qt.Key_Up || event.text === "k") { root.move(-1); event.accepted = true }
    else if (event.key === Qt.Key_Home) { root.cursor = root.usable[0]; event.accepted = true }
    else if (event.key === Qt.Key_End) { root.cursor = root.usable[root.usable.length - 1]; event.accepted = true }
    else if ((event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) && root.cursor >= 0) {
      root.chosen(root.rows[root.cursor]); event.accepted = true
    } else if (Util.opensMenu(event) && root.cursor >= 0) {
      flick.reveal(root.cursor)
      const item = repeater.itemAt(root.cursor)
      if (item) root.menuRequested(root.rows[root.cursor], item, Style.size(40), item.height)
      event.accepted = true
    }
  }

  Flickable {
    id: flick
    WheelScroll {}
    anchors.fill: parent
    clip: true
    contentHeight: column.implicitHeight
    boundsBehavior: Flickable.StopAtBounds
    Controls.ScrollBar.vertical: ListScrollBar {}

    function reveal(i) {
      const item = repeater.itemAt(i)
      if (!item) return
      if (item.y < contentY) contentY = item.y
      else if (item.y + item.height > contentY + height) contentY = item.y + item.height - height
    }

    Column {
      id: column
      width: flick.width
      Repeater {
        id: repeater
        model: root.rows
        delegate: Item {
          id: row
          required property var modelData
          required property int index
          readonly property bool heading: modelData.kind === "heading"
          readonly property bool here: !heading && modelData.location === root.current
          readonly property bool hasCursor: root.activeFocus && root.cursor === index
          width: column.width
          // A heading with no words is a gap between groups.
          height: heading ? (modelData.label ? Style.size(30) : Style.spacing.lg) : Style.spacing.popupRowHeight

          Text {
            visible: row.heading
            anchors.bottom: parent.bottom
            anchors.bottomMargin: Style.spacing.sm
            x: Style.spacing.lg
            textFormat: Text.PlainText
            text: row.modelData.label || ""
            color: Commons.Color.textSecondary
            font.family: Style.font.family
            font.pixelSize: Style.font.caption
            font.bold: true
            font.capitalization: Font.AllUppercase
            font.letterSpacing: Style.font.labelSpacing
          }

          Rectangle {
            visible: !row.heading
            anchors.fill: parent
            radius: Style.radius.control
            color: row.here ? Style.selectedFill
              : hover.hovered ? Style.hoverFill : "transparent"
            FocusRing { shown: row.hasCursor; control: root; keyboardOnly: true }
            DropMark { anchors.fill: parent; visible: drop.marked }
          }
          Row {
            visible: !row.heading
            anchors.verticalCenter: parent.verticalCenter
            x: Style.spacing.lg + (row.modelData.indent ? Style.spacing.xxl : 0)
            width: parent.width - x - Style.spacing.lg
            spacing: Style.spacing.lg
            Text {
              anchors.verticalCenter: parent.verticalCenter
              width: Style.font.iconLarge
              horizontalAlignment: Text.AlignHCenter
              textFormat: Text.PlainText
              text: row.modelData.icon ? Icons.glyph(row.modelData.icon) : ""
              color: row.modelData.icon === "files.folder" ? Commons.Color.accent : Commons.Color.foreground
              font.family: Icons.family
              font.pixelSize: Style.font.icon
            }
            Text {
              anchors.verticalCenter: parent.verticalCenter
              width: parent.width - Style.font.iconLarge - Style.spacing.lg - (busy.visible ? busy.width + Style.spacing.lg : 0)
              textFormat: Text.PlainText
              text: row.modelData.label || ""
              color: Commons.Color.foreground
              font.family: Style.font.family
              font.pixelSize: Style.font.body
              font.bold: row.here
              elide: Text.ElideRight
            }
            Spinner {
              id: busy
              anchors.verticalCenter: parent.verticalCenter
              visible: row.modelData.busy === true
              running: visible
              size: Style.font.iconSmall
            }
          }

          HoverHandler { id: hover; enabled: !row.heading; onPointChanged: if (hovered) InputMode.pointerAt(point.scenePosition) }
          TapHandler {
            enabled: !row.heading
            onTapped: { root.cursor = row.index; root.forceActiveFocus(Qt.MouseFocusReason); root.chosen(row.modelData) }
          }
          TapHandler {
            enabled: !row.heading
            acceptedButtons: Qt.RightButton
            onTapped: function(p) { root.cursor = row.index; root.menuRequested(row.modelData, row, p.position.x, p.position.y) }
          }
          DropTarget {
            id: drop
            anchors.fill: parent
            enabled: !row.heading && !!row.modelData.location && row.modelData.location !== "drives"
            location: row.modelData.location || ""
            test: root.dropTest
            onFilesDropped: function(locations, modifiers) { root.dropRequested(locations, row.modelData.location, modifiers) }
          }
          Accessible.role: row.heading ? Accessible.StaticText : Accessible.ListItem
          Accessible.name: row.modelData.label || ""
        }
      }
    }
  }
}
