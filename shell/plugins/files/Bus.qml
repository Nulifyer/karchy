import QtQuick
import Karchy.Files

// org.freedesktop.FileManager1, held while karchy-files.desktop opens
// folders (Service.qml says why). Each call opens a window, as Explorer and
// Thunar do: ShowItems one per folder with the items selected, ShowFolders
// each folder, ShowItemProperties the items' Properties.
//
// And org.karchy.FilePicker, held while the shell runs: other apps' Open and
// Save dialogs (D-207). karchy-files-portal passes each portal request here,
// and each opens a Files window in picker mode (Explorer.qml › the picker).
QtObject {
  id: root

  Component.onCompleted: FilePicker.active = true
  property Connections pickerRequests: Connections {
    target: FilePicker
    function onRequested(id, request) { root.summon({ picker: request }) }
  }

  property var shell: null
  readonly property bool isDefault: Apps.folderApp === "karchy-files.desktop"

  // At most this many windows from one call: a call with a hundred folders
  // shouldn't bury the desktop.
  readonly property int most: 8

  function summon(payload) {
    if (root.shell) root.shell.summon("karchy.files", JSON.stringify(payload))
  }

  property FileManagerBus bus: FileManagerBus {
    active: root.isDefault
    onShowFolders: function(locations) {
      locations.slice(0, root.most).forEach(function(l) { root.summon({ location: l }) })
    }
    onShowItems: function(locations) {
      const byFolder = {}
      const order = []
      locations.forEach(function(l) {
        const parent = FileOps.parentOf(l)
        if (!byFolder[parent]) { byFolder[parent] = []; order.push(parent) }
        byFolder[parent].push(l)
      })
      order.slice(0, root.most).forEach(function(parent) {
        root.summon({ location: byFolder[parent][0], select: byFolder[parent] })
      })
    }
    onShowItemProperties: function(locations) {
      if (locations.length) root.summon({ location: locations[0], select: locations, properties: true })
    }
  }
}
