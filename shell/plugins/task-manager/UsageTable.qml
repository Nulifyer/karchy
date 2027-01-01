import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import Karchy.TaskManager
import "Model.js" as Model

// Processes' table (D-351): one row per app (a systemd unit), grouped as
// Apps, Virtual machines, Containers, Background processes and System, with
// a column per figure the computer reports. Each heading shows the whole
// computer's figure over its name and sorts on click. Cells are tinted in
// five steps by their share of the computer, as Windows' heat map.
//
// Narrow: one list, heaviest first, with the one figure `figure` names at
// the right and the row's state, or its memory, under its name.
//
// The rows come from Karchy.TaskManager (Sampler.units), which updates
// changed rows in place, so a row's figures change without the list being
// rebuilt. While the pointer is over the rows, and for 2 seconds after, the
// order holds, so a row doesn't move from under a click.
FocusScope {
  id: root

  required property Item window
  property bool narrow: false
  // Narrow: the figure at the right of each row.
  property string figure: "cpu"

  readonly property var columns: Model.columns(Sampler.available)
  readonly property real cellWidth: Style.size(88)
  readonly property real rowHeight: Math.max(Style.spacing.controlHeight, Style.font.body * 2 + Style.spacing.sm)
  readonly property real narrowRowHeight: Style.font.body * 2 + Style.font.caption + Style.spacing.md
  readonly property int count: view.count

  // The five tints, from none to the top step: the warning colour over the
  // page, lightened until the text on it still reads at 4.5:1.
  readonly property var tints: {
    var base = Commons.Color.status.warning
    var bg = Commons.Color.background
    var fg = Commons.Color.foreground
    return [0, 0.12, 0.22, 0.34, 0.48].map(function(a) {
      if (a === 0) return Qt.rgba(0, 0, 0, 0)
      var c = Util.mix(base, bg, a)
      while (a > 0.04 && Util.contrast(fg, c) < 4.5) {
        a -= 0.04
        c = Util.mix(base, bg, a)
      }
      return c
    })
  }

  // The same under a row's highlight (the strongest state fill), which takes
  // some of the contrast: lightened further where the text needs it.
  readonly property var litTints: tints.map(function(c) {
    if (c.a === 0) return c
    var bg = Commons.Color.background
    var fg = Commons.Color.foreground
    for (var step = 0; step < 10; step++) {
      var lighter = Util.mix(bg, c, step / 10)
      if (Util.contrast(fg, Commons.Color.stateFill(fg, lighter)) >= 4.5) return lighter
    }
    return Qt.rgba(0, 0, 0, 0)
  })

  // A row asked for its menu (right click, the Menu key).
  signal menuRequested(string key, Item item, real x, real y)

  function takeFocus() { view.forceActiveFocus(Qt.TabFocusReason) }

  // The selected row into view, once the rows are there.
  function reveal(key) {
    for (var i = 0; i < view.count; i++) {
      var it = view.itemAtIndex(i)
      if (it && it.rowKey === key) { view.positionViewAtIndex(i, ListView.Contain); view.currentIndex = i; return true }
    }
    // Not drawn yet: walk the rows from the top until it is.
    for (var j = 0; j < view.count; j++) {
      view.positionViewAtIndex(j, ListView.Contain)
      var d = view.itemAtIndex(j)
      if (d && d.rowKey === key) { view.currentIndex = j; return true }
    }
    return false
  }

  // With nothing selected the keyboard still stands on a row, so the ring
  // says where it is: the top one as the order changes, until a row is
  // selected. When that row goes, the keyboard stays near its place.
  property bool cursorAtTop: true
  function placeCursor() {
    if (root.window.selectedKey !== "") { root.cursorAtTop = false; return }
    if (!view.activeFocus || view.count === 0) return
    var at = view.itemAtIndex(view.currentIndex)
    if (!root.cursorAtTop && at && at.rowType !== "group") return
    for (var i = 0; i < view.count; i++) {
      var it = view.itemAtIndex(i)
      if (it && it.rowType !== "group") { view.currentIndex = i; return }
    }
  }

  // Whether a row has processes to open under it.
  function opens(r) { return !!r && r.rowType === "unit" && r.count > 1 && Sampler.units.tree }

  // Up and Down move between rows that can be chosen (not the group headings).
  function move(step) {
    var dir = step >= 0 ? 1 : -1
    var from = Math.max(0, Math.min(view.count - 1, view.currentIndex + step))
    for (var i = from; i >= 0 && i < view.count; i += dir) {
      view.positionViewAtIndex(i, ListView.Contain)
      var it = view.itemAtIndex(i)
      if (it && it.rowType !== "group") {
        view.currentIndex = i
        root.window.selectedKey = it.rowKey
        return
      }
    }
  }


  function sortBy(column) {
    var units = Sampler.units
    if (units.sortKey === column) units.descending = !units.descending
    else {
      units.sortKey = column
      units.descending = column !== "name"
    }
  }

  Binding { target: Sampler.units; property: "flat"; value: root.narrow }
  Binding { target: Sampler.units; property: "grouped"; value: root.window.viewGrouped }
  Binding { target: Sampler.units; property: "tree"; value: root.window.viewTree }
  Binding { target: Sampler.units; property: "containers"; value: root.window.viewContainers }
  Binding { target: Sampler.units; property: "sortKey"; value: root.figure; when: root.narrow }
  Binding { target: Sampler.units; property: "descending"; value: true; when: root.narrow }
  Binding { target: Sampler.units; property: "holdOrder"; value: rowsHover.hovered || holdTimer.running }
  Timer { id: holdTimer; interval: 2000 }
  Connections {
    target: Sampler
    function onTickChanged() { Qt.callLater(root.placeCursor) }
  }
  Connections {
    target: root.window
    function onSelectedKeyChanged() { root.placeCursor() }
  }
  Connections {
    target: rowsHover
    function onHoveredChanged() { if (!rowsHover.hovered) holdTimer.restart() }
  }

  ColumnLayout {
    anchors.fill: parent
    spacing: 0

    // ---------- Headings ----------
    Item {
      id: headings
      visible: !root.narrow
      Layout.fillWidth: true
      Layout.preferredHeight: headingRow.implicitHeight + Style.spacing.md

      RowLayout {
        id: headingRow
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.rightMargin: Style.spacing.lg
        anchors.bottom: parent.bottom
        anchors.bottomMargin: Style.spacing.xs
        spacing: 0

        Heading {
          Layout.fillWidth: true
          Layout.preferredWidth: 0
          column: "name"
          alignRight: false
          total: ""
        }
        Repeater {
          model: root.columns
          delegate: Heading {
            required property string modelData
            Layout.preferredWidth: root.cellWidth
            Layout.minimumWidth: root.cellWidth
            Layout.maximumWidth: root.cellWidth
            column: modelData
            alignRight: true
            total: Model.total(modelData, Sampler.totals)
          }
        }
      }
      Rectangle {
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        height: Style.spacing.hairline
        color: Util.alpha(Commons.Color.foreground, Style.opacity.line)
      }
    }

    // ---------- Rows ----------
    ListView {
      id: view
      Layout.fillWidth: true
      Layout.fillHeight: true
      clip: true
      focus: true
      model: Sampler.units
      boundsBehavior: Flickable.StopAtBounds
      keyNavigationEnabled: false
      highlightFollowsCurrentItem: false
      currentIndex: -1
      reuseItems: true
      cacheBuffer: root.rowHeight * 10
      ScrollBar.vertical: ListScrollBar {}
      WheelScroll {}
      Accessible.role: Accessible.Table
      Accessible.name: Commons.I18n.t("taskManager.processes")

      onActiveFocusChanged: { InputMode.focusCame(view); Qt.callLater(root.placeCursor) }

      HoverHandler { id: rowsHover }

      Keys.onPressed: function(event) {
        InputMode.keyPressed()
        var sel = root.window.selectedKey
        if (event.key === Qt.Key_Down || event.key === Qt.Key_J) { root.move(1); event.accepted = true }
        else if (event.key === Qt.Key_Up || event.key === Qt.Key_K) { root.move(-1); event.accepted = true }
        else if (event.key === Qt.Key_Home) { view.currentIndex = -1; root.move(1); event.accepted = true }
        else if (event.key === Qt.Key_End) { view.currentIndex = view.count; root.move(-1); event.accepted = true }
        else if (event.key === Qt.Key_PageDown) { root.move(Math.max(1, Math.floor(view.height / root.rowHeight))); event.accepted = true }
        else if (event.key === Qt.Key_PageUp) { root.move(-Math.max(1, Math.floor(view.height / root.rowHeight))); event.accepted = true }
        else if (sel === "" && event.key === Qt.Key_Space && view.currentItem && !view.currentItem.isGroup) {
          root.window.selectedKey = view.currentItem.rowKey
          event.accepted = true
        }
        else if (sel !== "" && (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space)) {
          var r = root.window.row(sel)
          if (root.opens(r)) Sampler.units.toggle(sel)
          event.accepted = true
        }
        else if (sel !== "" && (event.key === Qt.Key_Right || event.key === Qt.Key_L)) {
          var a = root.window.row(sel)
          if (root.opens(a) && !a.expanded) Sampler.units.toggle(sel)
          event.accepted = true
        }
        else if (sel !== "" && (event.key === Qt.Key_Left || event.key === Qt.Key_H)) {
          var b = root.window.row(sel)
          if (root.opens(b) && b.expanded) Sampler.units.toggle(sel)
          event.accepted = true
        }
        else if (sel !== "" && event.key === Qt.Key_Delete) { root.window.endSelected(); event.accepted = true }
        else if (sel !== "" && Util.opensMenu(event)) {
          if (view.currentItem) root.menuRequested(sel, view.currentItem, Style.spacing.xxl, view.currentItem.height)
          event.accepted = true
        }
      }

      delegate: Item {
        id: rowItem
        required property var model
        required property int index

        readonly property string rowKey: model.key
        readonly property string rowType: model.rowType
        readonly property bool isGroup: rowType === "group"
        readonly property bool selected: !isGroup && rowKey === root.window.selectedKey
        readonly property string ending: Model.endingState(root.window.endings[rowKey], root.window.now, model.stuck)
        readonly property string stateWord: ending !== "" ? Model.stateWord(ending, model.kind)
          : model.frozen ? Model.stateWord("suspended", model.kind) : ""
        readonly property var figures: ({ cpu: model.cpu, memory: model.memory, diskRead: model.diskRead, diskWrite: model.diskWrite,
          netDown: model.netDown, netUp: model.netUp, gpu: model.gpu })
        readonly property bool lit: selected || rowMouse.containsMouse

        width: view.width
        height: root.narrow ? root.narrowRowHeight : root.rowHeight
        onSelectedChanged: if (selected) view.currentIndex = index

        Accessible.role: isGroup ? Accessible.StaticText : Accessible.Row
        Accessible.name: model.name + (model.count > 1 ? " (" + model.count + ")" : "")
        Accessible.selected: selected

        // The heat map, under the highlight so the row's fill and ring run
        // whole across it.
        Row {
          visible: !root.narrow && !rowItem.isGroup
          anchors.top: parent.top
          anchors.bottom: parent.bottom
          anchors.right: parent.right
          anchors.rightMargin: Style.spacing.lg
          Repeater {
            model: root.columns
            delegate: Rectangle {
              required property string modelData
              width: root.cellWidth
              height: rowItem.height
              color: (rowItem.lit ? root.litTints : root.tints)[Model.tintStep(modelData, rowItem.figures, Sampler.totals)]
            }
          }
        }

        RowHighlight {
          visible: !rowItem.isGroup
          selected: rowItem.selected
          hovered: rowMouse.containsMouse
          cursor: view.activeFocus && (rowItem.selected || (root.window.selectedKey === "" && view.currentIndex === rowItem.index))
          control: view
        }

        MouseArea {
          id: rowMouse
          anchors.fill: parent
          enabled: !rowItem.isGroup
          hoverEnabled: true
          acceptedButtons: Qt.LeftButton | Qt.RightButton
          onPositionChanged: function(mouse) { InputMode.pointerAt(rowMouse.mapToItem(null, mouse.x, mouse.y)) }
          onPressed: function(mouse) {
            InputMode.pointerMoved()
            root.window.selectedKey = rowItem.rowKey
            view.currentIndex = rowItem.index
            view.forceActiveFocus(Qt.MouseFocusReason)
          }
          onClicked: function(mouse) {
            if (mouse.button === Qt.RightButton) root.menuRequested(rowItem.rowKey, rowItem, mouse.x, mouse.y)
          }
          onDoubleClicked: function(mouse) {
            if (mouse.button === Qt.RightButton) root.menuRequested(rowItem.rowKey, rowItem, mouse.x, mouse.y)
            else if (root.opens(rowItem.model)) Sampler.units.toggle(rowItem.rowKey)
          }
        }

        // ---------- Wide ----------
        RowLayout {
          visible: !root.narrow
          anchors.fill: parent
          anchors.rightMargin: Style.spacing.lg
          spacing: 0

          RowLayout {
            Layout.fillWidth: true
            Layout.preferredWidth: 0
            Layout.fillHeight: true
            Layout.leftMargin: rowItem.isGroup ? Style.spacing.xs : Style.spacing.rowPaddingX + Math.max(0, rowItem.model.depth - 1) * Style.spacing.iconColumn
            spacing: Style.spacing.md

            // The chevron that opens a unit's processes.
            Item {
              visible: !rowItem.isGroup
              Layout.preferredWidth: Style.font.icon
              Layout.fillHeight: true
              Text {
                anchors.centerIn: parent
                visible: root.opens(rowItem.model)
                text: Icons.glyph(rowItem.model.expanded ? "ui.chevron.down" : "ui.chevron.right")
                font.family: Icons.family
                font.pixelSize: Style.font.iconSmall
                color: Commons.Color.textSecondary
              }
              MouseArea {
                anchors.fill: parent
                enabled: root.opens(rowItem.model)
                cursorShape: Qt.PointingHandCursor
                onClicked: Sampler.units.toggle(rowItem.rowKey)
              }
            }
            AppIcon {
              visible: rowItem.model.depth === 1
              icon: rowItem.model.icon
              kind: rowItem.model.kind
            }
            Text {
              Layout.preferredWidth: implicitWidth
              Layout.minimumWidth: 0
              text: rowItem.isGroup
                ? Model.groupName(rowItem.model.kind) + " (" + Commons.I18n.formatCount(rowItem.model.count) + ")"
                : rowItem.model.name + (rowItem.rowType === "unit" && rowItem.model.count > 1 ? " (" + Commons.I18n.formatCount(rowItem.model.count) + ")" : "")
              color: rowItem.isGroup ? Commons.Color.textSecondary : Commons.Color.foreground
              font.family: Style.font.family
              font.pixelSize: rowItem.isGroup ? Style.font.bodySmall : Style.font.body
              font.bold: rowItem.isGroup
              elide: Text.ElideRight
            }
            Spinner {
              visible: rowItem.ending === "closing" || rowItem.ending === "stopping"
              running: visible
              size: Style.font.iconSmall
              color: Commons.Color.textSecondary
            }
            Text {
              visible: rowItem.stateWord !== ""
              Layout.preferredWidth: implicitWidth
              Layout.minimumWidth: 0
              text: rowItem.stateWord
              color: rowItem.ending === "notClosing" || rowItem.ending === "cantStop" ? Commons.Color.status.warning : Commons.Color.textSecondary
              font.family: Style.font.family
              font.pixelSize: Style.font.bodySmall
              elide: Text.ElideRight
            }
            Item { Layout.fillWidth: true }
          }

          Repeater {
            model: root.columns
            delegate: Item {
              required property string modelData
              Layout.preferredWidth: root.cellWidth
              Layout.minimumWidth: root.cellWidth
              Layout.maximumWidth: root.cellWidth
              Layout.fillHeight: true
              Text {
                anchors.right: parent.right
                anchors.rightMargin: Style.spacing.md
                anchors.verticalCenter: parent.verticalCenter
                text: Model.cell(modelData, rowItem.figures)
                color: rowItem.isGroup ? Commons.Color.textSecondary : Commons.Color.foreground
                font.family: Style.font.family
                font.pixelSize: rowItem.isGroup ? Style.font.bodySmall : Style.font.body
                font.features: { "tnum": 1 }
              }
              // Disk and network: the two directions.
              PanelToolTip {
                text: Model.split(modelData, rowItem.figures)
                visible: text !== "" && cellHover.hovered
              }
              HoverHandler { id: cellHover }
            }
          }
        }

        // ---------- Narrow ----------
        RowLayout {
          visible: root.narrow
          anchors.fill: parent
          anchors.leftMargin: Style.spacing.rowPaddingX
          anchors.rightMargin: Style.spacing.md
          spacing: Style.spacing.md

          AppIcon {
            icon: rowItem.model.icon
            kind: rowItem.model.kind
          }
          ColumnLayout {
            Layout.fillWidth: true
            spacing: 0
            Text {
              Layout.fillWidth: true
              text: rowItem.model.name + (rowItem.model.count > 1 ? " (" + Commons.I18n.formatCount(rowItem.model.count) + ")" : "")
              color: Commons.Color.foreground
              font.family: Style.font.family
              font.pixelSize: Style.font.body
              elide: Text.ElideRight
            }
            Text {
              Layout.fillWidth: true
              // The state, else one other figure; nothing when it isn't known.
              readonly property string other: root.figure === "memory" ? "cpu" : "memory"
              readonly property string otherValue: Model.cell(other, rowItem.figures)
              text: rowItem.stateWord !== "" ? rowItem.stateWord
                : otherValue !== "" ? Model.columnName(other) + " " + otherValue : ""
              color: rowItem.ending === "notClosing" || rowItem.ending === "cantStop" ? Commons.Color.status.warning : Commons.Color.textSecondary
              font.family: Style.font.family
              font.pixelSize: Style.font.caption
              font.features: { "tnum": 1 }
              elide: Text.ElideRight
            }
          }
          Rectangle {
            readonly property int step: Model.tintStep(root.figure, rowItem.figures, Sampler.totals)
            Layout.preferredWidth: figureText.implicitWidth + Style.spacing.lg * 2
            Layout.preferredHeight: figureText.implicitHeight + Style.spacing.sm * 2
            radius: Style.radius.control
            color: root.tints[step]
            Text {
              id: figureText
              anchors.centerIn: parent
              text: Model.cell(root.figure, rowItem.figures)
              color: Commons.Color.foreground
              font.family: Style.font.family
              font.pixelSize: Style.font.body
              font.features: { "tnum": 1 }
            }
          }
        }
      }
    }
  }

  // A column heading: the computer's figure over the column's name; a click
  // sorts by it, a second click turns the order round.
  component Heading: Item {
    id: heading
    property string column: ""
    property string total: ""
    property bool alignRight: true
    readonly property bool sorted: Sampler.units.sortKey === column
    implicitHeight: headingColumn.implicitHeight
    Layout.fillHeight: true

    Rectangle {
      anchors.fill: parent
      visible: headingMouse.containsMouse
      radius: Style.radius.control
      color: Style.hoverFill
    }
    ColumnLayout {
      id: headingColumn
      anchors.left: heading.alignRight ? undefined : parent.left
      anchors.leftMargin: Style.spacing.xs
      anchors.right: heading.alignRight ? parent.right : undefined
      anchors.rightMargin: Style.spacing.md
      anchors.bottom: parent.bottom
      spacing: 0
      Text {
        Layout.alignment: heading.alignRight ? Qt.AlignRight : Qt.AlignLeft
        text: heading.total !== "" ? heading.total : " "
        color: Commons.Color.foreground
        font.family: Style.font.family
        font.pixelSize: Style.font.subtitle
        font.bold: true
        font.features: { "tnum": 1 }
      }
      RowLayout {
        Layout.alignment: heading.alignRight ? Qt.AlignRight : Qt.AlignLeft
        spacing: Style.spacing.xs
        Text {
          visible: heading.sorted
          text: Icons.glyph(Sampler.units.descending ? "ui.chevron.down" : "ui.chevron.up")
          font.family: Icons.family
          font.pixelSize: Style.font.iconSmall
          color: Commons.Color.textSecondary
        }
        Text {
          text: Model.columnName(heading.column)
          color: Commons.Color.textSecondary
          font.family: Style.font.family
          font.pixelSize: Style.font.caption
        }
      }
    }
    MouseArea {
      id: headingMouse
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: root.sortBy(heading.column)
    }
    Accessible.role: Accessible.ColumnHeader
    Accessible.name: Model.columnName(heading.column) + (heading.total !== "" ? " " + heading.total : "")
  }

  // An app's icon from its desktop entry; a virtual machine, a container and
  // anything without one get karchy's glyph for what it is.
  component AppIcon: Item {
    id: appIcon
    property string icon: ""
    property string kind: ""
    readonly property string path: icon !== "" ? Quickshell.iconPath(icon, true) : ""
    Layout.preferredWidth: Style.font.iconLarge
    Layout.preferredHeight: Style.font.iconLarge
    Image {
      anchors.fill: parent
      visible: appIcon.path !== ""
      source: appIcon.path
      sourceSize.width: Style.font.iconLarge * 2
      sourceSize.height: Style.font.iconLarge * 2
      fillMode: Image.PreserveAspectFit
      asynchronous: true
    }
    Text {
      anchors.centerIn: parent
      visible: appIcon.path === ""
      text: Icons.glyph(appIcon.kind === "vm" ? "vms" : appIcon.kind === "container" ? "containers"
        : appIcon.kind === "system" ? "task.services" : "task.processes")
      font.family: Icons.family
      font.pixelSize: Style.font.icon
      color: Commons.Color.textSecondary
    }
  }
}
