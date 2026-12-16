function deviceLabel(device) {
  if (!device) return ""
  return String(device.deviceName || device.name || "").trim()
}

function toArray(values) {
  if (!values) return []
  if (Array.isArray(values)) return values.slice()

  var length = Number(values.length || 0)
  if (!isFinite(length) || length <= 0) return []

  var list = []
  for (var i = 0; i < length; i++) list.push(values[i])
  return list
}

function isUuidLike(value) {
  var text = String(value || "").trim()
  if (text === "") return false
  return /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(text)
    || /^[0-9a-f]{32}$/i.test(text)
    || /^0x[0-9a-f]{4,32}$/i.test(text)
    || /^0000[0-9a-f]{4}-0000-1000-8000-00805f9b34fb$/i.test(text)
}

function isAddressLike(value) {
  var text = String(value || "").trim()
  return /^([0-9a-f]{2}[:-]){5}[0-9a-f]{2}$/i.test(text)
}

function normalizedAddress(value) {
  return String(value || "").trim().toLowerCase().replace(/[^0-9a-f]/g, "")
}

function hasHumanName(device) {
  var label = deviceLabel(device)
  return label !== "" && !isUuidLike(label) && !isAddressLike(label)
}

function nodeProps(node) {
  return node && node.ready && node.properties ? node.properties : {}
}

function nodeText(node) {
  var props = nodeProps(node)
  return [
    node ? node.name : "",
    node ? node.description : "",
    node ? node.nickname : "",
    node ? node.nick : "",
    props["node.name"],
    props["node.description"],
    props["node.nick"],
    props["device.name"],
    props["device.description"],
    props["device.product.name"],
    props["device.alias"],
    props["device.string"],
    props["api.bluez5.address"],
    props["bluez5.address"],
    props["media.name"]
  ].join(" ").toLowerCase()
}

function bluetoothSinkMatchesDevice(node, device) {
  if (!node || !node.isSink || node.isStream || !device) return false

  var address = normalizedAddress(device.address)
  var text = nodeText(node)
  if (address !== "" && normalizedAddress(text).indexOf(address) !== -1) return true

  var label = deviceLabel(device).toLowerCase()
  return label !== "" && text.indexOf(label) !== -1
}

function sortedByLabel(devices) {
  var list = toArray(devices)
  list.sort(function(a, b) { return deviceLabel(a).localeCompare(deviceLabel(b)) })
  return list
}

// Primitives-only projection of a BlueZ device for list-model rows. Holding
// the Device QObject in model data puts a live wrapper into every delegate's
// var property, and BlueZ churn (discovery timeouts, unpair) can destroy the
// object while a delegate is still incubating, which segfaults quickshell.
// Actions resolve the backend object via Panel.deviceFor().
function deviceRow(d) {
  if (!d) return null
  return {
    address: d.address || "",
    name: d.name || "",
    deviceName: d.deviceName || "",
    connected: !!d.connected,
    state: d.state !== undefined ? d.state : -1,
    batteryAvailable: !!d.batteryAvailable,
    battery: d.battery !== undefined ? d.battery : 0,
    pairing: !!d.pairing
  }
}

// A device's identity in the lists: its address, whatever its case.
function rowKey(row) {
  return row ? String(row.address || "").toLowerCase() : ""
}

// One row for each address. A computer with two controllers has a record of
// the same device for each: the one that is connected stands for it, else the
// one that is paired, so a paired device isn't also listed as a new one.
function deviceLists(devices) {
  var values = toArray(devices)
  var connected = []
  var known = []
  var discovered = []
  var entries = []
  var byKey = {}

  for (var i = 0; i < values.length; i++) {
    var d = values[i]
    if (!d || !hasHumanName(d)) continue
    var rank = d.connected ? 2 : (d.paired || d.bonded || d.trusted) ? 1 : 0
    var key = rowKey(d)
    var seen = key !== "" ? byKey[key] : null
    if (seen) {
      if (rank > seen.rank) { seen.device = d; seen.rank = rank }
      continue
    }
    var entry = { device: d, rank: rank }
    if (key !== "") byKey[key] = entry
    entries.push(entry)
  }

  for (var e = 0; e < entries.length; e++) {
    if (entries[e].rank === 2) connected.push(entries[e].device)
    else if (entries[e].rank === 1) known.push(entries[e].device)
    else discovered.push(entries[e].device)
  }

  return {
    connected: sortedByLabel(connected),
    known: sortedByLabel(known),
    discovered: sortedByLabel(discovered)
  }
}

// Brings a ListModel of { deviceKey } rows to `keys`, in their order, by
// removing, adding and moving only the rows that differ. A list view over it
// keeps the rows it already drew, and with them its scroll position, where a
// new array as its model would draw every row again from the top.
function syncKeyModel(model, keys) {
  var wanted = {}
  var i
  for (i = 0; i < keys.length; i++) wanted[keys[i]] = true
  for (i = model.count - 1; i >= 0; i--) {
    if (!wanted[model.get(i).deviceKey]) model.remove(i)
  }
  for (i = 0; i < keys.length; i++) {
    var at = i
    while (at < model.count && model.get(at).deviceKey !== keys[i]) at++
    if (at === model.count) model.insert(i, { deviceKey: keys[i] })
    else if (at !== i) model.move(at, i, 1)
  }
  while (model.count > keys.length) model.remove(model.count - 1)
}

function cloneMap(map) {
  var next = ({})
  for (var key in map || {}) next[key] = map[key]
  return next
}

function pendingAction(actions, address) {
  return address && actions && actions[address] ? actions[address] : ""
}

function withPendingAction(actions, address, action) {
  var next = cloneMap(actions)
  if (!address) return next
  if (action) next[address] = action
  else delete next[address]
  return next
}

function visibleSections(lists, discovering) {
  var sections = []
  if (lists && lists.connected && lists.connected.length > 0) sections.push("connected")
  if (lists && lists.known && lists.known.length > 0) sections.push("known")
  if (discovering && lists && lists.discovered && lists.discovered.length > 0) sections.push("discovered")
  return sections
}

function sectionDevices(lists, section) {
  if (!lists) return []
  if (section === "connected") return lists.connected || []
  if (section === "known") return lists.known || []
  if (section === "discovered") return lists.discovered || []
  return []
}

// One line from karchy-bluetooth-pair (its header lists the events): a
// question to show, or how the pairing went.
var pairQuestions = ["confirm", "passkey", "pin", "enter-pin", "enter-passkey"]

function parsePairEvent(line) {
  var words = String(line || "").trim().split(/\s+/)
  var kind = words[0] || ""
  var value = words.slice(1).join(" ")

  if (pairQuestions.indexOf(kind) >= 0) return { type: "question", kind: kind, code: value }
  if (kind === "paired" || kind === "connected") return { type: kind }
  if (kind === "failed") return { type: "failed", reason: value || "failed" }
  return null
}

// A question the person answers by typing, rather than by reading a code.
function pairQuestionTyped(kind) {
  return kind === "enter-pin" || kind === "enter-passkey"
}

// What may be sent as the answer to a typed question; "" when it is not one yet.
function pairTypedAnswer(kind, text) {
  var value = String(text || "").trim()
  if (kind === "enter-passkey") return /^[0-9]{1,6}$/.test(value) ? value : ""
  if (kind === "enter-pin") return /^[\x20-\x7e]{1,16}$/.test(value) ? value : ""
  return ""
}

function pairQuestionText(kind, name, tr) {
  var t = typeof tr === "function" ? tr : function(key, english) { return english }
  var device = String(name || "")
  var text = ""
  if (kind === "confirm") text = t("bluetooth.pairConfirm", "Does %1 show this code?")
  else if (kind === "passkey" || kind === "pin") text = t("bluetooth.pairTypeCode", "Type this code on %1, then press Enter on it")
  else if (kind === "enter-pin") text = t("bluetooth.pairEnterPin", "Enter the PIN of %1")
  else if (kind === "enter-passkey") text = t("bluetooth.pairEnterPasskey", "Enter the number %1 shows")
  return text.replace("%1", device)
}

// Declining or cancelling here needs no explanation, so it has no text.
function pairFailureText(reason, tr) {
  var t = typeof tr === "function" ? tr : function(key, english) { return english }
  if (reason === "canceled") return ""
  if (reason === "rejected") return t("bluetooth.pairFailedRejected", "Wrong code, or the device refused")
  if (reason === "timeout" || reason === "no-answer") return t("bluetooth.pairFailedTimeout", "Pairing timed out")
  if (reason === "unreachable" || reason === "unknown-device") return t("bluetooth.pairFailedUnreachable", "No answer: is it on and in pairing mode?")
  if (reason === "busy") return t("bluetooth.pairFailedBusy", "Bluetooth is busy, try again")
  if (reason === "connect") return t("bluetooth.pairFailedConnect", "Paired, but it did not connect")
  return t("bluetooth.pairFailed", "Pairing failed")
}

if (typeof module !== "undefined") {
  module.exports = {
    parsePairEvent: parsePairEvent,
    pairQuestionTyped: pairQuestionTyped,
    pairTypedAnswer: pairTypedAnswer,
    pairQuestionText: pairQuestionText,
    pairFailureText: pairFailureText,
    deviceLabel: deviceLabel,
    toArray: toArray,
    isUuidLike: isUuidLike,
    isAddressLike: isAddressLike,
    normalizedAddress: normalizedAddress,
    hasHumanName: hasHumanName,
    nodeProps: nodeProps,
    nodeText: nodeText,
    bluetoothSinkMatchesDevice: bluetoothSinkMatchesDevice,
    sortedByLabel: sortedByLabel,
    deviceRow: deviceRow,
    rowKey: rowKey,
    deviceLists: deviceLists,
    syncKeyModel: syncKeyModel,
    cloneMap: cloneMap,
    pendingAction: pendingAction,
    withPendingAction: withPendingAction,
    visibleSections: visibleSections,
    sectionDevices: sectionDevices
  }
}
