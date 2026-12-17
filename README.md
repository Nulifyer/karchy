<div align="center">

# karchy

<img src="docs/logo.svg" alt="karchy logo" width="128" height="128">

**A minimal Arch Linux desktop on Hyprland, with one Settings window, signed updates and snapshots you can boot.**

[![Release](https://github.com/nulifyer/karchy/actions/workflows/release.yml/badge.svg)](https://github.com/nulifyer/karchy/actions/workflows/release.yml)
[![Latest release](https://img.shields.io/github/v/release/nulifyer/karchy?include_prereleases&label=release&logo=github&cacheSeconds=300)](https://github.com/nulifyer/karchy/releases)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue)](LICENSE)
![Arch Linux + Hyprland](https://img.shields.io/badge/Arch%20Linux-Hyprland-1793d1?logo=archlinux&logoColor=white)

</div>

<p align="center">
  <img src="docs/screenshots/demo.webp" alt="A tour of karchy in about a minute: the menu opens Files, where Disk usage maps what fills the drive, and a terminal tiles beside it; the menu finds the Night light setting; Quick install is searched for an app; Task manager shows processes and performance; Containers lists a Compose project, and Virtual machines tiles beside it; the theme picker turns every app to Everforest and then Tokyo Night; and the workspace overview shows all five workspaces">
</p>

<p align="center">
  <a href="docs/screenshots/desktop.png"><img src="docs/screenshots/desktop.png" alt="The karchy desktop: a terminal with fastfetch and a git project, btop and Files, tiled under the bar" width="32%"></a>
  <a href="docs/screenshots/menu.png"><img src="docs/screenshots/menu.png" alt="The menu, searching: settings pages, package actions and apps in one list" width="32%"></a>
  <a href="docs/screenshots/settings.png"><img src="docs/screenshots/settings.png" alt="The Settings window on About: the computer's name, its hardware and software, and the theme's colors, beside karchy's mark" width="32%"></a>
</p>

karchy is a tiling desktop that works out of the box and stays out of the way.
The base install is small and fast. Everything is a pacman package, so the
system is updated, never reinstalled.

## What's in it

- **The desktop.** A bar with quick panels for sound, network and power, a
  menu that searches apps and settings with `Super` + `Space`, notifications,
  a clipboard history on `Super` + `V`, and 26 themes that recolor everything
  at once.
- **Windows.** Workspaces tile, or float as on Windows, with title bars and
  halves and quarters on `Super` + arrows. `Alt` + `Tab` switches windows, and
  `Super` + `Tab` shows every window and workspace.
- **Its own apps.** Files, which is also every app's Open and Save dialog and
  maps what fills a folder or drive.
  Task manager on `Ctrl` + `Shift` + `Esc`, with processes, performance and
  services. Containers, for Podman or Docker, and Virtual machines, on QEMU
  and KVM, are in Quick install.
- **Settings.** One window for network, displays, input, keybindings,
  appearance, power, storage, users and more, with a search that finds a
  single setting. Your own config files still win.
- **Keybindings.** Every binding is listed with its keys, and you can change,
  add or reset them in Settings.
- **Quick install.** About 730 apps, fonts and optional features, installed
  from one window.
- **Updates.** One command or one button updates the whole system, with a
  snapshot before and after, and a history of past updates to go back to.
  Packages are signed, and you pick the stable or nightly channel.
- **Accessibility.** High-contrast themes, dark and light, and a magnifier
  that enlarges the screen around the pointer.
- **The system.** btrfs with snapshots you can boot from the boot menu. Disk
  encryption and a firewall are on by default, and Secure Boot is supported.
- **The installer.** A short form, a clear summary of what gets erased, and the
  right drivers for laptops and NVIDIA GPUs. A welcome at the first sign-in
  chooses the window layout and the theme.
- **AI agents.** Skills teach coding agents how karchy works, so they can help
  you customize or troubleshoot it. Agent screens give each agent an invisible
  screen of its own to open and test apps on, while you keep using yours.
- **Commands.** Everything in Settings and the menu is also a `karchy`
  command, for a terminal, a script or an agent.

## Get it

Download the ISO from [releases](https://github.com/Nulifyer/karchy/releases),
write it to a USB stick and boot it. The installer starts by itself.
[Installing karchy](docs/installing.md) has the details.

## Its themes on other computers

karchy's themes also work in apps on any Linux computer or on Windows. Run
the line for your system, then choose a theme and the apps to use it in. The
list shows each theme's colours, and the theme you pick is shown in a sample
to confirm before any app is changed. Run it again later to update the theme,
choose another one, or remove it.

Linux (Alacritty, kitty, Ghostty, foot, Helix, Neovim, micro, btop, VS Code,
Discord with Vesktop or Vencord, Obsidian, T3 Code, Claude Code, Codex,
OpenCode, Pi, Fcitx 5):

```sh
bash <(curl -fsSL https://github.com/Nulifyer/karchy/releases/download/repo-stable/karchy-themes.sh)
```

Windows, in PowerShell (Alacritty, Helix, Neovim, micro, VS Code, Discord with
Vesktop or Vencord, Obsidian, T3 Code, Claude Code, Codex, OpenCode, Pi):

```powershell
irm https://github.com/Nulifyer/karchy/releases/download/repo-stable/karchy-themes.ps1 | iex
```

Each app gets its own theme file and one line in its config that loads it;
your other settings keep their values. Removing the theme takes both out
again and puts back the theme the app had, unless you've chosen another one
since.

## Docs

- [Installing](docs/installing.md)
- [Using karchy](docs/using.md)
- [Recovery](docs/recovery.md)
- [Keybindings](docs/keybindings.md)
- [Everything else](docs/README.md), including how karchy is built

## License

[MIT](LICENSE)
