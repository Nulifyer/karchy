// What makes a thing hard to point at: names that repeat, names in other
// scripts, rows scrolled away under buttons that matter, buttons that leave
// while they are clicked, a splitter two pixels thin.
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

ApplicationWindow {
  visible: true
  width: 900
  height: 640
  title: "Hard"
  function hit(what) { console.log("HIT " + what) }

  RowLayout {
    anchors { fill: parent; margins: 10 }
    ColumnLayout {
      Layout.alignment: Qt.AlignTop
      Repeater {
        model: ["work.txt", "old.txt", "temp.txt"]
        RowLayout {
          id: file
          required property string modelData
          Label { text: file.modelData; Layout.preferredWidth: 120 }
          Button { text: "Delete"; onClicked: hit("delete " + file.modelData) }
        }
      }
      Repeater {
        model: ["Übernehmen", "Größe ändern", "Настройки", "設定"]
        Button { required property string modelData; text: modelData; onClicked: hit(modelData) }
      }
      Rectangle {
        Layout.preferredWidth: 200; Layout.preferredHeight: 2; Layout.topMargin: 20
        color: "#888888"
        Accessible.role: Accessible.Separator; Accessible.name: "Pane split"; Accessible.focusable: true
        MouseArea {
          anchors.fill: parent
          preventStealing: true
          onReleased: (mouse) => hit(mouse.y > 40 ? "split dragged" : "split short")
        }
      }
    }
    ColumnLayout {
      Layout.alignment: Qt.AlignTop
      ScrollView {
        Layout.preferredHeight: 160
        Layout.preferredWidth: 250
        clip: true
        Column { Repeater { model: 40; Button { required property int index; text: "Row " + (index + 1); onClicked: hit("row " + (index + 1)) } } }
      }
      Repeater { model: 5; Button { required property int index; text: "Erase disk " + (index + 1); onClicked: hit("ERASE " + (index + 1)) } }
    }
    ColumnLayout {
      Layout.alignment: Qt.AlignTop
      Button { property int n: 0; text: "Leaves"; onClicked: { hit("leaves " + ++n); if (n === 3) visible = false } }
      Button { property int n: 0; text: "Switches off"; onClicked: { hit("off " + ++n); if (n === 3) enabled = false } }
      Button { id: runner; property int n: 0; text: "Runs away"; onClicked: { hit("runs " + ++n); if (n === 3) Layout.topMargin = 120 } }
      Button { text: "Must not be hit"; onClicked: hit("WRONG") }
    }
  }
}
