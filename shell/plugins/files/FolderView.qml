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
//   drag a file                      to a folder here, the sidebar or another app
//   drag on empty space              select what the box covers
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
  // Files dropped on `target` (a folder's location): what to do with them.
  signal dropRequested(var locations, string target, int action)
  signal renameCommitted(int row, string name)
  signal renameCanceled()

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
    if (event.key === Qt.Key_Menu || (event.key === Qt.Key_F10 && (event.modifiers & Qt.ShiftModifier))) {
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
          : dropHere.containsDrag ? Style.hoverFill
          : rowHover.hovered ? Style.hoverFill : "transparent"
        FocusRing { shown: row.isCurrent && root.activeFocus && root.renaming < 0; control: root; keyboardOnly: true }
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
        text: root.trash ? Model.pathText(row.origPath.slice(0, row.origPath.lastIndexOf("/")) || "/", FileOps.home)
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
        text: Model.sizeText(row.isDir, row.size)
        color: Commons.Color.textSecondary
        font.family: Style.font.family
        font.pixelSize: Style.font.bodySmall
        font.features: { "tnum": 1 }
      }

      HoverHandler { id: rowHover; onPointChanged: InputMode.pointerMoved() }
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
      FileDrag { anchors.fill: parent; folder: root.model; row: row.index; enabled: root.renaming !== row.index }
      DropArea {
        id: dropHere
        anchors.fill: parent
        enabled: row.isDir
        onDropped: function(drop) { root.dropOn(drop, row.location) }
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
          : cellDrop.containsDrag ? Style.hoverFill
          : cellHover.hovered ? Style.hoverFill : "transparent"
        FocusRing { shown: cell.isCurrent && root.activeFocus && root.renaming < 0; control: root; keyboardOnly: true }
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
      HoverHandler { id: cellHover; onPointChanged: InputMode.pointerMoved() }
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
      FileDrag { anchors.fill: parent; folder: root.model; row: cell.index; enabled: root.renaming !== cell.index }
      DropArea {
        id: cellDrop
        anchors.fill: parent
        enabled: cell.isDir
        onDropped: function(drop) { root.dropOn(drop, cell.location) }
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
      property bool onFile: false
      target: null
      acceptedButtons: Qt.LeftButton
      onActiveChanged: if (active) {
        band.onFile = root.fileAt(centroid.pressPosition) >= 0
        if (!band.onFile) root.model.clearSelection()
      }
      onCentroidChanged: if (active && !band.onFile) root.bandSelect(centroid.pressPosition, centroid.position)
    }
  }
  Rectangle {
    visible: band.active && !band.onFile
    x: Math.min(band.centroid.pressPosition.x, band.centroid.position.x) + root.view.x
    y: Math.min(band.centroid.pressPosition.y, band.centroid.position.y) + root.view.y
    width: Math.abs(band.centroid.position.x - band.centroid.pressPosition.x)
    height: Math.abs(band.centroid.position.y - band.centroid.pressPosition.y)
    color: Util.alpha(Commons.Color.accent, Style.opacity.soft)
    border.color: Util.alpha(Commons.Color.accent, Style.opacity.edge)
    border.width: Style.spacing.hairline
    z: 3
  }

  // The file under a point of the view, or -1.
  function fileAt(p) {
    const v = root.view
    return v.indexAt(p.x + v.contentX, p.y + v.contentY)
  }

  function bandSelect(a, b) {
    const v = root.view
    const top = Math.min(a.y, b.y) + v.contentY, bottom = Math.max(a.y, b.y) + v.contentY
    if (root.layout === "details") {
      const first = Math.max(0, Math.floor(top / root.rowHeight)), last = Math.min(root.model.count - 1, Math.floor(bottom / root.rowHeight))
      if (last >= first) root.model.selectRange(first, last, false)
      else root.model.clearSelection()
      return
    }
    const left = Math.min(a.x, b.x), right = Math.max(a.x, b.x)
    const c0 = Math.max(0, Math.floor(left / grid.cellWidth)), c1 = Math.min(grid.columns - 1, Math.floor(right / grid.cellWidth))
    const r0 = Math.max(0, Math.floor(top / grid.cellHeight)), r1 = Math.floor(bottom / grid.cellHeight)
    const names = []
    for (let r = r0; r <= r1; r++)
      for (let c = c0; c <= c1; c++) {
        const i = r * grid.columns + c
        if (i < root.model.count) names.push(root.model.get(i).key)
      }
    root.model.selectNames(names)
  }

  // The views don't flick (a drag selects), so the wheel and the touchpad are
  // answered here, for whichever is showing.
  WheelScroll {
    view: root.view
    line: root.rowHeight
  }

  // A drop on the folder itself (its empty space, or a file in it).
  DropArea {
    anchors.fill: root.view
    z: -2
    onDropped: function(drop) { root.dropOn(drop, root.model.location) }
  }

  function dropOn(drop, target) {
    const locations = FileOps.fromUris(drop.urls)
    if (locations.length === 0) return
    drop.accept(Qt.CopyAction)
    root.dropRequested(locations, target, FileOps.modifiers())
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
