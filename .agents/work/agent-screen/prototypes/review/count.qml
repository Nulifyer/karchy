import QtQuick
Window { id: win; visible: true; width: 1280; height: 720; title: "Probe"; property int n: 0; color: Qt.hsla((win.n*7%360)/360,.5,.5,1)
  FrameAnimation { running: true; onTriggered: win.n++ }
  Repeater { model: 12; Rectangle { x: index*80; y: 60; width: 80; height: 80; color: (win.n>>index)&1 ? "white":"black" } } }
