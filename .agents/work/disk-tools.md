# Disk tools: karchy's own in place of Disktree and GNOME Disks

Owner: the thread of 2026-12-16 (Files' Disk usage, then Settings' Disks & volumes).
Request (user, 2026-12-16): "GNOME Disks / Disktree: I might either want to create our own here so we get visual consistency or choose other apps. [...] Disktree might be something we can build and more properly integrate into Karchy-Files. I think those are the remaining apps I might want to finish before a 1.0.0". Then "yes" to: Disk usage in Files first, Disks & volumes in Settings after it, and both apps leaving the default install (they stay in Quick install; a computer that has them keeps them).

## 1. Disk usage in Files: done (D-374)

- `native/files/src/diskusage.*`, `FolderModel.used`, `shell/plugins/files/UsageMap.qml`, `Explorer.qml` › Disk usage.
- Checked: `tests/files-native.sh` (26 disk usage checks against find's own count), `tests/files-model.js`; `/usr` equal to `du` to the byte; offscreen in tokyo-night, nulifyer, gruvbox and catppuccin-latte, 1100 to 480 px wide; in a VM with the packages installed over an older build: the map and the list's shared selection, double-click, Delete and Ctrl+Z with the Trash's own block growing and shrinking, a file made and one deleted outside Files, Disk usage on the System drive, Details again with the folder's own sort and hidden items, a small tile.
- Not checked: a drive that is slow to read (a hard disk, a cold cache on a large home), a kept network share, larger text sizes, a screen reader.

## 2. Disks and volumes in Settings (D-376)

- `system/storage/disk-manage`, `bin/karchy-settings-storage`, `shell/plugins/settings/Storage{Layout,VolumeDialog,Section,Volume}.qml`, `StorageModel.js` › changing volumes, Files' "Format…". `shell/plugins/files/FilesDialog.qml` is now `shell/Ui/FormDialog.qml`.
- The user saw the design on 2026-12-16 and said to commit if the VM tests pass. They did: `tests/disk-manage.sh` 153 of 153, and with the packages installed, through the windows: create (its password prompt cancelled, then given) and Change size in Settings, Format on a stick in Files, a restart with the new volume in fstab.
- What the VM found: given a whole disk, `format` looked only at the disk itself for what uses it. udisks took the disk's lines out of `/etc/fstab` before its mkfs failed on the busy disk, so the next start had no `/home`. Only volumes are taken now (`is_volume`), and the test compares fstab after every refusal.
- Not run: a disk unplugged during a change.

Done. Next action: none.
