# Using karchy

A short guide to the things you do in the first days. `Super` is the Windows key.

## First keys

| Keys | What they do |
| --- | --- |
| `Super` + `Space` | The menu. Type to search apps, menu rows and Settings pages |
| `Super` + `Return` | Terminal |
| `Super` + `E` | Files |
| `Super` + `K` | Every keybinding, and the editor to change them |
| `Alt` + `F4` | Close the window |
| `Super` + arrows | Left and Right move the focus, or on a floating workspace make halves and quarters; Up maximizes, Down restores or minimizes |
| `Super` + `1` … `0` | Go to a workspace. With `Shift`, take the window along |
| `Super` + `Tab` | Every window and workspace, to go to, move or close |
| `Super` + `Shift` + `S` | Screenshot of a region: copied, and open in the editor. `Esc` copies your edits and closes it; `Ctrl` + `S` saves a file |
| `Super` + `L` | Lock |
| `Super` + `Escape` | Power menu: lock, sleep, sign out, restart, shut down |

[Keybindings](keybindings.md) has the complete list.

At your first sign-in a welcome lets you choose tiled or overlapping windows and a theme, then shows the menu, the first keys, Quick install and Settings. Open it again with the **Welcome** app: type "welcome" in the menu.

![The lock screen: the time and the date over the blurred background, and a box that says "Enter your password"](screenshots/lock-screen.png)

`Super` + `L` locks the computer. Type your password and press `Enter` to get back in.

## The menu

`Super` + `Space` opens the menu. Typing searches at once: installed apps, the menu's own rows, and every Settings page and setting ("brightness" offers Settings › Displays with Brightness under it, and opens Settings at that row).

| Row | What it holds |
| --- | --- |
| Apps | Your installed apps |
| Packages | Quick install, Install package, Remove package, web apps |
| Recording | Record the screen, with or without sound, microphone and webcam |
| Keybindings | Opens Settings › Keybindings |
| Updates | Opens the Updates window |
| Settings | Opens Settings |
| Reload | Restart one part of the desktop: shell, Hyprland, audio, Wi-Fi, Bluetooth, trackpad |
| Power | Lock, sleep, hibernate, sign out, restart, shut down |

In a row's list, the arrow beside its name goes back, as `Backspace` and the mouse's back button do. To uninstall an app, point at it under Apps and click the bin at the end of its row, or press `Delete`; the menu asks first.

## Settings

Settings is one window. Open it from the menu, or type what you look for in the menu's search ("wifi", "monitor", "timezone").

**Find a setting**, at the top of the page list (`Ctrl` + `F`), finds a single setting by its name or a word you'd use for it: "hostname" finds About › Rename this computer, "snapshot" finds Storage › Restore points. Choose one and its page opens with that row marked and the keyboard on it. A setting that needs something this computer doesn't have (a battery, a touchpad) isn't offered. When nothing matches, "Search apps and actions" opens the menu with the same words. From a terminal, `karchy settings search <words>` prints the matches and the command that opens each one.

Its pages:

- Network, Bluetooth, Printers, Displays, Sound, Input, Keybindings
- Appearance, Fonts, Notifications, Default apps, Startup apps
- Power, Storage, Date & time, Language & region, Accessibility
- Users, Security, SSH & Git
- About

**Settings › Security** shows whether Secure Boot is on. With the firmware in Setup Mode it offers **Set up…**, which turns it on with karchy's own keys after a restart, and after a firmware update cleared the keys, **Enroll keys…** puts them back. [Secure Boot](installing.md#secure-boot) explains Setup Mode.

**Firmware settings** on the same page has **Restart…**, which restarts the computer and opens the firmware's own settings screen (the UEFI or BIOS setup), where Secure Boot, the boot order and virtualization are set. `karchy system firmware-setup` does the same from a terminal. The row is absent on a computer whose firmware cannot be opened by a restart. There, press the firmware's key while the computer starts, often F2 or Delete.

When the disk runs low on space, a notification says how much is left, and again when it is almost full. **Storage settings** on it opens Settings › Storage, where **Clean up** frees the package cache, temporary files, the Trash and packages nothing needs.

**Settings › Storage** also sets up disks and drives. Each disk shows how it is divided. Use **Create volume…** on its unallocated space, and **…** on a volume to rename it, change its size, format it or delete it. **…** on a disk erases all of it. In Files, right-click a drive for **Format…**.

The bar has quick panels for the things you change often: sound, network, Bluetooth, brightness and power. Click an icon to open its panel. A click on the microphone mutes or unmutes it, and a middle click opens the sound panel, which has the microphone's level and device. Point at the arrow beside the tray for a drawer with more, the clipboard among them; click the arrow to choose which tray icons stay on the bar and which never show.

Settings › SSH & Git lists your SSH keys. **Delete** on a key removes it from this computer for good, after a question that names it: servers and Git hosts that trust that key stop accepting this computer.

Airplane mode turns off Wi-Fi and Bluetooth together: it is the airplane button in the network panel, the switch at the top of Settings › Network, and the airplane key. Turning it off brings back the radios that were on before.

## Files

`Super` + `E` opens Files, karchy's file manager. The pane on the left has Home, your pinned folders, Drives and the Trash; **Drives** shows every disk with how full it is, and your network locations.

![Files on Drives: the system disk and a USB stick named PHOTOS, each with a bar for how full it is, and a notification that says "PHOTOS" is connected, with Open in Files and Eject](screenshots/files.png)

A USB stick opens by itself when you plug it in, and a notification says so. **Eject** in the notification, or on the drive in Files, makes it safe to pull out.

Type in the search box (`Ctrl` + `F`) to filter the folder, and press `Enter` to search its subfolders too. Every word you type must be in the name, in any order, and a word without accents finds names with them. `*.pdf` finds PDF files, and a word with a `/` looks at folders: `photos/2024` or `src/**/*.cpp`. The best matches come first; keep typing to narrow the results.

Each folder keeps its own view and sort. Downloads lists the newest files first, so what you just downloaded is at the top; sort it another way and Downloads keeps that sort.

**Disk usage**, on a folder's or drive's right-click menu and under **View**, shows what takes up its space: a list sorted by size, and a map where each item is as large as the room it takes. Double-click a folder to look inside it, and move what you don't need to the Trash right there.

When an app asks you to open or save a file, the dialog is Files too: the same pane, address bar and search, with the file name and the app's file types at the bottom.

![GNOME Text Editor's Open dialog, which is Files: the folders on the left, the project's files in the middle, and File name, the file type, Open and Cancel at the bottom](screenshots/open-dialog.png)

## Windows and workspaces

- New windows tile: they share the workspace without overlapping. `Super` + `T` makes one window float. Settings, Quick install, Updates, Virtual machines and Containers tile too, and fold into a narrower layout beside other windows: their list of pages goes behind the menu button at the top left, beside the window's name. Click it, or press `Enter` on it, to see the list over the page; `Esc` or a click beside the list closes it.
- **Settings › Appearance › Workspace layout** chooses whether windows tile or float, on every workspace at once; Hover over the number of the workspace on screen in the bar to see its layout. On a floating workspace windows overlap as on Windows: each has a title bar with minimize, maximize and close, a click brings a window to the front, and a dialog stays in front of its app.
- `Super` + `Left` / `Right` move the focus, `Super` + `Up` maximizes and `Super` + `Down` restores or minimizes. With `Shift`, they swap windows, and at the edge carry the window on to the next monitor that way; on a floating workspace they move the window to the next monitor, keeping its half or quarter.
- On a floating workspace `Super` + `Left` / `Right` put the window on the left or right half of the screen instead, and the arrow the other way brings it back to the size it had. On a half, `Super` + `Up` / `Down` make it the top or bottom quarter, as on Windows 11. Dragging a window to the left or right edge of the screen does the same as the arrows, into a corner gives a quarter and to the top maximizes it; an outline shows where it will go before you let go. A window that floats again goes back to where it last floated.
- `Alt` + `Tab` goes back to the window you used last; keep `Alt` down and press `Tab` again to go further back. While you hold `Alt` a switcher shows the windows, minimized ones too: let go to switch, or press `Escape` to stay.
- `Super` + `Tab` shows the windows of the workspace and, below them, your workspaces, as Task View on Windows. Click a window or a workspace to go there, drag a window onto a workspace to move it, or type to find a window on any workspace. `Super` + `Ctrl` + `Right` / `Left` go to the next or previous workspace.
- `Super` + `M` minimizes every window on the workspace. `Super` + `Shift` + `M` brings them back, and `Alt` + `Tab` reaches one at a time.

![A floating workspace: a terminal with karchy's title bar and its minimize, maximize and close buttons, and in front of it GNOME Text Editor, which draws its own title bar with the same three buttons](screenshots/floating.png)

## Copy and paste

The clipboard works as on Windows.

- `Ctrl` + `C`, `Ctrl` + `X` and `Ctrl` + `V` copy, cut and paste in apps. What you copied stays after you close the app it came from.
- In a terminal `Ctrl` + `C` stops the running program, so copy and paste are `Ctrl` + `Shift` + `C` and `Ctrl` + `Shift` + `V` there.
- `Super` + `V` (or `Super` + `Ctrl` + `V`) opens the clipboard history, as `Win` + `V` does on Windows: everything you copied since you signed in, text, pictures and files. Type to search, and press `Enter` or click an entry to paste it where your cursor is.
- In the history, `Ctrl` + `P` pins an entry, `Delete` removes it and `Shift` + `Delete` clears everything that is not pinned.
- The same list is in the bar: point at the arrow beside the tray and click the clipboard icon.

The history is kept in memory and is empty again after a restart or after you sign out. A pinned entry stays until you unpin or delete it. What a password manager copies is never put in the history. To stop recording altogether, turn off "Keep a history" in the bar's clipboard panel.

## Reminders

`Super` + `Ctrl` + `R` sets a reminder: the number of minutes and, if you like, a message. When it is due, a notification shows the message until you close it. **Snooze 5 min** on it brings it back in 5 minutes. The same card lists the reminders that are waiting, a snoozed one among them, each with **Cancel reminder**.

## Install and remove apps

**Quick install** (menu › Packages › Quick install) lists about 730 apps, fonts and optional features by category. In a category the apps sit under headings that say what they are for, such as Coding agents or Read and write email. Select what you want and press Install; installed apps show as installed, and you remove them the same way.

![The Quick install window: the categories on the left with how many apps each has, a search box, and the apps as rows with Install, or Installed and Open](screenshots/quick-install.png)

- Apps from the signed repositories install in the window, with progress for each.
- An app is installed for everyone who uses the computer. Some also need each person set up: a group (Docker, Wireshark, GameMode), ID ranges for containers (Podman), or a background service of your own (Syncthing). Whoever installs the app is set up with it. Anyone else sees **Set up for me** on the installed app; an administrator's password approves it, and a standard user picks the administrator in the password prompt. A new group works from your next sign-in, and the app's details say so until then.
- Docker's and Virtual Machine Manager's groups give full control of the computer without a password. Anyone who installs one of these apps, administrators included, is told so before the install starts, and the password prompt says it again to the administrator who approves. That prompt asks every time: one approval installs the app and adds the person to its group. Cancel installs nothing. An app installed without its group shows Set up for me, which says the same and asks the same way.
- Apps from the AUR are built on your computer from a community script. They install in a terminal, where you can read the build files first.
- Optional features, under **System**: Printers & scanners (then Settings › Printers lists and adds printers), and a container engine, Podman or Docker (one of the two; karchy sets Podman up without root, with the `docker` command).
- karchy's own apps, under **karchy**: Containers (a window for your containers, with whichever engine you installed), Virtual machines, Agent screens and the project picker.
  - In Containers, each running container shows its CPU and memory use in the list. **Open shell** on a running container's page opens bash, or sh where the image has no bash, in a terminal. **Volumes** lists each volume with its size and the containers that use it; an unused one can be removed.

For anything not in the list, use menu › Packages › **Install package**, which searches every package in the repositories and the AUR. **Remove package** lists what you installed.

In a terminal, `pacman` and `paru` work as on any Arch system.

## Update

Open the Updates window (menu › Updates, or the bar's update icon) and press **Install**, or run `karchy update` in a terminal.

1. karchy first shows what would change: each package with its old and new version, the download size, whether a restart is needed, and Arch's news since your last update.
2. Nothing is installed until you agree. Install in the Updates window is that agreement: on a list more than a minute old it checks again first, and a list that changed stays in the window for you to read before you press Install again. The terminal then asks for your password and goes on. Mirrors publish all day, and Arch keeps only the newest version of each package, so a package published after the check comes with the update too; the terminal names it before it installs.
3. One pass updates karchy, the system packages and your AUR packages, after taking a restore point you can go back to. The Updates window shows how it is going, and at the end how it went.

When an update needs a restart, it asks at the end whether to restart now. After an NVIDIA driver update it adds a warning above that question: until the restart, apps you open run without the graphics card.

While an update or an install from Quick install runs, Restart, Shut down, Sign out, Sleep and Hibernate ask first: when it's done, now anyway, or cancel.

While an app keeps the computer awake (T3 Code does while its agents work), Sleep and Hibernate name it and ask first: **Sleep anyway** pauses its work until the computer wakes.

karchy says so when its own updates stop reaching the computer, so a computer left alone never falls behind unnoticed. Each is a notification once and a note in the Updates window until it ends:

- **"karchy's updates have stopped arriving"**: your channel has published nothing for 14 days. Updates from Arch keep arriving; karchy's own resume once the channel publishes again. **Open build status** shows karchy's builds on GitHub.
- **"Hyprland's update is held back"**: the update has kept Hyprland back for 3 days or more, because karchy's window titlebars don't support the new Hyprland series. It names the packages and since when. Everything else keeps updating, and the first update after karchy's titlebars support the new series takes Hyprland too; there is nothing to do on the computer.

The Updates window keeps an **Update history**: each past update with its date, its packages and the karchy release before and after. If an update breaks something, open that update there and press **Go back…** while its restore point is still kept: it restarts the computer and tells you which restore point to start. If the restore point is gone, the update says why. The steps are in [An update broke the system](recovery.md#an-update-broke-the-system).

![The Updates window: "Everything is up to date", and under it the update history with the newest update opened: the snapshot from before it, Go back…, and each package with its old and new version](screenshots/updates.png)

### Release channels

karchy's own packages come from one channel. The rest of the system is the same on every channel.

| Channel | What you get |
| --- | --- |
| stable | Releases: nightly, once it has gone a week without a change |
| nightly | Every change, once its automatic checks pass |

Change the channel in the Updates window, or with `karchy channel set <stable|nightly>`. `karchy channel` shows the current one. Moving from nightly to stable installs stable's versions, even though they are older.

## Look and themes

- **Settings › Appearance › Theme** switches the theme. One switch recolors the desktop, terminals, GTK and Qt apps, VS Code, btop, the browser and the shell prompt.
- **Settings › Appearance › Install a theme** takes the git address of an Omarchy or karchy theme (`https://github.com/someone/omarchy-name-theme`), downloads it and applies it. It shows in the theme picker from then on. A theme from a repository brings its colors and pictures; its Lua, terminal configs and other files that would run code are ignored.
- **Settings › Fonts** sets the interface font, the monospace font and the text size.

In a terminal: `karchy theme list`, `karchy theme set "<name>"` and `karchy theme install <git address>`.

## Change the keys

**Settings › Keybindings** (`Super` + `K`) lists every binding with its keys and where it comes from. You can search by name or by pressing keys, change, add, remove and reset a binding. It warns before two actions get the same keys.

## Keyboard layouts

**Settings › Input › Layouts** lists your keyboard layouts in order. Add one by its name ("German", "English (US, intl., with dead keys)"), move it up or down, or remove it. The first is the default: each sign-in and the lock screen start in it. With two layouts or more, `Left Alt` + `Left Shift` goes to the next one when you let go of both keys, as on Windows, so `Alt` + `Shift` + `Tab` still goes back through the windows; **Switch layouts** on the same page picks another key or none. The bar shows the layout in use while you have more than one; a click on it goes to the next.

Shortcuts work in every layout. They are read in the first layout, so one that can't type Latin letters (Russian, Greek, Arabic) never goes first: English (US) stays in front of it.

## Display language

karchy is in English. Its text is kept in catalogs (`default/i18n/en/`) so that a language package, `karchy-lang-<code>`, can translate it; **Settings › Language & region › Display language** lists English and any language package installed or in the package repositories, and karchy's repository has English alone.

## Your own config files

karchy's defaults are in `/usr/share/karchy`, and updates replace them. Your changes go in your home folder, which updates never rewrite:

- `~/.config/hypr/` for Hyprland: windows, monitors, and your own keys in `bindings.lua`
- `~/.config/karchy/shell.json` for the shell: the bar's layout, panels and their options
- `~/.config/karchy/keyboard-layouts` for your keyboard layouts, which **Settings › Input** writes: `XKBLAYOUT=us,de` and `XKBVARIANT=,nodeadkeys`, one per layout in the same order. While it doesn't exist the desktop uses the layout chosen at install (`/etc/vconsole.conf`). The sign-in screen and the console keep the install's layout
- `~/.config/uwsm/env.d/` for environment variables: a file with a line such as `export DOTNET_CLI_TELEMETRY_OPTOUT=true` sets it for all your apps from the next sign-in

Where a Settings page has a file of yours behind it, the page links the file, and your file wins over the window. Write only what you want to differ from the defaults, so the rest keeps following them.

## More than one person

The installer makes one account, an administrator. Add the others in **Settings › Users**. Each person gets a home folder nobody else can open. The same page changes a name or role, resets a password and removes an account. Removing an account deletes its home folder for good, so copy what should be kept first.

What you see when the computer starts:

| Install | One person | More than one |
| --- | --- | --- |
| Encrypted | The disk password, then the desktop. "Sign in automatically" on the Users page can turn that off | The disk password, then the sign-in screen, where each person signs in |
| Not encrypted | The sign-in screen | The sign-in screen |

On an encrypted install, everyone who starts the computer has to know the disk password, which is the first person's install password. When you add a second person, change your own sign-in password in **Settings › Security**, so that it differs from the disk password. **Settings › Security › Drive password** changes the disk password itself.

Each person's saved passwords stay their own. If someone forgets a password, see [Someone can't sign in](recovery.md#someone-cant-sign-in).

## Networks you trust

karchy treats a network as untrusted until you mark it as trusted in **Settings › Network**.

- The firewall refuses incoming connections on every network.
- On an untrusted network, DNS goes to Quad9 over an encrypted connection, and file sharing with LocalSend stays closed.
- On a trusted network, such as your home, LocalSend's port opens so nearby devices can send you files. So do the ports of KDE Connect, Jellyfin and Plex when you install them from Quick install, so a phone can link and a TV can play from your media server.

## Snapshots

karchy takes a restore point, a snapshot of the system, before every update and every change Quick install makes. Before a big change of your own, make one in **Settings › Storage › Restore points** with **Create restore point…**, which also lists them, or with `karchy snapshot create "what you are about to change"`; `karchy snapshot list` lists them. The boot menu lists them under **Snapshots** by date and description, and you can start any of them and make it permanent. The newest 5 restore points of updates and of your own are always kept, and up to 10 while the disk has room. Your home folder is not part of a snapshot, so your files stay as they are.

[When karchy does not boot](recovery.md) explains how to use them, and what else to do when something goes wrong.

## Help from an AI agent

karchy installs [Agent Skills](https://agentskills.io) that tell an AI coding agent how this system works, in `~/.agents/skills`. Claude Code, Codex, Gemini CLI and other agents read them from there. Keep your own skills there too, and every agent gets them: for an agent that looks only in its own folder, such as Claude Code's `~/.claude/skills`, karchy makes that folder a link to `~/.agents/skills`, and links each skill into Hermes' folder. A skill you add or remove, and an agent you install, are set up at once. `karchy update` moves what such a folder already held into `~/.agents/skills` and says what it moved. An agent then makes a small change directly and tells you how to undo it, and plans with you and takes a snapshot before a large one.

**Agent screens** (Quick install › karchy) give an agent an invisible screen of its own. It opens an app there, looks at it, clicks its buttons by name and types, and your windows, pointer and keyboard stay yours. Several agents can each have one. A screen closes when the agent is done, or after 30 minutes without use.

- An agent's programs run as you, with your files. A screen keeps agents out of your way; it doesn't protect your files from them.
- A browser opened there is a new one, without your logins.
- An agent can record what an app does, to find flicker or slow loading, and save it as a video for you.
- While a screen is open, the bar has an icon with their number. Click it to see what each has open, for which project and chat, and the time until it closes. Click one to watch it live, with the agent's pointer: you can look, but not click or type there. Closing that window leaves the agent at work, and watching doesn't extend the time. The X closes the screen and everything on it. `karchy agent screen list --all` shows the same in a terminal.

## Commands

Everything in Settings and the menu is also a command.

```sh
karchy                    # lists the command groups
karchy <group> --help     # lists a group
karchy commands           # lists every command with a one-line summary
```

A few answer what is on your screens, for scripts and for agents:

```sh
karchy desktop                              # each monitor's workspaces and their windows
karchy window list                          # every window, with its id
karchy app open firefox --workspace 3       # opens on workspace 3 without going there
karchy capture screenshot --window firefox  # a picture of one window, its path printed
```

`karchy ports` lists the network ports programs listen on, with the project each program runs in and what started it: a T3 Code chat by its title, a container or a system service. `karchy ports 3000` says what uses port 3000, and `karchy ports free` prints one nothing uses.
