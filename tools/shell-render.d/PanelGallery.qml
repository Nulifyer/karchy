import Quickshell
import QtQuick
import qs.Commons
import qs.Commons as Commons

// A bar panel's card in a window: the plugin's own Panel.qml, with a
// stand-in for the layer-shell surface it hangs from the bar (--ui
// shell-render.d/panel) and a stand-in bar. The panel is not opened unless
// the payload says so, so nothing it starts on opening runs: no Wi-Fi scan,
// no Bluetooth discovery.
//
//   tools/shell-render --ui tools/shell-render.d/panel \
//     --payload '{"panel":"bluetooth"}' ../tools/shell-render.d/PanelGallery.qml card:0x0
//
// The payload:
//   panel   a folder of shell/plugins/panels (network, bluetooth, audio, ...)
//   open    true opens the panel as a click on its bar icon does. Only where
//           what the panel reaches is made up (RENDER_BLUEZ) or only read
//           (audio): Bluetooth then scans and the audio panel lists devices
//   set     properties to give the panel once it is there, for a state the
//           host isn't in: {"wifiStationAvailable":true,"wifiNetworks":[…],
//           "passwordSsid":"Cafe"} draws the Wi-Fi password prompt
// What the panel shows is this host's own (its network, its sound devices),
// read and never changed, except Bluetooth with RENDER_BLUEZ, which is a
// made-up adapter on a bus of the window's own (the tool's header).
Item {
  id: root

  property var shell: null
  property var manifest: null
  property string karchyPath: ""
  property bool opened: false
  property var plugin: null
  // The panel's card, for the tool to draw.
  property var activeWindow: null

  function open(payload) {
    var asked = {}
    try { asked = typeof payload === "string" ? JSON.parse(payload || "{}") : (payload || {}) } catch (e) {}
    var name = String(asked.panel || "")
    var made = Qt.createComponent(Qt.resolvedUrl("../../shell/plugins/panels/" + name + "/Panel.qml"))
    if (made.status !== Component.Ready) { console.log("RENDER error:", made.errorString()); return }
    plugin = made.createObject(anchor, { bar: bar })
    var card = null
    for (var i = 0; i < plugin.resources.length; i++)
      if (plugin.resources[i] && typeof plugin.resources[i].ensureContent === "function") card = plugin.resources[i]
    if (!card) { console.log("RENDER error: no panel in", name); return }
    var given = asked.set || {}
    for (var key in given) plugin[key] = given[key]
    card.ensureContent()
    // A moment later, as a click would come: over what the panel has read
    // by then, which is where its cursor starts.
    if (asked.open === true) opening.start()
    activeWindow = card
    opened = true
  }
  function close() { opened = false }

  // What a panel asks of the bar it sits in.
  QtObject {
    id: bar
    property var shell: root.shell
    property string position: "top"
    property bool vertical: false
    property string fontFamily: Style.font.family
    property color barForeground: Commons.Color.foreground
    property color foreground: Commons.Color.foreground
    property color background: Commons.Color.background
    property color urgent: Commons.Color.urgent
    property int barSize: Style.size(32)
    property int iconSize: Style.font.icon
    property bool foregroundAnimationEnabled: false
    property var activePopout: null
    property var clickTargets: []
    function moduleWidgets(name) { return [] }
    function requestPopout(key) {}
    function releasePopout(key) {}
    function showTooltip() {}
    function hideTooltip() {}
    function switchPanelFrom(panel, direction) { return false }
  }

  Timer {
    id: opening
    interval: 800
    onTriggered: root.plugin.open()
  }

  Item { id: anchor; visible: false }
}
