import QtQuick
Window { id: win; visible: true; width: 1280; height: 720; title: "Probe"; color: "#1a1b26"; property int n: 0; property string c: Qt.application.arguments[Qt.application.arguments.length-1]
  FrameAnimation { running: true; onTriggered: win.n++ }
  Rectangle { x: 100; y: 100; width: 400; height: 300; color: (win.n%60==30) ? "#"+c : "#292e42" } }
