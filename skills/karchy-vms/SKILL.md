---
name: karchy-vms
description: Use on a karchy system for virtual machines run by `karchy vm`, to create, run, change, snapshot or debug them, and for anything under ~/VMs. Not for libvirt, virsh or virt-manager. Use karchy-where-to-run to decide whether a VM is the right place to test something.
---

# karchy virtual machines

karchy runs QEMU/KVM directly, as the user, with no libvirt. Do not reach for `virsh`, `virt-install` or libvirt XML. Every operation goes through `karchy vm` (the same program as `karchy-vm`). The VMs panel and window call the same command, so a change made here shows there.

`karchy vm` lists the VMs and `karchy vm --help` prints the usage; `karchy-vm-drive --help` gives the details of `type`, `key`, the pointer and `exec`. The header of `/usr/share/karchy/bin/karchy-vm` is the reference.

## Change rules

Follow the change rules in the `karchy` skill. Creating, starting, stopping and `set` on a VM the user asked for are small changes: do them, then say what changed. Ask before you create or clone one for a test of your own: it takes disk space and time. These count as large, so describe them and get the user's agreement first:

- `karchy vm delete` and `karchy vm snapshot restore|delete`. Delete removes the folder and the disk and cannot be undone. Once the user agrees: `karchy vm delete <name> --yes`, with the VM stopped (without a terminal it refuses to run without `--yes`).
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

`KARCHY_VM_ROOT=<folder>` keeps VMs in another folder; their unit names carry 8 hex digits of that folder (`karchy-vm-1a2b3c4d-<name>.service`), the VMs window doesn't list them, and every command on them needs the same `KARCHY_VM_ROOT`. Make a VM there only for a test that deletes it when it ends: every VM that stays belongs in `~/VMs`, where the user sees it in the window and the panel. karchy's development tool `tools/vm` keeps its test VMs in `~/VMs` too, each marked by a `.tools-vm` file.

A VM name starts with a letter or digit and uses letters, digits, `.`, `_` and `-`, up to 40 characters. Snapshot names follow the same rule.

`~/VMs` is marked no-copy-on-write on btrfs when it is first created, so disk images do not fragment. New files inherit the mark. A disk image copied in from elsewhere keeps it only if the copy creates a new file inside `~/VMs`.

## Check the feature first

`karchy-feature-vms status` says `installed` or `available`. While it is `available`, the user adds Virtual machines from Quick install › karchy (`karchy quick-install install vms` in a terminal). Removing it refuses while a VM runs and keeps `~/VMs`.

`karchy vm start` needs a writable `/dev/kvm` (`ls -l /dev/kvm`). With no device, virtualization (Intel VT-x or AMD-V) is off in the firmware settings, which only the user can change. A device that isn't writable means the user isn't in the `kvm` group yet: the feature's install adds the person who installed it, from their next sign-in, and anyone else gets it from "Set up for me" on Virtual machines in Quick install (`karchy quick-install apply setup vms` in their desktop session, with an administrator's password).

## Create and run

```bash
karchy vm create <name> [--iso <file> | --from <image>] [--os linux|windows] [--disk 64G] [--ram 4G] [--cpus N] [--tpm] [--secureboot]
karchy vm start <name> [--iso <file>]
karchy vm open <name>            # the screen, in spicy, on the user's desktop
karchy vm stop <name> [--timeout SEC]
karchy vm restart <name> [--timeout SEC]
karchy vm clone <name> <new-name>
karchy vm list [--json]
karchy vm status <name> [--json]
```

- The disk boots first. While the disk is empty, the firmware falls through to the ISO saved in `vm.conf`. `start --iso <file>` boots that ISO first, for one boot only.
- `create --from <image>` makes the VM from a disk that already holds a system (qcow2, raw, VMDK, VDI, VHDX or VHD). Read [references/import.md](references/import.md) before you import one, or when an imported VM doesn't boot.
- A VM runs headless and keeps running when its window closes, when the shell restarts and after `open` exits. Closing `spicy` does not stop it.
- `stop` sends an ACPI power-off over QMP and waits, 90 seconds by default. A guest that ignores the power button stays up and the command exits 4, with `"shutdown_ignored": true` in `status --json` ("Didn't shut down" in the window) until the VM stops or is asked again. Run without a terminal, as an agent runs it, it also notifies the user "<name> didn't shut down", so tell them what that was. A karchy guest shuts down from its login screen; signed in, the power button opens its power menu, so it stays up. Only then consider `kill`, with the user's agreement.
- `restart` is `stop` then `start`, and exits as `stop` does when the guest stays up.
- `clone` copies a stopped VM's whole folder (settings, disk with its snapshots, UEFI variables, TPM, shared folders), sharing the disk's blocks on btrfs. It is the same installed system, so give the copy its own computer name when both run on a network.
- `start` fails with QEMU's own message when a setting is wrong, for example a missing ISO or more memory than the host has.
- Use `--json` output when you need state. The `state` field is `running`, `starting`, `stopping` or `stopped`. `busy` is `{"action", "since"}` while any `karchy vm` command changes the VM, else null; `failed` is `{"action", "at", "message"}` after one that failed, until the next change.
- A VM takes one change at a time: another command on it while one runs fails with "is busy with another change". `kill` is the exception, so a shutdown that is still waiting can be forced.
- `karchy vm manage [name]` opens the VMs window. `karchy vm choose-iso` and `karchy vm choose-disk` open the desktop's Open dialog (Files, D-207), for an installer ISO or a disk image, and print the path. All three need the desktop session, and like `open` they put a window on the user's desktop: ask first. To see a VM yourself, use `screenshot`.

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
- `exec` runs a shell command as root in a Linux guest with `qemu-guest-agent` (a karchy guest has it), prints its output when it ends and exits with its status: 124 when `--timeout` stopped it, 125 when it could not run. `exec <name> -` reads a script from standard input. `--user` runs it as who is signed in to a karchy guest's desktop, in their session, for `karchy`, `hyprctl` or opening an app.
- To leave a program running in the guest, use `setsid -f <program> >/dev/null 2>&1 </dev/null`. A command that keeps its output open keeps `exec` waiting.
- Keys and pointer work without anything in the guest, also at the firmware, the disk password and an installer. `type` types as a US keyboard does, so the guest needs the US layout for symbols, and refuses a character a US keyboard can't type. A newline in the text is Enter and a tab is Tab; `--enter` adds an Enter at the end.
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

- Prefer `set` to editing `vm.conf`: it checks the value, and rewrites the file whole, dropping comments and unknown keys.
- `disk_size` only grows the image. Grow the partition inside the guest afterwards.
- `secureboot=yes` needs `uefi=yes`. Setting `uefi=no` turns Secure Boot off.
- `net=user`, the default, shares this computer's connection and reaches everything it reaches, its own servers on `127.0.0.1` too (at `10.0.2.2`). `net=passt` ("Outside only") reaches the same but this computer. `net=none` has no network. Nothing reaches into the guest. Read [references/network.md](references/network.md) when you choose or explain what a guest can reach.
- `karchy vm` has no port forwarding and no bridge. Say so instead of inventing one. Which network untrusted code gets is the `karchy-where-to-run` skill's rule.
- `gl=yes` applies to `display=virtio` only: the guest's 3D runs on the host's GPU (virgl), which needs a render node in `/dev/dri`.
- `screens=2` gives the guest a second display output; `open` shows each in its own spicy window.
- Changing `disk_bus` or `uefi` on an installed guest can stop it from booting. Take a snapshot first.

## Shared folders

A VM shares no host folder until one is added (`karchy vm share add|set|remove|list`, the VM stopped); a Linux guest mounts each over 9p, a karchy guest by itself at boot. Read [references/shared-folders.md](references/shared-folders.md) before you share a folder or when one doesn't mount.

## Snapshots

```bash
karchy vm snapshot create|restore|delete <name> <snapshot>
karchy vm snapshot list <name> [--json]
```

`create`, `restore` and `delete` need the VM stopped. A snapshot holds the disk state, plus copies of the UEFI variables and the TPM state, and `restore` brings back all three. These are not snapper snapshots of the host. Take one before a risky change inside a guest or to its settings.

## Windows 11

`--os windows` picks a profile without virtio devices (SATA disk, `e1000e`, QXL, 8G, 4 CPUs, TPM and the Secure Boot firmware). Read [references/windows.md](references/windows.md) when the guest is Windows.

## When a VM misbehaves

```bash
karchy vm logs <name>                                  # last 100 journal lines of the unit
journalctl --user -u karchy-vm-<name>.service -b       # the full log; each start's line `Starting: …` is the QEMU command
systemctl --user status karchy-vm-<name>.service
karchy vm screenshot <name> <file.png> [--screen 2]    # what the screen shows, without opening a window
```

- [references/errors.md](references/errors.md) says what `karchy vm`'s messages mean.
- `karchy vm` exits 1 on an error, 2 when it was called wrongly, 3 when the ISO given to `create`, `start --iso` or `set <name> iso` is missing, 4 when `stop` gave up on a guest that ignored the shutdown, and 5 when the disk image given to `create --from` can't be a VM's disk. Its messages are in the person's language; the exit status is the same in every language.
- A unit left in the failed state is cleared by the next `start`.
- Do not run `karchy-vm __run` or `__stopped` by hand. The unit calls them.
- Talking to `qmp.sock` directly can change or stop the VM. Use it only when `karchy vm` has no command for the job, and say what was sent.

## Panel and window

Read [references/window.md](references/window.md) when the user asks about the VMs panel or window, or you tell them where to click in it.

## karchy as a guest

Read [references/karchy-guest.md](references/karchy-guest.md) when the guest runs karchy and its display size, its shared folders or its guest agents are the subject.
