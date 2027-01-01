# Menu

The Omarchy menu engine with a karchy tree (D-18). Super+Space opens it, and typing searches apps. Tags: [O] Omarchy entry kept, [New] karchy addition.

**What belongs here** (D-133, D-135; user 2026-11-19): the menu is for what you do now. A row is an action (reload, record, install, shut down), a quick-open link (Keybindings, Updates, Settings) or an app launch. What you set and leave (preferences, enrolment, accounts, passwords) is in the Settings window, and every Settings page is found from the menu's search. A new row that is a preference picker goes to Settings instead.

```
Apps        ›  installed apps
Packages    ›  Quick install · Install package · Remove package · Install web app · Remove web app
Recording   ›  Stop · No audio · Desktop audio · Desktop + microphone · Desktop + microphone + webcam
Keybindings    opens Settings › Keybindings
Updates        opens the Updates window
Settings       opens Settings
Reload      ›  Shell · Hyprland · Audio · Wi-Fi · Bluetooth · Trackpad
Power       ›  Lock · Sleep · Hibernate · Sign out · Restart · Shut down
```

In a submenu the Back button beside its name goes back a level, as Backspace or Left on an empty search line and the mouse's back button do. The cursor is then on the submenu just left.

- **Apps:** search installed desktop apps [O]. The app the cursor is on has an Uninstall button at the end of its row; it and Delete ask before uninstalling. App results carry no "Apps" subtitle. The Virtual Machines and Containers windows are apps here while their feature is installed (D-116), not menu rows. So is Welcome, the welcome of a person's first sign-in opened again (D-253; found by welcome, help, tips, get started, tour, shortcuts).
- **Packages**
  - Quick install: the Quick install window, common apps and karchy's optional features by category, searched like fzf (D-70) [New]
  - Install package: one fzf list over the repositories and the AUR (D-135) [O] + [New]. Each row says its source (the repository's name, or "AUR · built here from a user-submitted script"). Repository packages are listed before AUR ones whatever is typed, a name in both shows the repository's first, and within a source the shortest names lead, so the package named exactly what was typed is on top. The list opens on the repositories at once and the AUR's names are added as they load. Preview: `pacman -Sii`, or paru's info with the AUR's caution; Alt+B shows an AUR package's build script. Tab selects several; repository packages install with pacman and AUR ones with paru (which shows the build files and asks), in one run. `karchy pkg install`; `karchy pkg aur-install` lists the AUR only.
  - Remove package [O]
  - Install web app, Remove web app (once one exists): icons from the site, then Dashboard Icons (D-82) [O] + [New]
- **Recording:** Stop while one runs; No audio, Desktop audio, Desktop + microphone, Desktop + microphone + webcam (only when a webcam is present). Then pick a region, window or monitor [O] + [New]
- **Keybindings:** Settings › Keybindings, the list of every binding and its editor (Super+K; D-134) [New]
- **Updates:** the Updates window (`karchy updates`; D-81) [New]
- **Settings:** opens the karchy Settings window (D-27) [New]
- **Reload:** restart or reload one part of the desktop: Shell, Hyprland, Audio, Wi-Fi, Bluetooth (with an adapter), Trackpad (with a touchpad) [O]
- **Power:** Lock, Sleep, Hibernate (only if available), Sign out, Restart, Shut down; Super+Escape and the power key open it [O]; while the screen is locked the power key doesn't open it, and the lock screen says "Unlock to use the power menu". While an update or install runs, the last five ask first: when it's done, now anyway, or cancel (D-194); while someone else is signed in, Sleep, Hibernate, Restart and Shut down ask first, naming them: "… anyway" or Cancel, in one question with an install's (D-201); while an app keeps the computer awake, Sleep and Hibernate ask first, naming it and its reason: "… anyway" or Cancel (D-388). Sign out, Restart and Shut down then close every window; an app that keeps one open, such as one asking to save, stops them with a question naming it: "… anyway" or Cancel, as Windows does [New]. While Alt is held, Restart reads "Restart into firmware settings" and restarts into the firmware's (UEFI) settings, asking the same questions first; Enter or a click with Alt held runs it. It shows only where a restart can open them (`karchy-system firmware-setup --available`). It is not a row: nothing lists it and no search finds it; Settings › Security has the same restart as a button [New]. In the menu file it is an entry of its own (`system.firmware`) that Restart names with `"alt"`; `altVariant` in `MenuModel.js` decides when it stands in

One card width at every level; the header shows where you are ("Reload"), or "Search…" at the top; sentence case throughout, as in Settings and the windows the rows open, so a thing has one name everywhere (D-197: "Quick install", "Default apps", "Shut down"). The root is eight rows. A list ends in a cut-off row only when it is more than one row over 70% of the screen's height.

## Search

**A result from a submenu reads as its path**: "Power › Restart", "Reload › Hyprland", "Packages › Quick install", "Settings › Security". The menu draws the parent, dimmed, before the label, from the tree; labels inside a submenu are short and never repeat the parent (this replaces D-73's rule that every label reads on its own). The words of the path find the row too: "power restart", "reload hyprland", "settings displays".

**Search-only rows** are found, never listed:

- Theme (the theme picker; also themes) and Background (the wallpaper picker; also wallpaper), marked `"searchOnly": true`. Settings › Appearance has both.
- The children of a row that runs an action: Settings' pages and the Updates window's Firmware part.

| Result | Opens | Found by |
| --- | --- | --- |
| Settings › Network | `karchy settings network` | network, wifi, wi-fi, ethernet, vpn, dns, airplane mode, flight mode |
| Settings › Bluetooth (with an adapter) | `karchy settings bluetooth` | bluetooth, pair, pairing, headset, bt |
| Settings › Printers (with printing installed) | `karchy settings printers` | printer, printers, printing, print, cups |
| Settings › Displays | `karchy settings displays` | displays, monitors, screen, resolution, scale, night light |
| Settings › Sound | `karchy settings sound` | sound, audio, volume, speaker, speakers, microphone, mic, output, input device, headphones |
| Settings › Input | `karchy settings input` | keyboard, mouse, touchpad, trackpad, input, input config |
| Keybindings (the root row) | `karchy settings keybindings` | keybinds, keybindings, shortcuts, keys, hotkeys |
| Settings › Appearance | `karchy settings appearance` | appearance, style, bar style, bar position, bar size, bar background, taskbar, lock screen clock, workspace layout, tiling, floating, looknfeel |
| Settings › Fonts | `karchy settings fonts` | font, fonts, text size, monospace font, interface font, app font, terminal font |
| Settings › Notifications | `karchy settings notifications` | notifications, do not disturb, dnd, silent |
| Settings › Default apps | `karchy settings apps` | default apps, default browser, file associations |
| Settings › Startup apps | `karchy settings startup` | startup, startup apps, autostart, start at login, login items |
| Settings › Power | `karchy settings power` | power, sleep, idle, hibernate |
| Settings › Storage | `karchy settings storage` | disk, storage, space, bees, smart, nas, smb, samba, share, network shares, mount |
| Settings › Date & time | `karchy settings datetime` | timezone, time, clock, date, ntp |
| Settings › Language & region | `karchy settings language` | language, region, locale, regional format, date format, number format, display language, first day of week |
| Settings › Accessibility | `karchy settings accessibility` | accessibility, a11y, magnifier, zoom, high contrast, contrast, cursor size, animations, reduce motion |
| Settings › Users | `karchy settings users` | user, users, account, accounts, add user, sign in, automatic sign-in, login, auto-login |
| Settings › Security | `karchy settings security` | security, fingerprint, fido2, yubikey, security key, password, passwd, change password, drive password, luks, encryption, keyring, saved passwords |
| Settings › SSH & Git | `karchy settings ssh` | ssh, sshd, ssh server, ssh agent, git, github |
| Settings › About | `karchy settings about` | about, version, system info, fastfetch, hyprland config, update, updates, channel |
| Updates › Firmware | `karchy updates firmware` (the Updates window at its Firmware part) | firmware, update firmware, fwupd, bios |

The Settings rows are in the window's own order (`karchy-settings --sections`).

**A Settings page's row is also found by its settings** (D-254): the names and words of the settings Settings' own search finds (`shell/plugins/settings/SearchIndex.json`) count as search terms of the page's row, so "brightness" offers Settings › Displays, "hostname" and "rename" Settings › About, "snapshot" and "cleanup" Settings › Storage, "firewall" Settings › Network, "scroll", "pointer" and "repeat" Settings › Input, "HDR" and "orientation" Settings › Displays, "clipboard" and "screenshot" Keybindings. The result shows the setting the words found as its second line ("Rename this computer"), and opens Settings at that row (`karchy settings about rename-this-computer`). A setting this computer doesn't show (the battery's, the lid's, the touchpad's, by `karchy settings search --hardware`, asked each time the menu opens) adds no words, so "lid" finds nothing on a desktop. These terms rank as aliases do, after the page's own aliases above. "uninstall" is an alias of Packages › Remove package. Opened with words (`{"filter": "…"}` in the summon payload, which Settings' "Search apps and actions" sends when no setting matches), the menu starts with them typed.

Matching (D-136): a word typed is found at the start of a word, never loosely inside one. It matches a row at the start of a word of its name or its path; from two letters on, at the start of a word of an alias (an app's generic name and keywords are its aliases); from three letters on, inside a word of the row's own name ("fox" finds Firefox) or as a whole word of its description. So "b" lists what is named b…, "sc" gives Recording and Settings › Displays (screen, scale), then the pages with a setting called sc… (screenshot, scrolling, screensaver), and not Disks for its keyword "disc", "up" gives Updates and not Disks for "backup", and "the" gives Theme (then pages with a setting whose name has a word "the…") and not Settings › Network for "ethernet". Several words match in any order, each on its own.

Ranking: a root row named exactly what was typed comes first ("power" is the Power menu, then Settings › Power); then a row that names the query as an alias ("reboot" is Power › Restart; "restart" is that row's own name, then the Reload rows); then names that start with it, names with a later word that starts with it, paths, aliases that start with it, and last names that only contain it. A row whose own name matches comes before one matched only by an alias, so "sleep" puts Power › Sleep first and Settings › Power second, and "install package" puts Packages › Install package above the Packages submenu (D-77). "sound" and "bluetooth" give the Settings page, then the Reload row that restarts that part; "audio" is Reload › Audio's own name, with Settings › Sound after it. "update" gives Updates, then Settings › About (which shows the version and the channel, and has the button to the Updates window), then Updates › Firmware. `tests/menu-search.js` checks the tree, every alias above and these orders against the shipped menu.

## Where the rows that left went (D-133, D-135)

| Was in the menu | Now |
| --- | --- |
| Appearance › Theme, Background | found by search ("Theme", "Background"); Settings › Appearance |
| Appearance › Font | Settings › Fonts |
| Appearance › Workspace Layout | Settings › Appearance (`karchy-hyprland-workspace-layout-default`) |
| Packages › Install AUR Package | Packages › Install package, one list with the repositories first |
| Setup › Security (fingerprint, FIDO2) | Settings › Security |
| Setup › Network Shares | Settings › Storage (Keep a share mounted…, Stop keeping) |
| Setup › Set Up Git | Settings › SSH & Git |
| Setup › Keybindings (the viewer) | the Keybindings row: Settings › Keybindings, an editor |
| Setup › Config Files | an "Open config file" link in the header of the matching Settings page (Input: `input.lua`; Keybindings: `bindings.lua`; About: `hyprland.lua`) |
| Update › Update System | the Updates row |
| Update › Update Firmware | the Updates window's Firmware part |
| Update › Restart | the Reload submenu |
| Update › Passwords | Settings › Security |
| Update › Set Timezone, Sync Clock | Settings › Date & time (`karchy menu timezone` still opens the picker by itself) |
| System Info | Settings › About ("Open in a terminal" opens the fastfetch window, `karchy-launch-about`) |

Dropped: Agent, Learn, the Install and Remove app catalogs, toggles, the rest of the Capture submenu (text, QR, color; screenshots stay on Print), Share (LocalSend), bar and window style options, channels, kernel picker, branding, Direct Boot, Reset Computer.
