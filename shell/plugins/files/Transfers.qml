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

  readonly property var shown: FileOps.jobs.filter(function(j) { return j.state !== "done" && j.state !== "canceled" })
  visible: shown.length > 0
  spacing: 0

  Repeater {
    model: root.shown
    delegate: Item {
      id: job
      required property var modelData
      readonly property bool failed: modelData.state === "failed"
      Layout.fillWidth: true
      implicitHeight: line.implicitHeight + Style.spacing.md * 2

      Rectangle {
        anchors.fill: parent
        color: job.failed ? Util.alpha(Commons.Color.status.error, 0.08) : Util.alpha(Commons.Color.foreground, 0.03)
      }
      Rectangle {
        anchors.top: parent.top
        width: parent.width
        height: Style.spacing.hairline
        color: Util.alpha(Commons.Color.foreground, 0.08)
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
            text: job.failed ? job.modelData.title + " didn't finish" : job.modelData.title
            color: Commons.Color.foreground
            font.family: Style.font.family
            font.pixelSize: Style.font.body
            elide: Text.ElideRight
          }
          Text {
            Layout.fillWidth: true
            visible: text !== ""
            textFormat: Text.PlainText
            text: job.failed ? job.modelData.message
              : job.modelData.state === "asking" ? "Waiting for your answer"
              : [Model.jobDetail(job.modelData), job.modelData.totalItems > 1 ? job.modelData.current : ""].filter(function(t) { return t !== "" }).join(", ")
            color: job.failed ? Commons.Color.status.error : Commons.Color.textSecondary
            font.family: Style.font.family
            font.pixelSize: Style.font.bodySmall
            font.features: { "tnum": 1 }
            elide: Text.ElideMiddle
          }
        }
        // How far it is: a bar where the total is known.
        Rectangle {
          visible: !job.failed && job.modelData.progress >= 0
          Layout.preferredWidth: Style.space(160)
          implicitHeight: Style.space(6)
          radius: height / 2
          color: Util.alpha(Commons.Color.foreground, 0.12)
          Rectangle {
            height: parent.height
            radius: parent.radius
            width: Math.max(height, parent.width * Math.min(1, job.modelData.progress))
            color: Commons.Color.accent
          }
        }
        Button {
          text: job.failed ? "Dismiss" : "Cancel"
          focusable: true
          onClicked: job.failed ? FileOps.dismiss(job.modelData.id) : FileOps.cancel(job.modelData.id)
        }
      }
    }
  }
}
