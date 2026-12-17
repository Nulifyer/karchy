# Disk tools: karchy's own in place of Disktree and GNOME Disks

Owner: the thread of 2026-12-16 (Files' Disk usage, then Settings' Disks & volumes).
Request (user, 2026-12-16): "GNOME Disks / Disktree: I might either want to create our own here so we get visual consistency or choose other apps. [...] Disktree might be something we can build and more properly integrate into Karchy-Files. I think those are the remaining apps I might want to finish before a 1.0.0". Then "yes" to: Disk usage in Files first, Disks & volumes in Settings after it, and both apps leaving the default install (they stay in Quick install; a computer that has them keeps them).

## 1. Disk usage in Files: done (D-374)

- `native/files/src/diskusage.*`, `FolderModel.used`, `shell/plugins/files/UsageMap.qml`, `Explorer.qml` › Disk usage.
- Checked: `tests/files-native.sh` (26 disk usage checks against find's own count), `tests/files-model.js`; `/usr` equal to `du` to the byte; offscreen in tokyo-night, nulifyer, gruvbox and catppuccin-latte, 1100 to 480 px wide; in a VM with the packages installed over an older build: the map and the list's shared selection, double-click, Delete and Ctrl+Z with the Trash's own block growing and shrinking, a file made and one deleted outside Files, Disk usage on the System drive, Details again with the folder's own sort and hidden items, a small tile.
- Not checked: a drive that is slow to read (a hard disk, a cold cache on a large home), a kept network share, larger text sizes, a screen reader.

## 2. Disks & volumes in Settings

- As Windows 11's: a page under Settings › Storage with each disk, its partitions and free space; create, format, resize, label and delete a volume. "Format…" on a drive in Files. Writing and restoring disk images stays with a Quick install app.
- UDisks2 (installed) does each over D-Bus with polkit. Already in Settings › Storage: health, mount, unlock, eject, keep mounted, check for errors, speed test, password.
- Never offered on the system's disk partitions in use (`docs/components.md`, the subvolume layout). Each destructive step names the disk, its size and what is on it.
- Also to move: `bin/karchy-launch-disks`, `bin/karchy-disk-health` (opens GNOME Disks), `shell/services/AppLibrary.qml`, D-34, D-148.
- Acceptance: every action run in a VM on spare disks (GPT and MBR, ext4, btrfs, exFAT, NTFS, FAT32, LUKS), a busy volume, a wrong password, a cancelled password prompt, a disk unplugged during it.

Next action: the page's design, from Windows 11's Disks & volumes, for the user to see before it is built.
