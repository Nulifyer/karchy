// The port an output plays through: one sound card is headphones or speakers
// under the same name, and its active port says which. What `pactl
// --format=json list sinks` gives (AudioNodesModel.parseSinkPorts), and what
// the bar, the audio panel and the volume OSD make of it: the icon and the
// output's name.
// Usage: bun tests/audio-ports.js "$PWD"
const assert = require("assert")
const load = require("./lib/qml-js.js").load
const root = process.argv[2]
const N = load(root + "/shell/Commons/AudioNodesModel.js")
const M = load(root + "/shell/Commons/AudioControlModel.js")
const O = load(root + "/shell/plugins/osd/OsdModel.js")
const eq = (a, b, what) => assert.deepStrictEqual(a, b, what)

const port = (name, description, type) => ({ name, description, type, availability: "available" })
const lineout = port("analog-output-lineout", "Line Out", "Line")
const speaker = port("analog-output-speaker", "Speakers", "Speaker")
const phones = port("analog-output-headphones", "Headphones", "Headphones")
const hdmi = port("hdmi-output-0", "HDMI / DisplayPort", "HDMI")
const sinks = active => JSON.stringify([
  { name: "alsa_output.pci.analog-stereo", active_port: active, ports: [speaker, phones] },
  { name: "alsa_output.pci.hdmi-stereo", active_port: "hdmi-output-0", ports: [hdmi] },
  { name: "bluez_output.AA_BB.1", active_port: "headset-output", ports: [port("headset-output", "Headset", "Headset")] },
  { name: "alsa_output.desk.analog-stereo", active_port: "analog-output-lineout", ports: [lineout, phones] },
  { name: "easyeffects_sink", ports: [] }
])

// Speakers in use: the card's sink is speakers, and is named by its port.
// An output with one port has no port name to add; HDMI does not say
// headphones or speakers, so the device's name decides.
const onSpeakers = N.parseSinkPorts(sinks("analog-output-speaker"))
eq(onSpeakers["alsa_output.pci.analog-stereo"], { headphones: false, label: "Speakers" })
eq(onSpeakers["alsa_output.pci.hdmi-stereo"], { headphones: undefined, label: "" })
eq(onSpeakers["bluez_output.AA_BB.1"], { headphones: true, label: "" })
eq(onSpeakers["alsa_output.desk.analog-stereo"], { headphones: false, label: "Line Out" })
eq(onSpeakers["easyeffects_sink"], undefined, "a sink with no port has no entry")
// Headphones plugged in: the same sink is headphones.
const onPhones = N.parseSinkPorts(sinks("analog-output-headphones"))
eq(onPhones["alsa_output.pci.analog-stereo"], { headphones: true, label: "Headphones" })
// An active port the list does not have, and what is not a listing.
eq(N.parseSinkPorts(sinks("analog-output-gone"))["alsa_output.pci.analog-stereo"], undefined)
eq(N.parseSinkPorts(""), {})
eq(N.parseSinkPorts("Connection failure: Connection refused"), {})
eq(N.parseSinkPorts("{}"), {})

const node = (id, name, nick, props) => ({ id, name, nickname: nick, ready: true, isSink: true, properties: props || {} })
const analog = node(1, "alsa_output.pci.analog-stereo", "Analog Stereo")
const usbPhones = node(2, "alsa_output.usb.analog-stereo", "USB Headphones")

// Headphones or speakers: the port where it says, else the name.
eq(M.isHeadphones(analog), false)
eq(M.isHeadphones(analog, onPhones[analog.name]), true)
eq(M.isHeadphones(analog, onSpeakers[analog.name]), false)
eq(M.isHeadphones(usbPhones), true, "by its name")
eq(M.isHeadphones(usbPhones, { headphones: undefined, label: "" }), true, "a port that does not say leaves it to the name")
eq(M.isHeadphones(usbPhones, { headphones: false, label: "Line Out" }), false, "a port that says speakers wins over the name")
eq(M.isHeadphones(null, { headphones: true, label: "" }), false)
eq(M.sinkGlyph(analog, onPhones[analog.name]), "audio.headphones")
eq(M.sinkGlyph(analog, onSpeakers[analog.name]), "audio.speaker")
eq(M.sinkGlyph(analog), "audio.speaker")

// The icon: muted and zero before headphones.
eq(M.outputIconName(true, true, false, 0.4), "audio.headphones")
eq(M.outputIconName(true, true, true, 0.4), "audio.volume.muted", "muted headphones")
eq(M.outputIconName(true, true, false, 0), "audio.volume.muted", "headphones at zero")

// The name, as Windows names an output: the port, then the device.
eq(M.sinkLabel(analog, onPhones[analog.name]), "Headphones (Analog Stereo)")
eq(M.sinkLabel(analog, onSpeakers[analog.name]), "Speakers (Analog Stereo)")
eq(M.sinkLabel(analog, null), "Analog Stereo")
eq(M.sinkLabel(analog, { headphones: undefined, label: "" }), "Analog Stereo", "one port: the device's name")
eq(M.sinkLabel(usbPhones, { headphones: true, label: "Headphones" }), "USB Headphones", "a name that says it already")
eq(M.sinkLabel(null, onPhones[analog.name]), "Unknown")

// In a list: alone, with its port; two cards with one name are told apart by
// what differs, and the port leads.
const portOf = ports => n => ports[n.name] || null
eq(M.distinctLabel(analog, [analog, usbPhones], null, portOf(onPhones)), "Headphones (Analog Stereo)")
eq(M.distinctLabel(usbPhones, [analog, usbPhones], null, portOf(onPhones)), "USB Headphones")
const jabra = node(3, "alsa_output.usb-jabra", "USB", { "device.product.name": "Jabra Link 380" })
const creative = node(4, "alsa_output.usb-creative", "USB", { "device.product.name": "Sound Blaster X4" })
const two = { "alsa_output.usb-jabra": { headphones: true, label: "Headphones" }, "alsa_output.usb-creative": { headphones: false, label: "Speakers" } }
eq(M.distinctLabel(jabra, [jabra, creative], null, portOf(two)), "Headphones (Jabra Link 380)")
eq(M.distinctLabel(creative, [jabra, creative], null, portOf(two)), "Speakers (Sound Blaster X4)")
// Without ports the names are as they were.
eq(M.distinctLabel(jabra, [jabra, creative]), "USB (Jabra Link 380)")
eq(M.distinctLabel(jabra, [jabra, creative], null, portOf({})), "USB (Jabra Link 380)")
// Nothing tells them apart but their place.
const twinA = node(5, "alsa_output.twin-a", "USB")
const twinB = node(6, "alsa_output.twin-b", "USB")
const twins = { "alsa_output.twin-a": { headphones: true, label: "Headphones" }, "alsa_output.twin-b": { headphones: true, label: "Headphones" } }
eq(M.distinctLabel(twinB, [twinA, twinB], null, portOf(twins)), "Headphones (USB 2)")
eq(M.distinctLabel(twinB, [twinA, twinB]), "USB (2)")

// The volume OSD: headphones for an audible level of an output that is
// headphones; muted stays muted, and other icons are not touched.
eq(O.iconFor("volume-high", 40, true), "audio.headphones")
eq(O.iconFor("volume-high", 40, false), "audio.volume.high")
eq(O.iconFor("volume-high", 40), "audio.volume.high")
eq(O.iconFor("volume-muted", 40, true), "audio.volume.muted")
eq(O.iconFor("brightness", 40, true), "display")
eq(O.iconFor("microphone", 40, true), "audio.mic")
const shown = O.stateForShow("volume-high", "", "40", "100", "", "", null, true)
eq([shown.icon, shown.muted, shown.message], ["audio.headphones", false, "40%"])
const silent = O.stateForShow("volume-muted", "", "40", "100", "", "", null, true)
eq([silent.icon, silent.muted], ["audio.volume.muted", true])
eq(O.stateForShow("volume-high", "", "40", "100", "", "").icon, "audio.volume.high")

console.log("audio ports ok")
