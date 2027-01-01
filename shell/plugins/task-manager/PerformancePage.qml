import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import Karchy.TaskManager
import "Model.js" as Model

// Performance (D-351): the computer's devices, each with a live graph of the
// last minute, as Windows' Performance page. Left, the list (CPU, Memory,
// each disk, each connected network adapter, each GPU, Fans where the
// computer reports any); right, the chosen device's large graph and its
// facts. A fact the hardware doesn't give is left out.
//
// Narrow: the list is the page; a device opens its own, with "‹ Performance"
// to go back.
FocusScope {
  id: page

  required property Item window
  readonly property bool narrow: window.narrow
  // The chosen device's roles, from its list row (DeviceModel).
  property var device: null
  readonly property string chosen: narrow ? window.narrowDevice : window.performanceDevice
  readonly property bool showList: !narrow || chosen === ""
  readonly property bool showDevice: !narrow || chosen !== ""

  function takeFocus() {
    if (page.showList) list.forceActiveFocus(Qt.TabFocusReason)
    else backButton.forceActiveFocus(Qt.TabFocusReason)
  }
  function focusFilter() {}

  function choose(id) {
    if (page.narrow) page.window.narrowDevice = id
    else page.window.performanceDevice = id
  }

  // The series a device's thumbnail draws, and the main line of its graph.
  function headline(d) {
    if (!d) return ""
    if (d.series) return d.series
    if (d.kind === "cpu" || d.kind === "memory") return d.kind
    if (d.kind === "disk") return d.id + ".active"
    if (d.kind === "net") return d.id + ".down"
    if (d.kind === "gpu") return d.id
    return ""
  }
  function factValue(d, key) {
    var out
    ;(d && d.facts || []).forEach(function(f) { if (f && f.key === key) out = f.value })
    return out
  }
  // A graph's fixed top, or 0 to follow the traffic.
  function ceilingFor(d) {
    if (!d) return 0
    if (d.kind === "cpu" || d.kind === "gpu") return 100
    if (d.kind === "memory") return Number(page.factValue(d, "total")) || 0
    return 0
  }
  function topLabel(d, top) {
    if (!d) return ""
    if (d.kind === "cpu" || d.kind === "gpu") return Model.percentWhole(100)
    if (d.kind === "memory") return Model.memoryText(top)
    if (d.kind === "disk") return Model.diskRate(top)
    if (d.kind === "net") return Model.netRate(top)
    return ""
  }
  function caption(d) {
    if (!d) return ""
    if (d.kind === "cpu") return Commons.I18n.t("taskManager.graphUtilization")
    if (d.kind === "memory") return Commons.I18n.t("taskManager.graphMemory")
    if (d.kind === "disk") return Commons.I18n.t("taskManager.graphDisk")
    if (d.kind === "net") return Commons.I18n.t("taskManager.graphNet")
    if (d.kind === "gpu") return Commons.I18n.t("taskManager.graphUtilization")
    return ""
  }

  RowLayout {
    anchors.fill: parent
    spacing: Style.spacing.xxl

    // ---------- Devices ----------
    ColumnLayout {
      visible: page.showList
      Layout.fillHeight: true
      Layout.fillWidth: page.narrow
      Layout.preferredWidth: page.narrow ? -1 : Style.size(240)
      spacing: Style.spacing.lg

      PageHeader {
        visible: page.narrow
        Layout.fillWidth: true
        title: Commons.I18n.t("taskManager.performance")
        PauseButton {}
      }

      ListView {
        id: list
        Layout.fillWidth: true
        Layout.fillHeight: true
        clip: true
        focus: true
        model: Sampler.devices
        spacing: Style.spacing.xs
        boundsBehavior: Flickable.StopAtBounds
        keyNavigationEnabled: false
        ScrollBar.vertical: ListScrollBar {}
        WheelScroll {}
        Accessible.role: Accessible.List
        Accessible.name: Commons.I18n.t("taskManager.performance")

        onActiveFocusChanged: InputMode.focusCame(list)
        Keys.onPressed: function(event) {
          InputMode.keyPressed()
          if (event.key === Qt.Key_Down || event.key === Qt.Key_J || event.key === Qt.Key_Up || event.key === Qt.Key_K) {
            var step = event.key === Qt.Key_Down || event.key === Qt.Key_J ? 1 : -1
            var i = Math.max(0, Math.min(list.count - 1, list.currentIndex + step))
            list.currentIndex = i
            list.positionViewAtIndex(i, ListView.Contain)
            if (!page.narrow && list.currentItem) page.choose(list.currentItem.deviceId)
            event.accepted = true
          } else if (page.narrow && (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space)) {
            if (list.currentItem) page.choose(list.currentItem.deviceId)
            event.accepted = true
          }
        }

        delegate: Item {
          id: entry
          required property var model
          required property int index
          readonly property string deviceId: model.id
          readonly property bool selected: !page.narrow && deviceId === page.window.performanceDevice
          readonly property var roles: ({ id: model.id, kind: model.kind, name: model.name, product: model.product, value: model.value, facts: model.facts, series: model.series })
          width: list.width
          height: entryRow.implicitHeight + Style.spacing.md * 2

          onSelectedChanged: if (selected) list.currentIndex = index
          // The chosen device's page reads its roles from here.
          Binding {
            target: page
            property: "device"
            value: entry.roles
            when: entry.deviceId === page.chosen
          }
          Component.onCompleted: {
            if (!page.narrow && page.window.performanceDevice === "") page.window.performanceDevice = deviceId
          }

          Accessible.role: Accessible.ListItem
          Accessible.name: entry.model.name + ", " + Model.deviceLine(entry.roles)
          Accessible.selected: selected

          RowHighlight {
            selected: entry.selected
            hovered: entryMouse.containsMouse
            cursor: list.activeFocus && list.currentIndex === entry.index
            control: list
          }
          MouseArea {
            id: entryMouse
            anchors.fill: parent
            hoverEnabled: true
            onPositionChanged: function(mouse) { InputMode.pointerAt(entryMouse.mapToItem(null, mouse.x, mouse.y)) }
            onClicked: {
              InputMode.pointerMoved()
              list.currentIndex = entry.index
              list.forceActiveFocus(Qt.MouseFocusReason)
              page.choose(entry.deviceId)
            }
          }

          RowLayout {
            id: entryRow
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            anchors.leftMargin: Style.spacing.rowPaddingX
            anchors.rightMargin: Style.spacing.md
            spacing: Style.spacing.lg

            Rectangle {
              Layout.preferredWidth: Style.size(64)
              Layout.preferredHeight: Style.size(40)
              color: "transparent"
              border.width: Style.spacing.hairline
              border.color: Util.alpha(Commons.Color.foreground, Style.opacity.line)
              Graph {
                anchors.fill: parent
                anchors.margins: Style.spacing.hairline
                series: page.headline(entry.roles)
                ceiling: page.ceilingFor(entry.roles)
                color: Commons.Color.deviceColor(entry.model.kind)
                fillOpacity: 0.18
                lineWidth: 1
                slide: false
              }
              Text {
                anchors.centerIn: parent
                visible: entry.model.kind === "fans"
                text: Icons.glyph("hardware.fan")
                font.family: Icons.family
                font.pixelSize: Style.font.iconLarge
                color: Commons.Color.textSecondary
              }
            }
            ColumnLayout {
              Layout.fillWidth: true
              spacing: 0
              Text {
                Layout.fillWidth: true
                text: entry.model.name
                color: Commons.Color.foreground
                font.family: Style.font.family
                font.pixelSize: Style.font.body
                font.bold: true
                elide: Text.ElideRight
              }
              Text {
                Layout.fillWidth: true
                visible: entry.model.kind === "net" || entry.model.kind === "disk"
                text: entry.model.product
                color: Commons.Color.textSecondary
                font.family: Style.font.family
                font.pixelSize: Style.font.caption
                elide: Text.ElideRight
              }
              Text {
                Layout.fillWidth: true
                text: Model.deviceLine(entry.roles)
                color: Commons.Color.textSecondary
                font.family: Style.font.family
                font.pixelSize: Style.font.caption
                font.features: { "tnum": 1 }
                elide: Text.ElideRight
              }
            }
            Text {
              visible: page.narrow
              text: Icons.glyph("ui.chevron.right")
              font.family: Icons.family
              font.pixelSize: Style.font.iconSmall
              color: Commons.Color.textSecondary
            }
          }
        }
      }
    }

    Rectangle {
      visible: !page.narrow
      Layout.fillHeight: true
      Layout.preferredWidth: Style.spacing.hairline
      color: Util.alpha(Commons.Color.foreground, Style.opacity.line)
    }

    // ---------- The chosen device ----------
    Flickable {
      id: detail
      visible: page.showDevice
      Layout.fillWidth: true
      Layout.fillHeight: true
      clip: true
      contentWidth: width
      contentHeight: detailColumn.implicitHeight
      boundsBehavior: Flickable.StopAtBounds
      ScrollBar.vertical: ListScrollBar {}
      WheelScroll {}

      ColumnLayout {
        id: detailColumn
        // Clear of the scroll bar.
        width: detail.width - Style.spacing.lg
        spacing: Style.spacing.xxl

        Button {
          id: backButton
          visible: page.narrow
          focusable: true
          leftAlign: true
          iconText: Icons.glyph("ui.chevron.left")
          text: Commons.I18n.t("taskManager.performance")
          onClicked: { page.window.narrowDevice = ""; Qt.callLater(page.takeFocus) }
          Keys.onEscapePressed: { page.window.narrowDevice = ""; Qt.callLater(page.takeFocus) }
        }

        PageHeader {
          Layout.fillWidth: true
          title: page.device ? page.device.name : ""
          status: page.device ? page.device.product : ""
          PauseButton { visible: !page.narrow }
        }

        // The last minute, its top labelled.
        ColumnLayout {
          Layout.fillWidth: true
          spacing: Style.spacing.xs
          visible: page.device !== null && page.device.kind !== "fans"
          RowLayout {
            Layout.fillWidth: true
            Text {
              Layout.fillWidth: true
              text: page.caption(page.device)
              color: Commons.Color.textSecondary
              font.family: Style.font.family
              font.pixelSize: Style.font.caption
            }
            Text {
              text: page.topLabel(page.device, bigGraph.axisTop)
              color: Commons.Color.textSecondary
              font.family: Style.font.family
              font.pixelSize: Style.font.caption
              font.features: { "tnum": 1 }
            }
          }
          Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: page.narrow ? Style.size(140) : Style.size(200)
            color: "transparent"
            border.width: Style.spacing.hairline
            border.color: Util.alpha(Commons.Color.foreground, Style.opacity.line)
            Graph {
              id: bigGraph
              anchors.fill: parent
              anchors.margins: Style.spacing.hairline
              series: page.headline(page.device) === "" ? "" : page.device.kind === "disk" ? page.device.id + ".read" : page.headline(page.device)
              series2: !page.device ? "" : page.device.kind === "disk" ? page.device.id + ".write" : page.device.kind === "net" ? page.device.id + ".up" : ""
              ceiling: page.ceilingFor(page.device)
              color: Commons.Color.deviceColor(page.device ? page.device.kind : "")
              color2: Commons.Color.deviceColor2(page.device ? page.device.kind : "")
              fillOpacity: 0.18
              gridColor: Util.alpha(Commons.Color.foreground, Style.opacity.quiet)
              gridLines: 4
              lineWidth: 1.5
            }
          }
          RowLayout {
            Layout.fillWidth: true
            Text {
              Layout.fillWidth: true
              text: Commons.I18n.t("taskManager.sixtySeconds")
              color: Commons.Color.textSecondary
              font.family: Style.font.family
              font.pixelSize: Style.font.caption
            }
            // Disk and network draw two lines: which is which.
            Repeater {
              model: bigGraph.series2 === "" ? [] : page.device.kind === "disk"
                ? [{ label: Commons.I18n.t("taskManager.factRead"), color: bigGraph.color }, { label: Commons.I18n.t("taskManager.factWrite"), color: bigGraph.color2 }]
                : [{ label: Commons.I18n.t("taskManager.factDownload"), color: bigGraph.color }, { label: Commons.I18n.t("taskManager.factUpload"), color: bigGraph.color2 }]
              delegate: RowLayout {
                required property var modelData
                spacing: Style.spacing.xs
                Layout.rightMargin: Style.spacing.lg
                Rectangle {
                  Layout.preferredWidth: Style.size(12)
                  Layout.preferredHeight: Style.size(2)
                  color: modelData.color
                }
                Text {
                  text: modelData.label
                  color: Commons.Color.textSecondary
                  font.family: Style.font.family
                  font.pixelSize: Style.font.caption
                }
              }
            }
            Text {
              text: "0"
              color: Commons.Color.textSecondary
              font.family: Style.font.family
              font.pixelSize: Style.font.caption
            }
          }
        }

        // CPU: one small graph per logical processor.
        GridLayout {
          visible: page.device !== null && page.device.kind === "cpu" && coreRepeater.count > 1
          Layout.fillWidth: true
          columns: Math.max(2, Math.floor(detailColumn.width / Style.size(96)))
          columnSpacing: Style.spacing.sm
          rowSpacing: Style.spacing.sm
          Repeater {
            id: coreRepeater
            model: page.device && page.device.kind === "cpu" ? Number(page.factValue(page.device, "logicalProcessors")) || 0 : 0
            delegate: Rectangle {
              required property int index
              Layout.fillWidth: true
              Layout.preferredHeight: Style.size(44)
              color: "transparent"
              border.width: Style.spacing.hairline
              border.color: Util.alpha(Commons.Color.foreground, Style.opacity.line)
              Accessible.ignored: true
              Graph {
                anchors.fill: parent
                anchors.margins: Style.spacing.hairline
                series: "cpu." + index
                ceiling: 100
                color: Commons.Color.device.cpu
                fillOpacity: 0.18
                lineWidth: 1
                slide: false
              }
            }
          }
        }

        // Fans: each fan's graph.
        Repeater {
          model: page.device && page.device.kind === "fans"
            ? (page.device.facts || []).filter(function(f) { return f && String(f.key).indexOf("fan:") === 0 }) : []
          delegate: ColumnLayout {
            required property var modelData
            Layout.fillWidth: true
            spacing: Style.spacing.xs
            Text {
              text: String(modelData.key).slice(4)
              color: Commons.Color.textSecondary
              font.family: Style.font.family
              font.pixelSize: Style.font.caption
            }
            Rectangle {
              Layout.fillWidth: true
              Layout.preferredHeight: Style.size(60)
              color: "transparent"
              border.width: Style.spacing.hairline
              border.color: Util.alpha(Commons.Color.foreground, Style.opacity.line)
              Graph {
                anchors.fill: parent
                anchors.margins: Style.spacing.hairline
                series: "fans." + String(modelData.key).slice(4)
                color: Commons.Color.device.fans
                fillOpacity: 0.18
                lineWidth: 1
                slide: false
              }
            }
          }
        }

        KeyValueGrid {
          Layout.fillWidth: true
          rows: (page.device ? page.device.facts || [] : []).map(Model.fact).filter(function(f) { return f !== null })
        }

        // Waiting is pressure stall information: say what it measures.
        Note {
          visible: page.device !== null && (page.device.facts || []).some(function(f) { return f && f.key === "waiting" })
          text: Commons.I18n.t("taskManager.waitingExplained")
        }
      }
    }
  }

  component PauseButton: Button {
    focusable: true
    bordered: true
    iconText: Icons.glyph(page.window.paused ? "media.play" : "media.pause")
    tooltipText: page.window.paused ? Commons.I18n.t("taskManager.resumeUpdates") : Commons.I18n.t("taskManager.pauseUpdates")
    selected: page.window.paused
    onClicked: page.window.paused = !page.window.paused
  }
}
