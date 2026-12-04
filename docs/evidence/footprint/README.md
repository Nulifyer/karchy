# Footprint of a fresh karchy install, 2026-12-03

A fresh unattended install in a local VM, measured at the desktop after it sat idle, to see what karchy costs in memory, disk, packages, services and boot time, and to set the [system requirements](../../installing.md#system-requirements). Measured 2026-12-03/04 (UTC), from commit `1001879` (packages `0.1.0.r302.g1001879`).

## Summary

| | karchy, GPU drawing (virgl) | karchy, software drawing (llvmpipe) | Pop!_OS 26.04 (reviews) |
| --- | --- | --- | --- |
| Memory used at idle | **1,165 MiB** | 1,749 MiB | about 1.5–1.7 GB |
| Disk used | **7.9 GiB of files**: 5.9 GiB system, 2.0 GiB package cache; 5.8 GiB on disk after btrfs compression | same | 9–12 GB |
| Packages | **691** (43 explicitly installed), 5.0 GiB installed | same | about 1,579 |
| Boot, power on to `graphical.target` | **about 9 s** (8.7 and 9.5 s), without the 3 s boot menu and the time spent typing the disk password | same | 6.6 s |
| Install | **2 min 31 s** for the installer; the desktop 8 s after the disk password at the first boot | — | — |

The Pop!_OS figures are the ones the 2026-12-03 comparison took from published reviews. They were not measured here, and the reviews' hardware and method are not known. Read the rows as orders of magnitude.

- **Memory.** "Used" is MemTotal − MemAvailable, the figure `free` and most system monitors show. The VM without 3D draws the desktop on the processor (llvmpipe), which costs the shell and Hyprland about 580 MiB more; real hardware with a working graphics driver is closer to the virgl column. Neither column has a browser or any app open.
- **Disk.** The 2.0 GiB package cache is the packages the installer downloaded. pacman keeps them, and Settings › Storage › Cleanup keeps the installed version of each, so it stays. The system's own files are 5.9 GiB uncompressed and about 3.9 GiB on disk with zstd. Not counted: the 4 GiB EFI partition and the swap file, which is the size of the memory (4 GiB here).
- **Boot.** The VM's disk is encrypted, so the initrd waits at the disk password. The figure adds firmware, loader (without Limine's 3 s menu timeout), kernel, the initrd up to the prompt, about 2 s for the key derivation (argon2id with 1 GiB, which cryptsetup tunes to take about 2 s), the initrd after the unlock and userspace, from `systemd-analyze` and the journal (below). The desktop session (Hyprland, then the shell) starts about 1.6 s after `graphical.target`.

## Setup

- Packages built from the checkout with `packaging/build --native` (62 packages, 4 min) and served with `tools/vm repo`.
- The VM: QEMU/KVM, q35, OVMF without Secure Boot, 4 vCPUs of the host's Ryzen 7 3700X, 4 GiB of memory, a 40 GiB virtio disk, virtio GPU, user networking, the guest agent. That is `tools/vm`'s VM. This host had no libvirt, so it ran as plain QEMU with the same devices, from a scratch script, with its files in `~/.local/state/karchy-vm/assess/`.
- The install: the Arch ISO of 2026-12-03, `install/karchy-install --config tests/vm-install.conf` (encrypted disk, US keymap, user `tester`, `KARCHY_UI=plain`). It started at 23:53:45 and ended at 23:56:16. The steps and their times are at the top of `install.log`; the desktop packages (step 18) took 68 s.
- First boot: disk password typed at 23:57:34, the shell running at 23:57:42. The welcome window was closed.
- Run 1 (llvmpipe): `tools/footprint` 13 minutes after sign-in, after the 10-minute update check had run. Then the main shell process's memory once a minute for 10 minutes (`trend-llvmpipe.txt`): it stays at 732 MB PSS, so nothing leaks while idle. It had been 535 MB at 3 minutes, before the update check and the closed welcome window.
- Run 2 (virgl): the same VM restarted with `virtio-vga-gl` and `egl-headless` on the host's GPU (the guest's `glxinfo` says `virgl (NVIDIA GeForce RTX 5080)`), measured 13 minutes after sign-in.

To repeat it on a later release, install the same way and run the script in the guest as root once the desktop has been idle for about 13 minutes:

```sh
tools/vm exec 'mkdir -p /root/karchy && mount -t 9p -o trans=virtio,version=9p2000.L,ro karchy /root/karchy; /root/karchy/tools/footprint' > footprint.txt
```

`tools/footprint` prints the summary lines used above, then each command and its raw output: `/proc/meminfo`, `free`, per-process PSS and RSS from `/proc/*/smaps_rollup`, `btrfs filesystem usage`, `du`, `pacman -Q` counts and installed size by package, running and enabled system and user units and timers, and `systemd-analyze` with `blame` and `critical-chain`.

## Memory at idle (virgl)

| Process | PSS | |
| --- | --- | --- |
| quickshell (the shell) | 317 MiB | 715 MiB with llvmpipe |
| Hyprland | 119 MiB | 240 MiB with llvmpipe |
| quickshell (Files, kept running by `karchy-files.service`) | 115 MiB | |
| bees (deduplication) | 67 MiB | 92 MiB in run 1 |
| 3 Python processes: `karchy-prompter` and `karchy-system-idle-inhibit` (watch and serve) | 53 MiB | `karchy-files-portal` too, at times |
| Xwayland | 33 MiB | |
| xdg-desktop-portal, -hyprland, -gtk | 31 MiB | |
| uwsm | 19 MiB | |
| everything else (systemd, NetworkManager, PipeWire, journald, …) | about 150 MiB | |
| All processes | 901 MiB | 1,481 MiB |

In run 1 `fwupd` was also running (20 MiB): it was started by a `fwupdmgr get-updates` sent while testing the firmware notice, and was still running more than 20 minutes later, although `fwupd.conf` documents a 300 s idle exit.

## Packages by installed size (top 10)

brave-origin-bin 451 MiB, noto-fonts-cjk 299, gcc 234, ttf-jetbrains-mono-nerd 232, linux-cachyos-lts 162, linux-cachyos 151, llvm-libs 147, linux-firmware-intel 142, qt6-declarative 137, papirus-icon-theme 112. The full list is in the reports; why each is there is in `packages-why.txt`.

## Services

18 system services run (19 with fwupd), among them `qemu-guest-agent` from `karchy-vm`, which only a VM gets. 28 user services run, 9 of them karchy's own (clipboard, disk health, Files, Files portal, idle inhibit, prompter, session lock watch, sleep lock, sleep shares). The enabled units and timers are in the reports.

## What costs a lot for little

Candidates, ranked by what they cost. None is removed; each needs the user's decision.

1. **The install's package cache: 2,007 MiB of disk** (1,372 files). Every package the installer downloaded stays in `/var/cache/pacman/pkg`. Clearing it at the end of the install, or keeping no installed version, frees it all; the cost is re-downloading a package to reinstall it.
2. **The shell's memory: 317 MiB PSS** (715 MiB with software drawing), the largest process. Not looked into: what it loads at start that no window shows yet.
3. **A build toolchain on every computer: 471 MiB of disk, 28 packages.** `base-devel` (explicit, for AUR builds with paru) and what only it needs come to 63 MiB, gdb (35 MiB, through debugedit) the biggest; `karchy-hyprland-titlebars` builds its plugin on the computer (D-227) and needs cmake (106 MiB) and, with `base-devel`, gcc (234 MiB) and make. Together, from `pacman -Rspdd`.
4. **Files kept running: 115 MiB PSS** with no window open (`karchy-files.service`, a second quickshell). It makes Files open at once and serves the Open and Save dialog.
5. **ttf-jetbrains-mono-nerd: 232 MiB of disk**, 48 font files, the whole family with the Nerd symbols patched into every style. A smaller pair (JetBrains Mono and the Nerd symbols font alone) would cover the same; its size was not measured.
6. **bees: 67–92 MiB of memory**, always running. On a new install with one system there is little to deduplicate; what it saves on this kind of disk was not measured.
7. **Python services: 53 MiB PSS** for the password prompter and the idle inhibitor's two processes, each with its own Python (`karchy-files-portal` adds 17 MiB while it runs).
8. **noto-fonts-cjk: 299 MiB of disk.** Chinese, Japanese and Korean text in every app. Pop!_OS ships CJK fonts too.
9. **The fallback kernel, linux-cachyos-lts: 162 MiB** plus its initramfs on the EFI partition (D-45).
10. **linux-firmware, every part: 419 MiB**, including NVIDIA 104 MiB and Intel 142 MiB in a VM with neither. Pop!_OS also installs all of it; installing only the parts the hardware needs breaks when hardware changes.

Seen on the way, not footprint: both quickshell processes log "Quickshell was built against Qt 6.12.0 but the system has updated to Qt 6.12.1 without rebuilding the package", which Quickshell says is likely to cause crashes.

## Not covered

- Real hardware. The VM has no battery, Wi-Fi, Bluetooth, printer or NVIDIA driver, so services that start only with them are missing, and the VM adds the guest agent and SPICE agent (`karchy-vm`).
- Memory with apps open, and after days of use.
- Disk after updates and snapshots: the install has no snapshot besides the current system yet.
- A boot without disk encryption (`KARCHY_ENCRYPT=login`).
- The processor and graphics rows of the requirements are not measured: the minimum follows from what karchy installs for (generic x86_64 repositories, and drawing on the processor when there is no 3D driver), and the recommendation from CachyOS's x86-64-v3 repositories and the drivers the installer sets up.

## Files

- `footprint-virgl.txt`, `footprint-llvmpipe.txt`: `tools/footprint`'s reports. Run 1 used the script before its disk summary split off the package cache; its raw `du` lines have the same figures.
- `trend-llvmpipe.txt`, `trend-virgl.txt`: the shell's and Hyprland's PSS and MemAvailable once a minute.
- `boot.txt`: the journal lines the boot figures come from.
- `packages-why.txt`: installed size and what requires each large package; `pacman -Rsp base-devel` and `pacman -Rspdd karchy-hyprland-titlebars base-devel`; the firmware parts, the package cache, fonts and icons.
- `install.log`: the installer's log (`/var/log/karchy-install.log`).
