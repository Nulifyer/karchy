import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import Karchy.Files
import "Model.js" as Model

// Disk usage's picture of a folder: a block for each item, as large as the
// room it takes on the disk, with the largest folders' own items drawn
// inside them. It shows the same items and selection as the list beside it
// (FolderView), and the pointer does the same here: a click selects an item
// of the folder, a double-click opens it, the right button opens its menu.
// The keyboard stays in the list, which also reaches the items too small
// for a block of their own. A name typed in the search box dims the blocks
// that don't match.
Item {
  id: root

  required property DiskUsage usage
  required property FolderModel model
  property string location: ""
  property string placeName: ""
  // The list takes the pointer's clicks: it keeps the cursor and the range.
  property var view: null

  readonly property real headerHeight: Style.size(22)
  readonly property var totals: { root.usage.revision; return root.usage.totals(root.location) }

  // Laid out for this size; a window being resized stretches the blocks and
  // lays them out once it rests.
  property real laidWidth: 0
  property real laidHeight: 0
  property var blocks: []
  function lay() {
    root.laidWidth = root.width
    root.laidHeight = root.height
    root.blocks = root.visible && !root.usage.measuring
      ? root.usage.blocks(root.location, map.width, map.height, Style.spacing.xxs, root.headerHeight, Style.size(26)) : []
  }
  onWidthChanged: resting.restart()
  onHeightChanged: resting.restart()
  onVisibleChanged: root.lay()
  onLocationChanged: root.lay()
  onHeaderHeightChanged: root.lay()
  Connections { target: root.usage; function onChanged() { root.lay() } }
  Timer { id: resting; interval: 60; onTriggered: root.lay() }

  // The block at a point: the innermost, as they are drawn in that order.
  function blockAt(p) {
    const x = (p.x - map.x) / map.stretchX, y = (p.y - map.y) / map.stretchY
    for (let i = root.blocks.length - 1; i >= 0; i--) {
      const b = root.blocks[i]
      if (x >= b.x && x < b.x + b.width && y >= b.y && y < b.y + b.height) return b
    }
    return null
  }
  function rowAt(p) {
    const b = root.blockAt(p)
    return b && b.top !== "" ? root.model.indexOfName(b.top) : -1
  }

  // What a block's text is on: its own tint over those of the folders around
  // it, for as many levels as the module draws.
  readonly property var grounds: {
    const folder = Style.opacity.line, file = Style.opacity.quiet, out = []
    let c = Commons.Color.background
    for (let i = 0; i < 3; i++) {
      const inner = Util.mix(Commons.Color.accent, c, folder)
      out.push({ folder: Commons.Color.secondaryText(Commons.Color.foreground, inner),
        file: Commons.Color.secondaryText(Commons.Color.foreground, Util.mix(Commons.Color.foreground, c, file)) })
      c = inner
    }
    return out
  }

  Item {
    id: map
    anchors.fill: parent
    anchors.margins: Style.spacing.md
    readonly property real stretchX: root.laidWidth > 0 ? root.width / root.laidWidth : 1
    readonly property real stretchY: root.laidHeight > 0 ? root.height / root.laidHeight : 1

    Repeater {
      model: root.blocks
      delegate: Rectangle {
        id: block
        required property var modelData
        readonly property color quietText: (root.grounds[modelData.depth] || root.grounds[2])[modelData.isDir ? "folder" : "file"]
        readonly property bool outer: modelData.depth === 0
        // Read again as rows come, go and are selected.
        readonly property int row: { root.model.count; return outer && modelData.top !== "" ? root.model.indexOfName(modelData.top) : -1 }
        readonly property bool selected: { root.model.selectedCount; root.selections; return row >= 0 && root.model.isSelected(row) }
        x: modelData.x * map.stretchX
        y: modelData.y * map.stretchY
        width: modelData.width * map.stretchX
        height: modelData.height * map.stretchY
        radius: Style.radius.control
        color: block.selected ? Style.selectedAccentFill
          : modelData.isDir ? Util.alpha(Commons.Color.accent, Style.opacity.line)
          : Util.alpha(Commons.Color.foreground, Style.opacity.quiet)
        border.width: block.selected ? Style.border.control : 0
        border.color: Commons.Color.accent
        // An item the search box leaves out of the list.
        opacity: root.model.filter !== "" && modelData.top !== "" && root.model.indexOfName(modelData.top) < 0 ? Style.opacity.dim : 1

        Rectangle {
          anchors.fill: parent
          radius: parent.radius
          visible: block.outer && block.modelData.top !== "" && root.hovered !== null && root.hovered.top === block.modelData.top
          color: Style.hoverFill
        }

        // The name, and the size beside it or, in a block with room, under it.
        Item {
          id: label
          readonly property bool under: !block.modelData.nested && block.height >= Style.size(44)
          visible: block.width >= Style.size(48) && block.height >= Style.size(18)
          anchors.fill: parent
          anchors.leftMargin: Style.spacing.md
          anchors.rightMargin: Style.spacing.md
          anchors.topMargin: label.under ? Style.spacing.sm : 0
          readonly property real line: label.under ? nameText.implicitHeight : Math.min(root.headerHeight, block.height)
          Text {
            id: nameText
            width: label.under || !sizeText.visible ? parent.width : parent.width - sizeText.implicitWidth - Style.spacing.md
            height: label.line
            verticalAlignment: Text.AlignVCenter
            textFormat: Text.PlainText
            text: block.modelData.more > 0 ? Model.moreText(block.modelData.more) : block.modelData.name
            color: block.modelData.more > 0 ? block.quietText : Commons.Color.foreground
            font.family: Style.font.family
            font.pixelSize: Style.font.bodySmall
            font.bold: block.outer && block.modelData.nested
            elide: Text.ElideMiddle
          }
          Text {
            id: sizeText
            // In full or not at all: hovering says it.
            visible: label.width >= implicitWidth + (label.under ? 0 : Style.size(64))
            x: label.under ? 0 : parent.width - width
            y: label.under ? label.line : 0
            width: label.under ? parent.width : implicitWidth
            height: label.line
            verticalAlignment: Text.AlignVCenter
            textFormat: Text.PlainText
            text: Model.sizeText(false, block.modelData.bytes)
            color: block.quietText
            font.family: Style.font.family
            font.pixelSize: Style.font.bodySmall
            font.features: { "tnum": 1 }
          }
        }
      }
    }
  }

  // Counts up with every change of the selection, the same number of items
  // or not.
  property int selections: 0
  Connections { target: root.model; function onSelectionChanged() { root.selections++ } }

  property var hovered: null
  HoverHandler {
    id: hover
    onPointChanged: {
      root.hovered = hovered ? root.blockAt(point.position) : null
      if (hovered) InputMode.pointerAt(point.scenePosition)
    }
    onHoveredChanged: if (!hovered) root.hovered = null
  }
  onBlocksChanged: root.hovered = hover.hovered ? root.blockAt(hover.point.position) : null

  Item {
    x: hover.point.position.x
    y: hover.point.position.y
    PanelToolTip {
      visible: root.hovered !== null
      text: root.hovered ? Model.usageTip(root.hovered, root.totals.bytes, root.placeName) : ""
    }
  }

  TapHandler {
    acceptedButtons: Qt.LeftButton
    gesturePolicy: TapHandler.ReleaseWithinBounds
    onSingleTapped: function(eventPoint) {
      const row = root.rowAt(eventPoint.position)
      if (row < 0) { root.model.clearSelection(); root.view.forceActiveFocus(Qt.MouseFocusReason); return }
      root.view.pick(row, point.modifiers)
      root.view.setCurrent(row, "")
    }
    onDoubleTapped: function(eventPoint) {
      const row = root.rowAt(eventPoint.position)
      if (row < 0) return
      root.view.pick(row, 0)
      root.view.activated(row)
    }
  }
  TapHandler {
    acceptedButtons: Qt.RightButton
    gesturePolicy: TapHandler.ReleaseWithinBounds
    onTapped: function(eventPoint) {
      root.view.menuAt(root.rowAt(eventPoint.position), root, eventPoint.position.x, eventPoint.position.y)
    }
  }

  EmptyState {
    anchors.centerIn: parent
    width: Math.min(parent.width - Style.spacing.panelPadding * 2, Style.spacing.dialogWidth)
    centered: true
    visible: root.usage.measuring || root.totals.bytes === 0
    busy: root.usage.measuring
    iconName: "disk"
    title: root.usage.measuring ? Commons.I18n.t("files.usageMeasuring").arg(root.placeName) : Commons.I18n.t("files.usageNone")
    body: root.usage.measuring && root.usage.measuredFiles > 0 ? Model.measuredText(root.usage.measuredFiles, root.usage.measuredBytes) : ""
  }

  // The list says each item and its size; the picture says what it is.
  Accessible.role: Accessible.Graphic
  Accessible.name: Commons.I18n.t("files.usage")
}
