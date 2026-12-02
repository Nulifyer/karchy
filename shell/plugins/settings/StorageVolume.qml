import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "StorageModel.js" as Model

// One volume of a disk on Settings › Storage: its name, where it is mounted
// and how full it is right now (the filesystem's own totals, read again
// every two seconds while the page is open), then what can be done with it.
// A btrfs filesystem can also show the breakdown that "Measure now" counts:
// what its files hold against what they take on the disk. That part carries
// its date and never a figure that was not counted. The system disk carries
// the switch for background deduplication.
//
// Under the name, quietly, what the volume sits on (the partition, any
// encryption, the filesystem). A btrfs filesystem also lists its subvolumes,
// one click away: their names and where each is mounted, and how many
// snapshots there are. They share the filesystem's one pool of space, so no
// subvolume gets a size or free space of its own: btrfs only knows those
// with quotas on or by walking every file.
ColumnLayout {
  id: root

  // The Storage page: `usage`, `measurement`, `bees`, `nowMs`, `acting`, `error`,
  // `errorKey` and the functions that carry out each action.
  property var page: null
  property var disk: ({})
  property var volume: ({})

  readonly property bool mounted: (volume.mounts || []).length > 0
  readonly property bool btrfs: volume.fstype === "btrfs" && mounted
  // Now: size, bytes on the disk, room left. null when not mounted.
  readonly property var live: mounted ? Model.live(volume, page && volume.uuid ? page.usage[volume.uuid] : null) : null
  // As of the last "Measure now".
  readonly property var figures: Model.figures(volume.measured)
  readonly property var bars: Model.bars(volume)
  readonly property bool measuring: !!page && page.measurement.running === true
  readonly property string name: Model.volumeName(volume)
  // The filesystem's subvolumes (the page's `subvolumes`, by UUID), and
  // whether their rows are open.
  readonly property var subvolumeInfo: btrfs && page && volume.uuid ? (page.subvolumes[volume.uuid] || null) : null
  readonly property var subvolumeRows: Model.subvolumeRows(subvolumeInfo)
  property bool subvolumesOpen: false
  // Replaced only when the set of actions changes, so a refresh doesn't
  // rebuild the buttons (and take the keyboard out of them).
  property var actions: []
  function syncActions() {
    var next = Model.volumeActions(root.volume, root.disk, root.administrator)
    if (next.join(" ") === root.actions.join(" ")) return
    // The keyboard was on one of the buttons (Unmount, just pressed): it
    // goes to the first of the new ones instead of nowhere.
    var inside = false
    for (var item = root.Window.activeFocusItem; item; item = item.parent)
      if (item === buttons) { inside = true; break }
    root.actions = next
    if (inside) Qt.callLater(function() {
      var first = buttonRepeater.itemAt(0)
      if (first) first.forceActiveFocus(Qt.TabFocusReason)
    })
  }
  // Whether the person may keep a disk (the page asks once; false until then).
  readonly property bool administrator: !!page && page.administrator === true
  onAdministratorChanged: syncActions()
  onVolumeChanged: syncActions()
  onDiskChanged: syncActions()
  Component.onCompleted: syncActions()

  readonly property var actionLabels: ({
    open: "Open in Files", mount: "Mount", unmount: "Unmount", unlock: "Unlock…",
    keep: "Keep mounted…", unkeep: "Stop keeping mounted…", check: "Check for errors…",
    speedtest: "Speed test", password: "Change password…"
  })

  Layout.fillWidth: true
  spacing: Style.spacing.lg

  component Quiet: Text {
    textFormat: Text.PlainText
    color: Commons.Color.textSecondary
    font.family: Style.font.family
    font.pixelSize: Style.font.bodySmall
  }

  component Figure: Text {
    Layout.preferredWidth: Style.space(84)
    Layout.alignment: Qt.AlignVCenter
    horizontalAlignment: Text.AlignRight
    textFormat: Text.PlainText
    color: Commons.Color.foreground
    font.family: Style.font.family
    font.pixelSize: Style.font.body
    font.features: { "tnum": 1 }
  }

  // On a narrow page a meter's name is a line of its own above it.
  readonly property bool wide: !page || page.wide !== false
  component RowLabel: Text {
    Layout.columnSpan: root.wide ? 1 : 2
    Layout.preferredWidth: Style.space(110)
    Layout.alignment: Qt.AlignVCenter
    textFormat: Text.PlainText
    color: Commons.Color.foreground
    font.family: Style.font.family
    font.pixelSize: Style.font.body
    elide: Text.ElideRight
  }

  // A saving or a cost under the bars: its name (and what it means, behind
  // the (i)), then the amount in the figures' column.
  component Amount: RowLayout {
    id: amount
    property string label: ""
    property string explanation: ""
    property string value: ""
    property color valueColor: Commons.Color.foreground
    Layout.fillWidth: true
    spacing: Style.spacing.sm
    Text {
      textFormat: Text.PlainText
      text: amount.label
      color: Commons.Color.textSecondary
      font.family: Style.font.family
      font.pixelSize: Style.font.body
    }
    InfoTip {
      visible: amount.explanation !== ""
      subject: amount.label
      text: amount.explanation
    }
    Item { Layout.fillWidth: true; implicitHeight: 1 }
    Figure { text: amount.value; color: amount.valueColor }
  }

  PanelSeparator { Layout.fillWidth: true }

  // Name, what it is and where, and the room left.
  RowLayout {
    Layout.fillWidth: true
    spacing: Style.spacing.lg

    Text {
      textFormat: Text.PlainText
      text: root.name
      // The boot partition is part of the layout, not somewhere files go.
      color: root.volume.role === "boot" ? Commons.Color.textSecondary : Commons.Color.foreground
      font.family: Style.font.family
      font.pixelSize: Style.font.body
      font.bold: true
      Layout.maximumWidth: Style.space(220)
      elide: Text.ElideRight
    }
    Quiet {
      Layout.fillWidth: true
      text: Model.volumeDetail(root.volume)
      elide: Text.ElideMiddle
    }
    BorderSurface {
      visible: !!root.volume.kept
      implicitWidth: keptText.implicitWidth + Style.spacing.md * 2
      implicitHeight: keptText.implicitHeight + Style.spacing.xxs * 2
      color: "transparent"
      borderSpec: Border.flat(Style.normalBorderColor, Style.border.control)
      Quiet { id: keptText; anchors.centerIn: parent; text: root.mounted ? "kept mounted" : "mounts at startup" }
    }
    Text {
      textFormat: Text.PlainText
      text: root.live && root.live.free !== null
        ? Model.bytes(root.live.free) + " free" : Model.bytes(root.volume.size)
      color: Commons.Color.foreground
      font.family: Style.font.family
      font.pixelSize: Style.font.body
      font.features: { "tnum": 1 }
    }
  }

  // What it sits on, outermost first.
  Quiet {
    Layout.fillWidth: true
    Layout.topMargin: -Style.spacing.sm
    text: Model.stackText(root.volume)
    color: Commons.Color.disabledText(Commons.Color.foreground)
    elide: Text.ElideRight
  }

  // Now: how much of it is taken, from the filesystem itself.
  StorageMeter {
    visible: root.live !== null
    value: root.live ? root.live.share : 0
  }
  Quiet {
    visible: root.live !== null
    Layout.fillWidth: true
    Layout.topMargin: -Style.spacing.sm
    wrapMode: Text.Wrap
    font.features: { "tnum": 1 }
    text: Model.liveLine(root.live)
  }

  // A btrfs filesystem's subvolumes, one click away.
  RowLayout {
    visible: root.subvolumeRows.length > 0
    Layout.fillWidth: true
    spacing: Style.spacing.sm

    Button {
      focusable: true
      leftAlign: true
      // The arrow lines up with the text above; the button's padding hangs out.
      Layout.leftMargin: -horizontalPadding
      iconText: Icons.glyph(root.subvolumesOpen ? "ui.chevron.down" : "ui.chevron.right")
      text: Model.subvolumeSummary(root.subvolumeInfo)
      accessibleName: (root.subvolumesOpen ? "Hide the subvolumes of " : "Show the subvolumes of ") + root.name
      onClicked: root.subvolumesOpen = !root.subvolumesOpen
    }
    InfoTip {
      subject: "subvolumes"
      text: "A btrfs filesystem is one pool of space, divided into subvolumes that all draw on it: the room left above is the room every one of them has. A subvolume has no size of its own to show without counting its files. A snapshot is a read-only copy of a subvolume as it was, such as the ones taken before each update; it takes only the room of what has changed since."
    }
    Item { Layout.fillWidth: true; implicitHeight: 1 }
  }

  GridLayout {
    visible: root.subvolumesOpen && root.subvolumeRows.length > 0
    Layout.fillWidth: true
    Layout.leftMargin: Style.spacing.xxl
    columns: 3
    columnSpacing: Style.spacing.xxl
    rowSpacing: Style.spacing.sm

    Repeater {
      model: root.subvolumesOpen ? root.subvolumeRows.length * 3 : 0
      delegate: Text {
        required property int index
        readonly property var entry: root.subvolumeRows[Math.floor(index / 3)] || ({})
        readonly property int column: index % 3
        Layout.fillWidth: column === 2
        textFormat: Text.PlainText
        text: column === 0 ? entry.name : column === 1 ? (entry.where !== "" ? entry.where : "not mounted") : entry.what
        color: column === 0 ? Commons.Color.foreground : Commons.Color.textSecondary
        font.family: Style.font.family
        font.pixelSize: Style.font.bodySmall
        elide: Text.ElideRight
      }
    }
  }
  // What the rows leave out: subvolumes made inside these ones (the folder
  // snapshots are kept in, a container store).
  Quiet {
    visible: root.subvolumesOpen && !!root.subvolumeInfo && root.subvolumeInfo.nested > 0
    Layout.fillWidth: true
    Layout.leftMargin: Style.spacing.xxl
    wrapMode: Text.Wrap
    text: root.subvolumeInfo && root.subvolumeInfo.nested > 0
      ? "and " + Model.plural(Number(root.subvolumeInfo.nested), "other subvolume") + " inside these" : ""
  }

  // The breakdown, which has to be counted: when it was, or that it is being
  // counted. Measure now is with the volume's other actions.
  Quiet {
    visible: root.btrfs && !!root.page && text !== ""
    Layout.fillWidth: true
    wrapMode: Text.Wrap
    text: {
      if (!root.page) return ""
      if (root.measuring) return "Counting what the files hold…"
      if (root.figures) return "Breakdown as counted " + Model.when(root.page.measurement.time, root.page.nowMs)
      if (root.volume.measured && root.volume.measured.error)
        return "The count " + Model.when(root.page.measurement.time, root.page.nowMs) + " failed here: this filesystem " + root.volume.measured.error + "."
      return ""
    }
  }

  // Counted: what the files hold, what that takes, and where the disk ends,
  // on one scale.
  GridLayout {
    visible: root.figures !== null
    Layout.fillWidth: true
    columns: root.wide ? 3 : 2
    columnSpacing: Style.spacing.xl
    rowSpacing: Style.spacing.md

    RowLabel { text: "Your files" }
    StorageMeter { value: root.bars ? root.bars.files : 0; track: false; fillColor: Commons.Color.textSecondary }
    Figure { text: root.figures ? Model.bytes(root.figures.files) : "" }

    RowLabel { text: "Files on disk" }
    StorageMeter { value: root.bars ? root.bars.stored : 0 }
    Figure { text: root.figures ? Model.bytes(root.figures.stored) : "" }

    RowLabel { text: "Disk size"; color: Commons.Color.textSecondary }
    StorageMeter { value: root.bars ? root.bars.size : 0; mark: true }
    Figure { text: Model.bytes(root.volume.fsSize); color: Commons.Color.textSecondary }
  }

  ColumnLayout {
    visible: root.figures !== null
    Layout.fillWidth: true
    spacing: Style.spacing.sm

    Amount {
      label: "Saved by sharing"
      explanation: "Files that hold the same data store it once: copies made in the file manager or with cp, and what background deduplication finds. Counted over your files as they are now, not over snapshots."
      value: root.figures ? (root.figures.sharing > 0 || root.figures.overhead === 0 ? Model.bytes(root.figures.sharing) : "none") : ""
      valueColor: root.figures && root.figures.sharing > 0 ? Commons.Color.status.success : Commons.Color.foreground
    }
    Amount {
      visible: !!root.figures && root.figures.overhead > 0
      label: "Kept by partly rewritten files"
      explanation: "btrfs keeps a whole block of data while any part of it is in use, so files that were partly overwritten take more room than they hold. Right now that is more than sharing saves."
      value: root.figures ? Model.bytes(root.figures.overhead) : ""
    }
    Amount {
      label: "Saved by compression"
      value: root.figures ? Model.bytes(root.figures.compression) : ""
      valueColor: root.figures && root.figures.compression > 0 ? Commons.Color.status.success : Commons.Color.foreground
    }
    Amount {
      label: "Held only by snapshots"
      explanation: "On the disk only because a read-only snapshot still points at it, such as the snapshots taken before updates. Deleting snapshots frees it."
      value: !root.figures ? "" : root.figures.snapshots === null ? "not counted" : Model.bytes(root.figures.snapshots)
    }
  }

  // Background deduplication, on the system disk.
  readonly property bool beesFailed: !!root.page && root.page.bees.on === true && root.page.bees.active !== true && root.page.bees.failed === true
  RowLayout {
    visible: root.volume.role === "system" && !!root.page && root.page.bees.available === true
    Layout.fillWidth: true
    spacing: Style.spacing.lg

    ColumnLayout {
      Layout.fillWidth: true
      spacing: Style.spacing.xxs
      RowLayout {
        Layout.fillWidth: true
        spacing: Style.spacing.sm
        Text {
          // Its own width, on two lines where the card is narrow.
          Layout.fillWidth: true
          Layout.maximumWidth: Math.ceil(implicitWidth)
          textFormat: Text.PlainText
          text: "Background deduplication"
          color: Commons.Color.foreground
          font.family: Style.font.family
          font.pixelSize: Style.font.body
          wrapMode: Text.Wrap
        }
        InfoTip {
          subject: "Background deduplication"
          text: "Finds the same data in different files and stores it once (bees), while the computer is idle. The amount under it is bees' own running count since it started: an estimate of its work, not of what is saved now, because it starts again with bees and doesn't go down when those files are deleted. \"Measure now\" counts what sharing saves exactly."
        }
      }
      // Its state and what it has shared, on one line.
      Quiet {
        Layout.fillWidth: true
        wrapMode: Text.Wrap
        text: root.page ? [Model.beesLine(root.page.bees), Model.beesTotal(root.page.bees, root.page.nowMs)].filter(function(t) { return t !== "" }).join(", ") : ""
        color: root.beesFailed ? Commons.Color.status.error : Commons.Color.textSecondary
      }
    }

    // Only when it stopped with an error: what it said, in a terminal.
    Button {
      visible: root.beesFailed
      Layout.alignment: Qt.AlignVCenter
      focusable: true
      bordered: true
      text: "Show log"
      accessibleName: "Show the log of background deduplication"
      onClicked: root.page.showBeesLog()
    }

    ToggleSwitch {
      Layout.alignment: Qt.AlignVCenter
      flush: true
      enabled: !!root.page && !root.page.bees.lockedOff && (root.page.acting === "" || busy)
      checked: !!root.page && root.page.bees.on === true
      busy: !!root.page && root.page.acting === "bees"
      accessibleName: "Background deduplication"
      onToggled: if (root.page) root.page.setBees(!checked, root.volume.path)
    }
  }

  // What a check of this filesystem found (karchy-disk-health's warnings).
  Repeater {
    model: root.volume.warnings || []
    delegate: InlineMessage {
      required property var modelData
      Layout.fillWidth: true
      kind: "warning"
      text: "The last check found errors: " + modelData.summary
      actionText: "Details…"
      onAction: root.page.inTerminal(["karchy-disk-health", "details", modelData.name])
    }
  }

  // A data disk karchy keeps mounted: who on this PC can use it (D-203).
  StorageAccess {
    choice: Model.diskAccess(root.volume, !!root.page && root.page.administrator === true)
    subject: root.name
    busy: !!root.page && root.page.acting === "access " + root.volume.path
    blocked: !!root.page && root.page.acting !== ""
    onChosen: function(value) { root.page.setDiskAccess(root.volume, value) }
  }

  InlineMessage {
    Layout.fillWidth: true
    kind: "error"
    text: root.page && root.page.errorKey === root.volume.path ? root.page.error : ""
    dismissible: true
    onDismissed: root.page.error = ""
  }

  readonly property bool canMeasure: root.btrfs && !!root.page && root.page.measurement.available === true

  Flow {
    id: buttons
    visible: root.actions.length > 0 || root.canMeasure
    Layout.fillWidth: true
    spacing: Style.spacing.md

    Repeater {
      id: buttonRepeater
      model: root.actions
      delegate: Button {
        required property string modelData
        focusable: true
        bordered: true
        text: root.actionLabels[modelData] || modelData
        accessibleName: text.replace("…", "") + ", " + root.name
        enabled: !!root.page && (root.page.acting === "" || busy)
        busy: !!root.page && root.page.acting === modelData + " " + root.volume.path
        onClicked: root.page.volumeAction(modelData, root.volume, root.disk)
      }
    }

    // Counts what the files hold against what they take (the breakdown).
    Button {
      visible: root.canMeasure
      focusable: true
      bordered: true
      busy: root.measuring
      text: "Measure now"
      accessibleName: "Measure now, " + root.name
      onClicked: root.page.measure(root.volume.path)
    }
  }
}
