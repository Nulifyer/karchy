# Storage, bees, disks and kept mounts

Read this before you mount or unmount storage, change `/etc/fstab`, switch background deduplication, check a disk, or change an encryption password. Partitioning, formatting and `/etc/fstab` edits are large changes: plan them with the user first.

## Reading the state

`karchy-settings-storage` is the Settings › Storage page's command. Nothing in it runs as root.

- `karchy-settings-storage status` prints JSON: every disk with its volumes, space and mount points, the partition and layers each volume sits on (`partition`, `layers`), the disk's other partitions (`others`), what karchy keeps mounted, the counted btrfs breakdown when there is one, and current disk-health warnings.
- `karchy-settings-storage usage` prints only the space figures, by filesystem UUID: `fsSize`, `fsUsed`, `fsAvail`, and for btrfs `onDisk` with `data` and `metadata` in bytes. It is instant and needs no root.
- `karchy-settings-storage health` prints each disk's SMART health, wear and temperature, asked of the disks now. No password for an administrator at the computer; for anyone else it prints an empty list.
- `karchy-settings-storage subvolumes` prints, for each mounted btrfs filesystem by UUID, its top-level subvolumes with where each is mounted, and how many snapshots and nested subvolumes it has. btrfs lets only root list them: an administrator at the computer gets the full list without a password; anyone else gets the mounted ones and `null` counts. No size per subvolume exists: they share the filesystem's space.
- `karchy-settings-storage snapshots` prints the system's snapshots (snapper's, of `/`): number, kind (`single` for karchy's restore points, `pre`, `post`), date, description, `important` and snapper's `cleanup`. `karchy snapshot list` gives the restore points from it. `null` when the session may not ask without a password. Read `snapshots.md` before you act on one.
- `karchy-settings-storage shares` prints the network shares kept at `/mnt`, each `connected`, `idle`, `unreachable` or `private` (someone else's, for them only), with who can use it (`access`: `me` or `everyone`), who kept it (`keeper`, `mine`) and whether you may change it (`manage`). It never waits on a server that is away. Prefer it to `df` or `ls /mnt/<share>`, which can block for about 30 seconds on an unreachable share.
- `karchy-settings-storage bees` prints whether deduplication is on, running, and how far it is. Switched on but not running, it says why: `waitsForPower` (a laptop on battery; it starts again on the charger) or `failed` (it ended with an error; `karchy-settings-storage bees log` prints the end of its log). Neither set means it was stopped by hand.
- `karchy settings storage` opens the page.
- `karchy-drive-info <drive>` prints one drive's size, model and partitions.

## The system disk layout

- Partition 1 is the EFI partition at `/boot`. Partition 2 is LUKS2 with one btrfs filesystem inside. An install made without disk encryption has the btrfs filesystem directly on partition 2. `lsblk -o NAME,FSTYPE` shows which: `crypto_LUKS` or `btrfs`. `KARCHY_ENCRYPT` in `/etc/karchy/install.conf` records the install's answer (`encrypted` or `login`).
- A data disk the installer encrypted is one LUKS2 volume with btrfs, mounted at `/mnt/data` (`data2`, …). `/etc/crypttab` opens it at boot with a key file in `/etc/cryptsetup-keys.d` (root only). The install password opens it too. Do not delete the key file or the crypttab line while the disk is in use.
- The subvolumes are `@ @home @root @srv @cache @log @tmp @swap`. Mount options are `noatime,compress=zstd:1`.
- Do not change the subvolume layout, the system lines in `/etc/fstab`, or the swap file. Snapshots, hibernation and recovery depend on them.

## Space figures

btrfs shares and compresses data, so `du` and `df` disagree.

- For how full a disk is, use `karchy-settings-storage usage`. `onDisk.data + onDisk.metadata` is what btrfs has written to the disk (the "Used" of `btrfs filesystem usage`), snapshots included, and `fsAvail` is the room left, an estimate. These are btrfs's own running totals, so they are always current.
- The breakdown of where the space goes is not kept by btrfs and has to be counted from every file's metadata. Nothing counts it in the background. `karchy-settings-storage measure` starts the count (the page's "Measure now"); it takes from half a minute to many minutes and writes `/var/lib/karchy/storage/measurement.json`, which `status` then shows as `measured` with `measurement.time`. Ask the user before starting it on a large disk, and say how old the figures are when you quote them.
- "Your files" is what files reference. "Files on disk" is what those extents take. "Saved by sharing" covers reflink copies and all deduplication, not only bees. "Held only by snapshots" is space that returns when snapper deletes old snapshots.
- When the disk is full, check "Held only by snapshots" before you delete user files. Read `snapshots.md` to remove snapshots.

## Freeing space

Settings › Storage has "Cleanup recommendations": four rows with a size and a checkbox, and one "Clean up" button. `karchy-storage-cleanup` is its command.

- `karchy-storage-cleanup scan` measures and changes nothing. It prints one JSON object per line: `cache` (downloaded package files), `orphans` (packages nothing needs any more, with their names in `packages`), `trash`, and `temp` (`~/.cache`). Use it to answer "what can I free?".
- `karchy-storage-cleanup clean [cache] [orphans=<name>,<name>...] [trash] [temp]` removes what is named and prints `done <id> <bytes>` or `failed <id> <reason>` per item. `cache` and `orphans` ask for an administrator's password; a closed prompt cancels the whole clean (exit 130).
- `cache` keeps the newest version of every installed package and removes the rest (`paccache -rk1` and `paccache -ruk0`). The weekly `paccache.timer` already keeps three versions.
- `orphans=` takes exactly the names `scan` listed. A different list is refused and nothing is removed. Packages karchy is made of are never listed. Show the user the names before you remove them.
- `trash` empties the Trash for good. Ask the user first.
- `temp` removes what is in `~/.cache`, except what a running program has open, karchy's own folders, and anything holding a socket. Apps make these files again.
- Snapshots are never removed by a clean.

## Restore points on the page

- Settings › Storage › Restore points lists the system's restore points, newest first (`karchy snapshot list --json`): date, description, and Update, Apps, Manual or Package change. A package change's description is snap-pac's, pacman's command line cut at 72 characters; the page says it in words ("Installed claude-code", "Removed htop", "Updated all packages"), and `karchy snapshot list` prints it as it is. It shows the newest five; "Show all" shows the rest. Under the list it says what snapshots hold once "Measure now" has counted it.
- "Create restore point…" asks for a description and makes an important restore point after an administrator's password, as `karchy snapshot create "<description>"` does. "Before" is put in front of the description, and the page says how it will be listed while the user types.
- The page restores nothing. To go back to a restore point the user restarts and picks it under `Snapshots` in the boot menu; an update is gone back to from "Update history". Read `snapshots.md`.

## bees (background deduplication)

bees deduplicates the system disk as `karchy-bees.service`, with limits set by the package: one thread, idle CPU and I/O. On a laptop it runs on AC power only.

- `dedupBytes` in `karchy-settings-storage bees` is bees' own count of data it has shared since it started (`since`). It restarts with the service and never goes down, so call it an estimate of bees' work, not the space saved now. "Saved by sharing" in the counted breakdown is the exact figure.

- Switch it with `karchy-settings-storage bees on|off`. No password for an administrator at the computer; a standard user is asked for an administrator's. `off` writes `ENABLED=no` to `/etc/karchy/bees.conf` and stops the service. Space already shared stays shared.
- Do not run `systemctl enable|disable karchy-bees.service` yourself. The switch above keeps the config and the service in step.
- karchy's defaults are in `/usr/share/karchy/bees.conf`. The user's `/etc/karchy/bees.conf` is read last and wins. Change options there only when the user asks, and keep the edit small: bees does not start with an option it does not know.
- `on` is refused while the packaged default is `ENABLED=no`. karchy ships that when a kernel release is unsafe with bees. Do not work around it.
- Do not delete bees' state (`.beeshome`). A VM disk image or database is safe: karchy's options keep preallocated space and never rewrite read-only snapshots.

## Mounting

| Need | Command |
| --- | --- |
| Mount or unmount one volume | `karchy-settings-storage mount <device>`, `unmount <device>` |
| Unmount and power off a removable disk | `karchy-settings-storage eject <disk>` |
| Unlock an encrypted volume | `karchy shell karchy.drives unlock <device>` (the shell's password prompt, then a notification; D-208). In a terminal: `karchy-settings-storage unlock <device>` |

USB drives mount by themselves: the shell's Files service (`karchy-files`, D-208) mounts each drive udisks says to mount automatically when it is plugged in, says so in a notification ("“PHOTOS” is connected", with Open in Files and Eject), and asks for an encrypted one's password in its own prompt. Only the person whose session is on screen gets it mounted. udiskie is not used. Do not add fstab lines for removable drives.

## Kept mounts

A kept mount is a line in `/etc/fstab` that karchy wrote. Use the commands. Do not write those lines by hand.

- Internal data disk: `karchy-settings-storage keep <device>` opens a terminal that runs `karchy-disk-keep <device>`. It asks who can use the disk and mounts it at `/mnt/<label>` with `nofail`. `karchy-disk-keep --remove <device>` unmounts it and takes the line out again. `karchy-disk-keep --ignore <device>` stops the "new disk" notification for it.
- `karchy-disk-fstab list` shows data partitions that have no fstab line yet. At login `karchy-disks-check` offers them in a notification.
- Network share: `karchy-mount-keep smb://server/share` keeps an SMB share at `/mnt/<share>` for the person who runs it. It asks who can use it, then for the server's username and password. It writes an automount line tagged `# karchy-kept-mount`, listed in Files' Drives (from `karchy-settings-storage shares`) and in file dialogs as "<share> on <server>" (`x-gvfs-show`, `x-gvfs-name`, `x-gvfs-icon`), and connects it. `/usr/lib/karchy/kept-shares` (root, run by NetworkManager's dispatcher on every network change) mounts each kept share whose server answers on port 445 and lets go of the ones whose server doesn't, so it is connected at home or through the VPN and never hangs away from it. Don't add an idle timeout to these lines: an unmounted share makes the file manager try to mount it itself, as the user, which fails on the root-only credentials. It writes the credentials to `/etc/karchy/smb/<server>-<share>-<hash>.cred`, readable by root only. `karchy-mount-keep --remove [folder]` undoes both. A second person who keeps the same share gets an entry and a sign-in of their own, at `/mnt/<server>-<share>` or `/mnt/<share>-<account>`.
- `karchy-disk-keep` uses sudo, so Settings › Storage offers keeping a disk, or stopping, to an administrator only; `karchy-mount-keep` asks for an administrator's password in the desktop's dialog (a standard user picks the administrator there). Both ask questions. Run them in a terminal with the user present. Never read or print a `.cred` file.

### Who can use it

Settings › Storage shows "Who can use it" under each kept disk and share, with the choices "Everyone on this PC" and "Only me".

| Kept | Default | Change it | Who may |
| --- | --- | --- | --- |
| Network share | Only the person who kept it | `karchy-settings-storage share-access <folder> me\|everyone` | The keeper or an administrator; an administrator's password |
| Data disk | Everyone on this PC | `karchy-settings-storage disk-access <device> everyone\|me` | An administrator; their password |

- A share for everyone is used by every person with the keeper's account on the server. Say so before you switch one.
- A share only its keeper can use still shows in everyone's file manager; other people get "Permission denied" when they open it.
- NTFS, exFAT and FAT disks get the choice from mount options (`umask=000` or `umask=077` with the person's `uid`). The disk is unmounted and mounted again for it, so the change is refused while a file on it is open.
- ext4, btrfs and xfs disks get it on their top folder: `0777` with a default ACL (`getfacl /mnt/<label>` shows `default:other::rwx`) for everyone, or the person's own `0700` folder. Only the top folder changes. Files already on the disk keep their owners, and files copied in with their permissions kept (the file manager does this) can still be changed only by the person who copied them: `chmod -R a+rwX <folder>` by that person opens them.
- A disk kept before this choice existed shows "Only <name> can change files": everyone can open it, its keeper writes. It stays that way until an administrator chooses.
- Do not edit `uid=`, `umask=`, `file_mode=` or `dir_mode=` in these fstab lines by hand, and do not add people to a group for this: karchy uses no shared group.
- If you must edit `/etc/fstab` for something else, keep `nofail` on every line that is not the system disk. A wrong fstab line is the usual cause of a boot that stops in emergency mode.

## Network shares and sleep

Shares opened in the file manager (gvfs) are disconnected before sleep by `karchy-sleep-shares.service`, because a program reading from one blocks the sleep. They open again from the bookmark after wake. This is expected. Shares kept at `/mnt` stay mounted across sleep. For a share the user works on all the time, suggest a kept mount.

## Disk health

- smartd watches every disk. A btrfs scrub of `/` runs each month (`btrfs-scrub@-.timer`). Warnings land in `/var/lib/karchy/disk-health` and show as notifications that stay until dismissed.
- `karchy-disk-health check` shows warnings not shown before. `karchy-disk-health details <warning>` opens the disk's SMART report or the scrub's result and needs the password.
- `karchy-settings-storage check <mount point>` runs a scrub now in a terminal and says what it found.
- Treat a SMART or scrub warning as urgent. Tell the user to back up first. Do not clear warnings, and do not run `btrfs check --repair`.
- `karchy-disk-speedtest [target-dir]` measures read and write speed. It writes scratch files in the target and removes them.

## Encryption password

`karchy-drive-password` changes a drive's LUKS password. On a computer with no encrypted drive it says so and changes nothing; that is not an error, and the sign-in password is changed with `passwd` (Settings › Security starts both). After it changes the system disk's password, it offers the new one to each other encrypted drive the old password still opens (the installer's encrypted data disks). A data disk's key file slot is not a password and is left alone. It is interactive and uses sudo. The user must run it and type the passwords. Never take a disk password as an argument, in a file, or in chat. After a change, remind the user to make a new LUKS header backup. `/usr/share/doc/karchy/recovery.md`, "Back up the LUKS header now, while everything works", describes the backup.
