# Storage, bees, disks and kept mounts

Read this before you mount or unmount storage, change `/etc/fstab`, switch background deduplication, check a disk, or change an encryption password. Partitioning, formatting and `/etc/fstab` edits are large changes: plan them with the user first.

## Reading the state

`karchy-settings-storage` is the Settings › Storage page's command. Nothing in it runs as root.

- `karchy-settings-storage status` prints JSON: every disk with its volumes, space and mount points, the partition each volume lies on (`partition`, its device), what karchy keeps mounted, and current disk-health warnings.
- `karchy-settings-storage usage` prints only the space figures, by filesystem UUID: `fsSize`, `fsUsed`, `fsAvail`, and for btrfs `onDisk` with `data` and `metadata` in bytes. It is instant and needs no root.
- `karchy-settings-storage health` prints each disk's SMART health, wear and temperature, asked of the disks now. No password for an administrator at the computer; for anyone else it prints an empty list.
- `karchy-settings-storage snapshots` prints the system's snapshots (snapper's, of `/`): number, kind (`single` for karchy's restore points, `pre`, `post`), date, description, `important` and snapper's `cleanup`. `karchy snapshot list` gives the restore points from it. `null` when the session may not ask without a password. Read `snapshots.md` before you act on one.
- `karchy-settings-storage shares` prints the network shares kept at `/mnt`, each `connected`, `idle`, `unreachable` or `private` (someone else's, for them only), with who can use it (`access`: `me` or `everyone`), who kept it (`keeper`, `mine`) and whether you may change it (`manage`). It never waits on a server that is away. Prefer it to `df` or `ls /mnt/<share>`, which can block for about 30 seconds on an unreachable share.
- `karchy-settings-storage bees` prints whether deduplication is on and running, and while it runs whether it is on its first pass or catching up (`state`, `firstPass`, `backlog`). Switched on but not running, it says why: `waitsForPower` (a laptop on battery; it starts again on the charger) or `failed` (it ended with an error; `karchy-settings-storage bees log` prints the end of its log). Neither set means it was stopped by hand.
- `karchy settings storage` opens the page.
- `karchy-drive-info <drive>` prints one drive's size, model and partitions.

## The system disk layout

- Partition 1 is the EFI partition at `/boot`. Partition 2 is LUKS2 with one btrfs filesystem inside. An install made without disk encryption has the btrfs filesystem directly on partition 2. `lsblk -o NAME,FSTYPE` shows which: `crypto_LUKS` or `btrfs`. `KARCHY_ENCRYPT` in `/etc/karchy/install.conf` records the install's answer (`encrypted` or `login`).
- A data disk the installer erased for storage is one btrfs filesystem, inside LUKS2 when it was erased encrypted, mounted at `/mnt/<its name>` (the name given in the installer, spaces as `-`; `data`, `data2`, … from an answer file without names). A kept disk's partitions are mounted at `/mnt/<the name given>` with `x-gvfs-name=` in their fstab line when the name differs from the label; Files and Settings › Storage show that name. `/etc/crypttab` opens each encrypted data disk at boot with a key file in `/etc/cryptsetup-keys.d` (root only), also an encrypted disk the installer kept and was given the password of. The install password, or the kept disk's own password, opens it too. Do not delete the key file or the crypttab line while the disk is in use.
- The subvolumes are `@ @home @root @srv @cache @log @tmp @swap`. Mount options are `noatime,compress=zstd:1`.
- Do not change the subvolume layout, the system lines in `/etc/fstab`, or the swap file. Snapshots, hibernation and recovery depend on them.

## Space figures

btrfs shares and compresses data, so `du` and `df` disagree.

- For how full a disk is, use `karchy-settings-storage usage`. `onDisk.data + onDisk.metadata` is what btrfs has written to the disk (the "Used" of `btrfs filesystem usage`), snapshots included, and `fsAvail` is the room left, an estimate. These are btrfs's own running totals, so they are always current.
- What the files add up to, and what sharing, compression and snapshots account for, btrfs keeps no total of, and Settings › Storage doesn't show it (D-248). When the user asks, `sudo compsize -x <folder>` counts it from every file's metadata (`pacman -S compsize`; karchy doesn't install it). It takes from half a minute to many minutes on a full disk: ask first.
- What takes up the space of a folder or a drive: `karchy-files --usage <folder>` opens it for the user in Files' Disk usage view (the home folder when none is named). Its sizes are what `du` counts: before compression, with shared blocks counted each time, snapshots and other drives left out. To read the figures yourself, use `du -xh --max-depth=1 <folder> | sort -h`.
- When the disk is full, look at the snapshots before you delete user files. Read `snapshots.md` to remove snapshots.

## Freeing space

Settings › Storage has "Cleanup recommendations": four rows with a size and a checkbox, and one "Clean up" button. `karchy-storage-cleanup` is its command.

- `karchy-storage-cleanup scan` measures and changes nothing. It prints one JSON object per line: `cache` (downloaded package files), `orphans` (packages nothing needs any more, with their names in `packages`), `trash`, and `temp` (`~/.cache`). Use it to answer "what can I free?".
- `karchy-storage-cleanup clean [cache] [orphans=<name>,<name>...] [trash] [temp]` removes what is named and prints `done <id> <bytes>` or `failed <id> <reason>` per item. `cache` and `orphans` ask for an administrator's password; a closed prompt cancels the whole clean (exit 130).
- `cache` keeps the newest version of every installed package and removes the rest (`paccache -rk1` and `paccache -ruk0`). The weekly `paccache.timer` does the same (karchy's drop-in `/usr/lib/systemd/system/paccache.service.d/10-karchy-keep-one.conf`; `PACCACHE_ARGS=-k3` in `/etc/conf.d/pacman-contrib` keeps three), so `cache` frees what updates left since its last run. A fresh install starts with an empty cache.
- `orphans=` takes exactly the names `scan` listed. A different list is refused and nothing is removed. Packages karchy is made of are never listed. Show the user the names before you remove them.
- `trash` empties the Trash for good. Ask the user first.
- `temp` removes what is in `~/.cache`, except what a running program has open, karchy's own folders, and anything holding a socket. Apps make these files again.
- Snapshots are never removed by a clean.

## Low disk space

- `karchy-disk-space` warns when the volume of the home, or the system's when that is another, runs low: "Low disk space" under 5 % free and under 2 GB, "Disk almost full" under 1 % and under 500 MB. Free is df's Avail.
- `karchy-disk-space status` prints each volume, its free and total bytes and its level (`none`, `low`, `urgent`). `karchy-disk-space check` looks now and notifies only when a level got worse; the last levels are in `~/.local/state/karchy/disk-space`.
- It runs at sign-in, after `karchy update`, after a Files transfer and every 10 minutes (`karchy-disk-space.timer`, a user unit with the graphical session).
- The first level is the "Storage" app in Settings › Notifications, where the person can silence it. Don't delete the state file to silence it.

## Restore points on the page

- Settings › Storage › Restore points lists the system's restore points, newest first (`karchy snapshot list --json`): date, description, and Update, Apps, Manual or Package change. A package change's description is snap-pac's, pacman's command line cut at 72 characters; the page says it in words ("Installed claude-code", "Removed htop", "Updated all packages"), and `karchy snapshot list` prints it as it is. It shows the newest five; "Show all" shows the rest.
- "Create restore point…" asks for a description and makes an important restore point after an administrator's password, as `karchy snapshot create "<description>"` does. "Before" is put in front of the description, and the page says how it will be listed while the user types.
- The page restores nothing. To go back to a restore point the user restarts and picks it under `Snapshots` in the boot menu; an update is gone back to from "Update history". Read `snapshots.md`.

## bees (background deduplication)

bees deduplicates the system disk as `karchy-bees.service`, with limits set by the package: one thread, idle CPU and I/O. On a laptop it runs on AC power only.

- How far bees' scan is and what it has shared are not on the page (D-248). `sudo cat /run/karchy-bees/status` shows bees' own progress table and counters (`dedup_bytes` under TOTAL counts since it started and never goes down, so it is an estimate of bees' work, not the space saved now). The file can name files being read: don't paste it whole.

- Switch it with `karchy-settings-storage bees on|off`. No password for an administrator at the computer; a standard user is asked for an administrator's. `off` writes `ENABLED=no` to `/etc/karchy/bees.conf` and stops the service. Space already shared stays shared.
- Do not run `systemctl enable|disable karchy-bees.service` yourself. The switch above keeps the config and the service in step.
- karchy's defaults are in `/usr/share/karchy/bees.conf`. The user's `/etc/karchy/bees.conf` is read last and wins. Change options there only when the user asks, and keep the edit small: bees does not start with an option it does not know.
- `on` is refused while the packaged default is `ENABLED=no`. karchy ships that when a kernel release is unsafe with bees. Do not work around it.
- Do not delete bees' state (`.beeshome`). A VM disk image or database is safe: karchy's options keep preallocated space and never rewrite read-only snapshots.

## Volumes: create, format, resize, rename, delete, erase

Settings › Storage does all of these: "Create volume…" on a disk's unallocated space, "…" on a volume (Rename, Change size, Format, Delete) and on a disk (Erase disk). Files has "Format…" on a drive. Prefer sending the user there: it says what is lost before anything is.

These commands do the same and ask nothing. `format`, `delete` and `erase` destroy data at once, so run one only after the user has named that exact volume or disk in this conversation.

| Need | Command |
| --- | --- |
| What can be done with each volume, and the unallocated space (`parts`, `can`, `erase`) | `karchy-settings-storage status` |
| How small and how large a volume can be made | `karchy-settings-storage sizes <volume>` |
| Create | `karchy-settings-storage create <disk> <offset> <bytes> <fs> <name> [encrypt]` |
| Format | `karchy-settings-storage format <volume> <fs> <name> [encrypt]` |
| Change size | `karchy-settings-storage resize <volume> <bytes> [password]` |
| Rename, delete | `karchy-settings-storage rename <volume> <name>`, `delete <volume>` |
| Erase a disk and make one volume on it | `karchy-settings-storage erase <disk> <fs> <name> [encrypt]` |

- `<fs>` is `btrfs`, `ext4`, `exfat`, `ntfs` or `fat32`. With `encrypt` (btrfs and ext4) or `password` the password is the first line of stdin.
- `<name>` can't start with `-`, has no control characters, and fits the file system (ext4 16 bytes, exFAT and FAT32 11 characters, NTFS 32); FAT32 names are in capitals.
- An internal disk asks for an administrator's password in the desktop's dialog; a removable drive asks nothing. Exit 130 means the password wasn't given and nothing was changed.
- A volume made on an internal disk is kept mounted at `/mnt/<name>` for everyone, unless it is encrypted. An encrypted or removable one is mounted for the user.
- A volume the running system uses, swap in use, and a member of an LVM group, a RAID or a btrfs filesystem over several devices are refused. So is a volume `/etc/fstab` names in a line karchy didn't write.
- exFAT can't change size. Making a volume smaller needs it mounted.

## Mounting

| Need | Command |
| --- | --- |
| Mount a drive, unlocking an encrypted one first | `karchy drive mount <device>` (`sdb1`, `/dev/sdb1`, or a whole disk such as `sdb`). Without a device it asks which, so name one |
| Unmount a drive, locking an encrypted one | `karchy drive unmount <device or folder>` (`sdb1`, or the folder it is mounted at) |
| Mount or unmount one volume as the Storage page does, with nothing printed | `karchy-settings-storage mount <device>`, `unmount <device>` (a `/dev` path only; an unmounted encrypted volume stays unlocked) |
| Unmount and power off a removable disk | `karchy-settings-storage eject <disk>` |
| Unlock an encrypted volume | `karchy shell karchy.drives unlock <device>` (the shell's password prompt, then a notification; D-208). In a terminal: `karchy-settings-storage unlock <device>` |

`karchy drive mount` and `karchy drive unmount` act on the volumes `karchy-settings-storage status` lists, through the page's own `mount`, `unlock` and `unmount`. They never touch the system's volumes (`/`, `/boot`, swap). An encrypted volume's password is asked in the terminal, so the user runs the mount. `karchy drive unmount` leaves an encrypted disk karchy keeps mounted unlocked, and refuses a volume mounted at several folders. Exit status 130 means nothing was chosen.

USB drives mount by themselves: the shell's Files service (`karchy-files`, D-208) mounts each drive udisks says to mount automatically when it is plugged in, says so in a notification ("“PHOTOS” is connected", with Open in Files and Eject), and asks for an encrypted one's password in its own prompt. Only the person whose session is on screen gets it mounted. udiskie is not used. Do not add fstab lines for removable drives.

## Kept mounts

A kept mount is a line in `/etc/fstab` that karchy wrote. Use the commands. Do not write those lines by hand.

- Internal data disk: `karchy-settings-storage keep <device>` opens a terminal that runs `karchy-disk-keep <device>`. It asks who can use the disk and mounts it at `/mnt/<label>` with `nofail`. `karchy-disk-keep --remove <device>` unmounts it and takes the line out again. `karchy-disk-keep --ignore <device>` stops the "new disk" notification for it.
- `karchy-disk-fstab list` shows data partitions that have no fstab line yet. At login `karchy-disks-check` offers them in a notification.
- Network share: `karchy-mount-keep smb://server/share` keeps an SMB share at `/mnt/<share>` for the person who runs it. It asks who can use it, then for the server's username and password. It writes an automount line tagged `# karchy-kept-mount`, listed in Files' Drives (from `karchy-settings-storage shares`) and in file dialogs as "<share> on <server>" (`x-gvfs-show`, `x-gvfs-name`, `x-gvfs-icon`), and connects it. `/usr/lib/karchy/kept-shares` (root, run by NetworkManager's dispatcher on every network change) mounts each kept share whose server answers on port 445 and lets go of the ones whose server doesn't, so it is connected at home or through the VPN and never hangs away from it. Don't add an idle timeout to these lines: an unmounted share makes the file manager try to mount it itself, as the user, which fails on the root-only credentials. It writes the credentials to `/etc/karchy/smb/<server>-<share>-<hash>.cred`, readable by root only. `karchy-mount-keep --remove [folder]` undoes both. A second person who keeps the same share gets an entry and a sign-in of their own, at `/mnt/<server>-<share>` or `/mnt/<share>-<account>`.
- `karchy-disk-keep` uses sudo, so Settings › Storage offers keeping a disk, or stopping, to an administrator only; `karchy-mount-keep` asks for an administrator's password in the desktop's dialog (a standard user picks the administrator there). Both ask questions. Run them in a terminal with the user present. Never read or print a `.cred` file.

### Who can use it

Settings › Storage shows "Who can use it" under each kept disk and share, with the choices "Everyone on this computer" and "Only me".

| Kept | Default | Change it | Who may |
| --- | --- | --- | --- |
| Network share | Only the person who kept it | `karchy-settings-storage share-access <folder> me\|everyone` | The keeper or an administrator; an administrator's password |
| Data disk | Everyone on this computer | `karchy-settings-storage disk-access <device> everyone\|me` | An administrator; their password |

- A share for everyone is used by every person with the keeper's account on the server. Say so before you switch one.
- A share only its keeper can use still shows in everyone's file manager; other people get "Permission denied" when they open it.
- NTFS, exFAT and FAT disks get the choice from mount options (`umask=000` or `umask=077` with the person's `uid`). The disk is unmounted and mounted again for it, so the change is refused while a file on it is open.
- ext4, btrfs and xfs disks get it on their top folder: `0777` with a default ACL (`getfacl /mnt/<label>` shows `default:other::rwx`) for everyone, or the person's own `0700` folder. Only the top folder changes. Files already on the disk keep their owners, and files copied in with their permissions kept (the file manager does this) can still be changed only by the person who copied them: `chmod -R a+rwX <folder>` by that person opens them.
- The installer makes every other internal disk for everyone, erased or kept (D-272); a kept disk that holds an operating system (`/etc/os-release` on its top folder) keeps its permissions.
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
