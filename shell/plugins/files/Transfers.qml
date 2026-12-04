import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import Karchy.Files
import "Model.js" as Model

// What is being copied, moved or deleted, at the foot of the window: one
// line each, with its progress and Cancel. One that failed stays, with
// what went wrong, until dismissed; one that went as asked leaves (the
// window says so in its toast).
ColumnLayout {
  id: root

  // Only these jobs, when set: another app's Open or Save dialog shows the
  // ones it started, not the Files windows' copies.
  property var onlyIds: null
  readonly property var shown: FileOps.jobs.filter(function(j) {
    return j.state !== "done" && j.state !== "canceled" && (root.onlyIds === null || root.onlyIds.indexOf(j.id) !== -1)
  })
  // The lines are kept by job: FileOps.jobs is a new list at every progress
  // step, and a Repeater given it would make each line again, taking the
  // Cancel button away between its press and its release.
  property var ids: []
  function syncIds() {
    const next = root.shown.map(function(j) { return j.id })
    if (next.join(",") !== root.ids.join(",")) root.ids = next
  }
  onShownChanged: syncIds()
  Component.onCompleted: syncIds()
  visible: shown.length > 0
  spacing: 0

  Repeater {
    model: root.ids
    delegate: Item {
      id: job
      required property int modelData
      readonly property var info: root.shown.find(function(j) { return j.id === job.modelData }) || ({ title: "", message: "", state: "", progress: -1, totalItems: 0, current: "" })
      readonly property bool failed: info.state === "failed"
      Layout.fillWidth: true
      implicitHeight: line.implicitHeight + Style.spacing.md * 2

      Rectangle {
        anchors.fill: parent
        color: job.failed ? Util.alpha(Commons.Color.status.error, Style.opacity.quiet) : Util.alpha(Commons.Color.foreground, Style.opacity.faint)
      }
      Rectangle {
        anchors.top: parent.top
        width: parent.width
        height: Style.spacing.hairline
        color: Util.alpha(Commons.Color.foreground, Style.opacity.quiet)
      }

      RowLayout {
        id: line
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        anchors.leftMargin: Style.spacing.panelPadding
        anchors.rightMargin: Style.spacing.lg
        spacing: Style.spacing.lg

        Spinner { visible: !job.failed; running: visible; size: Style.font.icon }
        Text {
          visible: job.failed
          textFormat: Text.PlainText
          text: Icons.glyph("ui.close.circle")
          color: Commons.Color.status.error
          font.family: Icons.family
          font.pixelSize: Style.font.icon
        }
        ColumnLayout {
          Layout.fillWidth: true
          spacing: Style.spacing.xxs
          Text {
            Layout.fillWidth: true
            textFormat: Text.PlainText
            text: job.failed ? Commons.I18n.t("files.didntFinish").arg(job.info.title) : job.info.title
            color: Commons.Color.foreground
            font.family: Style.font.family
            font.pixelSize: Style.font.body
            elide: Text.ElideRight
          }
          Text {
            Layout.fillWidth: true
            visible: text !== ""
            textFormat: Text.PlainText
            text: job.failed ? job.info.message
              : job.info.state === "asking" ? Commons.I18n.t("files.waitingAnswer")
              : Commons.I18n.list([Model.jobDetail(job.info), job.info.totalItems > 1 ? job.info.current : ""].filter(function(t) { return t !== "" }))
            color: job.failed ? Commons.Color.status.error : Commons.Color.textSecondary
            font.family: Style.font.family
            font.pixelSize: Style.font.bodySmall
            font.features: { "tnum": 1 }
            elide: Text.ElideMiddle
          }
        }
        // How far it is: a bar where the total is known.
        Rectangle {
          visible: !job.failed && job.info.progress >= 0
          Layout.preferredWidth: Style.size(160)
          implicitHeight: Style.size(6)
          radius: height / 2
          color: Util.alpha(Commons.Color.foreground, Style.opacity.line)
          Rectangle {
            height: parent.height
            radius: parent.radius
            width: Math.max(height, parent.width * Math.min(1, job.info.progress))
            color: Commons.Color.accent
          }
        }
        Button {
          text: job.failed ? Commons.I18n.t("files.dismiss") : Commons.I18n.t("common.cancel")
          focusable: true
          onClicked: job.failed ? FileOps.dismiss(job.modelData) : FileOps.cancel(job.modelData)
        }
      }
    }
  }
}
