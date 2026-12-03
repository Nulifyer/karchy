# Snapshots and rollback

Read this before a large or system-level change, to take a restore point first, and when the user wants to undo a system change. To diagnose a system that does not boot, use the `karchy-troubleshoot` skill.

## What a snapshot covers

karchy has one snapper config, `root`, for the subvolume `@` mounted at `/`.

- A snapshot holds the system: `/usr`, `/etc`, `/var/lib`, `/opt` and the installed packages.
- A snapshot does not hold the home folder (`@home`), `/root`, `/srv`, `/var/cache`, `/var/log`, `/var/tmp` or the swap file. Those are separate subvolumes.
- A rollback therefore does not undo a change in `~/.config`. Before a large change to user configuration, also copy the files you will change, for example `cp -a ~/.config/hypr ~/.config/hypr.bak-$(date +%F)`, and name the copy in your report.
- `/boot` is the EFI partition and is not in the snapshot. limine-snapper-sync keeps what each snapshot needs to boot.

## Restore points that karchy takes by itself

A restore point is a snapshot taken before a change, to go back to. The boot menu lists only restore points, by date and description.

- `karchy update` takes one before its first change, important, named `Before update: karchy <release>` or `Before update: <n> packages`. Its own pacman and paru runs skip snap-pac (`SNAP_PAC_SKIP=y`).
- Quick install takes one before each batch, plain, named `Before installing <apps>` or `Before removing <apps>`. Its pacman runs skip snap-pac too.
- pacman or paru run by hand (`sudo pacman -S`, `karchy-pkg-add`, an agent's install) gets snap-pac's pre and post pair. The pre is in the boot menu, named by pacman's command line; the post is not. A transaction that changes the kernel, limine, systemd, mkinitcpio, `karchy` or `karchy-settings`, or a command typed exactly `pacman -Syu`, is marked important (`/etc/snap-pac.ini`).
- There is no timeline. Nothing takes snapshots on a schedule.
- What snapper keeps (`/etc/snapper/configs/root`, cleaned hourly by `snapper-cleanup.timer`): the newest 5 important snapshots and the newest 4 of all kinds at least; up to 10 of each while more than 20% of the disk is free (`FREE_LIMIT`, which needs no btrfs quotas); nothing younger than 30 minutes is removed. An update's restore point therefore stays through any number of app installs.
- `karchy-update-history` gives each update's restore point (`snapshot.number`, `date`, `description`), whether it is still there (`exists`), and when it is gone, why (`gone`: `limit`, `space`, `deleted`, or `earlier` for snap-pac's pre).
- Because updates, Quick install and package changes already take one, take a restore point yourself only before a change pacman does not make: edits in `/etc`, services, the bootloader configuration, or a series of changes that you want to undo as one. Take one per planned change, not one per step: each one you take counts against the 5 to 10 important ones kept with the updates.

## Going back to before an update

The Updates window's "Update history" lists past updates with the restore point from before each (`karchy-update-history` prints the same; `snapshot.exists` says whether snapper still has it). "Go back…" on an update names the restore point by its date and description, as the boot menu shows it, and restarts the computer. It does not restore anything by itself: the user picks the restore point under `Snapshots` in the boot menu, and the desktop that starts from it offers "Restore this snapshot". The `karchy-troubleshoot` skill has the steps.

## Take a restore point before a large change

```sh
karchy snapshot create "<what you are about to change>"
```

- It takes an important snapshot named `Before <what you are about to change>` ("Before" is added when the text doesn't start with it) and prints its number. `--json` prints `{"number": …, "description": …}`.
- It asks for an administrator's password every time, through polkit (`pkexec /usr/lib/karchy/restore-point`). On the desktop the prompt is the shell's dialog, not your terminal: tell the user to look for it. Over SSH, pkexec asks in the terminal. Exit status 130 means the user closed the prompt; nothing was made.
- Write a description the user will recognize in the boot menu, at most 120 bytes on one line.
- The user can make the same restore point in Settings › Storage › Restore points with "Create restore point…", and sees the list there.
- Confirm with `karchy snapshot list` that it is there before you start the change. Tell the user its number and description.
- Without a session that can answer polkit, the same restore point by sudo: `sudo /usr/lib/karchy/restore-point create "Before <change>"`.

## List and inspect

```sh
karchy snapshot list                      # the restore points, newest first: number, date, description, (important)
karchy snapshot list --json               # the same as JSON, with kind: update, apps, manual, package
sudo snapper -c root list                 # every snapshot: number, type, date, cleanup, description
sudo snapper -c root status <number>..0   # files that changed between the snapshot and now
sudo snapper -c root diff <number>..0 /etc/<file>   # the change in one file
```

The files of a snapshot are readable as root under `/.snapshots/<number>/snapshot`. To restore one file, copy it from there with `sudo cp -a`. That is the smallest undo: prefer it when one config file is the problem.

## Roll back the whole system

A rollback returns `/` to the snapshot. Packages and `/etc` go back. The home folder stays as it is. Do it only with the user's agreement, and follow these steps in order.

1. Restart. In the Limine boot menu, open `Snapshots`, open the restore point, and boot `linux-cachyos` inside it. The menu shows each restore point's date and description, newest first.
2. Check that the system works. The snapshot runs on a writable layer in memory. Every change outside the home folder is lost at the next boot until you restore.
3. A notification names the running snapshot and offers "Restore this snapshot" (`karchy-snapshot-boot check` at sign-in). The button runs `karchy-snapshot-boot restore` in a terminal. By hand, run `sudo limine-snapper-restore`.
4. In `limine-snapper-restore`, check the number and date, press `r`, and type a description for the backup. The system being replaced is kept as a new snapshot under that description.
5. Restart. The normal entry now boots the restored system.

- Run `limine-snapper-restore` only from a booted snapshot. It decides what to restore from the kernel command line.
- If the restored system is worse, boot the backup snapshot from `Snapshots` and restore it the same way.
- A snapshot boot reports `systemd-remount-fs.service` as failed. This is expected.
- Do not use `snapper rollback` or `snapper undochange` on the running system. karchy's rollback path is the boot menu and `limine-snapper-restore`.
- An agent cannot drive the boot menu. Give the user steps 1 to 5 with the restore point's date and description before the restart.

## A kernel problem is not a snapshot problem

If only the new kernel misbehaves, boot `linux-cachyos-lts` from the boot menu. It is the same system with the long-term kernel. Roll back only when the LTS kernel shows the same fault.

## Delete snapshots

Delete snapshots only when the user asks, or when the disk is full and the user agrees.

```sh
sudo snapper -c root delete <number>
```

Never delete the newest update's restore point while the user still judges an update. Space comes back after btrfs cleans up, not at once.

## Secure Boot and recovery

- With Secure Boot on, the boot menu's entry editor is off. The user cannot add kernel parameters for one boot from the menu.
- Snapshot entries are signed with the rest: Limine's hooks sign and re-enroll after every change. Do not edit `/boot/limine.conf` by hand. Change `/etc/default/limine` and run `sudo limine-update`. This is a bootloader change: plan it, and take a snapshot first.
- The install media is not signed. To boot it, the user turns Secure Boot off in the firmware settings and must not erase the keys.
- `karchy-secureboot check` runs at sign-in. If a firmware update cleared the keys, it offers to enroll them again (`karchy-secureboot enroll`, which asks for the password). `karchy-secureboot setup` turns Secure Boot on from Setup Mode. `karchy-secureboot status` prints one word without root (on, off, cleared, ready, restart or unsupported), which Settings › Security shows; `restart` means keys were enrolled since this boot. The page's Set up… (ready) and Enroll keys… (cleared) run `setup` and `enroll` in a terminal, and Restart shows until the restart. Both change firmware keys: run them only at the user's request, or send the user to Settings › Security. Both ask for the password first; Ctrl+C there exits 130 with nothing changed. A failure before the keys are enrolled leaves the firmware checking nothing, so the computer boots as before.

## Source

`/usr/share/doc/karchy/recovery.md` (`docs/recovery.md` in github.com/Nulifyer/karchy) has the full recovery procedure, including repair from the install media and the LUKS header backup.
