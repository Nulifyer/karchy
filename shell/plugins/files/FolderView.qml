import QtQuick
import QtQuick.Controls as Controls
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import Karchy.Files
import "Model.js" as Model

// A folder's files: Details (a list with Name, Date modified, Type and Size,
// sortable by its headers) or Icons (a grid with thumbnails). One Tab stop;
// the keyboard and the pointer select as in Explorer:
//   arrows, Home, End, PageUp/Down   move (Shift extends, Ctrl moves alone)
//   Space                            select (Ctrl+Space toggles)
//   Enter, double-click              open
//   letters                          go to the next name that starts so
//   click, Ctrl+click, Shift+click   select one, toggle one, select a range
//   drag a file                      to a folder here, the sidebar or another app:
//                                    by its icon or name, or anywhere on it once
//                                    it is selected
//   drag from anywhere else          select what the box covers; Shift adds to
//                                    the selection, Ctrl turns each one over,
//                                    Escape puts it back
// A drag held at the top or bottom edge scrolls.
// Selection lives in the model, by name, so it survives sorting and files
// coming and going.
FocusScope {
  id: root

  required property FolderModel model
  property string layout: "details"
  property double nowMs: Date.now()
  // The file being renamed (its key, so a row added above it while typing
  // doesn't move the rename to another file), its row, -1 when none, and
  // what went wrong with the name.
  property string renameKey: ""
  readonly property int renaming: root.renameKey === "" ? -1 : (root.model.count, root.model.indexOfName(root.renameKey))
  onRenamingChanged: {
    if (root.renaming < 0 && root.renameKey !== "") root.renameKey = ""
    root.placeRename()
    // The list makes a moved row's item when it next lays out: look again.
    renamePlacer.restart()
  }
  onLayoutChanged: renamePlacer.restart()
  // The row's item the rename field sits on; the name selected only when a
  // rename starts, not when its row moves.
  property Item renameHost: null
  property bool renameFresh: false
  function placeRename() {
    root.renameHost = root.renaming >= 0 ? root.view.itemAtIndex(root.renaming) : null
  }
  Timer { id: renamePlacer; interval: 30; onTriggered: root.placeRename() }
  property string renameError: ""
  readonly property int current: view.currentIndex
  readonly property var view: layout === "icons" ? grid : list
  readonly property bool trash: model.isTrash
  // Search results: each with the folder it is in.
  readonly property bool searching: model.search !== ""
  readonly property bool placeColumn: trash || searching
  // Columns that fit: Type goes first, then the date.
  readonly property bool showType: width >= Style.size(640)
  readonly property bool showDate: width >= Style.size(460)
  readonly property real dateWidth: Style.size(trash ? 150 : 140)
  readonly property real typeWidth: Style.size(150)
  readonly property real sizeWidth: Style.size(80)
  readonly property real rowHeight: Style.size(26)
  readonly property real gutter: Style.spacing.lg
  readonly property real originWidth: placeColumn ? Math.round(width * 0.3) : 0
  readonly property real nameWidth: width - originWidth - (showDate ? dateWidth : 0)
    - (showType && !trash ? typeWidth : 0) - sizeWidth

  signal activated(int row)
  signal menuRequested(int row, Item item, real x, real y)
  // What dropping files on a folder would do, "move" or "copy", or "" when
  // it can't take them: the window's to say.
  property var dropTest: function(locations, target, modifiers) { return "" }
  // Files dropped on `target` (a folder's location): what to do with them.
  signal dropRequested(var locations, string target, int action)
  signal renameCommitted(int row, string name)
  signal renameCanceled()

  // The keyboard's ring stays out of a drag, where it would look like the
  // folder the files would land in.
  readonly property bool ringed: root.activeFocus && root.renaming < 0
    && !root.banding && !fileDrag.dragging && !dropArea.containsDrag

  property int anchorRow: -1
  property string typed: ""

  function setCurrent(i, how) {
    const n = root.model.count
    if (n === 0) return
    i = Math.max(0, Math.min(n - 1, i))
    list.currentIndex = i
    grid.currentIndex = i
    root.view.positionViewAtIndex(i, ListView.Contain)
    if (how === "move") { root.model.selectOnly(i); root.anchorRow = i }
    else if (how === "extend") root.model.selectRange(root.anchorRow < 0 ? i : root.anchorRow, i, false)
  }

  function revealName(name, select) {
    const i = root.model.indexOfName(name)
    if (i < 0) return false
    root.setCurrent(i, select ? "move" : "")
    return true
  }

  // Click, Ctrl+click and Shift+click.
  function pick(i, modifiers) {
    if (modifiers & Qt.ShiftModifier) root.model.selectRange(root.anchorRow < 0 ? i : root.anchorRow, i, (modifiers & Qt.ControlModifier) !== 0)
    else if (modifiers & Qt.ControlModifier) { root.model.toggle(i); root.anchorRow = i }
    else { root.model.selectOnly(i); root.anchorRow = i }
    list.currentIndex = i
    grid.currentIndex = i
    root.forceActiveFocus(Qt.MouseFocusReason)
  }

  // The pointer's right button selects what it is on, unless that is already
  // part of the selection.
  function menuAt(i, item, x, y) {
    if (i >= 0 && !root.model.isSelected(i)) { root.model.selectOnly(i); root.anchorRow = i }
    if (i >= 0) { list.currentIndex = i; grid.currentIndex = i }
    if (i < 0) root.model.clearSelection()
    root.forceActiveFocus(Qt.MouseFocusReason)
    root.menuRequested(i, item, x, y)
  }

  function step(rows, cols) { return rows * (root.layout === "icons" ? grid.columns : 1) + cols }

  Keys.onPressed: function(event) {
    if (root.renaming >= 0) return
    if (event.key === Qt.Key_Escape && root.banding) { root.cancelBand(); event.accepted = true; return }
    // The Escape that ends a drag comes here too; the selection stays.
    if (event.key === Qt.Key_Escape && fileDrag.dragging) { event.accepted = true; return }
    InputMode.keyPressed()
    const shift = event.modifiers & Qt.ShiftModifier, ctrl = event.modifiers & Qt.ControlModifier
    const how = shift ? "extend" : ctrl ? "" : "move"
    const cur = Math.max(0, root.current)
    const page = Math.max(1, Math.floor(root.view.height / (root.layout === "icons" ? grid.cellHeight : root.rowHeight)) - 1)
    let target = -1
    switch (event.key) {
      case Qt.Key_Down: target = root.current < 0 ? 0 : cur + root.step(1, 0); break
      case Qt.Key_Up: target = root.current < 0 ? 0 : cur - root.step(1, 0); break
      case Qt.Key_Right: if (root.layout === "icons") target = cur + 1; break
      case Qt.Key_Left: if (root.layout === "icons") target = cur - 1; break
      case Qt.Key_PageDown: target = cur + root.step(page, 0); break
      case Qt.Key_PageUp: target = cur - root.step(page, 0); break
      case Qt.Key_Home: target = 0; break
      case Qt.Key_End: target = root.model.count - 1; break
    }
    if (target >= 0 || (target < 0 && [Qt.Key_Up, Qt.Key_PageUp, Qt.Key_Left].indexOf(event.key) !== -1 && root.model.count > 0)) {
      root.setCurrent(Math.max(0, target), how)
      event.accepted = true
      return
    }
    if (event.key === Qt.Key_Space && root.current >= 0 && root.typed === "") {
      if (ctrl) root.model.toggle(root.current)
      else { root.model.select(root.current, true); root.anchorRow = root.current }
      event.accepted = true
      return
    }
    if ((event.key === Qt.Key_Return || event.key === Qt.Key_Enter) && root.current >= 0) {
      root.activated(root.current)
      event.accepted = true
      return
    }
    if (Util.opensMenu(event)) {
      const item = root.view.itemAtIndex(Math.max(0, root.current))
      root.menuAt(root.current, item || root, Style.size(40), root.rowHeight)
      event.accepted = true
      return
    }
    // Type to go to a name: letters within a second of each other add up.
    if (!ctrl && event.text.length === 1 && event.text.charCodeAt(0) > 32 && event.text !== "\u007f") {
      root.typed += event.text
      typedReset.restart()
      const from = root.typed.length === 1 ? root.current + 1 : Math.max(0, root.current)
      const i = root.model.findPrefix(root.typed, from)
      if (i >= 0) root.setCurrent(i, "move")
      event.accepted = true
    }
  }
  Timer { id: typedReset; interval: 1000; onTriggered: root.typed = "" }

  // ------------------------------------------------------------ Details

  // The column headers: each sorts by itself; again reverses.
  Row {
    id: header
    visible: root.layout === "details"
    x: 0
    width: parent.width
    height: visible ? Style.size(28) : 0
    z: 2

    component HeaderCell: Item {
      id: cell
      property string label: ""
      property string key: ""
      property bool alignRight: false
      readonly property bool active: root.model.sortKey === key
      height: header.height
      Rectangle {
        anchors.fill: parent
        color: cellHover.hovered ? Style.hoverFill : "transparent"
      }
      Row {
        anchors.verticalCenter: parent.verticalCenter
        anchors.left: cell.alignRight ? undefined : parent.left
        anchors.right: cell.alignRight ? parent.right : undefined
        anchors.leftMargin: root.gutter
        anchors.rightMargin: root.gutter
        spacing: Style.spacing.sm
        layoutDirection: cell.alignRight ? Qt.RightToLeft : Qt.LeftToRight
        Text {
          anchors.verticalCenter: parent.verticalCenter
          textFormat: Text.PlainText
          text: cell.label
          color: cell.active ? Commons.Color.foreground : Commons.Color.textSecondary
          font.family: Style.font.family
          font.pixelSize: Style.font.bodySmall
          font.bold: cell.active
        }
        // Which way it sorts.
        Text {
          visible: cell.active
          anchors.verticalCenter: parent.verticalCenter
          textFormat: Text.PlainText
          text: Icons.glyph(root.model.sortDescending ? "ui.arrow.down" : "ui.arrow.up")
          color: Commons.Color.foreground
          font.family: Icons.family
          font.pixelSize: Style.font.iconSmall
        }
      }
      HoverHandler { id: cellHover; cursorShape: Qt.PointingHandCursor }
      TapHandler {
        onTapped: {
          if (cell.active) root.model.sortDescending = !root.model.sortDescending
          else { root.model.sortKey = cell.key; root.model.sortDescending = cell.key === "modified" || cell.key === "deleted" || cell.key === "size" }
        }
      }
      Accessible.role: Accessible.ColumnHeader
      Accessible.name: Commons.I18n.t("files.sortByName").arg(cell.label)
    }

    HeaderCell { label: Commons.I18n.t("files.colName"); key: "name"; width: root.nameWidth }
    HeaderCell { visible: root.placeColumn; label: root.trash ? Commons.I18n.t("files.colOrigin") : Commons.I18n.t("files.folder"); key: root.trash ? "origin" : "folder"; width: root.originWidth }
    HeaderCell { visible: root.showDate; label: root.trash ? Commons.I18n.t("files.colDeleted") : Commons.I18n.t("files.colModified"); key: root.trash ? "deleted" : "modified"; width: root.dateWidth }
    HeaderCell { visible: root.showType && !root.trash; label: Commons.I18n.t("files.colType"); key: "type"; width: root.typeWidth }
    HeaderCell { label: Commons.I18n.t("files.colSize"); key: "size"; width: root.sizeWidth; alignRight: true }
  }
  Rectangle {
    visible: header.visible
    anchors.top: header.bottom
    width: parent.width
    height: Style.spacing.hairline
    color: Util.alpha(Commons.Color.foreground, Style.opacity.quiet)
  }

  ListView {
    id: list
    visible: root.layout === "details"
    anchors.fill: parent
    anchors.topMargin: header.height + Style.spacing.hairline
    clip: true
    model: root.layout === "details" ? root.model : null
    reuseItems: true
    interactive: false
    boundsBehavior: Flickable.StopAtBounds
    currentIndex: -1
    highlightFollowsCurrentItem: false
    keyNavigationEnabled: false
    cacheBuffer: Style.size(400)
    Controls.ScrollBar.vertical: ListScrollBar {}
    footer: Item { width: list.width; height: root.rowHeight }

    delegate: Item {
      id: row
      // Above the items after it, so the rename's error under it isn't
      // painted over.
      z: root.renameHost === row ? 1 : 0
      required property int index
      required property string name
      required property string path
      required property string location
      required property string kind
      required property string typeName
      required property bool isDir
      required property bool selected
      required property bool hidden
      required property double size
      required property bool sized
      required property double modified
      required property string origPath
      required property double deleted
      required property string folder
      width: list.width
      height: root.rowHeight
      opacity: row.hidden ? 0.65 : 1
      readonly property bool isCurrent: list.currentIndex === row.index
      readonly property bool cut: FileOps.clipboardIsCut && FileOps.clipboardLocations.indexOf(row.location) !== -1

      Rectangle {
        anchors.fill: parent
        anchors.leftMargin: Style.spacing.xs
        anchors.rightMargin: Style.spacing.xs
        radius: Style.radius.control
        color: row.selected ? Style.selectedAccentFill
          : rowHover.hovered ? Style.hoverFill : "transparent"
        FocusRing { shown: row.isCurrent && root.ringed; control: root; keyboardOnly: true }
        DropMark { anchors.fill: parent; visible: root.dropRow === row.index }
      }

      FileIcon {
        id: icon
        x: root.gutter
        anchors.verticalCenter: parent.verticalCenter
        size: Style.font.iconLarge
        kind: row.kind
        opacity: row.cut ? 0.5 : 1
      }
      Text {
        id: nameText
        visible: root.renaming !== row.index
        anchors.left: icon.right
        anchors.leftMargin: Style.spacing.lg
        anchors.verticalCenter: parent.verticalCenter
        width: root.nameWidth - x - root.gutter
        textFormat: Text.PlainText
        text: row.name
        color: Commons.Color.foreground
        font.family: Style.font.family
        font.pixelSize: Style.font.body
        elide: Text.ElideMiddle
      }
      Text {
        visible: root.placeColumn
        x: root.nameWidth + root.gutter
        width: root.originWidth - root.gutter * 2
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        // In the Trash, an entry whose record names no valid place has none.
        text: root.trash ? (row.origPath ? Model.pathText(row.origPath.slice(0, row.origPath.lastIndexOf("/")) || "/", FileOps.home) : "")
          : Model.pathText(Model.resultFolder(root.model.location, row.folder), FileOps.home)
        color: Commons.Color.textSecondary
        font.family: Style.font.family
        font.pixelSize: Style.font.bodySmall
        elide: Text.ElideMiddle
      }
      Text {
        visible: root.showDate
        x: row.width - root.sizeWidth - (root.showType && !root.trash ? root.typeWidth : 0) - root.dateWidth + root.gutter
        width: root.dateWidth - root.gutter * 2
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: Model.dateText(root.trash ? row.deleted : row.modified, root.nowMs, I18n.shortDate)
        color: Commons.Color.textSecondary
        font.family: Style.font.family
        font.pixelSize: Style.font.bodySmall
        font.features: { "tnum": 1 }
        elide: Text.ElideRight
      }
      Text {
        visible: root.showType && !root.trash
        x: row.width - root.sizeWidth - root.typeWidth + root.gutter
        width: root.typeWidth - root.gutter * 2
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: row.typeName
        color: Commons.Color.textSecondary
        font.family: Style.font.family
        font.pixelSize: Style.font.bodySmall
        elide: Text.ElideRight
      }
      Text {
        anchors.right: parent.right
        anchors.rightMargin: root.gutter
        width: root.sizeWidth - root.gutter * 2
        horizontalAlignment: Text.AlignRight
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: Model.sizeText(!row.sized, row.size)
        color: Commons.Color.textSecondary
        font.family: Style.font.family
        font.pixelSize: Style.font.bodySmall
        font.features: { "tnum": 1 }
      }

      HoverHandler { id: rowHover; onPointChanged: if (hovered) InputMode.pointerAt(point.scenePosition) }
      TapHandler {
        acceptedButtons: Qt.LeftButton
        gesturePolicy: TapHandler.ReleaseWithinBounds
        onSingleTapped: function(eventPoint, button) { root.pick(row.index, point.modifiers) }
        onDoubleTapped: { root.pick(row.index, 0); root.activated(row.index) }
      }
      TapHandler {
        acceptedButtons: Qt.RightButton
        gesturePolicy: TapHandler.ReleaseWithinBounds
        onTapped: function(eventPoint) { root.menuAt(row.index, row, eventPoint.position.x, eventPoint.position.y) }
      }
      // What a drag takes the file by; the rest of an unselected row is
      // empty space, where a selection box starts, as in Explorer.
      readonly property Item grip: Item {
        parent: row
        width: row.selected ? parent.width : nameText.x + nameText.contentWidth + Style.spacing.lg
        height: parent.height
        DragHandler {
          target: null
          acceptedButtons: Qt.LeftButton
          enabled: root.renaming !== row.index && !fileDrag.dragging
          onActiveChanged: if (active) root.dragFrom(row.index); else fileDrag.letGo()
        }
      }
    }
  }

  // ------------------------------------------------------------ Icons

  GridView {
    id: grid
    visible: root.layout === "icons"
    anchors.fill: parent
    anchors.leftMargin: Style.spacing.md
    anchors.topMargin: Style.spacing.md
    clip: true
    model: root.layout === "icons" ? root.model : null
    reuseItems: true
    interactive: false
    boundsBehavior: Flickable.StopAtBounds
    currentIndex: -1
    highlightFollowsCurrentItem: false
    keyNavigationEnabled: false
    cacheBuffer: Style.size(400)
    readonly property int columns: Math.max(1, Math.floor(width / cellWidth))
    cellWidth: Style.size(104)
    cellHeight: Style.size(104)
    Controls.ScrollBar.vertical: ListScrollBar {}

    delegate: Item {
      id: cell
      // Above the items after it, so the rename's error under it isn't
      // painted over.
      z: root.renameHost === cell ? 1 : 0
      required property int index
      required property string name
      required property string path
      required property string location
      required property string kind
      required property bool isDir
      required property bool selected
      required property bool hidden
      required property double modified
      width: grid.cellWidth
      height: grid.cellHeight
      opacity: cell.hidden ? 0.65 : 1
      readonly property bool isCurrent: grid.currentIndex === cell.index
      readonly property bool cut: FileOps.clipboardIsCut && FileOps.clipboardLocations.indexOf(cell.location) !== -1

      Rectangle {
        anchors.fill: parent
        anchors.margins: Style.spacing.xs
        radius: Style.radius.control
        color: cell.selected ? Style.selectedAccentFill
          : cellHover.hovered ? Style.hoverFill : "transparent"
        FocusRing { shown: cell.isCurrent && root.ringed; control: root; keyboardOnly: true }
        DropMark { anchors.fill: parent; visible: root.dropRow === cell.index }
      }
      FileIcon {
        anchors.horizontalCenter: parent.horizontalCenter
        y: Style.spacing.lg
        size: Style.size(52)
        kind: cell.kind
        path: cell.path
        modified: cell.modified
        thumbnail: true
        opacity: cell.cut ? 0.5 : 1
      }
      Text {
        id: cellName
        visible: root.renaming !== cell.index
        anchors.horizontalCenter: parent.horizontalCenter
        y: Style.spacing.lg + Style.size(52) + Style.spacing.md
        width: parent.width - Style.spacing.lg * 2
        horizontalAlignment: Text.AlignHCenter
        textFormat: Text.PlainText
        text: cell.name
        wrapMode: Text.Wrap
        maximumLineCount: 2
        elide: Text.ElideRight
        color: Commons.Color.foreground
        font.family: Style.font.family
        font.pixelSize: Style.font.bodySmall
      }
      HoverHandler { id: cellHover; onPointChanged: if (hovered) InputMode.pointerAt(point.scenePosition) }
      TapHandler {
        acceptedButtons: Qt.LeftButton
        gesturePolicy: TapHandler.ReleaseWithinBounds
        onSingleTapped: root.pick(cell.index, point.modifiers)
        onDoubleTapped: { root.pick(cell.index, 0); root.activated(cell.index) }
      }
      TapHandler {
        acceptedButtons: Qt.RightButton
        gesturePolicy: TapHandler.ReleaseWithinBounds
        onTapped: function(eventPoint) { root.menuAt(cell.index, cell, eventPoint.position.x, eventPoint.position.y) }
      }
      // What a drag takes the file by, as in Details.
      readonly property Item grip: Item {
        parent: cell
        readonly property real span: cell.selected ? parent.width : Math.max(Style.size(52), cellName.contentWidth) + Style.spacing.md * 2
        x: (parent.width - width) / 2
        y: cell.selected ? 0 : Style.spacing.lg
        width: Math.min(parent.width, span)
        height: cell.selected ? parent.height : cellName.y + cellName.contentHeight - y
        DragHandler {
          target: null
          acceptedButtons: Qt.LeftButton
          enabled: root.renaming !== cell.index && !fileDrag.dragging
          onActiveChanged: if (active) root.dragFrom(cell.index); else fileDrag.letGo()
        }
      }
    }
  }

  // ------------------------------------------------------------ Background

  // Under the rows: a click on nothing clears the selection, the right button
  // opens the folder's menu, a drag draws a box that selects, and the wheel
  // scrolls (the views themselves don't take the mouse: a file manager's
  // drag moves files, not the list).
  Item {
    id: background
    anchors.fill: root.view
    z: -1
    TapHandler {
      acceptedButtons: Qt.LeftButton
      onTapped: function(eventPoint) {
        if (root.fileAt(eventPoint.position) >= 0) return
        root.model.clearSelection()
        root.forceActiveFocus(Qt.MouseFocusReason)
      }
    }
    TapHandler {
      acceptedButtons: Qt.RightButton
      onTapped: function(eventPoint) {
        if (root.fileAt(eventPoint.position) >= 0) return
        root.menuAt(-1, background, eventPoint.position.x, eventPoint.position.y)
      }
    }
    DragHandler {
      id: band
      target: null
      acceptedButtons: Qt.LeftButton
      enabled: !fileDrag.dragging
      onActiveChanged: if (active) root.beginBand(centroid.pressPosition, centroid.position, centroid.modifiers); else root.endBand()
      onCentroidChanged: if (active) root.moveBand(centroid.position)
    }
  }

  FileDrag { id: fileDrag; folder: root.model }

  function dragFrom(i) {
    list.currentIndex = i
    grid.currentIndex = i
    root.forceActiveFocus(Qt.MouseFocusReason)
    fileDrag.start(i)
    root.anchorRow = i
  }

  // ------------------------------------------------------------ The box

  // Its two corners are places in the content, so what it covers stays
  // covered as the list scrolls under it.
  property bool banding: false
  property point bandFrom: Qt.point(0, 0)
  property point bandTo: Qt.point(0, 0)
  property int bandRow: -1

  function inContent(p) { return Qt.point(p.x, p.y + root.view.contentY - root.view.originY) }

  function beginBand(from, to, modifiers) {
    if (root.renaming >= 0 || root.gripAt(from)) return
    root.forceActiveFocus(Qt.MouseFocusReason)
    root.model.bandBegin(modifiers & Qt.ControlModifier ? FolderModel.BandToggle
      : modifiers & Qt.ShiftModifier ? FolderModel.BandAdd : FolderModel.BandReplace)
    root.bandFrom = root.inContent(from)
    root.bandRow = -1
    root.edgeArmed = false
    root.banding = true
    root.moveBand(to)
  }

  function moveBand(p) {
    if (!root.banding) return
    root.pointAt(p)
    root.coverBand()
  }

  function coverBand() {
    // The pointer may be anywhere; the box ends where the files do.
    const at = root.inContent(root.pointer)
    root.bandTo = at
    const details = root.layout === "details"
    const columns = details ? 1 : grid.columns
    const cells = Model.bandCells(root.bandFrom, at, details ? root.view.width : grid.cellWidth,
      details ? root.rowHeight : grid.cellHeight, details ? 0 : Style.spacing.md)
    if (!cells) { root.model.bandSelect(0, -1, 0, -1, columns); return }
    root.model.bandSelect(cells.firstRow, cells.lastRow, cells.firstColumn, cells.lastColumn, columns)
    const r = at.y < root.bandFrom.y ? Math.max(0, cells.firstRow) : cells.lastRow
    const c = details ? 0 : Math.max(0, Math.min(columns - 1, at.x < root.bandFrom.x ? cells.firstColumn : cells.lastColumn))
    root.bandRow = Math.min(root.model.count - 1, r * columns + c)
  }

  // The keyboard goes on from the last file covered.
  function endBand() {
    if (!root.banding) return
    root.banding = false
    if (root.model.selectedCount === 0 || root.bandRow < 0) return
    list.currentIndex = root.bandRow
    grid.currentIndex = root.bandRow
    root.anchorRow = root.bandRow
  }

  function cancelBand() {
    root.banding = false
    root.model.bandCancel()
  }

  Item {
    anchors.fill: root.view
    clip: true
    visible: root.banding
    z: 3
    Rectangle {
      readonly property real scrolled: root.view.contentY - root.view.originY
      x: Math.min(root.bandFrom.x, root.bandTo.x)
      y: Math.min(root.bandFrom.y, root.bandTo.y) - scrolled
      width: Math.abs(root.bandTo.x - root.bandFrom.x)
      height: Math.abs(root.bandTo.y - root.bandFrom.y)
      color: Util.alpha(Commons.Color.accent, Style.opacity.soft)
      border.color: Util.alpha(Commons.Color.accent, Style.opacity.edge)
      border.width: Style.spacing.hairline
    }
  }

  // ------------------------------------------------------------ The edges

  // Where the pointer is in the view during a box or a drop. The view scrolls
  // while it is held at the top or bottom, once it has been away from there:
  // a drag that starts on the top row doesn't set off at once.
  property point pointer: Qt.point(0, 0)
  property bool edgeArmed: false
  readonly property real edgeSpeed: (root.banding || dropArea.containsDrag) && root.edgeArmed
    ? Model.edgeSpeed(root.pointer.y, root.view.height, root.rowHeight) : 0

  function pointAt(p) {
    root.pointer = Qt.point(p.x, p.y)
    if (Model.edgeSpeed(p.y, root.view.height, root.rowHeight) === 0 || p.y < 0 || p.y > root.view.height) root.edgeArmed = true
  }

  FrameAnimation {
    running: root.edgeSpeed !== 0
    onTriggered: wheel.moveBy(-root.edgeSpeed * Math.min(frameTime, 0.05))
  }

  Connections {
    target: root.view
    function onContentYChanged() {
      if (root.banding) root.coverBand()
      else if (dropArea.containsDrag) dropArea.find()
    }
  }

  // The file under a point of the view, or -1.
  function fileAt(p) {
    const v = root.view
    return v.indexAt(p.x + v.contentX, p.y + v.contentY)
  }

  // Whether a point is on what a drag takes a file by.
  function gripAt(p) {
    const i = root.fileAt(p)
    const item = i < 0 ? null : root.view.itemAtIndex(i)
    return item !== null && item.grip.contains(item.grip.mapFromItem(root.view, p.x, p.y))
  }

  // The views don't flick (a drag selects), so the wheel and the touchpad are
  // answered here, for whichever is showing.
  WheelScroll {
    id: wheel
    view: root.view
    line: root.rowHeight
  }

  // ------------------------------------------------------------ Dropping

  // The folder under the pointer, else the one that is open. One area for the
  // whole view, which looks for the folder itself: an area in each row would
  // go on marking a row that scrolled away or was reused.
  readonly property int dropRow: dropArea.action !== "" ? dropArea.row : -1
  DropArea {
    id: dropArea
    property var locations: []
    property int row: -1
    property string target: ""
    property string action: ""
    anchors.fill: root.view
    z: -2

    function test(location) { return root.dropTest(dropArea.locations, location, FileOps.modifiers()) }

    function find() {
      const i = root.trash ? -1 : root.fileAt(root.pointer)
      const entry = i < 0 ? null : root.model.get(i)
      const into = entry && entry.isDir ? dropArea.test(entry.location) : ""
      dropArea.row = into !== "" ? i : -1
      dropArea.target = into !== "" ? entry.location : root.model.location
      dropArea.action = into !== "" ? into : dropArea.test(root.model.location)
    }

    function follow(drag) {
      root.pointAt(drag)
      dropArea.find()
      if (dropArea.action === "") drag.accepted = false
      else drag.accept(dropArea.action === "copy" ? Qt.CopyAction : Qt.MoveAction)
    }

    function clear() {
      dropArea.locations = []
      dropArea.row = -1
      dropArea.action = ""
    }

    onEntered: function(drag) {
      dropArea.locations = FileOps.fromUris(drag.urls)
      root.edgeArmed = false
      root.pointAt(drag)
      dropArea.find()
      // Taken in either way, or a drag that starts where it can't be dropped
      // is never heard of again; each move then says whether it can.
      drag.accept(dropArea.action === "copy" ? Qt.CopyAction : Qt.MoveAction)
    }
    onPositionChanged: function(drag) { dropArea.follow(drag) }
    onExited: dropArea.clear()
    onDropped: function(drop) {
      dropArea.follow(drop)
      const locations = dropArea.locations, target = dropArea.target, action = dropArea.action
      dropArea.clear()
      if (action === "") return
      drop.accept(Qt.CopyAction)
      root.dropRequested(locations, target, FileOps.modifiers())
    }
  }
  DropMark {
    anchors.fill: root.view
    z: 3
    whole: true
    visible: dropArea.action !== "" && dropArea.row < 0
  }

  // ------------------------------------------------------------ Renaming

  TextField {
    id: renameField
    readonly property Item host: root.renameHost
    visible: host !== null
    z: 5
    parent: host || root
    x: root.layout === "details" ? root.gutter + Style.font.iconLarge + Style.spacing.md : Style.spacing.sm
    y: root.layout === "details" ? (root.rowHeight - height) / 2 : Style.spacing.lg + Style.size(52) + Style.spacing.sm
    width: root.layout === "details" ? Math.min(Style.size(420), root.width - x - root.sizeWidth) : grid.cellWidth - Style.spacing.sm * 2
    verticalPadding: Style.spacing.xxs
    font.pixelSize: Style.font.body
    onVisibleChanged: if (visible) Qt.callLater(function() {
      renameField.forceActiveFocus(Qt.OtherFocusReason)
      if (!root.renameFresh) return
      root.renameFresh = false
      // The name without its extension is selected, as Explorer does.
      const dot = renameField.text.lastIndexOf(".")
      renameField.select(0, dot > 0 && !root.model.get(root.renaming).isDir ? dot : renameField.text.length)
    })
    onAccepted: root.renameCommitted(root.renaming, text)
    Keys.onEscapePressed: function(event) { root.renameCanceled(); event.accepted = true }
    onActiveFocusChanged: if (!activeFocus && visible && root.renaming >= 0) root.renameCommitted(root.renaming, text)
  }
  Rectangle {
    visible: renameField.visible && root.renameError !== ""
    parent: renameField.parent
    z: 6
    x: renameField.x
    y: renameField.y + renameField.height + Style.spacing.xxs
    width: Math.min(errorText.implicitWidth + Style.spacing.lg * 2, root.width - x)
    height: errorText.implicitHeight + Style.spacing.md * 2
    radius: Style.radius.control
    color: Commons.Color.popups.background
    border.color: Commons.Color.status.error
    border.width: Style.border.control
    Text {
      id: errorText
      anchors.centerIn: parent
      width: Math.min(implicitWidth, root.width - Style.spacing.lg * 2)
      wrapMode: Text.Wrap
      textFormat: Text.PlainText
      text: root.renameError
      color: Commons.Color.status.error
      font.family: Style.font.family
      font.pixelSize: Style.font.bodySmall
    }
  }

  function startRename(i) {
    if (i < 0) return
    root.setCurrent(i, "move")
    root.renameError = ""
    const e = root.model.get(i)
    renameField.text = e.name
    root.renameFresh = true
    root.renameKey = e.key
  }

  function endRename() {
    root.renameKey = ""
    root.renameError = ""
    root.forceActiveFocus(Qt.OtherFocusReason)
  }
}
