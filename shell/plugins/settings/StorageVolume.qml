import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "StorageModel.js" as Model

// One volume of a disk on Settings › Storage: its name (the device behind
// its (i)), what it is and where it is mounted, how full it is right now (the
// filesystem's own totals, read again every two seconds while the page is
// open) and the room left, then what can be done with it. The system disk
// carries the switch for background deduplication (D-248).
ColumnLayout {
  id: root

  // The Storage page: `usage`, `bees`, `acting`, `error`, `errorKey` and the
  // functions that carry out each action.
  property var page: null
  property var disk: ({})
  property var volume: ({})

  readonly property bool mounted: (volume.mounts || []).length > 0
  // Now: size, bytes on the disk, room left. null when not mounted.
  readonly property var live: mounted ? Model.live(volume, page && volume.uuid ? page.usage[volume.uuid] : null) : null
  readonly property string name: Model.volumeName(volume)
  // Unallocated space that a volume can be made in.
  readonly property bool canCreate: volume.role === "free" && volume.create === true && (disk.removable === true || administrator)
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
    open: Commons.I18n.t("storage.openInFiles"), mount: Commons.I18n.t("storage.mount"), unmount: Commons.I18n.t("storage.unmount"),
    unlock: Commons.I18n.t("storage.unlockMore"), keep: Commons.I18n.t("storage.keepMounted"), unkeep: Commons.I18n.t("storage.unkeepMounted"),
    check: Commons.I18n.t("storage.checkErrors"), speedtest: Commons.I18n.t("storage.speedTest"), password: Commons.I18n.t("storage.changePassword")
  })

  Layout.fillWidth: true
  spacing: Style.spacing.lg

  component Quiet: Text {
    textFormat: Text.PlainText
    color: Commons.Color.textSecondary
    font.family: Style.font.family
    font.pixelSize: Style.font.bodySmall
  }

  PanelSeparator { Layout.fillWidth: true }

  // A volume kept mounted says so in a badge, in the name's row when it
  // fits there and under it on a narrow page with large text, so the row
  // never runs past the card.
  component KeptBadge: BorderSurface {
    implicitWidth: keptText.implicitWidth + Style.spacing.md * 2
    implicitHeight: keptText.implicitHeight + Style.spacing.xxs * 2
    color: "transparent"
    borderSpec: Border.flat(Style.normalBorderColor, Style.border.control)
    Quiet { id: keptText; anchors.centerIn: parent; text: root.mounted ? Commons.I18n.t("storage.keptMounted") : Commons.I18n.t("storage.mountsAtStartup") }
  }

  // Name, what it is and where, and the room left.
  RowLayout {
    id: head
    Layout.fillWidth: true
    spacing: Style.spacing.lg
    // The name, its (i), the badge and the free space side by side, with
    // some of the detail between them.
    readonly property bool roomForBadge: width >= Math.min(nameText.implicitWidth, Style.size(220)) + info.implicitWidth + rowBadge.implicitWidth
      + freeText.implicitWidth + Style.size(48) + spacing * 4

    Text {
      id: nameText
      textFormat: Text.PlainText
      text: root.name
      // The boot partition is part of the layout, not somewhere files go.
      color: root.volume.role === "boot" ? Commons.Color.textSecondary : Commons.Color.foreground
      font.family: Style.font.family
      font.pixelSize: Style.font.body
      font.bold: true
      Layout.maximumWidth: Style.size(220)
      elide: Text.ElideRight
    }
    InfoTip {
      id: info
      visible: text !== ""
      subject: root.name
      text: Model.deviceText(root.volume)
    }
    Quiet {
      Layout.fillWidth: true
      text: Model.volumeDetail(root.volume)
      elide: Text.ElideMiddle
    }
    KeptBadge {
      id: rowBadge
      visible: !!root.volume.kept && head.roomForBadge
    }
    Text {
      id: freeText
      textFormat: Text.PlainText
      text: root.live && root.live.free !== null
        ? Commons.I18n.t("storage.free").arg(Model.bytes(root.live.free)) : Model.bytes(root.volume.size)
      color: Commons.Color.foreground
      font.family: Style.font.family
      font.pixelSize: Style.font.body
      font.features: { "tnum": 1 }
    }
  }

  KeptBadge { visible: !!root.volume.kept && !head.roomForBadge }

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

  // Background deduplication, on the system disk.
  readonly property bool beesFailed: !!root.page && root.page.bees.on === true && root.page.bees.active !== true && root.page.bees.failed === true
  LabelRow {
    visible: root.volume.role === "system" && !!root.page && root.page.bees.available === true
    label: Commons.I18n.t("storage.dedup")
    info: Commons.I18n.t("storage.dedupInfo")

    // One word: Idle, Running, Paused, Off…
    Text {
      Layout.alignment: Qt.AlignVCenter
      textFormat: Text.PlainText
      text: root.page ? Model.beesLine(root.page.bees) : ""
      color: root.beesFailed ? Commons.Color.status.error : Commons.Color.textSecondary
      font.family: Style.font.family
      font.pixelSize: Style.font.body
    }

    // Only when it stopped with an error: what it said, in a terminal.
    Button {
      visible: root.beesFailed
      Layout.alignment: Qt.AlignVCenter
      focusable: true
      bordered: true
      text: Commons.I18n.t("storage.showLog")
      accessibleName: Commons.I18n.t("storage.showLogName")
      onClicked: root.page.showBeesLog()
    }

    ToggleSwitch {
      Layout.alignment: Qt.AlignVCenter
      flush: true
      enabled: !!root.page && !root.page.bees.lockedOff && (root.page.acting === "" || busy)
      checked: !!root.page && root.page.bees.on === true
      busy: !!root.page && root.page.acting === "bees"
      accessibleName: Commons.I18n.t("storage.dedup")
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
      text: Commons.I18n.t("storage.checkFoundErrors").arg(modelData.summary)
      actionText: Commons.I18n.t("storage.details")
      onAction: root.page.inTerminal(["karchy-disk-health", "details", modelData.name])
    }
  }

  // A data disk karchy keeps mounted: who on this computer can use it (D-203).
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

  Flow {
    id: buttons
    visible: root.actions.length > 0 || root.canCreate || more.visible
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

    Button {
      id: createButton
      visible: root.canCreate
      focusable: true
      bordered: true
      text: Commons.I18n.t("storage.createMore")
      enabled: !!root.page && root.page.changing === ""
      onClicked: root.page.createVolume(createButton, root.volume, root.disk)
    }

    // Rename, change size, format, delete (D-376).
    Button {
      id: more
      visible: Model.volumeMenu(root.volume, root.disk, root.administrator).length > 0
      focusable: true
      bordered: true
      iconText: Icons.glyph("ui.more")
      tooltipText: root.page && root.page.asking ? "" : Commons.I18n.t("storage.more")
      accessibleName: Commons.I18n.t("storage.moreNamed").arg(root.name)
      enabled: !!root.page && ((root.page.acting === "" && root.page.changing === "") || busy)
      busy: !!root.page && root.page.changing === root.volume.path
      onClicked: root.page.volumeMenuAt(more, root.volume, root.disk)
    }
  }
}
