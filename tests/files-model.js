// The Files window's words and small decisions (shell/plugins/files/Model.js).
// Usage: node tests/files-model.js "$PWD"
const assert = require("assert")
const M = require("./lib/qml-js.js").load(process.argv[2] + "/shell/plugins/files/Model.js")
const eq = (a, b) => assert.deepStrictEqual(a, b)
const home = "/home/ann"

// Counts and the selection line.
eq(M.countText(1), "1 item"); eq(M.countText(0), "0 items"); eq(M.countText(50000), "50,000 items")
eq(M.selectionText(0, 0, 0), "")
eq(M.selectionText(3, 4.2e6, 0), "3 selected, 4.2 MB")
// Folders aren't counted up: a selection of folders alone says no size.
eq(M.selectionText(2, 0, 2), "2 selected")
eq(M.selectionText(2, 0, 1), "2 selected, 0 B")

// Dates: the time alone today, the short date before.
const now = new Date(2026, 10, 30, 15, 0).getTime()
const short = d => ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"][d.getMonth()] + " " + d.getDate() + ", " + d.getFullYear()
eq(M.dateText(new Date(2026, 10, 30, 9, 5).getTime(), now, short), "Today 09:05")
eq(M.dateText(new Date(2026, 9, 2, 8, 5).getTime(), now, short), "Oct 2, 2026 08:05")
eq(M.dateText(0, now, short), "")

// The address bar's parts.
eq(M.crumbs(home + "/Projects/karchy", home, null).map(c => c.label), ["Home", "Projects", "karchy"])
eq(M.crumbs(home + "/Projects/karchy", home, null)[1].location, home + "/Projects")
eq(M.crumbs("/usr/share", home, null).map(c => [c.label, c.location]), [["System", "/"], ["usr", "/usr"], ["share", "/usr/share"]])
eq(M.crumbs("/", home, null), [{ label: "System", location: "/" }])
// A drive's own folder starts with its name.
eq(M.crumbs("/run/media/ann/USB/Photos", home, { root: "/run/media/ann/USB", name: "USB" }).map(c => c.label), ["USB", "Photos"])
// A share starts with its server; each part is a place to go back to.
eq(M.crumbs("smb://nas/media/Films%202026", home, null),
  [{ label: "nas", location: "smb://nas/" }, { label: "media", location: "smb://nas/media" }, { label: "Films 2026", location: "smb://nas/media/Films%202026" }])
eq(M.crumbs("smb://nas/", home, null), [{ label: "nas", location: "smb://nas/" }])
eq(M.crumbs("drives", home, null), [{ label: "Drives", location: "drives" }])
eq(M.crumbs("trash:///", home, null), [{ label: "Trash", location: "trash:///" }])
eq(M.pathText(home + "/Documents", home), "Home › Documents")
// A file from a drive (the Trash's original location) starts at the drive.
eq(M.pathText("/run/media/tester/STICK/Photos", home), "STICK › Photos")
eq(M.pathText("/run/media/tester/STICK", home), "STICK")
eq(M.pathText("/srv/data", home), "System › srv › data")
eq(M.serverOf("smb://ann@nas.local/media"), "nas.local")
eq(M.isServer("smb://nas/"), true); eq(M.isServer("smb://nas"), true); eq(M.isServer("smb://nas/media"), false)
eq(M.isRemote("smb://nas/media"), true); eq(M.isRemote("trash:///"), false); eq(M.isRemote("/home"), false)

// Names of places.
eq(M.placeName(home, home), "Home"); eq(M.placeName("/", home), "System")
eq(M.placeName(home + "/Downloads", home), "Downloads"); eq(M.placeName("smb://nas/media/", home), "media")

// Pins are GTK's bookmarks: "uri [label]" lines, kept as they were.
const pins = M.parseBookmarks("file:///home/ann/Downloads\nfile:///home/ann/My%20Projects Work\n\nsmb://nas/media\n")
eq(pins.map(p => [p.location, p.label]), [["/home/ann/Downloads", ""], ["/home/ann/My Projects", "Work"], ["smb://nas/media", ""]])
eq(M.bookmarksText(pins), "file:///home/ann/Downloads\nfile:///home/ann/My%20Projects Work\nsmb://nas/media\n")
eq(M.bookmarksText([]), "")
eq(M.uriFor("/home/ann/My Projects"), "file:///home/ann/My%20Projects")
eq(M.pinIndex(pins, "smb://nas/media"), 2); eq(M.pinIndex(pins, "/tmp"), -1)

// A drop: the same drive moves, another copies; Ctrl copies, Shift moves.
eq(M.dropAction(true, 0), "move"); eq(M.dropAction(false, 0), "copy")
eq(M.dropAction(true, 0x04000000), "copy"); eq(M.dropAction(false, 0x02000000), "move")

// Progress lines.
eq(M.jobDetail({ done: 12e6, total: 40e6, doneItems: 0, totalItems: 3 }), "12 MB of 40 MB")
// Time left, once there is a rate to go by.
eq(M.jobDetail({ done: 12e6, total: 40e6, secondsLeft: -1 }), "12 MB of 40 MB")
eq(M.jobDetail({ done: 12e6, total: 40e6, secondsLeft: 20 }), "12 MB of 40 MB, less than a minute left")
eq(M.jobDetail({ done: 12e6, total: 40e6, secondsLeft: 70 }), "12 MB of 40 MB, about 1 minute left")
eq(M.jobDetail({ done: 12e6, total: 40e6, secondsLeft: 600 }), "12 MB of 40 MB, about 10 minutes left")
eq(M.jobDetail({ done: 12e6, total: 40e6, secondsLeft: 3590 }), "12 MB of 40 MB, about 1 hour left")
eq(M.jobDetail({ done: 0, total: 0, doneItems: 2, totalItems: 5 }), "2 of 5")
eq(M.jobDetail({ done: 0, total: 0, doneItems: 0, totalItems: 1 }), "")

// The name conflict's two files: the newer one says so.
const older = { size: 1000, modified: new Date(2026, 9, 2, 8, 5).getTime() }
const newer = { size: 2000, modified: new Date(2026, 10, 30, 9, 5).getTime() }
eq(M.fileFacts(newer, short, now, older), "2 kB, modified Today 09:05 (newer)")
eq(M.fileFacts(older, short, now, newer), "1 kB, modified Oct 2, 2026 08:05")

// What an empty list says: a filter that matches nothing is not an empty
// folder, and a folder of hidden files offers to show them.
eq(M.emptyState(2, "tax", 0, 12, false).action, "Clear filter")
// Where subfolders can be searched, that is what it offers, in the search's words.
eq(M.emptyState(2, "tax", 0, 12, false, "", false, true), { title: "No items match “tax”", body: "", action: "Search subfolders", actionText: "Search subfolders" })
eq(M.emptyState(2, "", 3, 3, false), { title: "This folder has only hidden items", body: "", action: "Show hidden items", actionText: "Show hidden items" })
eq(M.emptyState(2, "", 0, 0, false).title, "This folder is empty")
eq(M.emptyState(2, "", 0, 0, true).title, "The Trash is empty")
eq(M.emptyState(2, "", 0, 0, true).body, "")
eq(M.emptyState(2, "tax", 0, 12, false).body, "")
// A search says it is looking, then what it didn't find.
eq(M.emptyState(1, "tax", 0, 0, false, "tax", true).title, "Searching…")
eq(M.emptyState(2, "tax", 0, 12, false, "tax", false).action, "Clear search")
eq(M.searchText(0, true, false), "Searching… 0 results")
// A result's folder as an address: a share's in its own words.
eq(M.resultFolder(home, ""), home)
eq(M.resultFolder(home, "Notes/2026"), home + "/Notes/2026")
eq(M.resultFolder("/", "etc"), "/etc")
eq(M.resultFolder("smb://nas/media/", "Films 2026"), "smb://nas/media/Films%202026")
eq(M.pathText(M.resultFolder("smb://nas/media", "Films 100%"), home), "nas › media › Films 100%")
eq(M.searchText(1, false, false), "1 result")
eq(M.searchText(5000, false, true), "The first 5,000 results")

// The drive a window is on, and when it went away.
const system = { path: "/dev/vda2", target: "/", name: "System", state: "open" }
const stick = { path: "/dev/sda1", target: "/run/media/ann/PHOTOS", name: "PHOTOS", state: "open" }
eq(M.driveOf("/run/media/ann/PHOTOS/Holiday", [system, stick]), { path: "/dev/sda1", target: "/run/media/ann/PHOTOS", name: "PHOTOS" })
eq(M.driveOf(home + "/Documents", [system, stick]), null)
// A name that only starts like the drive's folder isn't on it.
eq(M.driveOf("/run/media/ann/PHOTOS2", [system, stick]), null)
const on = M.driveOf("/run/media/ann/PHOTOS", [system, stick])
eq(M.driveGone(on, "/run/media/ann/PHOTOS", [system]), true)
eq(M.driveGone(on, "/run/media/ann/PHOTOS", [system, Object.assign({}, stick, { state: "unlock" })]), true)
eq(M.driveGone(on, "/run/media/ann/PHOTOS", [system, stick]), false)
// Left already: nothing to do.
eq(M.driveGone(on, home, [system]), false)

// Files as another app's dialog (D-207): its words follow the request.
eq(M.pickerWords({ kind: "open", title: "Open Document" }).title, "Open Document")
eq(M.pickerWords({ kind: "open" }).accept, "Open")
eq(M.pickerWords({ kind: "open", multiple: true }).multiple, true)
eq(M.pickerWords({ kind: "save" }), { folder: false, saving: true, title: "Save As", accept: "Save", nameLabel: "File name:", multiple: false })
eq(M.pickerWords({ kind: "open", directory: true }).accept, "Select Folder")
eq(M.pickerWords({ kind: "open", directory: true }).nameLabel, "Folder:")
eq(M.pickerWords({ kind: "savefiles" }).folder, true)
// An app's own label, without GTK's mnemonic underscore.
eq(M.pickerWords({ kind: "open", acceptLabel: "_Import" }).accept, "Import")
// How a folder sorts before the person picks: Downloads newest first, the
// Trash by date deleted, the rest by name. Only the XDG download folder.
eq(M.defaultSort(home + "/Downloads", home + "/Downloads", home), { sort: "modified", desc: true })
eq(M.defaultSort(home + "/Downloads/", home + "/Downloads", home), { sort: "modified", desc: true })
eq(M.defaultSort(home + "/Téléchargements", home + "/Téléchargements", home), { sort: "modified", desc: true })
eq(M.defaultSort(home + "/Downloads", home + "/Téléchargements", home), { sort: "name", desc: false })
eq(M.defaultSort(home + "/Documents", home + "/Downloads", home), { sort: "name", desc: false })
eq(M.defaultSort("/run/media/ann/USB/Downloads", home + "/Downloads", home), { sort: "name", desc: false })
// The download folder taken away (xdg-user-dirs names home): home by name.
eq(M.defaultSort(home, home + "/", home), { sort: "name", desc: false })
eq(M.defaultSort(home + "/Downloads", "", home), { sort: "name", desc: false })
eq(M.defaultSort("trash:///", home + "/Downloads", home), { sort: "deleted", desc: true })
// Where it opens: the app's folder, the folder of the file it saves over,
// where this app's dialog last was, or home.
eq(M.pickerStart({ currentFolder: "/srv/photos" }, home + "/Pictures", home), "/srv/photos")
eq(M.pickerStart({ currentFile: home + "/Documents/report.odt" }, "", home), home + "/Documents")
eq(M.pickerStart({}, home + "/Pictures", home), home + "/Pictures")
eq(M.pickerStart({}, "", home), home)
// The file name box: several files quoted, as Windows writes them, and read back.
eq(M.pickerNameText(["a.txt"]), "a.txt")
eq(M.pickerNameText(["a.txt", "my notes.md"]), '"a.txt" "my notes.md"')
eq(M.pickerNames('"a.txt" "my notes.md"'), ["a.txt", "my notes.md"])
eq(M.pickerNames("  report final.pdf "), ["report final.pdf"])
eq(M.pickerNames(""), [])
// A typed name is in the folder open now; a path or an address is itself.
eq(M.pickerTarget(home + "/Documents", "letter.odt"), home + "/Documents/letter.odt")
eq(M.pickerTarget("/", "etc"), "/etc")
eq(M.pickerTarget(home, "~/Downloads"), "~/Downloads")
eq(M.pickerTarget(home, "/tmp/x"), "/tmp/x")
eq(M.pickerTarget("smb://nas/media", "Films 2026"), "smb://nas/media/Films%202026")
eq(M.pickerFilterOptions([{ name: "Images", rules: [] }, { name: "All files", rules: [] }]),
  [{ value: "0", label: "Images" }, { value: "1", label: "All files" }])

// The window's title follows its folder.
eq(M.windowTitle(home + "/Documents", home), "Documents – Files")
eq(M.windowTitle(home, home), "Home – Files")
eq(M.windowTitle("drives", home), "Drives – Files")
eq(M.windowTitle("", home), "Files")

// What a double click does: programs run, launchers start, the rest opens.
eq(M.openAction({ isDir: true }), "folder")
eq(M.openAction({ isLink: true, broken: true, mime: "inode/symlink" }), "broken")
eq(M.openAction({ mime: "application/x-pie-executable", executable: true }), "run")
eq(M.openAction({ mime: "application/vnd.appimage", executable: true }), "run")
// A downloaded program isn't run until it may be.
eq(M.openAction({ mime: "application/vnd.appimage", executable: false }), "blocked")
eq(M.openAction({ mime: "application/x-desktop", executable: true }), "launch")
eq(M.openAction({ mime: "application/x-desktop", executable: false }), "open")
// A script opens in its editor, as Thunar does, even when it may run.
eq(M.openAction({ mime: "application/x-shellscript", executable: true }), "open")

// The app rows of a file's menu follow what is installed.
const all = () => true, none = () => false
const labels = (e, paths, has) => M.appActions(e, paths, "/d", has).map(a => a.label)
eq(labels({ isDir: true }, ["/d/a"], all), ["Open in VS Code", "Send with LocalSend"])
eq(labels({ isDir: true }, ["/d/a", "/d/b"], all), ["Open in VS Code", "Send with LocalSend"])
eq(labels({ isDir: true }, ["/d/a"], none), [])
eq(labels({ kind: "image" }, ["/d/p.png"], none), ["Set as background"])
// Archives are Files' own (D-208): no app rows for them, even with an
// archive app installed.
eq(labels({ kind: "archive" }, ["/d/a.zip"], p => p === "xarchiver"), [])
eq(M.appActions({ isDir: true }, ["/d/a", "/d/b"], "/d", all)[0].argv, ["code", "/d/a", "/d/b"])
// A file with no local path (a server's share list) gets no app rows.
eq(labels({ isDir: true }, [""], all), [])

// Disk usage: a folder with a path, and what its map and status line say.
eq([home, "/", "smb://nas/media", "trash:///", "drives", ""].map(M.canMeasure), [true, true, false, false, false, false])
eq(M.usageText(12, 48.2e9), "12 items, 48.2 GB"); eq(M.usageText(1, 0), "1 item, 0 B")
eq(M.measuredText(1234567, 2e9), "1,234,567 files, 2 GB")
eq(M.moreText(1), "1 smaller item"); eq(M.unreadableText(2), "2 folders can't be opened")
eq(M.usageTip({ path: "Projects/karchy", bytes: 2e9, more: 0 }, 8e9, "Home"), "Projects › karchy\n2 GB, 25% of Home")
// The block for what is too small to draw, in a folder and in the one shown.
eq(M.usageTip({ path: "Projects", bytes: 1e6, more: 30 }, 8e9, "Home"), "Projects › 30 smaller items\n1 MB, < 1% of Home")
eq(M.usageTip({ path: "", bytes: 8e9, more: 3 }, 8e9, "Home"), "3 smaller items\n8 GB, 100% of Home")
eq(M.usageTip({ path: "a", bytes: 0, more: 0 }, 0, "Home"), "a\n0 B, 0% of Home")

// Properties' permissions: one class changed, the others kept.
eq(M.accessOf(0o644, 6), "write"); eq(M.accessOf(0o644, 3), "read"); eq(M.accessOf(0o640, 0), "none")
eq(M.withAccess(0o644, 0, "none", false).toString(8), "640")
eq(M.withAccess(0o600, 3, "read", false).toString(8), "640")
// A file keeps its run bit; a folder's goes with reading it.
eq(M.withAccess(0o755, 3, "write", false).toString(8), "775")
eq(M.withAccess(0o700, 0, "read", true).toString(8), "705")
eq(M.withAccess(0o755, 0, "none", true).toString(8), "750")
eq(M.withRun(0o644, true).toString(8), "755"); eq(M.withRun(0o640, true).toString(8), "750")
eq(M.withRun(0o755, false).toString(8), "644")
eq(M.totalsText(false, 11000, null), "11 kB (11,000 bytes)")
eq(M.totalsText(false, 28, null), "28 bytes")
eq(M.totalsText(true, 0, null), "Counting…")
eq(M.totalsText(true, 0, { bytes: 2.4e6, files: 3, folders: 1, done: false }), "2.4 MB…")
eq(M.containsText({ bytes: 0, files: 1, folders: 2, done: true }), "1 file, 2 folders")
// Another person's folder: nothing counted, and it says why.
eq(M.totalsText(true, 0, { bytes: 0, files: 0, folders: 0, done: true, unreadable: 1 }), "Unknown")
eq(M.containsText({ bytes: 0, files: 0, folders: 0, done: true, unreadable: 1 }), "No permission to open")
eq(M.containsText({ bytes: 0, files: 4, folders: 1, done: true, unreadable: 2 }), "4 files, 1 folder (some folders can't be read)")

// A drive that is plugged in (D-208): the notification, and its actions.
const plugged = M.driveNotice({ name: "PHOTOS", location: "/run/media/ann/PHOTOS", drive: "/dev/sdb", size: 16e9, ok: true })
eq(plugged.headline, "“PHOTOS” is connected")
eq(plugged.body, "A 16 GB drive. Select to open it in Files.")
eq(plugged.actions.map(a => a.label), ["Open in Files", "Eject"])
eq(plugged.actions[0].argv, ["karchy-files", "/run/media/ann/PHOTOS"])
eq(plugged.actions[1].argv, ["karchy-shell", "karchy.drives", "eject", "/dev/sdb", "PHOTOS"])
// The card's click is the first action: Open in Files.
eq(M.noticeArgv(plugged).slice(0, 9), ["karchy-notification-send", "--app-name", "karchy-drives", "-u", "normal", "-g", "disk.usb", plugged.headline, plugged.body])
eq(M.noticeArgv(plugged).slice(9, 13), ["--action", "Open in Files", "karchy-files", "/run/media/ann/PHOTOS"])
// No drive to power off: only Open. No size: no size said.
eq(M.driveNotice({ name: "X", location: "/m/X", ok: true }).actions.length, 1)
eq(M.driveNotice({ name: "X", location: "/m/X", ok: true }).body, "Select to open it in Files.")
// A canceled password says nothing; another failure says why.
eq(M.driveNotice({ name: "SECRET", ok: false, error: "canceled" }), null)
eq(M.driveNotice({ name: "SECRET", ok: false, error: "Not authorized" }).headline, "“SECRET” couldn't be opened")
eq(M.driveNotice({ name: "SECRET", ok: false, error: "Not authorized" }).body, "Not authorized")
// Eject: safe to remove, or what still has it open.
eq(M.ejectNotice("PHOTOS", true, ""), { headline: "Safe to remove “PHOTOS”", body: "It can be unplugged now." })
eq(M.ejectNotice("", true, "").headline, "Safe to remove the drive")
eq(M.ejectNotice("PHOTOS", false, "PHOTOS is in use, so the disk was not ejected.\n").body, "PHOTOS is in use, so the disk was not ejected.")
eq(M.ejectNotice("PHOTOS", false, "").body, "Close what has it open and try again.")
// The unlock prompt, in Windows' words.
eq(M.unlockWords({ name: "SECRET", retry: false, canRemember: true }),
  { title: "SECRET", message: "Enter the password to unlock this drive.", error: "", remember: "Automatically unlock on this computer" })
eq(M.unlockWords({ name: "", retry: true, canRemember: false }).error, "The password is incorrect. Try again.")
eq(M.unlockWords({ name: "", retry: true, canRemember: false }).title, "Encrypted drive")
eq(M.unlockWords({ name: "", retry: true, canRemember: false }).remember, "")

// Which dragged files a place takes: not into itself, inside itself or where
// they already are.
const up = l => l.slice(0, l.lastIndexOf("/")) || "/"
const took = (files, target) => M.droppable(files, target, up)
eq(took(["/h/a.txt", "/h/b.txt"], "/h/Docs"), ["/h/a.txt", "/h/b.txt"])
eq(took(["/h/a.txt"], "/h"), [])
eq(took(["/h/Docs"], "/h/Docs"), [])
eq(took(["/h/Docs"], "/h/Docs/Old/New"), [])
eq(took(["/h/Docs"], "/h/Docs2"), ["/h/Docs"])
// A dragged selection dropped on a folder in it: the others go.
eq(took(["/h/Docs", "/h/a.txt"], "/h/Docs"), ["/h/a.txt"])
eq(took(["/h/a.txt", "/x/b.txt"], "/h"), ["/x/b.txt"])
eq(took(["smb://nas/media/"], "smb://nas/media/Films"), [])
eq(took(["/h/a.txt"], ""), [])
eq(took(["/h/a.txt"], "drives"), [])

// A drag held at an edge scrolls: nothing in the middle, faster further out,
// never without limit, and not in a view too low to have a middle.
eq(M.edgeSpeed(200, 400, 26), 0)
eq(M.edgeSpeed(26, 400, 26), 0)
eq(M.edgeSpeed(0, 400, 26), -500)
eq(M.edgeSpeed(400, 400, 26), 500)
assert.ok(M.edgeSpeed(390, 400, 26) < M.edgeSpeed(410, 400, 26))
eq(M.edgeSpeed(-900, 400, 26), -1500)
eq(M.edgeSpeed(9000, 400, 26), 1500)
eq(M.edgeSpeed(10, 50, 26), 0)

// The selection box: rows in Details, cells in Icons, whichever corner it
// started from.
const at = (x, y) => ({ x: x, y: y })
const rows = (r0, r1, c0, c1) => ({ firstRow: r0, lastRow: r1, firstColumn: c0, lastColumn: c1 })
eq(M.bandCells(at(300, 10), at(350, 60), 800, 26, 0), rows(0, 2, 0, 0))
eq(M.bandCells(at(350, 60), at(300, 10), 800, 26, 0), rows(0, 2, 0, 0))
eq(M.bandCells(at(150, 150), at(250, 90), 100, 100, 8), rows(0, 1, 1, 2))
// In the gap between two icons it covers neither.
eq(M.bandCells(at(96, 20), at(104, 80), 100, 100, 8), null)
// Past the top it starts above the first row; wholly above, it covers none.
eq(M.bandCells(at(10, 30), at(20, -40), 800, 26, 0), rows(-2, 1, 0, 0))
eq(M.bandCells(at(10, -30), at(20, -40), 800, 26, 0), null)

console.log("files-model: ok")
