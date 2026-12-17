.import "../../Commons/Words.js" as Words

// The words and the small decisions of the Files window, apart from its QML
// so they can be checked on their own. Locations are a local path ("/home/a"),
// a URI GIO opens ("smb://nas/media/"), or one of the window's own views:
// "drives" and "trash:///".

var drives = "drives"
var trash = "trash:///"

// The icon map's name for a file of a kind (Karchy.Files' Kind::of).
function glyphName(kind) {
  var names = {
    folder: "files.folder", share: "files.network", image: "files.image", video: "files.video",
    audio: "files.audio", pdf: "files.pdf", archive: "files.archive", code: "files.code", text: "files.text",
    document: "files.document", program: "files.app", link: "files.link"
  }
  return names[kind] || "files.file"
}

// 1234567 as "1,234,567", grouped as the regional format groups it.
function number(n) {
  return Words.count(n)
}

function countText(n) {
  return Words.fill(Words.tn("files.items", n, "%1 item", "%1 items"), [number(n)])
}

// "3 selected, 4.2 MB": what a selection holds. Folders aren't counted up.
function selectionText(count, bytes, folders) {
  if (count <= 0) return ""
  if (bytes > 0 || folders < count)
    return Words.fill(Words.tn("files.selectedSize", count, "%1 selected, %2", "%1 selected, %2"), [count, Words.bytes(bytes)])
  return Words.fill(Words.tn("files.selected", count, "%1 selected", "%1 selected"), [count])
}

function sizeText(isDir, size) {
  return isDir ? "" : Words.bytes(size)
}

function two(n) { return (n < 10 ? "0" : "") + n }

// A file's date as the list shows it: the time alone today, else the short
// date and the time.
function dateText(ms, nowMs, shortDate) {
  if (!ms) return ""
  var d = new Date(ms)
  var now = new Date(nowMs)
  var time = two(d.getHours()) + ":" + two(d.getMinutes())
  if (d.getFullYear() === now.getFullYear() && d.getMonth() === now.getMonth() && d.getDate() === now.getDate())
    return Words.t("files.today", "Today %1").replace("%1", time)
  return shortDate(d) + " " + time
}

function isRemote(location) {
  return /^[a-z][a-z0-9+.-]*:\/\//.test(location) && location !== trash
}

// smb://nas/ itself: a list of shares, where nothing can be made.
function isServer(location) {
  return /^[a-z][a-z0-9+.-]*:\/\/[^\/]+\/?$/.test(location)
}

function serverOf(location) {
  var m = /^[a-z][a-z0-9+.-]*:\/\/([^\/]*)/.exec(location)
  return m ? decodeURIComponent(m[1]).replace(/^[^@]*@/, "") : ""
}

// The parts of the address bar, each a place to go back to. The home folder
// is "Home"; a drive's own folder starts with its name; a network place
// with its server.
function crumbs(location, home, volume) {
  if (location === drives) return [{ label: Words.t("files.drives", "Drives"), location: drives }]
  if (location === trash) return [{ label: Words.t("files.trash", "Trash"), location: trash }]
  if (isRemote(location)) {
    var m = /^([a-z][a-z0-9+.-]*:\/\/)([^\/]*)\/?(.*)$/.exec(location)
    if (!m) return [{ label: location, location: location }]
    var out = [{ label: serverOf(location), location: m[1] + m[2] + "/" }]
    var acc = m[1] + m[2]
    m[3].split("/").filter(function(p) { return p !== "" }).forEach(function(p) {
      acc += "/" + p
      out.push({ label: decodeURIComponent(p), location: acc })
    })
    return out
  }
  var base, baseLabel
  if (volume && volume.root && (location === volume.root || location.indexOf(volume.root + "/") === 0)) {
    base = volume.root
    baseLabel = volume.name
  } else if (location === home || location.indexOf(home + "/") === 0) {
    base = home
    baseLabel = Words.t("files.home", "Home")
  } else {
    base = "/"
    baseLabel = Words.t("files.system", "System")
  }
  var parts = [{ label: baseLabel, location: base }]
  var rest = location.slice(base.length).split("/").filter(function(p) { return p !== "" })
  var path = base === "/" ? "" : base
  rest.forEach(function(p) {
    path += "/" + p
    parts.push({ label: p, location: path })
  })
  return parts
}

// A folder's path as the address bar would show it: "Home › Documents".
// A path as the address bar shows it. One on a drive udisks mounted
// (/run/media/<user>/<name>, or /media/…) starts at the drive's name, as
// the address bar does on it, not at "System › run › media".
function pathText(path, home) {
  var m = /^(\/run\/media\/[^\/]+\/[^\/]+|\/media\/[^\/]+\/[^\/]+)(\/|$)/.exec(path)
  var volume = m ? { root: m[1], name: m[1].slice(m[1].lastIndexOf("/") + 1) } : null
  return crumbs(path, home, volume).map(function(c) { return c.label }).join(" › ")
}

// What a location is called: in the sidebar, the window's list and the
// sentences about it.
function placeName(location, home) {
  if (location === drives) return Words.t("files.drives", "Drives")
  if (location === trash) return Words.t("files.trash", "Trash")
  if (location === home) return Words.t("files.home", "Home")
  if (location === "/") return Words.t("files.system", "System")
  var c = location.replace(/\/+$/, "")
  if (isRemote(location)) {
    var parts = crumbs(location, home, null)
    return parts.length ? parts[parts.length - 1].label : location
  }
  return c.slice(c.lastIndexOf("/") + 1) || location
}

// ~/.config/gtk-3.0/bookmarks, the pinned folders the GTK file picker and
// Thunar also show: one "uri [label]" per line.
function parseBookmarks(text) {
  var out = []
  String(text || "").split("\n").forEach(function(line) {
    line = line.trim()
    if (line === "") return
    var space = line.indexOf(" ")
    var uri = space === -1 ? line : line.slice(0, space)
    var label = space === -1 ? "" : line.slice(space + 1).trim()
    var location = uri.indexOf("file://") === 0 ? decodeURIComponent(uri.slice(7)) : uri
    out.push({ uri: uri, location: location, label: label })
  })
  return out
}

function bookmarksText(list) {
  return list.map(function(b) { return b.uri + (b.label ? " " + b.label : "") }).join("\n") + (list.length ? "\n" : "")
}

function uriFor(location) {
  if (location.charAt(0) !== "/") return location
  return "file://" + location.split("/").map(function(p) { return encodeURIComponent(p) }).join("/")
}

function pinIndex(list, location) {
  for (var i = 0; i < list.length; i++) if (list[i].location === location) return i
  return -1
}

// The icon of a pinned folder: the XDG folders keep their own.
function pinGlyph(location, dirs) {
  if (isRemote(location)) return "files.network"
  return "files.folder"
}

// A running job's second line: how far it is.
function jobDetail(job) {
  if (!job) return ""
  if (job.total > 0) {
    var left = timeLeft(job.secondsLeft)
    return Words.fill(left ? Words.t("files.jobBytesLeft", "%1 of %2, %3") : Words.t("files.jobBytes", "%1 of %2"), [Words.bytes(job.done), Words.bytes(job.total), left])
  }
  if (job.totalItems > 1) return Words.fill(Words.t("files.jobItems", "%1 of %2"), [job.doneItems, job.totalItems])
  return ""
}

// A transfer's time left, roughly, as Explorer says it: nothing until
// there is a rate to go by.
function timeLeft(seconds) {
  if (seconds === undefined || seconds < 0) return ""
  if (seconds < 60) return Words.t("files.lessThanMinuteLeft", "less than a minute left")
  var minutes = Math.round(seconds / 60)
  if (minutes < 60) return Words.fill(Words.tn("files.minutesLeft", minutes, "about %1 minute left", "about %1 minutes left"), [minutes])
  var hours = Math.round(seconds / 3600)
  return Words.fill(Words.tn("files.hoursLeft", hours, "about %1 hour left", "about %1 hours left"), [hours])
}

// The conflict question's two files, side by side; the newer one says so,
// as Explorer's "Replace or Skip Files" does.
function fileFacts(info, shortDate, nowMs, other) {
  if (!info || info.size === undefined) return ""
  var newer = other && other.modified !== undefined && info.modified > other.modified
  var when = dateText(info.modified, nowMs, shortDate)
  if (info.isDir) return (newer ? Words.t("files.folderFactsNewer", "Folder, modified %1 (newer)") : Words.t("files.folderFacts", "Folder, modified %1")).replace("%1", when)
  return Words.fill(newer ? Words.t("files.fileFactsNewer", "%1, modified %2 (newer)") : Words.t("files.fileFacts", "%1, modified %2"), [Words.bytes(info.size), when])
}

// Where a drop moves rather than copies: the same filesystem, as Explorer
// does on one drive. Shift forces a move and Ctrl a copy.
var controlModifier = 0x04000000
var shiftModifier = 0x02000000

// Of dragged files, those a folder can take: none into itself or a folder
// inside it, nor where it already is. `parentOf` is FileOps'.
function droppable(locations, target, parentOf) {
  if (!target || target === drives) return []
  return locations.filter(function(l) {
    var inside = l.charAt(l.length - 1) === "/" ? l : l + "/"
    return l !== target && target.indexOf(inside) !== 0 && parentOf(l) !== target
  })
}

// How fast a view scrolls under a drag held at its edge, in pixels a second:
// nothing until the pointer is within `zone` of the top or bottom, then
// faster the further it goes, past the edge too. Negative is up.
function edgeSpeed(y, height, zone) {
  if (height <= zone * 2) return 0
  var past = y < zone ? y - zone : y > height - zone ? y - (height - zone) : 0
  return Math.max(-3, Math.min(3, past / zone)) * 500
}

// The files a selection box covers, as the view's rows and columns: the box's
// corners in the content's coordinates, and `inset`, the room around a file
// in its cell that covering doesn't count. null for none.
function bandCells(a, b, cellWidth, cellHeight, inset) {
  var left = Math.min(a.x, b.x), right = Math.max(a.x, b.x), top = Math.min(a.y, b.y), bottom = Math.max(a.y, b.y)
  var cells = {
    firstRow: Math.floor((top + inset) / cellHeight), lastRow: Math.floor((bottom - inset) / cellHeight),
    firstColumn: Math.floor((left + inset) / cellWidth), lastColumn: Math.floor((right - inset) / cellWidth)
  }
  return cells.lastRow < cells.firstRow || cells.lastColumn < cells.firstColumn || cells.lastRow < 0 || cells.lastColumn < 0 ? null : cells
}

function dropAction(sameDevice, modifiers) {
  if (modifiers & controlModifier) return "copy"
  if (modifiers & shiftModifier) return "move"
  return sameDevice ? "move" : "copy"
}

// What the list says when it shows nothing. A filter that matches nothing
// in the folder offers to look in its subfolders (`canSearch`: not the
// Trash, not a server's list of shares), as Enter in the box does.
function emptyState(status, filter, hiddenCount, total, isTrash, search, searching, canSearch) {
  if (search) {
    if (searching) return { title: Words.t("files.searching", "Searching…"), body: "", action: "" }
    return { title: noMatch(search), body: "", action: "Clear search", actionText: Words.t("files.clearSearch", "Clear search") }
  }
  if (filter !== "" && total > 0)
    return canSearch ? { title: noMatch(filter), body: "", action: "Search subfolders", actionText: Words.t("files.searchSubfolders", "Search subfolders") }
      : { title: noMatch(filter), body: "", action: "Clear filter", actionText: Words.t("files.clearFilter", "Clear filter") }
  if (isTrash) return { title: Words.t("files.trashEmpty", "The Trash is empty"), body: "", action: "" }
  if (hiddenCount > 0 && hiddenCount === total)
    return { title: Words.t("files.onlyHidden", "This folder has only hidden items"), body: "", action: "Show hidden items", actionText: Words.t("files.showHidden", "Show hidden items") }
  return { title: Words.t("files.folderEmpty", "This folder is empty"), body: "", action: "" }
}

function noMatch(text) {
  return Words.t("files.noMatch", "No items match “%1”").replace("%1", text)
}

// Where a search result is: the folder searched and the result's folder
// under it, as an address (a share's stays an smb:// one, not gvfs's own
// folder for it).
function resultFolder(location, rel) {
  var base = location.length > 1 ? location.replace(/\/+$/, "") : location
  if (!rel) return location
  if (!isRemote(location)) return (base === "/" ? "" : base) + "/" + rel
  return base + "/" + rel.split("/").map(encodeURIComponent).join("/")
}

// The drive (not the system's) a location is on: { path, target, name }, or
// null. `devices` are Drives' places.
function driveOf(location, devices) {
  for (var i = 0; i < devices.length; i++) {
    var d = devices[i]
    if (d.state !== "open" || !d.target || d.target === "/") continue
    if (location === d.target || location.indexOf(d.target + "/") === 0) return { path: d.path, target: d.target, name: d.name }
  }
  return null
}

// The drive a window was on went away (ejected, unplugged, locked) while the
// window still shows it.
function driveGone(was, location, devices) {
  if (!was || (location !== was.target && location.indexOf(was.target + "/") !== 0)) return false
  return !devices.some(function(d) { return d.path === was.path && d.state === "open" })
}

// ------------------------------------------------------------ the picker
//
// Files as another app's Open or Save dialog (D-207). A request (from
// karchy-files-portal through FilePicker) is { id, kind: "open" | "save" |
// "savefiles", title, app, multiple, directory, acceptLabel, filters,
// currentFilter, currentName, currentFolder, currentFile, files, choices }.

// What the dialog is: its title, its button, and whether it picks a folder.
function pickerWords(request) {
  var folder = !!request.directory || request.kind === "savefiles"
  var saving = request.kind === "save" || request.kind === "savefiles"
  var accept = request.acceptLabel ? String(request.acceptLabel).replace(/_/g, "") : ""
  return {
    folder: folder,
    saving: request.kind === "save",
    title: request.title || (request.kind === "save" ? Words.t("files.saveAs", "Save As") : folder ? Words.t("files.selectFolder", "Select Folder") : Words.t("common.open", "Open")),
    accept: accept || (request.kind === "save" ? Words.t("common.save", "Save") : request.kind === "savefiles" ? Words.t("files.saveHere", "Save here")
      : folder ? Words.t("files.selectFolder", "Select Folder") : Words.t("common.open", "Open")),
    nameLabel: folder ? Words.t("files.folderLabel", "Folder:") : Words.t("files.fileNameLabel", "File name:"),
    multiple: !!request.multiple && !saving
  }
}

// How a folder sorts until the person picks a sort there: the Trash by
// date deleted and Downloads (the XDG download folder) by date modified,
// newest first, so the latest file is on top; every other folder by name.
// "downloads" is "" when that folder is taken away (xdg-user-dirs then
// names home).
function defaultSort(location, downloads, home) {
  if (location === trash) return { sort: "deleted", desc: true }
  var d = String(downloads || "").replace(/\/+$/, "")
  if (d !== "" && d !== String(home || "").replace(/\/+$/, "") && location.replace(/\/+$/, "") === d)
    return { sort: "modified", desc: true }
  return { sort: "name", desc: false }
}

// Where it opens: the folder the app asked for, the folder of the file it
// saves over, where this app's dialog was last, or home.
function pickerStart(request, remembered, home) {
  if (request.currentFolder) return request.currentFolder
  if (request.currentFile) {
    var f = request.currentFile.replace(/\/+$/, "")
    var cut = f.lastIndexOf("/")
    if (cut > 0) return f.slice(0, cut)
  }
  return remembered || home
}

// The file name box for the files selected: one name, or each name quoted,
// as Windows writes several.
function pickerNameText(names) {
  if (names.length === 0) return ""
  if (names.length === 1) return names[0]
  return names.map(function(n) { return "\"" + n + "\"" }).join(" ")
}

// The names typed or listed in the box: quoted ones, or the whole text.
function pickerNames(text) {
  var t = String(text || "").trim()
  if (t === "") return []
  var quoted = t.match(/"[^"]+"/g)
  if (quoted && quoted.join(" ") === t.replace(/\s+(?=")/g, " ")) return quoted.map(function(q) { return q.slice(1, -1) })
  return [t]
}

// A typed name as a location: an address or a path as it is ("~/x" too),
// anything else inside the folder open now.
function pickerTarget(location, typed) {
  var t = String(typed || "").trim()
  if (t === "") return ""
  if (t.charAt(0) === "/" || t.charAt(0) === "~" || /^[a-z][a-z0-9+.-]*:\/\//.test(t) || t.indexOf("\\\\") === 0) return t
  if (isRemote(location)) return location.replace(/\/+$/, "") + "/" + t.split("/").map(encodeURIComponent).join("/")
  return (location === "/" ? "" : location.replace(/\/+$/, "")) + "/" + t
}

// The filter list as the type box shows it.
function pickerFilterOptions(filters) {
  return (filters || []).map(function(f, i) { return { value: String(i), label: f.name } })
}

// The status line of a search: how many it found, and whether it goes on.
function searchText(count, searching, limited) {
  if (searching) return Words.fill(Words.tn("files.searchingResults", count, "Searching… %1 result", "Searching… %1 results"), [number(count)])
  if (limited) return Words.fill(Words.tn("files.firstResults", count, "The first %1 result", "The first %1 results"), [number(count)])
  return Words.fill(Words.tn("files.results", count, "%1 result", "%1 results"), [number(count)])
}

// A window's title: its folder, then the app ("Documents – Files").
function windowTitle(location, home) {
  // "Files" stays as it is: the window switcher knows Files' windows by it.
  return (location ? placeName(location, home) + " – " : "") + "Files"
}

// The apps a file's menu offers beyond the window's own: karchy's file
// actions (D-36, D-76: VS Code on folders, the background on an image,
// LocalSend). Archives and Disk usage are Files' own (Explorer.qml, D-208,
// D-374). `paths` are the selected files' local paths, `e` the one
// right-clicked, `folder` where they are; `has(program)` whether an
// optional app is installed. Each { label, icon, argv }.
function appActions(e, paths, folder, has) {
  var out = []
  if (!e || !paths.length || paths.some(function(p) { return !p })) return out
  var single = paths.length === 1
  if (e.isDir && has("code")) out.push({ label: Words.t("files.openVsCode", "Open in VS Code"), icon: "files.code", argv: ["code"].concat(paths) })
  // A background is a picture the desktop draws (karchy-theme-bg-set's).
  if (e.kind === "image" && single && /\.(jpe?g|png|webp|bmp|gif)$/i.test(String(paths[0]))) out.push({ label: Words.t("files.setBackground", "Set as background"), icon: "files.image", argv: ["karchy-file-action", "wallpaper", paths[0]] })
  if (has("localsend")) out.push({ label: Words.t("files.sendLocalSend", "Send with LocalSend"), icon: "files.send", argv: ["localsend", "--headless", "send"].concat(paths) })
  return out
}

// ------------------------------------------------------------ Disk usage

// Whether Disk usage can measure a place: a folder with a path of its own,
// not a server's address, the Trash or the list of drives.
function canMeasure(location) {
  return String(location || "").charAt(0) === "/"
}

// How far a measurement is: "245,112 files, 48 GB".
function measuredText(files, bytes) {
  return Words.fill(Words.tn("files.usageMeasured", files, "%1 file, %2", "%1 files, %2"), [number(files), Words.bytes(bytes)])
}

// The block that stands for what is too small to draw.
function moreText(count) {
  return Words.fill(Words.tn("files.usageMore", count, "%1 smaller item", "%1 smaller items"), [number(count)])
}

// A folder's status line in Disk usage: "12 items, 48 GB".
function usageText(count, bytes) {
  return Words.fill(Words.tn("files.usageHolds", count, "%1 item, %2", "%1 items, %2"), [number(count), Words.bytes(bytes)])
}

function unreadableText(count) {
  return Words.fill(Words.tn("files.usageUnreadable", count, "%1 folder can't be opened", "%1 folders can't be opened"), [number(count)])
}

// What hovering a block says: where it is, its size, and how much of the
// folder shown that is.
function usageTip(block, total, place) {
  var name = block.more > 0 ? moreText(block.more) : ""
  var where = String(block.path || "").split("/").filter(function(p) { return p !== "" }).join(" › ")
  var first = name === "" ? where : where === "" ? name : where + " › " + name
  var share = total > 0 ? block.bytes / total * 100 : 0
  return first + "\n" + Words.fill(Words.t("files.usageShare", "%1, %2% of %3"),
    [Words.bytes(block.bytes), share > 0 && share < 1 ? "< 1" : number(Math.round(share)), place])
}

// Properties: who may do what, from the permission bits. `shift` is 6 for
// the owner, 3 for the group, 0 for everyone else.
function accessOf(mode, shift) {
  var bits = (mode >> shift) & 7
  if (bits & 2) return "write"
  if (bits & 4) return "read"
  return "none"
}

function accessOptions(isDir) {
  return isDir
    ? [{ value: "write", label: Words.t("files.accessCreateDelete", "Create and delete files") }, { value: "read", label: Words.t("files.accessOpen", "Open files") },
      { value: "none", label: Words.t("files.accessNone", "None") }]
    : [{ value: "write", label: Words.t("files.accessReadWrite", "Read and write") }, { value: "read", label: Words.t("files.accessReadOnly", "Read only") },
      { value: "none", label: Words.t("files.accessNone", "None") }]
}

// The mode with one class's access changed. A folder's x (enter it) goes
// with reading it; a file keeps its x (run it), which has its own switch.
function withAccess(mode, shift, access, isDir) {
  var keep = isDir ? 0 : (mode >> shift) & 1
  var bits = access === "write" ? 6 : access === "read" ? 4 : 0
  if (isDir && bits) bits |= 1
  return (mode & ~(7 << shift)) | ((bits | keep) << shift)
}

// "Allow running as a program": run for whoever may read it.
function withRun(mode, on) {
  if (!on) return mode & ~0o111
  var out = mode | 0o100
  if (mode & 0o40) out |= 0o10
  if (mode & 0o4) out |= 0o1
  return out
}

// Properties' Size line: a file's bytes, or what a count has found so far.
// A folder that couldn't be opened at all (another person's) has no totals
// to show; one with such folders inside has totals without theirs.
function unreadable(totals) {
  return !!totals && totals.done && totals.unreadable > 0 && totals.files === 0 && totals.folders === 0
}

function totalsText(counted, size, totals) {
  if (!counted) return size >= 1000 ? Words.fill(Words.tn("files.sizeBytes", size, "%1 (%2 byte)", "%1 (%2 bytes)"), [Words.bytes(size), number(size)])
    : Words.fill(Words.tn("files.bytes", size, "%1 byte", "%1 bytes"), [number(size)])
  if (!totals) return Words.t("files.counting", "Counting…")
  if (unreadable(totals)) return Words.t("files.unknown", "Unknown")
  return Words.bytes(totals.bytes) + (totals.done ? "" : "…")
}

function containsText(totals) {
  if (!totals) return Words.t("files.counting", "Counting…")
  if (unreadable(totals)) return Words.t("files.noPermission", "No permission to open")
  var files = Words.fill(Words.tn("files.fileCount", totals.files, "%1 file", "%1 files"), [number(totals.files)])
  var folders = Words.fill(Words.tn("files.folderCount", totals.folders, "%1 folder", "%1 folders"), [number(totals.folders)])
  var text = !totals.done ? Words.t("files.containsCounting", "%1, %2…")
    : totals.unreadable > 0 ? Words.t("files.containsSome", "%1, %2 (some folders can't be read)")
    : Words.t("files.contains", "%1, %2")
  return Words.fill(text, [files, folders])
}

function typeLine(info, described) {
  if (info.isLink) return info.broken ? Words.t("files.linkBroken", "Link (its target is missing)") : Words.t("files.linkTo", "Link to %1").replace("%1", described.toLowerCase())
  return described
}

// What opening a file does: a program that may run runs, a launcher that
// may run starts its app, a program that may not run ("blocked": a download
// isn't allowed to until Properties says so) says why, anything else opens
// in its app.
function openAction(e) {
  if (e.isDir) return "folder"
  // A link whose target is gone: there is nothing to open.
  if (e.broken) return "broken"
  var mime = e.mime || ""
  var program = mime === "application/x-executable" || mime === "application/x-pie-executable"
    || mime === "application/vnd.appimage" || mime === "application/x-sharedlib"
  if (program) return e.executable ? "run" : "blocked"
  if (e.executable && mime === "application/x-desktop") return "launch"
  return "open"
}

// A drive that is plugged in (D-208): the notification that says it was
// opened, as Windows names "USB Drive (E:)", or why it wasn't. Its card
// opens the drive in Files; Eject is the other action. `result` is
// AutoMount's: { name, location, drive, size, ok, error }. Null when there
// is nothing to say (the person canceled the password).
function driveNotice(result) {
  var named = !!result.name
  if (!result.ok) {
    if (result.error === "canceled") return null
    return { headline: named ? Words.t("files.driveNotOpened", "“%1” couldn't be opened").replace("%1", result.name) : Words.t("files.theDriveNotOpened", "The drive couldn't be opened"),
      body: String(result.error || ""), actions: [] }
  }
  var body = result.size > 0 ? Words.t("files.driveSizeOpen", "A %1 drive. Select to open it in Files.").replace("%1", Words.bytes(result.size))
    : Words.t("files.driveOpen", "Select to open it in Files.")
  var actions = [{ label: Words.t("files.openInFiles", "Open in Files"), argv: ["karchy-files", result.location] }]
  if (result.drive) actions.push({ label: Words.t("files.eject", "Eject"), argv: ["karchy-shell", "karchy.drives", "eject", result.drive, String(result.name || "")] })
  return { headline: named ? Words.t("files.driveConnected", "“%1” is connected").replace("%1", result.name) : Words.t("files.theDriveConnected", "The drive is connected"),
    body: body, actions: actions }
}

// The notification after Eject: Windows' "Safe to remove hardware", or what
// still has it open.
function ejectNotice(name, ok, error) {
  if (ok) return { headline: name ? Words.t("files.safeToRemove", "Safe to remove “%1”").replace("%1", name) : Words.t("files.safeToRemoveDrive", "Safe to remove the drive"),
    body: Words.t("files.canUnplug", "It can be unplugged now.") }
  return { headline: name ? Words.t("files.notEjected", "“%1” wasn't ejected").replace("%1", name) : Words.t("files.driveNotEjected", "The drive wasn't ejected"),
    body: String(error || "").trim() || Words.t("files.closeAndRetry", "Close what has it open and try again.") }
}

// karchy-notification-send's arguments for a notice: shown as it comes
// (normal urgency; a low one goes straight to the Silent list).
function noticeArgv(notice) {
  var argv = ["karchy-notification-send", "--app-name", "karchy-drives", "-u", "normal", "-g", "disk.usb", notice.headline, notice.body]
  ;(notice.actions || []).forEach(function(a) { argv = argv.concat(["--action", a.label]).concat(a.argv) })
  return argv
}

// The unlock prompt for an encrypted drive, in Windows' words for a
// BitLocker drive.
function unlockWords(question) {
  return {
    title: String(question.name || "") || Words.t("files.encryptedDrive", "Encrypted drive"),
    message: Words.t("files.unlockAsk", "Enter the password to unlock this drive."),
    error: question.retry ? Words.t("files.wrongPassword", "The password is incorrect. Try again.") : "",
    remember: question.canRemember ? Words.t("files.autoUnlock", "Automatically unlock on this computer") : ""
  }
}

if (typeof module !== "undefined") {
  module.exports = {
    drives: drives, trash: trash, isServer: isServer, glyphName: glyphName, number: number, countText: countText,
    selectionText: selectionText, sizeText: sizeText, dateText: dateText, isRemote: isRemote, serverOf: serverOf,
    crumbs: crumbs, pathText: pathText, placeName: placeName, parseBookmarks: parseBookmarks,
    bookmarksText: bookmarksText, uriFor: uriFor, pinIndex: pinIndex, jobDetail: jobDetail, fileFacts: fileFacts,
    dropAction: dropAction, droppable: droppable, edgeSpeed: edgeSpeed, bandCells: bandCells, emptyState: emptyState, searchText: searchText, windowTitle: windowTitle, resultFolder: resultFolder,
    driveOf: driveOf, driveGone: driveGone,
    pickerWords: pickerWords, defaultSort: defaultSort, pickerStart: pickerStart, pickerNameText: pickerNameText, pickerNames: pickerNames,
    pickerTarget: pickerTarget, pickerFilterOptions: pickerFilterOptions,
    driveNotice: driveNotice, ejectNotice: ejectNotice, noticeArgv: noticeArgv, unlockWords: unlockWords,
    appActions: appActions, accessOf: accessOf, accessOptions: accessOptions, withAccess: withAccess,
    canMeasure: canMeasure, measuredText: measuredText, moreText: moreText, usageText: usageText,
    unreadableText: unreadableText, usageTip: usageTip,
    withRun: withRun, totalsText: totalsText, containsText: containsText, typeLine: typeLine, openAction: openAction
  }
}
