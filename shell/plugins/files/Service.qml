import QtQuick

// What other apps call to show a file in the file manager: a browser's "Show
// in folder", an editor's "Reveal in file manager", the desktop portal's
// OpenDirectory. They call org.freedesktop.FileManager1 on the session bus,
// which Bus.qml answers while Files is the app that opens folders (Settings ›
// Default apps); with another chosen, that one answers it.
//
// And drives that are plugged in (PluggedDrives.qml, D-208): opened, said in
// a notification, and an encrypted one's password asked.
//
// Both need the karchy-files package's Karchy.Files module. Without it
// this loads nothing and says nothing.
Item {
  id: root

  property var shell: null

  Loader {
    id: loader
    active: false
    source: "Bus.qml"
    onLoaded: item.shell = Qt.binding(function() { return root.shell })
  }

  Loader {
    id: drives
    active: false
    source: "PluggedDrives.qml"
  }

  Component.onCompleted: {
    try {
      Qt.createQmlObject("import QtQml; import Karchy.Files; QtObject {}", root, "probe").destroy()
    } catch (e) {
      return
    }
    loader.active = true
    drives.active = true
  }
}
