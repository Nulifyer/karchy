---
name: karchy
description: Use on a karchy system (Arch Linux with Hyprland and a Quickshell shell) before changing its settings, desktop, keybindings, themes, packages, updates, network, storage, power or snapshots, or any file under ~/.config/karchy, ~/.config/hypr or /usr/share/karchy, and to look at or arrange the user's desktop (workspaces, windows, apps, screenshots). Use karchy-where-to-run to choose where to run or test software, and karchy-troubleshoot when something is broken.
---

# karchy

karchy is an Arch-based desktop: Hyprland, a Quickshell shell, and a few hundred `karchy-*` commands. It ships as pacman packages. Everything karchy owns is in `/usr/share/karchy` (`$KARCHY_PATH`). Everything the user owns is in the home folder.

To run or test software without changing the computer, read the `karchy-where-to-run` skill first. It decides between this computer, a container and a VM.

## Find the owning command first

Change a setting through the command that owns it. Edit a file by hand only when no command owns the setting.

- `karchy` lists the command groups. `karchy <group> --help` lists a group. `karchy <group> <command> --help` shows usage, arguments and examples.
- `karchy commands` lists every public command with its summary. Add `--all` for the hidden ones, such as the `karchy-settings-*` commands that the Settings window calls. Add `--json` for a machine-readable list.
- `karchy theme set <name>` and `karchy-theme-set <name>` are the same program. The router maps words to the dashes of the file name.
- Each command is a script in `/usr/share/karchy/bin`. Its `# karchy:summary=` and `# karchy:args=` header lines say what it does. The comment block under them explains what it writes and why. Read that block before you run a command that you do not know.

## Match the care to the change

Small, reversible, user-level changes need no plan and no backup. Examples are one setting, one keybinding, a theme, a font, a bar widget.

1. Make the change through the owning command, or in the user's file under `~/.config`.
2. Tell the user what changed and how to undo it: the previous value, the reset command, or the line to delete.

Large or system-level changes need a plan and a restore point. Examples are installing or removing many packages, a rework of the desktop or the Hyprland config, anything in `/etc`, system services, the bootloader, disks or partitions, the firewall. A change in `/etc` reaches every person on the computer. The VPN is not on this list: it is the user's alone (below).

1. Write the plan: what changes, in which order, and what can go wrong. Get the user's agreement before you apply anything.
2. Take a restore point of the system: `karchy snapshot create "<change>"`. It asks the user for an administrator's password in a desktop dialog and prints the restore point's number. Tell the user its number and description.
3. Apply the plan.
4. Tell the user how to roll back: boot the restore point from the boot menu's `Snapshots` entry (listed by date and description), then run `sudo limine-snapper-restore`. Read [references/snapshots.md](references/snapshots.md) for the details.

A snapshot covers the system, not `/home`. If a large change rewrites files in the home folder, copy those files first and name the copy in your report. `karchy update` and Quick install take their own restore point, and pacman by hand (`karchy pkg`, `sudo pacman`) takes one before each transaction (snap-pac), so a package change is already covered.

If you cannot tell which kind a change is, treat it as large.

## Leave the VPN alone

karchy's VPN (WireGuard with a kill switch, part of karchy) is the user's to change: not its mode, its configuration, its profiles, its kill switch or its units, and don't work around the kill switch. You may read `karchy-vpn status` to explain why the internet is blocked (`connecting`, `failed` or `paused` blocks ordinary traffic on purpose). Then tell the user, who changes the VPN in the network panel or in Settings › Network › VPN.

## Never write under /usr/share/karchy

Read `/usr/share/karchy` freely. It is the best documentation of how a feature works. Do not change anything in it, and do not change `/usr/bin/karchy-*` or `/usr/lib/karchy`.

- pacman owns those files. The next `karchy update` replaces them, so an edit there is lost without notice.
- karchy updates a machine in place and never reinstalls it. Updates change the defaults in `/usr/share/karchy`. They never rewrite the user's files in `~/.config`. A user's file holds only the differences from the defaults, so the rest keeps following the defaults as they improve.
- Root runs code from there. A changed file is a security problem as well as a lost edit.

Put the change in the user layer instead: the owning command, a file in `~/.config/karchy` or `~/.config/hypr`, or a hook. If the user layer cannot express the change, say so and propose a report to the karchy repository. Do not patch the packaged file.

Do not copy a whole default file into `~/.config` to change one value. Write only the difference. A full copy stops that file from following later defaults.

## Privilege

- If a karchy command or the Settings window can make the change, use it. Those go through karchy's own root helpers (pkexec), which accept fixed choices only.
- Otherwise use `sudo` in a terminal, with the user present to type the password. Do not ask for the password, store it or pipe it.
- Never add a sudoers rule, a `NOPASSWD` entry or a polkit rule, and never widen an existing one, to save the user a prompt.

Read [references/privilege.md](references/privilege.md) before any change that needs root.

## Agent skills live in ~/.agents/skills

- Put a new skill, or a change to one, in `~/.agents/skills/<name>/`. Every agent sees that folder. Most read it themselves (Codex, Gemini CLI, OpenCode, Copilot, Cursor and others), and their own skills folders are left alone. Claude Code's `~/.claude/skills`, Antigravity's `~/.gemini/config/skills` and Kiro's `~/.kiro/skills` are links to it, so a skill written there lands in `~/.agents/skills` too. Hermes' `~/.hermes/skills` (and each profile's) stays its own folder, with one link per skill in `~/.agents/skills`, made when the skill appears and removed when it goes; don't put a skill for every agent in Hermes' folder.
- A user path unit runs `karchy-agent-skills` when `~/.agents/skills` gains or loses an entry, when a Hermes profile is made, and when Antigravity's, Kiro's or Hermes' config folder first appears, so nothing needs running by hand after adding a skill or installing an agent.
- `karchy agent skills status` shows the links. `karchy-agent-skills` manages them: read its header before you change one. Do not replace a link with a real folder; the next `karchy update` moves that folder's contents back into `~/.agents/skills`. Run from a script without a terminal, `karchy-agent-skills` moves nothing unless given `--move`; pass `--no-move` to only link karchy's skills. If the user wants an agent's folder to stay a real folder of its own, `karchy agent skills keep <folder>` makes it so (karchy's skills are then linked into it one by one); `share <folder>` undoes that.
- The `karchy*` entries there are links into `/usr/share/karchy/agents/skills`. Do not edit them: they are files under `/usr/share/karchy`. `synced/` and `.trash/` belong to Claude Code's skill sync, and a `.system/` there holds Codex's built-in skills; leave them to those agents.

## Read the reference for the task

| Read | When the task |
| --- | --- |
| [references/desktop.md](references/desktop.md) | looks at the screens or acts on them: lists workspaces, windows or installed apps, opens an app, focuses, moves or closes a window, waits for one, or takes a screenshot of a window or a screen. Read it before using `hyprctl` to answer about windows |
| [references/layout.md](references/layout.md) | needs to know where a file lives, who owns it, or whether an edit survives an update. Also for hooks, the menu extension and dev mode |
| [references/settings.md](references/settings.md) | changes something the Settings window shows: displays, input, power, notifications, default apps, security (passwords, fingerprint, FIDO2), SSH and git, date and time, appearance, fonts |
| [references/keybindings.md](references/keybindings.md) | adds, changes, removes or looks up a keyboard shortcut. karchy has its own keybinding system with layers; use `karchy-settings-keybindings` |
| [references/hyprland.md](references/hyprland.md) | touches `~/.config/hypr`, window rules, monitors, autostart, the bar, shell plugins, or needs a reload |
| [references/themes.md](references/themes.md) | sets, installs, makes or adjusts a theme, a background, the font or the text size |
| [references/privilege.md](references/privilege.md) | needs root, or meets a password prompt it did not expect |
| [references/packages.md](references/packages.md) | installs or removes software, runs an update, changes the release channel, or uses Quick install or the AUR |
| [references/network.md](references/network.md) | changes Wi-Fi, trusted networks, DNS, sharing or the firewall |
| [references/storage.md](references/storage.md) | touches disks, mounts, network shares, deduplication (bees), disk health or the low-disk warning |
| [references/power.md](references/power.md) | changes idle times, lid or power-button actions, sleep, hibernation, power profiles or notifications behaviour |
| [references/snapshots.md](references/snapshots.md) | takes, lists, boots or restores a restore point (snapshot) |

## After a change

- Check that it took effect: read the value back with the command's `status`, or run `hyprctl configerrors` after a Hyprland edit.
- Report the change, the file or command used, and the undo step.
- If something broke, switch to the karchy-troubleshoot skill.
