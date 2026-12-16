---
name: karchy-vms
description: Use on a karchy system for virtual machines run by `karchy vm`, to create, run, change, snapshot or debug them, and for anything under ~/VMs. Not for libvirt, virsh or virt-manager. Use karchy-where-to-run to decide whether a VM is the right place to test something.
---

# karchy virtual machines

To test or isolate something, check first that a VM is the right place: the `karchy-where-to-run` skill decides.

karchy runs QEMU/KVM directly, as the user, with no libvirt. Do not reach for `virsh`, `virt-install` or libvirt XML. Every operation goes through `karchy vm` (the same program as `karchy-vm`). The VMs panel and window call the same command, so a change made here shows there.

Run `karchy vm` with a wrong argument to print the full usage. The header of `/usr/share/karchy/bin/karchy-vm` is the reference.

## Change rules

Follow the change rules in the `karchy` skill. Creating, starting, stopping and `set` on a VM the user asked for are small changes: do them, then say what changed. Ask before you create or clone one for a test of your own: it takes disk space and time. These count as large, so describe them and get the user's agreement first:

- `karchy vm delete` and `karchy vm snapshot restore|delete`. Delete removes the folder and the disk and cannot be undone.
- `karchy vm kill`, which forces the VM off.
- Adding or removing the feature, and anything else that needs `sudo`.
- Editing or replacing `disk.qcow2`, `vars.fd` or `tpm/` by hand.

## Where things are

| What | Where |
| --- | --- |
| A VM | `~/VMs/<name>/` |
| Settings | `vm.conf`, lines of `key=value`, read as data |
| Disk | `disk.qcow2`, with snapshots stored inside it |
| UEFI variables | `vars.fd`, a copy of `/usr/share/edk2/x64/OVMF_VARS.4m.fd` |
| TPM state | `tpm/`, present when `tpm=yes` |
| Snapshot copies of the UEFI variables and TPM | `snapshots/<snapshot>.vars.fd`, `snapshots/<snapshot>.tpm` |
| The running VM | user unit `karchy-vm-<name>.service` |
| Sockets while it runs | `$XDG_RUNTIME_DIR/karchy-vm/<name>/` (`status --json` gives it as `run`): `qmp.sock`, `spice.sock`, `qga.sock` (the guest agent), and `swtpm.sock` with a TPM |

`KARCHY_VM_ROOT=<folder>` keeps VMs in another folder. karchy's development tool `tools/vm` keeps its test VMs in `~/.local/state/karchy-vm` this way. Their units and socket folders carry 8 hex digits of that folder before the name (`karchy-vm-1a2b3c4d-<name>.service`), and the VMs panel and window, which read `~/VMs`, don't list them. Pass the same `KARCHY_VM_ROOT` to reach them.

A VM name starts with a letter or digit and uses letters, digits, `.`, `_` and `-`, up to 40 characters. Snapshot names follow the same rule.

`~/VMs` is marked no-copy-on-write on btrfs when it is first created, so disk images do not fragment. New files inherit the mark. A disk image copied in from elsewhere keeps it only if the copy creates a new file inside `~/VMs`.

## Check the feature first

Virtual machines is one of karchy's own apps, installed from Quick install, and QEMU comes with it. Check before anything else:

```bash
karchy-feature-vms status     # installed | available
ls -l /dev/kvm
```

If the status is `available`, the user adds it from Quick install › karchy › Virtual machines (`karchy quick-install window @karchy`), or with `karchy quick-install install vms` in a terminal. It installs `qemu-desktop`, `edk2-ovmf`, `swtpm` and `spice-gtk` with `sudo`, and `passt` where it is missing. Removing it (`karchy quick-install remove vms`) refuses while a VM runs and keeps `~/VMs`.

`karchy vm start` needs a writable `/dev/kvm`. If the device is missing, virtualization (Intel VT-x or AMD-V) is off in the firmware settings, and only the user can turn it on. If the device exists but is not writable, the feature's install step adds the user to the `kvm` group, which takes effect at the next sign-in. Another person on the same computer gets the group from "Set up for me" on Virtual machines in Quick install (`karchy quick-install apply setup vms` in their desktop session, with an administrator's password).

## Create and run

```bash
karchy vm create <name> --iso <file> [--os linux|windows] [--disk 64G] [--ram 4G] [--cpus N] [--tpm] [--secureboot]
karchy vm create <name> --from <image> [--os linux|windows] [--disk 64G] [--ram 4G] [--cpus N]
karchy vm start <name> [--iso <file>]
karchy vm open <name>            # the screen, in spicy
karchy vm stop <name> [--timeout SEC]
karchy vm restart <name> [--timeout SEC]
karchy vm clone <name> <new-name>
karchy vm list [--json]
karchy vm status <name> [--json]
```

- The disk boots first. While the disk is empty, the firmware falls through to the ISO saved in `vm.conf`. `start --iso <file>` boots that ISO first, for one boot only.
- `create --from <image>` makes the VM from a disk that already holds a system, in place of an empty one: a qcow2, raw (`.img`), VMDK, VDI, VHDX or VHD file, from QEMU, VMware, VirtualBox or Hyper-V. The image is copied into the VM's folder as `disk.qcow2`, converted where needed, and stays as it was. The copy keeps the image's disk size; `--disk` grows it and can't be smaller. The copy of a large disk takes minutes; a terminal shows how far it is, and a copy that fails or is stopped leaves no VM.
- The image's partitions pick the settings it most likely boots with: the Windows profile when they are Windows' (`--os` decides otherwise), BIOS (`uefi=no`) when the disk has no EFI system partition, and a SATA disk for a Linux image in another program's format, whose system may have no VirtIO driver at boot. `create` prints the firmware and disk it chose, and the two commands that switch them. An imported VM that doesn't boot usually needs the other one: `karchy vm set <name> uefi yes|no` or `karchy vm set <name> disk_bus virtio|sata`. A UEFI system that still stops at the firmware has no boot entry in the VM's new `vars.fd` and no `\EFI\BOOT\BOOTX64.EFI`; start its boot loader from the firmware's menu (Boot Maintenance Manager › Boot From File) once, then install the fallback path from inside the guest.
- `create --from` refuses (exit 5) a file that is not such a disk image, an installer ISO (that is `--iso`), an encrypted image, and an image that reads another file: one with a backing file or data file, or a VMDK whose parts are not `.vmdk` files beside it. Such an image could put any file the user can read on the guest's disk. Merge it into one whole image with the tool that made it first; do not work around the refusal.
- A cloud image (one made for cloud-init) imports and boots, but karchy gives a VM no cloud-init data, so the image gets no user or password from it. Use an image whose login is known, or an installer ISO.
- A VM runs headless and keeps running when its window closes, when the shell restarts and after `open` exits. Closing `spicy` does not stop it.
- `stop` sends an ACPI power-off over QMP and waits, 90 seconds by default. A guest that ignores the power button stays up and the command exits 4; `status --json` then has `"shutdown_ignored": true`, which the panel and window show as "Didn't shut down", until the VM stops, a shutdown is asked for again or `open` shows its screen. A karchy guest shuts down from its login screen; signed in, the power button opens its power menu, so it stays up. Only then consider `kill`, with the user's agreement.
- `restart` is `stop` then `start`, and exits as `stop` does when the guest stays up.
- `clone` copies a stopped VM's whole folder under a new name: settings, disk with its snapshots, UEFI variables, TPM state and shared folders. On btrfs the copy shares the disk's blocks until either VM writes them. The copy is the same installed system, so give a Windows or Linux guest its own computer name inside it when both run on a network.
- `start` fails with QEMU's own message when a setting is wrong, for example a missing ISO or more memory than the host has.
- Use `--json` output when you need state. The `state` field is `running`, `starting`, `stopping` or `stopped`. `busy` is `{"action", "since"}` while a `karchy vm` command changes the VM (whoever ran it: the panel, the window, a terminal), else null; `failed` is `{"action", "at", "message"}` after one that failed, until the next change. Actions are `create`, `start`, `stop`, `restart`, `kill`, `clone`, `set:<key>`, `share`, `snapshot-create`, `snapshot-restore`, `snapshot-delete` and `delete`.
- A VM takes one change at a time: another command on it while one runs fails with "is busy with another change". `kill` is the exception, so a shutdown that is still waiting can be forced.
- `karchy vm manage [name]` opens the VMs window. `karchy vm choose-iso` and `karchy vm choose-disk` open the desktop's Open dialog (Files, D-207), for an installer ISO or a disk image, and print the path. All three need the desktop session.

## Work inside a running VM

Do this only in a VM you created or cloned for the task, or one the user named. In any other VM, a key or a command lands in the user's own work: ask first.

```bash
karchy vm screenshot <name> "$tmp/screen.png"          # see it; positions below are pixels of this picture
karchy vm click <name> <x> <y> [--right|--middle] [--double] [--times N]
karchy vm drag <name> <x1> <y1> <x2> <y2>
karchy vm scroll <name> <x> <y> up|down [steps]
karchy vm type <name> [--enter] [--] <text>
karchy vm key <name> <combo>...                        # ctrl+s, alt+f4, super, enter, pageup
karchy vm exec <name> [--user] [--timeout SEC] [--] <command>
```

- `exec` is the surest way to set something up or read a result. Use the pointer and keys for what only a person at the screen does: a dialog, a sign-in screen, the boot menu, an installer.
- `exec` runs a shell command as root in a Linux guest and needs `qemu-guest-agent` running there (a karchy guest has it). It prints the command's output when it ends and exits with its status: 124 when `--timeout` stopped it, 125 when it could not be run. `exec <name> -` reads a script from standard input. `--user` runs it as who is signed in to a karchy guest's desktop, in their session, for `karchy`, `hyprctl` or opening an app.
- To leave a program running in the guest, use `setsid -f <program> >/dev/null 2>&1 </dev/null`. A command that keeps its output open keeps `exec` waiting.
- Keys and pointer work without anything in the guest, also at the firmware, the disk password and an installer. `type` types as a US keyboard does, so the guest needs the US layout for symbols. It presses Enter only with `--enter`.
- Take a screenshot before and after a click. The command says it sent the click, not what it hit.
- With two screens, `--screen 2` on `screenshot`, `click`, `drag` and `scroll` means the second one, which has to be turned on in the guest.

## Change a VM

Stop the VM first. `set` refuses while it runs.

```bash
karchy vm set <name> <key> <value>
```

| Key | Values |
| --- | --- |
| `os` | `linux`, `windows` |
| `ram` | a size such as `4G` or `512M` |
| `cpus` | a number |
| `disk_bus` | `virtio`, `sata` |
| `nic` | `virtio`, `e1000e` |
| `net` | `user`, `passt`, `none` |
| `uefi`, `secureboot`, `tpm`, `gl` | `yes`, `no` |
| `iso` | a file path, or `none` to detach |
| `display` | `virtio`, `qxl`, `std` |
| `screens` | `1`, `2` (with `display=virtio`) |
| `audio` | `spice`, `pipewire`, `none` |
| `disk_size` | a size such as `128G` |

- Prefer `set` to editing `vm.conf`. `set` checks the value, and the file is rewritten whole on every `set`, so comments and unknown keys in it are lost.
- `disk_size` only grows the image. Grow the partition inside the guest afterwards.
- `secureboot=yes` needs `uefi=yes`. Setting `uefi=no` turns Secure Boot off.
- `net=user`, the default, is QEMU's user-mode network. It shares this computer's connection, through its VPN when one is on. Out of the guest it reaches everything this computer reaches: the internet, the local network and its router, and this computer's own servers, including ones that listen only on `127.0.0.1` (the guest finds them at `10.0.2.2`). Nothing on this computer or the local network reaches into the guest.
- `net=passt` ("Outside only" in the window) runs the guest's network through `passt`, which QEMU starts and stops with the VM. It shares this computer's connection and routing in the same way, VPN included, and reaches the internet, the local network and its router. It leaves this computer out: no address in the guest stands for it, so servers that listen only on `127.0.0.1` are out of reach, `10.0.2.2` included, and the guest carries this computer's own network address, so nothing of this computer answers there either. A server here that listens on every address can still be reached at another address this computer has, such as a VPN's or a container network's. Names resolve through this computer's resolver. Nothing reaches into the guest.
- `net=none` gives the guest no network at all.
- For code you do not trust, set `net=none`. When that code needs the network, ask the user first, then use `net=passt` and say that it still reaches the internet and the local network. `karchy vm` has no port forwarding and no bridge. Say so instead of inventing one.
- `gl=yes` applies to `display=virtio` only. The guest's 3D runs on the host's GPU (virgl), and QEMU reads each frame back for the viewer and for `screenshot`. It needs a render node in `/dev/dri`.
- `screens=2` gives the guest a second display output; `open` shows each in its own spicy window.
- Changing `disk_bus` or `uefi` on an installed guest can stop it from booting. Take a snapshot first.

## Shared folders

A VM shares no host folder until one is added. A Linux guest gets each shared folder over 9p.

```bash
karchy vm share add <name> <folder> [--name <share>] [--read-only] [--at <guest path>]
karchy vm share set <name> <share> [--read-only|--read-write] [--at <guest path>|none]
karchy vm share remove <name> <share>
karchy vm share list <name> [--json]
```

- The share's name is its 9p mount tag: letters, digits, `.`, `_` and `-`, up to 31, unique in the VM. Without `--name` it is the folder's own name made safe, with `-2` added when taken.
- `--at` is where a karchy guest mounts it: a folder in `/mnt`, `/media` or `/srv`, or one inside a home (`/home/<person>/Projects`, not `/home/<person>` itself); without it, `/mnt/<share>`. Any other path is refused, by `karchy vm` and again by the guest, which also refuses a mount point reached through a link.
- A karchy guest mounts every shared folder at boot by itself (see karchy as a guest). Any other Linux guest mounts each by hand: `share list --json` gives each folder's `mount_command`, for example `sudo mkdir -p /mnt/docs && sudo mount -t 9p -o trans=virtio,version=9p2000.L,ro docs /mnt/docs`.
- Files the guest writes there belong to the user on the host. `--read-only` keeps the guest from changing anything in it.
- `add`, `set` and `remove` need the VM stopped.
- In `vm.conf` each one is a line `folder=<share>|<rw|ro>|<guest path or empty>|<host folder>`. A VM made before several folders existed may still have `share=` and `share_readonly=`: it reads as the share `share`, and the next change writes the new line.
- Windows has no 9p driver, so the window offers shared folders for Linux guests only.

## Snapshots

```bash
karchy vm snapshot create|restore|delete <name> <snapshot>
karchy vm snapshot list <name> [--json]
```

`create`, `restore` and `delete` need the VM stopped. A snapshot holds the disk state, plus copies of the UEFI variables and the TPM state, and `restore` brings back all three. These are not snapper snapshots of the host. Take one before a risky change inside a guest or to its settings.

## Windows 11

`--os windows` picks a profile without virtio devices, because Windows has no virtio drivers until the user adds them: SATA disk, `e1000e` network card, QXL display, 8G of memory, 4 CPUs, TPM on and the Secure Boot firmware.

```bash
karchy vm create win11 --os windows --iso ~/Downloads/Win11.iso
```

- The Secure Boot firmware starts in Setup Mode, with no keys enrolled. karchy enrolls none.
- The TPM is `swtpm`, started with the VM. Its state in `tpm/` belongs to that Windows install. Do not delete it or copy it into another VM by hand; `clone` copies it with the disk it belongs to.
- Windows guests get what this list says. Do not offer shared folders or automatic guest drivers: Windows has no 9p driver, and karchy adds no guest drivers.

## When a VM misbehaves

```bash
karchy vm logs <name>                                  # last 100 journal lines of the unit
journalctl --user -u karchy-vm-<name>.service -b       # the full log; the first line is the QEMU command
systemctl --user status karchy-vm-<name>.service
karchy vm screenshot <name> <file.png> [--screen 2]    # what the screen shows, without opening a window
```

- "`<command>` is missing" from `karchy vm` means the feature is not installed.
- "the VM has a TPM but swtpm is missing" means the same, or `swtpm` was removed.
- "net=passt needs passt, which is not installed" means `passt` was removed, or Virtual machines was added before karchy used it. `sudo pacman -S passt` adds it.
- `open` reports "no display socket" when the VM is not fully up. Check `status` and the log.
- `karchy vm` exits 1 on an error, 2 when it was called wrongly, 3 when the ISO given to `create`, `start --iso` or `set <name> iso` is missing, 4 when `stop` gave up on a guest that ignored the shutdown, and 5 when the disk image given to `create --from` can't be a VM's disk. Its messages are in the person's language; the exit status is the same in every language.
- `screenshot` of a VM with 3D on reads the first screen through the viewer's socket (`spicy-screenshot`); `--screen 2` is refused there.
- A unit left in the failed state is cleared by the next `start`.
- Do not run `karchy-vm __run` or `__stopped` by hand. The unit calls them. `karchy-vm __image <file>` is the window's: what a disk image holds, as JSON, or why `create --from` refuses it.
- Talking to `qmp.sock` directly can change or stop the VM. Use it only when `karchy vm` has no command for the job, and say what was sent.

## Panel and window

The bar shows a VMs icon only while a VM runs. Its panel lists up to six VMs with a run switch and a button for the screen; a row opens the window at that VM. Each row and the window's page header say what is under way ("Shutting down… 0:23", "Cloning…") from `busy`, and what failed ("Couldn't start") from `failed`, with Try again and the reason on the VM's page; a failure puts a red dot on the bar icon, a VM that didn't shut down a yellow one, and the panel's header counts them in the same colour ("2 running, 1 with a problem") and lists them first in their section. The window (`karchy vm manage`) has creation (New VM takes the ISO first and fills the name and system from its file name until they are changed; Existing disk takes a disk image instead, as `create --from` does, fills them from the image, and the Disk field then shows the image's size, which a larger number grows), its use while it runs, Restart while it runs and Clone… while stopped, settings in Hardware and Advanced (with the number of screens; Boot once from ISO… on the Installer ISO row), shared folders for Linux guests (Add folder…, each with its mount point, Read/write or Read-only, its mount command to copy, and Stop sharing), snapshots (newest first; Take snapshot has a dated name filled in, and Restore… offers to take one of the current state first), force off and delete. A right-click on a VM in the window's list has the same actions, a one-click Take snapshot with a dated name, and Show in Files for its folder. Both update from `karchy vm` itself, so no refresh is needed after a command. The window also follows `karchy vm watch`, a line for each change under `~/VMs` and in the sockets folders, so a change made by hand shows too. `karchy vm stats` streams each running VM's CPU (a share of its own CPUs), memory and disk use as a JSON line every two seconds until stopped; the panel and window run it only while they show those figures.

## karchy as a guest

When karchy itself is installed inside a VM, the installer adds the `karchy-vm` package: the SPICE and QEMU guest agents, and a display that follows the viewer's window (D-174). Resizing the viewer's window resizes the guest's desktop, keeping its scale, unless a size was chosen in the guest's Settings › Displays or its `~/.config/hypr/monitors.lua`; set the size back to Preferred (`karchy-settings-displays set <monitor> mode preferred`) to follow again. A watcher in the guest's session (`/usr/lib/karchy-vm/display-watch`) applies it through `/usr/share/karchy/hypr.d/50-karchy-vm-display.lua`. It also mounts each folder the host shares over 9p when the guest starts (`karchy-vm-folder@<device>.service`, started by udev; `journalctl -u 'karchy-vm-folder@*'` says what it mounted where): at the mount point the host set (`karchy vm share … --at`, passed as the systemd credential `karchy.vm.folders`), else at `/mnt/<name>`, read-only when shared read-only. A folder already mounted elsewhere, by fstab or by hand, is left as it is. That package is unrelated to running VMs on this machine.
