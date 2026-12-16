// What happens over time, for the recorder: click the button (or wait, with
// "now") and one thing plays, drawn frame by frame. The last argument names it:
//   flash    a panel slides in; for one frame it has another colour of the
//            same brightness, and near the end its label jumps for two frames
//   second   the panel is there, and has the faults the second time it plays
//   clean    the same without the faults
//   scroll   the whole window scrolls for 8 seconds; one row turns red for a frame
//   smooth   the same without the fault
//   fade     a dark sheet fades in over a page of text
//   ball     a small ball crosses the window fast
//   spinner  dots that light up in turn
//   caret    only a text cursor blinks
//   strobe   a light that goes on and off five times
//   load     a window that loads: a grey page, after 700 ms its content
// It prints when a fault was on the screen.
import QtQuick
import QtQuick.Controls

ApplicationWindow {
  id: root
  visible: true
  width: 1280; height: 720
  title: "Motion"
  color: "#1a1b26"
  readonly property var words: Qt.application.arguments
  readonly property string what: words[words.length - 1].replace("now-", "")
  readonly property bool now: words[words.length - 1].indexOf("now-") === 0
  property int frame: 0
  property bool playing: false
  property int plays: 0
  readonly property bool faulty: what === "flash" || what === "second" && plays === 2
  readonly property bool slides: what === "flash" || what === "second" || what === "clean"
  readonly property bool scrolls: what === "scroll" || what === "smooth"
  function fault(on) { console.log("FAULT", on, Date.now()) }
  function play() { frame = 0; plays++; playing = true }
  Component.onCompleted: if (now) play()

  FrameAnimation {
    running: root.playing
    onTriggered: {
      root.frame++
      if (root.faulty && [9, 10, 30, 32].indexOf(root.frame) >= 0 || root.what === "scroll" && (root.frame === 240 || root.frame === 241)) root.fault(root.frame)
      var last = root.scrolls ? 480 : root.what === "spinner" ? 300 : 60
      if (root.frame >= last) root.playing = false
    }
  }

  ListView {
    id: list
    visible: root.scrolls
    anchors.fill: parent
    model: 900
    interactive: false
    contentY: root.frame * 7
    delegate: Rectangle {
      required property int index
      width: 1280; height: 26
      color: root.what === "scroll" && root.frame === 240 && index === 80 ? "#b03030" : index % 2 ? "#24283b" : "#1f2335"
      Text {
        anchors.verticalCenter: parent.verticalCenter
        x: 12
        color: "#c0caf5"
        text: "Row " + index + "  " + (index * 7919 % 10007).toString(36).repeat(3) + "  " + (index * 104729 % 1000003) + " of the list"
      }
    }
  }

  Rectangle {
    visible: root.slides
    y: 90; width: 420; height: 300
    readonly property real k: root.what === "second" ? 1 : Math.min(root.frame / 18, 1)
    x: -430 + 430 * (1 - Math.pow(1 - k, 3))
    // Green and red of one brightness.
    color: root.faulty && root.frame === 9 ? "#6b2a2a" : "#1f3f2f"
    Text {
      x: 24; y: root.faulty && (root.frame === 30 || root.frame === 31) ? 36 : 24
      text: "Agent screens"; color: "#c0caf5"; font.pixelSize: 20
    }
  }

  Rectangle {
    visible: root.what === "ball"
    width: 24; height: 24; radius: 12; color: "#7aa2f7"
    x: 100 + root.frame * 17; y: 200 + root.frame * 5
  }

  Rectangle {
    visible: root.what === "fade"
    anchors.fill: parent
    color: "#e8e4d8"
    Column {
      x: 60; y: 100; spacing: 6
      Repeater { model: 18; Text { required property int index; text: "Line " + index + " of a page of text that a sheet fades over"; color: index % 3 ? "#303446" : "#8839ef"; font.pixelSize: 18 } }
    }
    Rectangle { anchors.fill: parent; color: "#14151f"; opacity: Math.min(root.frame / 24, 1) * 0.9 }
  }

  Repeater {
    model: root.what === "spinner" ? 8 : 0
    Rectangle {
      required property int index
      width: 12; height: 12; radius: 6
      x: 600 + 30 * Math.cos(index * Math.PI / 4); y: 300 + 30 * Math.sin(index * Math.PI / 4)
      color: Math.floor(root.frame / 5) % 8 === index ? "#7aa2f7" : "#2a2f45"
    }
  }

  Rectangle {
    visible: root.what === "strobe"
    x: 500; y: 300; width: 60; height: 60
    color: root.playing && Math.floor(root.frame / 4) % 2 && root.frame < 40 ? "#e0af68" : "#2a2f45"
  }

  TextField { visible: root.what === "caret"; focus: visible; x: 40; y: 200; width: 400; text: "Hello" }

  Rectangle {
    id: page
    visible: root.what === "load"
    anchors.fill: parent
    color: ready ? "#24283b" : "#3b3f51"
    property bool ready: false
    Timer { running: page.visible && root.visible; interval: 700; onTriggered: page.ready = true }
    Column {
      visible: page.ready
      x: 60; y: 60; spacing: 12
      Repeater { model: 12; Text { required property int index; text: "Line " + index + " of the page"; color: "#c0caf5"; font.pixelSize: 20 } }
    }
  }

  Button { visible: !root.scrolls && root.what !== "load"; x: 20; y: 20; text: "Play"; onClicked: root.play() }
}
