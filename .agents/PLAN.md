# Project plan

## Goal

karchy is the user's own Arch-based Linux setup. Each component is picked on purpose and the default install stays minimal. It keeps the Omarchy ideas the user likes: the Quickshell desktop shell, the theme system and the simple installer. It leaves out Omarchy's large keybinding set, extra software, mise, and its update and package machinery. Software is installed with pacman, and with paru only when a package is not in the repositories.

Source: the user's inception rounds on 2026-11-13, based on an audit of Omarchy v4.5.0.

Guiding rule from the user: minimal software (small, fast, few dependencies), but basic things must just work out of the box, such as Bluetooth, printing, USB drives, audio, Wi-Fi and sleep.

## Success conditions

- [x] The VM boots to a working desktop. `checks.yml`'s VM job installs and updates one on every push to main.
- [x] Every component in `docs/components.md` works in the VM (phase 2; `archive/status-log.md`).
- [x] The user's two plugins work on karchy. Both are part of it now (D-106, D-156).
- [ ] The Framework 13 AMD laptop and the RTX 5080 desktop pass `reference/hardware-checks.md` (phases 4 and 5). Both run karchy; the list is not worked through.
- [x] A karchy ISO installs the same result (D-54).
- [ ] The home folder is backed up to the NAS, with a restore tested (phase 7, D-35).

## Scope

In:

- The installer and its ISO, the `[karchy]` package repository with its two channels, and `karchy update`.
- The desktop: the shell, Settings, Files, Task manager, Quick install, and the VMs and Containers apps.
- The theme system, the Hyprland layer, hardware detection, and the agent skills and agent screens.
- The user's dotfiles repository as the user layer.

Out:

- mise, and dev runtimes, containers, AI tools, Steam and Flatpak in the base. They are installed after setup.
- Omarchy's pacman config, Arch snapshot mirror, update guard, channels, `omarchy update`, `reinstall-configs`, factory reset, kernel and NVIDIA script.
- The dock and app grid, emoji picker, intro animations, video wallpaper, weather, world clock and Tailscale panel.
- SDDM.
- Vendor hardware quirks beyond what the user's machines need, except fixes taken from Omarchy that act only on their own hardware (D-377).

## Product boundaries

- Targets are x86_64: VMs, the Framework 13 AMD laptop and the RTX 5080 desktop.
- Keybindings are exactly `docs/keybindings.md` and the menu exactly `docs/menu.md`. Nothing is added to them, to the packages or to the bar without the user's approval.
- Common screens use the words and patterns of Windows Settings (`AGENTS.md`).
- The interactive shell is fish; karchy's commands are bash.

## Architecture boundaries

- Delivery is pacman packages (D-51 to D-55). A machine is updated, never reinstalled, so a change outside `/usr` ships a migration.
- An update never overwrites the files in a person's `~/.config`.
- karchy owns the code it took from Omarchy; nothing syncs (D-46).
- The initramfs is systemd-based with `sd-encrypt`. Omarchy's mkinitcpio, pacman, limine and update-guard drop-ins are never installed.
- Root runs packaged, root-owned code only. Administrator prompts go through the shell's polkit card, passwordless rules exist only for features that are kept, and ufw denies incoming traffic.

## Phases

1. VM bring-up: done.
2. Full VM check: done.
3. The user's plugins: done, as parts of karchy.
4. Framework 13 AMD laptop: installed; its hardware checks are open.
5. RTX 5080 desktop: installed; its hardware checks are open, with the bees soak test (D-83).
6. karchy ISO: done; each stable release builds one.
7. Home backup to the NAS (D-35): not started. It picks the tool, timer, target and a restore test.

## Open planning questions

- None. Open choices are in `DECISIONS.md` › Open decisions and in each task's ledger.
