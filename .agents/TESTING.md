# Testing and evidence

## Evidence standard

- A milestone closes only on a fresh install in the target environment, with the evidence saved under `docs/evidence/<milestone>/`: the install log, screenshots, and a filled checklist with the date and karchy commit.
- Static checks (shellcheck, `bash -n`, `hyprctl configerrors`) show that files parse. They don't show that a feature works.
- Results from the VM don't cover NVIDIA, fingerprint, suspend or docking. Phases 4 and 5 test those on hardware.
- A checklist item passes only when it was observed in that run. Items that are untested or skipped stay unticked, with a reason.

## Milestone 1 checklist (VM boots to a working desktop)

Environment: QEMU/KVM on this host, UEFI (OVMF), virtio-gpu with 3D (virgl), and a virtual disk of at least 40 GiB.

- [ ] From the stock Arch ISO, the karchy installer form runs an unattended install with no other manual steps.
- [ ] After reboot: the LUKS text prompt, then greetd auto-login, then Hyprland with the Omarchy shell bar.
- [ ] Super+Return opens foot, Super+E opens Files, Super+Space opens the menu, and Alt+F4 closes a window.
- [ ] Super+L locks and unlocking works; Super+Escape opens the power menu.
- [ ] Print and Super+Shift+S take screenshots.
- [ ] A notification and a polkit password prompt both appear.
- [ ] A theme switch changes the shell, Hyprland and foot.
- [ ] After a change in the checkout and a rebuild, `karchy update` installs only the changed karchy packages and the session picks up the change.
- [ ] Only the chosen packages are installed: `pacman -Qqe` is `install/packages/base.txt` plus microcode and `karchy-desktop` (and the detected metas).

## Fast checks

```text
shellcheck tools/vm          # extend to install/ and karchy's own bin/ as they land
tests/installer-network.sh         # the installer's Wi-Fi list from scan text, the network kept from a wpa_supplicant join, and that the network is asked for before the keyring
tests/limine-font-scale.sh         # limine-brand's boot-menu font size from made-up EDIDs (D-271): 2x2 on a connected eDP panel of 150 ppi or more below 2560x1440, Limine's own size for monitors, wide panels, and sizes that are missing or only an aspect ratio
tests/installer-disks.sh          # the installer's disks from a made-up lsblk (D-272): picker rows (model, decimal size, contents; media, zram and read-only left out), titles, the other internal disks, kept volumes, the disk plan and the name rules
tools/quick-install-search-check   # the Quick install window's search ranking and its headings (a category's groups), against the real list, and its sentence about the last install; `bun tools/quick-install-search-check` where node won't start
tools/quick-install-icons --check   # every Quick install entry has a Papirus icon (checked against Papirus where it is installed) or a kept 128 px picture with its source row (D-238); without --check it fetches the sources and makes the pictures
tools/karchy-glyph-font --check     # no installed Nerd Font uses karchy's codepoints (the mark, karchy Icons; D-125, D-241); without --check it rebuilds both fonts from docs/logo.svg and system/icons/symbolic (needs python-fonttools)
tools/catalog-popularity --check    # every entry has a popularity; without --check it fetches pkgstats and writes them (D-237)
tests/popularity-ci.sh               # the two-weekly refresh commits popularity alone, after the checks, or opens its issue (D-338)
bun tests/quick-install-model.js "$PWD"   # Quick install's bar under the list while a run is on: the apps it is for, and the password prompt named only until it is answered (A-9)
tests/app-access.sh                # on a karchy machine or test VM, as a user and as root: what the per-person setup helper (D-204) turns away (bad ids, names that aren't people, not root), that `needs` answers with JSON, and that the full-control variable gives nothing without root, to `grant` or to an install; the full-control program's `install` is judged as app-packages judges
tests/trusted-networks.sh          # karchy-trusted-networks against stand-in nmcli, ip and ping: a network whose router doesn't answer is listed with no router address and the command goes on
tests/bluetooth-device.sh          # karchy-bluetooth-device connect against a stand-in bluetoothctl: a connect doesn't trust the device again; a failed connect exits 2 with one sentence
bun tests/audio-streams.js "$PWD"  # Sound › Apps and the audio panel: one row per app, level and Mute reach all its streams, same-named apps told apart; a device's level (its loudest channel) and balance (D-283)
tests/audio-volume.sh              # karchy-audio-output-volume against a stand-in pactl: steps keep the balance, the OSD shows the loudest channel, the top at 100% or 150% and the OSD's bar with it (D-283, D-284), and the shell's own key step
bun tests/settings-search.js "$PWD"   # Settings' search index (D-254): every row a page shows is indexed and every indexed label is on its page; what people type finds the setting; hardware rows only where they show
tests/settings-input.sh            # karchy-settings-input: the layout list (add, remove, move, the non-Latin guard, the switch key) matches what keyboard.lua hands Hyprland
tests/airplane.sh                  # karchy-airplane: on records the radios that were on, off brings back only those, the key's path, no radios
tests/settings-startup.sh          # karchy-settings-startup: the autostart list, off as a Hidden=true copy, Add and Remove, what is left out
tests/settings-printers.sh         # karchy-settings-printers against stand-in CUPS commands: no CUPS, the list, add by address, a duplicate, remove, default, a cancelled password (130)
tests/disk-space.sh                # karchy-disk-space: the two levels, worse-only notices, leaving a level, the state file
tests/welcome.sh                   # the welcome's marker, command, app and window rule; no firstRun strings
tests/secureboot.sh                # karchy-secureboot against stand-in EFI variables, sudo, sbctl, pacman and limine-update: every status word, both cancels (130), a failure before enrollment, a working and a failed enroll
tests/theme-install.sh             # karchy-theme-install --batch against local repositories and a stand-in server: asks nothing, refuses a non-theme, an installed and a shipped theme; in CI
tests/settings-ssh.sh              # karchy-settings-ssh key delete in a temporary HOME with its own agent: only a listed key, a link not its target, the signing flag; in CI
tests/containers-command.sh        # karchy-containers volumes, stats, shell and remove-volume against a fake Podman and a fake Docker
bun tests/containers-model.js "$PWD"   # the Containers window's figures and volume lines
tests/hw-nvidia-stale.sh           # karchy-hw-nvidia-stale from stand-in files: the loaded NVIDIA module against the libraries on disk; in CI
tests/reminder.sh                  # karchy-reminder against stand-in systemd-run, systemctl and busctl: a reminder, its Snooze 5 min, a quiet snooze, one Snooze pressed twice, list and cancel; in CI
python3 tests/steam-proton.py      # karchy-steam-proton in a temporary HOME: Proton-CachyOS made Steam's default before Steam's first start, over Valve's Proton but not over another tool the person chose, waited for while Steam runs, dropped after its removal; in CI
KARCHY_PATH=$PWD bin/karchy commands --check   # every command has its metadata and file; in CI
tools/style-check            # the shell's look comes from its tokens (D-305): outside Commons/ and Ui/ no Style.space(), no gap, font size or radius as a number, no gap as a multiple of a step that is a step itself (`lg * 2` is `lg2`, D-331), no hex colour, and no Util.alpha() with a number outside Commons/; `--count` prints how many of each. On every push
tools/i18n-check             # interface text goes through the catalogs (D-342): no new English in a QML display property or a command's notification or prompt (the 992 of 2026-12-04 are tools/i18n-check.baseline, which only shrinks), every key read is in en/*.json and every key there is read, en/menu.json mirrors the menu, language catalogs match English's keys and placeholders; `--list` prints every literal. On every push
tests/i18n-check.sh               # the check's rules on made-up trees, then the repository; karchy-i18n without KARCHY_PATH. On every push
tests/languages.sh                # a language as its own package (D-343) with the test-only French of tests/languages/: the split builds nothing without a folder and karchy-lang-fr with one (makepkg where installed), installed into a made-up root it lists, switches, compiles its locale, sets LANG and (with Quickshell) draws Settings › Date & time in French; removed, English for whoever had it. On every push (without makepkg and Quickshell)
tools/busy-check             # busy is shown the one way (D-181): no turning or endless animation outside Ui/Spinner, no busy pointer, no loading glyph, `enabled` and `text` not bound to the run a control is busy for, a loading EmptyState with `busy`. On every push
python3 tests/keybindings.py       # karchy-settings-keybindings: keys, layers, rules, the generated Lua; with lua installed, karchy's real Lua layer under a stand-in Hyprland; the migration that moved Next and Previous workspace off Super+Tab (D-316)
bun tests/keybindings-model.js "$PWD"   # Settings › Keybindings: key capture, search, filters, grouping
lua tests/window-stacking.lua      # which window is in front, where Alt+Tab goes and what it tells the switcher, and the halves of a floating workspace (D-159, D-165): the real stacking.lua, window-switch.lua, snap.lua and workspace-modes.lua under a stand-in Hyprland that keeps the stacking order, the focus history and each window's place and size
bun tests/window-switcher.js "$PWD"   # the Alt+Tab switcher's reading of those events: the target, minimized windows, somebody else's event, the rows of tiles
bun tests/overview-model.js "$PWD"   # the workspace overview (D-315): a workspace's windows and their order, the strip, the search, the layout of the pictures, the keys and arrows, a drop, going to a minimized window, the miniatures
bun tests/scroll-model.js "$PWD"      # touchpad and wheel scrolling (D-215): the distance of a swipe and a notch, the lift-off speed and the glide, and that every scroll view in shell/ has a WheelScroll
bun tests/menu-search.js "$PWD"    # the menu: the root rows, every search alias finds its Settings page, what loose typing no longer finds (D-136), en/menu.json agrees
bun tests/notifications-panel.js "$PWD"   # the notifications panel: sections, groups, the names apps are listed under
bun tests/polkit-model.js "$PWD"   # the password prompt: what it says it is for, whose password, the order of several requests (D-193)
bun tests/updates-model.js "$PWD"   # the Updates window's reading of a running or finished update (D-194): what it says, its action, how long a result stays; and of the update history (D-199): dates, the release change, the rows, when Go back is offered and what it says
tests/screenshot-notification.sh   # the "Screenshot saved" notification: Edit first, so a click edits, and the editor on the focused display (D-251); the rest of an app's arguments pass through
tests/system-signed-in.sh          # who else is signed in, from stand-in logind sessions, and karchy-system's question before restart, shut down or sleep, alone and with an install's (D-201)
tests/theme-browser-policy.sh      # a standard user's theme change leaves the browsers' machine-wide colour alone, an administrator's writes it (D-201)
tests/system-installing.sh         # what counts as an install in progress for the power menu and karchy update (D-194), against stand-in logind inhibitors
tests/format.sh                    # how a size and a date are written (D-197): shell/Commons/Format.js and karchy-format-size give the same text, decimal for files and disks, binary for memory, and the short date from a locale's long one, and the regional format's decimal sign (D-287: Format.js given one, karchy-format-size under a German locale it compiles with localedef)
node tests/files-model.js "$PWD"   # Files (shell/plugins/files): the address bar's parts, pins as GTK bookmarks, the counts and dates, what a drop does, what an empty list and a search say, what opening a file does (run, launch, blocked, open), the app rows of its menu, and Properties' permissions
tests/files-process.sh              # Files in its own process (D-211): which process karchy-shell's targets reach (a stand-in qs), the manifest's process, the registry rule, files.qml's imports and app id, and the user unit (crash handler off, restart, the folders kept after a crash, enabled with the session, systemd-analyze verify)
tests/files-native.sh               # Karchy.Files (native/files) on real files, headless (builds the module first if needed): rename, New folder and file, lookups, Properties and chmod answered from background threads; Undo after a merged copy; copies into themselves refused; same-named files in the Trash; Empty Trash with orphans; search in a linked folder; FilePicker (D-207) over a private session bus, a caller that leaves taking its pick with it; archives (D-208): extract here and Extract All with names taken, a password, a climbing entry, a damaged archive, and Compress to ZIP; and karchy-file-chooser (D-209): real GtkFileChooserDialogs against a stand-in FilePicker, drawn by GTK's broadway backend (gtk_dialog_run and async, open, save with and without the app's own overwrite question, a folder, several files, cancel, filters, choices, an extra widget's check button and combos, an app's own and a stock accept button, a subclass, GtkFileChooserButton, GtkFileChooserNative without the portal, shown again, destroyed during the pick, and GTK's dialog when Files isn't there or leaves)
dbus-run-session -- python3 tests/files-portal.py "$PWD"   # karchy-files-portal (D-207) against a stand-in shell and GTK backend: the options it passes, the answer it builds, a cancel, Close, and GTK's backend when the shell isn't running
bun tests/prompts-model.js "$PWD"  # the prompt service's logic (D-245): what a request line means, the one primary button, where the keyboard starts and goes, Alt and a letter, the answer lines
tests/prompts-gtk3.sh               # karchy-message-dialog (D-245): real GtkMessageDialogs on broadway against a stand-in prompt socket: Electron's shape with its check box through gtk_dialog_run, async, Escape, shown again, stock buttons, markup, destructive, the app destroying it, and GTK's dialog for an entry, a service that goes away and none at all
tests/prompts-shell.sh              # the whole chain (D-245): a GTK dialog, the module, the shell's real prompt service drawn offscreen by tools/shell-render, and keys pressed in its window: Enter, Tab and Space, the check box and Escape; about 45 s
tests/prompts-prompter.sh           # karchy-prompter (D-246) on a private bus between gcr's client and a stand-in prompt socket: the password and choice through gcr's secret exchange, a second password on the same connection marked wrong, close, cancel, a new password, a confirmation, no shell; and oo7-daemon's own prompt making a keyring
tests/prompts-pinentry.sh           # karchy-pinentry (D-246): the Assuan conversation (GETPIN, asked again after SETERROR on one connection, SETREPEAT, cancel, CONFIRM's three buttons, MESSAGE, escapes), gpg signing through gpg-agent with the passphrase from the card, and the usual pinentry without the shell
tests/account-picture.sh            # an account picture (D-290) shows in a window that draws it after another already has, as the lock after Settings › Users (Qt then sends no imageLoaded); two of them drawn offscreen by tools/shell-render
tools/shell-render --payload '{"kind":"password","text":"Unlock the Login keyring"}' ../tools/shell-render.d/PasswordGallery.qml card:0x0   # the password card (its overlay needs a compositor)
bun tests/storage-model.js "$PWD"  # Settings › Storage: sizes, the live figures, the overview's tiles, the stack and subvolume rows, and the cleanup rows (D-199): defaults, the total, the arguments, the question, how a clean went
node tests/about-model.js "$PWD"   # Settings › About and karchy's fastfetch config are one list (D-212): the config's groups, rows, order, labels and icons against the icon map, and the page's reading of `karchy-about rows` on a made-up laptop and desktop, a second monitor, a row with no value, what Copy gives
tests/about.sh                     # karchy-about's own rows against made-up /sys, /proc and release files: memory, storage, battery health and cycles (none on a desktop), the release and channel, the release notes' address, the theme's name
tests/logo-colors.sh               # the logo's two colours in a terminal (D-213): logo.txt and logo-mark.txt mark every line with $1 and $2, and karchy-show-logo, the boot screen (on a pty from script), the installer's header, fastfetch and karchy-launch-about turn the markers into the accent and the text colour and leave them out of the width
bun tests/clipboard-history.js "$PWD"   # the clipboard history's rules (D-167): one entry per copy, pins, the limits, which files go, the picker's and the panel's rows
tests/clipboard-capture.sh         # what a copy becomes (shell/plugins/clipboard/capture.sh) against a stand-in wl-paste: text, image or files, the size limit, a stalled app, and that a password manager's copy is left out
bun tests/network-model.js "$PWD"  # the network panel: the internet through the VPN (never "No internet" while it protects), a WireGuard tunnel's health and its words
tests/network-join.sh              # who a joined Wi-Fi network is saved for (D-202): karchy-network-profile join against stand-in nmcli, id and systemctl: an administrator's profile for everyone, a standard user's own with an agent-owned password and the agent started first, exit 3 on a refused password
tests/settings-input.sh            # Settings › Input's command (D-216): what `set touchpadScrollFactor` takes and refuses, what it writes, and that karchy's input.lua with the generated file after it scales the touchpad's factor and the terminals' rules together; the touchpad's own pointer speed as device rules made at the session's start (D-280), tap twice and drag and drag lock (D-281), the wheel's scroll factor (D-282) (a made-up home, Hyprland's `hl` as a Lua table)
tests/settings-displays.sh         # Settings › Displays' command (D-236): the main display (`set … main`, status, the line it writes for Hyprland, forget), `arrange` and what it refuses, the color modes; on the stand-in compositor of tools/shell-render (a made-up home)
node tests/displays-model.js "$PWD"   # Settings › Displays' arrangement (D-236): logical sizes, where a dropped monitor lands (an edge, its ends and middle, never on another), the layout's corner at 0,0, which display is main and the numbers
node tests/main-display.js "$PWD"     # the shell's main display (D-251): the chosen one over Hyprland's first, its stand-in while unplugged (a laptop panel, else the lowest id), the display panel's order, and which OSDs go to it
lua tests/monitor-workspaces.lua   # the main display takes workspaces 1-10 (D-236): the two blocks swap, every window stays on its screen, the bar's state file follows, the session starts on it, a window dropped on a workspace slot by the overview (karchy's real monitor-workspaces.lua under a stand-in `hl`)
tests/settings-power.sh            # Settings › Power (D-160, D-162): karchy-settings-power, karchy-powerprofiles-set, karchy-power-source, karchy-battery-running-low, the screensaver's launcher, the root helper and the charge limit's (D-285: a made-up sysfs battery with and without a start threshold, a mouse's battery, a stand-in `framework_tool` that can fail, the wake hook, and karchy-battery-status' limit) on a made-up laptop and desktop in a user namespace (stand-in UPower, logind, power-profiles-daemon and backlight; the real systemd-analyze; UPower's files read by UPower's own rules). `--machine <dir> laptop|desktop <command>` keeps such a machine to try a command or the page on
tests/auto-timezone.sh             # "Set time zone automatically" (D-219) in a user namespace with a stand-in tzupdate and timedatectl: off by default, on looks up at once as nobody, answers that aren't a time zone are refused, no answer changes nothing and is reported, a choice by hand is refused while on, which network events the dispatcher hook acts on, a dismissed password dialog, off; the Wi-Fi country (D-233) follows the place found without a VPN and stays through one, also when turned on through a VPN, a country set by hand comes first, only a country code reaches iw, off leaves it
tests/regional-format.sh           # each person's regional format and first day of the week (D-287, D-288) in a user namespace with a stand-in locale, locale-gen, pkexec and hyprctl: the formats list and its English names, choosing one there and one to compile, a dismissed dialog, refused names, the session's environment, default, the root helper locale-generate on a made-up locale.gen, region-env.sh, month and day names that follow the language (D-339, with a French language of the test's own: a German format with French names in German order, a saved format kept through a language change and back, an unsaved one following, `karchy-language fr` building the twin; locale-time-names' refusals and --refresh), a size with a decimal comma, and the person's migration of the calendar's old first day
tests/display-dim.sh               # dimming before the screen turns off (D-162): the real karchy-brightness-display dim/undim against a made-up backlight, with the brightness keys, the charger, screen off, wake and a failing write in between
tests/keyboard-brightness.sh       # the keyboard backlight for a power source (D-220): the real karchy-brightness-keyboard set/max beside off and restore, and karchy-power-source, against a made-up backlight with 100, 3 and 2 levels
bun tests/idle-times.js "$PWD"     # the idle service's model: times per power source, the screensaver's default and when it starts (D-176), the order of the steps for every combination of times, the times changing under an idle stretch, when the screen dims, the order of dim and undim
bun tests/screensaver.js "$PWD"   # the shell screensaver's logic (D-184): the art's size, the logo files without their colour markers (D-213), one grid for every screen, ttfx's effect list, each effect once before any repeats, reading ttfx's frames cell by cell
tests/vesktop-theme.sh         # the Vesktop (Discord) theme: every theme renders to CSS, and karchy-theme-set-vesktop in a made-up home (no Vesktop, first start, a theme of the user's own, turned off, running, a linked settings file); with a folder of Discord's stylesheets as second argument, the colour map against them
tests/t3code-theme.sh          # the T3 Code theme: every theme renders, and karchy-theme-set-t3code in a made-up home (no T3 Code, first start, a window that has opened, an environment or published theme of the user's own, switched away, a linked or broken settings file); with the t3code-bin app present, the same with the real t3 command
tests/vpn-setup.sh                 # karchy-network-vpn: setup's configuration and refusals, and remove turning the VPN off first for its own profile (stand-in nmcli and karchy-vpn)
tests/network-dns-vpn.sh           # karchy's DNS beside the VPN (D-234) in a user namespace with stand-in nmcli, ip and trust query: encrypted DNS at once where the VPN is needed, trust taken from the VPN's answer, a trusted network, unencrypted settings, Off, a stopped VPN, a pause, a second link; the hook's events
tests/storage-helpers.sh system/storage   # Storage's root side: what the helpers refuse (the cleanup helper and the snapshot lister too, D-199), and how they read bees, SMART and the subvolume list
tests/kept-storage.sh             # who can use kept storage (D-203): what /usr/lib/karchy/kept-storage refuses and judges from a copy of fstab
tests/update-history.sh      # karchy-update-history against a made-up pacman.log (D-199): which transactions are updates, a run of karchy update as one, the release before and after, the snapshot from before each (the run's restore point, D-223), whether it is still there and why it is gone
tests/restore-points.sh      # restore points (D-223) without root: what the root helper accepts, karchy snapshot create's description and password answers, and karchy snapshot list
tests/agent-skills.sh        # karchy-agent-skills in a made-up home (never run the command against a real home to test it), and each skill packaged once
tests/users-settings.sh system/users/users-settings   # Settings › Users' root helper as a user: what it turns away, and, in a user namespace with a made-up /etc, the rules between several people and the greetd file automatic login writes; and account-profile (account pictures, the sign-in screen's layouts) as root in a namespace with a made-up /var/lib
bun tests/greeter-layouts.js "$PWD"   # the sign-in screen's keyboard layouts (shell/greeter/Layouts.js): what it reads from vconsole.conf and a person's layouts file, and the one call it hands its Hyprland
podman run --rm --user 0 -v "$PWD":/repo:ro localhost/karchy-build:<hash> bash /repo/tests/users-accounts.sh   # the same helper making real accounts, as root in a throwaway container (it refuses to run anywhere else)
tests/keyring-login.sh       # the login keyring's root hook (D-142), in a user namespace with a made-up /etc and a made-up oo7-cli: what it refuses, both directions, every interrupted state, the stale key; and the helper's mark and wish for automatic login. One check waits 10 seconds for the hook's time limit
tests/app-packages-rule.sh   # the apps' own packages (D-150): the same rule in the three places that install apps, what the PKGBUILD makes from the catalog, Quick install's status against a made-up pacman, and that the terminal a feature or AUR app goes on in reaches its Done or Failed prompt
tests/containers-split-container.sh <old> [new]   # the karchy-containers split (D-164) with the real pacman in a stock Arch container (podman, about 400 MB): from real Docker, from the old karchy-containers (built into <old> from a commit before D-164) and from nothing, `pacman -Syu --noconfirm` to the new packages; both replace the old one, Podman's parts stay needed, no orphan, the socket and DOCKER_HOST as before, the app removed alone, Docker refused beside Podman
tests/app-packages-container.sh   # the root helper with the real pacman in a stock Arch container (podman, about 150 MB): an app's package in and out with what came along, a part asked for by name, the refusal, an entry that became one package. Needs out/repo-dev from packaging/build
tests/plugin-abi.sh          # the plugin ABI string (D-217): the titlebars' build-time helper (compiles Hyprland's own __hyprland_api_get_client_hash) and the session's reader (default/hypr/plugin-abi.lua) agree on 0.57's format and 0.58's (no "_hlg_"), and on the installed Hyprland's headers when there are any. Needs g++ and lua
tests/titlebars-build.sh     # the titlebars' build on the machine (D-227), with a stand-in pacman and compile: built once and recorded, again only when a watched package changes, a failure keeps the previous plugin only while its ABI string matches and exits 0, a Hyprland outside the range isn't built for, --remove; and the notice's text for each recorded state
tests/titlebars-ci.sh        # packaging/ci/titlebars daily offline (D-227): a made-up checkout with a local origin, stand-in Arch version, try and gh: inside the range a failure is an issue and a failed run; a newer series that builds moves the range in one commit (--commit, --push with checks started, rebased onto a main that moved); one that doesn't opens "needs a change"
packaging/ci/titlebars try   # the titlebars package built and installed with Arch's current Hyprland in a fresh build container: its own hook compiles the plugin (a minute with warm caches)
tests/update-hold.sh         # karchy-update-hold against a pacman stand-in (D-227): a Hyprland past the titlebars' range held with hyprpm, a library whose new soname came with it and what needs it; a library moving under the same Hyprland, another failure, or no titlebars package hold nothing
tests/update-firmware.sh     # firmware updates (D-300) against a stand-in fwupdmgr in fwupd 2.1.10's JSON: the list (none, nothing to do, a failure, newest release, restart), updates.json for the bar keeping the last list when fwupd fails, --firmware, and karchy-update-firmware's Update, Not now, Skip this version, Esc and the restart question
tests/karchy-vm.sh           # karchy vm's settings and QEMU command line with a stand-in QEMU (D-327, D-335): shared folders (names, mount points, read-only, a comma in the path, the guest's credential, the old single share and its migration), one or two screens, 3D through egl-headless, and the units and sockets of a VM folder outside ~/VMs. Needs edk2-ovmf (OVMF_VARS) on the machine
tools/keyring-check          # the same lock change against the real oo7 of today's repositories, in a stock Arch container (podman): a keyring made with a key takes a password and the key back, keeps its secrets, and reads as locked with a wrong secret. On every push and in the daily upkeep
```

## A shell window without a VM

`tools/shell-render` draws one of the shell's windows offscreen (Quickshell with `QT_QPA_PLATFORM=offscreen`, no compositor) at any size, plays keys and clicks in it, and saves a picture and a listing of the visible text for each shot. Use it while working on a window's layout, words or keyboard path; its header lists the options, the stand-in data and what it cannot show.

```text
tools/shell-render --payload '{"section":"power"}' settings wide:0x0 narrow:480x740   # Settings › Power on a made-up laptop, at the window's own size and as a tile
RENDER_MACHINE=desktop tools/shell-render --payload '{"section":"power"}' settings desktop:0x0   # the same page on a desktop
RENDER_UPOWER=charging:45:50 tools/shell-render --payload '{"section":"power"}' settings wide:1100x900   # with a stand-in UPower (its own bus, fake-upower.py): the battery's charge at the top; discharging:62:135, full:100 and holding:80 for the other states
TZ=Europe/Berlin tools/shell-render --home <dir with .config/karchy/region.conf> --payload '{"section":"datetime"}' settings wide:1100x760   # Settings › Date & time with a regional format (format=de_DE.UTF-8); choosing one or a first day writes that home's region.conf only
tools/shell-render --payload '{"section":"about"}' settings wide:1100x700 narrow:400x900   # Settings › About on a made-up Framework Laptop 13 (the stand-in karchy-about; RENDER_MACHINE=desktop has no Battery row). The mark is a box on a host without the karchy Symbols font
tools/shell-render vms closed:480x700 open:480x700:Return chosen:480x700:Down\ Return   # the narrow pane: closed, opened with Enter, the next VM chosen
tools/shell-render --repo <export of main> --out out/before quick-install wide:0x0   # another checkout's window, to compare (magick compare -metric AE)
tools/shell-render --theme nulifyer --payload '{"screen":"greeter","people":3,"layouts":2,"picture":"<png>"}' ../tools/shell-render.d/SignInGallery.qml greeter:1280x800   # the sign-in screen (GreeterView) with made-up people, pictures and layouts; "screen":"lock" with "battery", "charging", "wallpaper" draws the lock screen (its clock and corner row have a shadow the software renderer doesn't draw)
tools/shell-render ../tools/shell-render.d/BusyGallery.qml gallery:0x0   # every shared control idle, busy, busy while disabled by its caller, and disabled (docs/architecture.md › Busy)
tools/shell-render --payload '{"large":true}' ../tools/shell-render.d/BarSizeGallery.qml large:0x0   # the bar's controls at the large bar size (Settings › Appearance › Bar); without the payload, the small one
tools/shell-render --bin <dir with a karchy-update that sleeps> updates busy:0x0:F5\ wait=600   # a busy state: a stand-in command that keeps running, then the key that starts it
```

- Files renders with the checkout's native module: `QML_IMPORT_PATH=native/files/build/qml tools/shell-render plugins/files/Window.qml …` (build it with `tests/files-native.sh` first).
- Each shot prints where the keyboard is, and anything that reaches past the window's edge ("cut") or was cut short ("elided"). `<out>/<name>.txt` is the visible text with its place.
- It is the real QML on Qt's software renderer with stand-in commands: a layout, its words and where the keyboard goes. It is not Hyprland (tiling, rules, the real size of a tile), not the bar or the panels, and not a real machine. Check behaviour in a VM before calling it done.
- Settings › Network, Users, Storage, Sound and About show this host's own data there. Keep those pictures out of anything shared.

## Full checks

```text
tools/vm fetch                       # download + verify (sha256 and Arch keyring signature) the Arch ISO
tools/vm new [--secureboot] [--tpm]  # karchy vm create: 40 GiB, blank UEFI vars (Setup Mode), the checkout as read-only shared folder
tools/vm run --iso [--headless] [--outputs 2]  # karchy vm start (+ open in spicy); checkout shared read-only as 9p tag "share"; 3D where a render node exists
                                     # headless --outputs 2: tools/vm-heads keeps screen 2 on; kill -USR1 $(cat <run dir>/heads.pid) unplugs/replugs it
tools/vm screenshot <file.png>       # karchy vm screenshot (with 3D: through the SPICE socket)
tools/vm type <text> / key <combo>   # drive the VM for unattended checks
tools/vm click [--output 1] <x> <y>  # click at a screenshot pixel (of the second screen with --output 1)
tools/vm exec [--user] <command>     # run in the guest (as root, or in the desktop session) via the guest agent
tools/vm stop [--force]              # clean shutdown; --force pulls the plug (recent guest writes can be lost)
tools/vm snap/restore <name>         # retry installs from a known state
tools/vm repo                        # serve out/repo-<channel> (from packaging/build) to guests at http://10.0.2.2:8090
```

Inside the live ISO: `mount -t 9p -o trans=virtio,version=9p2000.L,ro share /root/karchy` (not under `/mnt`, which the installer mounts over), then `/root/karchy/install/karchy-install --config /root/karchy/tests/vm-install.conf`. Build the packages first with `packaging/build`.

Dev mode in a test VM (D-55), to try shell and command changes without rebuilding packages: the guest's `karchy-vm` package mounts the checkout at `/mnt/karchy` at boot (`tools/vm` shares it there, D-335; a guest with an older package needs `share /mnt/karchy 9p trans=virtio,version=9p2000.L,ro,nofail 0 0` in its fstab, and guests set up before D-327 name the tag `karchy`), so add `KARCHY_PATH=/mnt/karchy` to `/etc/karchy.conf`, reboot, then `karchy-restart-shell` after each change. System files still come from the packages.

## Environment

- Host: CachyOS with KDE Plasma, RTX 5080, 31 GiB RAM. Test VMs are `karchy vm` VMs (D-327) run from the checkout's `bin/karchy-vm`, as transient user units; libvirt is not needed and not installed. `tools/vm` needs qemu-desktop, edk2-ovmf, spice-gtk (spicy, spicy-screenshot), socat, jq, python3, imagemagick, gpg and archlinux-keyring, and swtpm for `--tpm`. `tools/readme-shots` and `tools/theme-previews` still call virsh and need porting before their next run.
- VM files: `${KARCHY_VM_DIR:-~/.local/state/karchy-vm}`, karchy vm's layout; a folder from the libvirt-era tools/vm is taken over at its first use. Override the VM size with `KARCHY_VM_CPUS` and `KARCHY_VM_MEMORY`; `KARCHY_VM_GL=0` turns 3D off.
- Install media: the current stock Arch Linux ISO, from `geo.mirror.pkgbuild.com/iso/latest`.

- The VMs have QEMU's iTCO watchdog (q35's ICH9, action reset). A watchdog left running survives a forced reset: systemd arms it for 10 minutes on the way into a reboot, so a reboot that hangs and is then forced can reset the VM again up to 10 minutes later, in the middle of the next boot. Look for a `WATCHDOG` event on the VM's QMP socket before blaming the guest.

## Known gaps

- The VM cannot test NVIDIA, fingerprint, laptop power or suspend, real docking, or Wi-Fi.
- Wi-Fi's screens can be seen in a VM without a radio (D-169): as root in the guest, `modprobe mac80211_hwsim radios=2`, `nmcli device set wlan1 managed no`, `ip link set wlan1 up`, then `wpa_supplicant -B -i wlan1 -c <file>` with a `network={ ssid="…" mode=2 frequency=2412 key_mgmt=WPA-PSK proto=RSN pairwise=CCMP psk="…" }` block. The network panel lists it on `wlan0` after R (the panel reads the first Wi-Fi device, so the access point goes on the second), asks for its password, refuses a wrong one and associates with the right one; there is no DHCP, so it stops at getting an address. Real radios, range and roaming stay untested.

## Project notes

- Phase 2 extends this checklist to everything in `docs/components.md`, `docs/keybindings.md` and `docs/menu.md`, and adds:
  - Secure Boot in the VM using `OVMF_CODE.secboot.4m.fd`: enroll, boot signed, and boot a snapshot entry.
  - Hardware detection: a VM with no battery and no NVIDIA gets none of the Detected-tier packages.
  - The Settings window: a hand edit overrides a GUI value.
  - A mirror-ranking failure, simulated, keeps the old list.
  - The LocalSend port is open on a trusted network and closed on an untrusted one.

## On the real machines (from the docs audit, D-79)

Things a VM can't show. Write down what happened for each.

Both machines:
- Boot a snapshot from the Limine menu: the desktop comes up (writable overlay), then reboot normally.
- The Limine menu shows Limine's own font doubled both ways (D-182), in karchy's colours, and reads well on the Framework's panel; with Secure Boot set up the menu still comes up.
- `vainfo` and brave://gpu show hardware video decode.
- A data disk: mounted at boot; the 3.6 TB disk comes up without "timed out waiting for device" (`journalctl -b`).
- Secure Boot recovery, before relying on it: what turning Secure Boot off in the firmware does to booting, written down.

Desktop (RTX 5080, Ryzen 7 3700X):
- `pacman -Q linux-cachyos` comes from `cachyos-v3`.
- Firmware: the Updates window's "Check for firmware updates…" lists devices; with Secure Boot on, a BIOS update applies (the signed `fwupdx64.efi.signed` is used).
- Both monitors at their full refresh rate; HDMI color and refresh look right; VRR and 10-bit where the monitors take them.
- Suspend and resume work; Hibernate is not offered. To check NVIDIA issue #1343 once a driver says it's fixed: save everything, then follow the test in .agents/research/docs-audit/nvidia-hibernation.md (resume keeps the session, `boot_id` unchanged, no `nv_pmops_freeze -5`).
- Idle VRAM use (`nvidia-smi`) with the desktop running; only act if it's gigabytes.
- If the CPU's integrated GPU is enabled, Hyprland draws on the NVIDIA card.
- bees soak test (D-83, D-86), after a snapshot and a NAS backup: install with the default (bees on), use the machine normally for a week on linux-cachyos 7.x; `journalctl -k` shows no btrfs warnings or hung tasks, `btrfs scrub` is clean, and `karchy-bees.service` keeps running. Also: hibernate and resume while bees is deduplicating, and `btrfs inspect-internal map-swapfile -r /swap/swapfile` gives the same offset before and after.

Framework 13 AMD (commands and pass criteria for most lines: `.agents/research/pre-laptop/03-framework-readiness.md` §5):
- `pacman -Q linux-cachyos` comes from `cachyos-znver4` (Ryzen 7040).
- First boot: run the command block in `03-framework-readiness.md` §3.3 (failed units, kernel versions, command line, swap and resume offset, sleep states, power profiles); every line matches its comment. Then take a named snapshot.
- Firmware: the Updates window's "Check for firmware updates…" lists devices; decline System Firmware 3.20 (bricked boards reported, see `03-framework-readiness.md`).
- Back up the LUKS header to the NAS (`docs/recovery.md`).
- Wi-Fi on the install media (D-153): on the Framework's MT7922 iwd's join fails after `associated`; the installer should show "Trying another way to join..." and get to the form. Not yet run on the laptop from a built ISO.
- Wi-Fi: the network joined on the install media connects at the first boot without asking (the installer carries it over; a real connect was never tested in a VM). Then connect to another network from the network panel, reboot, and confirm it reconnects. `iw reg get` shows your country and the link is on 5 or 6 GHz.
- Bluetooth: pair headphones and a mouse; check the headset microphone.
- Speakers and internal microphone: `speaker-test -c 2 -t wav -l 1` plays left and right; `arecord -d 5 /tmp/mic.wav && aplay /tmp/mic.wav` plays your voice back.
- Webcam, speakers and microphone in one Brave video call; the two privacy switches cut the picture and the microphone (`sudo framework_tool --privacy`).
- Share a screen and a window in that call.
- Function row: brightness through its range (100 % is brighter than 95 %), keyboard backlight (Fn+Space), volume, media and the airplane key. F9 and F12 do nothing, which is expected.
- Touchpad: tap, two-finger scroll, the 3-finger swipe, palm rejection while typing.
- Display scale: `hyprctl monitors` shows 2 or the scale set in Settings › Displays, text is sharp; Steam or another X11 app has a usable size at that scale.
- Play a 10-minute video in Brave and in mpv on battery: the screensaver, lock and suspend do not start.
- Play music (a player, or a Brave tab with only sound) on battery past the idle suspend time: the screen locks and goes dark but the laptop stays awake; pause it and it suspends (D-110).
- s2idle reaches hardware sleep: on battery, `systemctl suspend`, wait 10 minutes, wake; `cat /sys/power/suspend_stats/last_hw_sleep` is close to 600000000.
- Power profiles: each profile in the power panel changes `energy_performance_preference`; `powerprofilesctl list-actions` shows `amdgpu_panel_power` disabled.
- bees follows the charger: `systemctl is-active karchy-bees` is active on AC, inactive 10 seconds after unplugging, active again when plugged in.
- Plug in a USB stick: a notification appears and Files shows it under Drives; eject it. Plug in a phone: Files shows its storage (MTP).
- External monitor: plug, unplug, mirror, close the lid, undock while asleep.
- Start one app that adds itself to autostart; log out and in: it starts and shows in the tray.
- After the snapshot boot above, make the snapshot permanent with `sudo limine-snapper-restore` (`docs/recovery.md`) and reboot: a package installed after the snapshot is gone and the system boots.
- Realtime audio: `grep 'Max realtime timeout' /proc/$(pgrep -x quickshell)/limits` shows no hard limit of 0.
- Idle power on battery with and without `90-karchy-usb-autosuspend.rules`; write both numbers down.
- Secure Boot, if the install was done without it (`03-framework-readiness.md` §1.3 recommends that for the first week): clear the keys in the firmware, run `karchy secureboot setup`, restart; `sbctl status` shows Secure Boot enabled.
- Lid on battery: suspend, then hibernate after 2 h; lid on AC, unplug, wait 2 h: it hibernates.
- Idle suspend on battery; resume with the Wi-Fi card (MT7922) working, no reboot instead of resume.
- Headphone jack: no buzz or pop at idle (if there is, `snd_hda_intel power_save=0` for Framework).
- Night light: the switch in the display panel visibly warms the screen; the schedule turns it on and off; it comes back after suspend.
- Settings › Power: close the lid on battery and plugged in with each choice; the hibernate delay with a short value; the screen-off, lock and sleep times on each power source.
- Settings › Power by power source (D-160; so far only run against stand-ins): the page shows "On battery" beside "Plugged in" with "(now)" on the right one, and it moves when the charger goes in or out.
  - Power mode: set Power saver on battery and Performance plugged in; pull the charger: within a second or two `powerprofilesctl get` says `power-saver` and `cat /sys/devices/system/cpu/cpu0/cpufreq/energy_performance_preference` changes; plug in: `performance`. Setting the mode of the source not in use leaves `powerprofilesctl get` alone. A mode picked in the bar's power panel shows in Settings and the other way round.
  - Screen brightness: set 40% on battery and 100% plugged in; pull the charger and plug it in: the screen follows each time (`karchy brightness display`), the brightness keys still work, and nothing changes it again until the next plug or unplug, also not suspend or a restart. With "Don't change" the screen stays as it was.
  - Power saver at low battery: with "Automatic Power saver" at "At the low battery warning" and the warning at a level just under the present charge ("Low battery warning" 30%), run on battery until the warning shows: `powerprofilesctl get` says `power-saver`, the page says another mode is running, the battery's own mode is still shown as chosen; plugging in brings the plugged-in mode back, and unplugging above the level the battery's own. Log in on battery under the level: Power saver from the start.
  - Hibernation while plugged in: with "Then hibernate after" 5 minutes (`karchy-settings-power set hibernateAfter 5`) and Plugged in "Not while plugged in", close the lid on the charger for 10 minutes: it wakes from suspend, not from hibernation (`journalctl -b -u systemd-suspend-then-hibernate`); with the same time chosen for plugged in, it hibernates. Set the delay back afterwards.
  - Unplug and plug in quickly several times: the mode and brightness end at the source in use (`karchy-shell battery status`, `journalctl --user -b | grep -i power`).
- The screensaver by power source (D-176; seen in a VM, which is always "plugged in", never on a battery). For the short times: `karchy-settings-power set screensaver.battery 30`, `lock.battery 120`; `journalctl --user -t karchy-shell -f | grep "karchy idle"` over SSH shows each step; put the settings back afterwards with "Back to karchy's defaults".
  - The report: plugged in with "Turn my screen off after" and "Lock my screen after" at Never, Settings › Power shows "Start the screensaver after" Never in the Plugged in column and 2.5 minutes on battery. Hands off for 5 minutes on the charger: nothing happens. Pull the charger, hands off: the screensaver starts 2.5 minutes later.
  - A choice wins: pick 1 minute for Plugged in: it starts after a minute on the charger. Pick Never on battery: it does not start there, and the screen still dims, locks and sleeps.
  - The charger while it runs: on battery let the screensaver start, then plug in (Plugged in at Never) without touching the keys: it ends within a second (`screensaver-end` in the journal) and nothing else happens. The other way: with 1 minute chosen for Plugged in and Never on battery, let it start on the charger and pull the charger: it ends, and the battery's lock comes at its time counted from when the charger was pulled; a key press in between starts that time again.
  - The charger before it starts: on battery (30 s) pull and plug the charger at 15 s without touching the keys: plugged in at Never nothing starts; plugged in at 1 minute it starts a minute after the last key, not 30 s.
  - A screensaver on both sources stays across the charger, and the lock that follows is the new source's, counted from the last key (`idle-cycle-retime` in the journal).
  - A clash: "Start the screensaver after" 10 minutes with "Turn my screen off after" 5 minutes: the line under the group says the screensaver never starts, and it does not.
  - Low battery (D-162) beside the row: at or under the first warning on battery no screensaver starts, whatever the row says.
- Dimmed brightness, keyboard brightness and the screensaver on battery (D-220; so far only run against stand-ins).
  - The page: "Keyboard brightness" is under "Screen brightness" with "Don't change" on both sources, and offers Off, 25%, 50%, 75%, 100% (`karchy-settings-power status` shows `keyboardLevels` 100). "Dimmed screen brightness" is a slider at 10% under "Dim my screen". "Start the screensaver after" is Never on battery and 2.5 minutes plugged in.
  - Keyboard: plugged in, pick Off for On battery: the keys stay as they are. Pull the charger: they go dark. Pick 50% for Plugged in and put the charger in: they light (`brightnessctl -d framework_laptop::kbd_backlight get`). Fn+Space still cycles afterwards and nothing puts the level back until the charger next moves. Picking a level for the source in use changes the keys at once.
  - Keyboard while locked: lock on battery (the keys go dark with the screen), put the charger in, wait, press a key: the keys come back at the Plugged in level, and they stayed dark until then.
  - Keyboard across a shutdown: shut down on battery, start plugged in: the keys are at the Plugged in level after login.
  - Dimmed level: with the short times of the dimming checks below, move the slider to 30%: the screen dims to about 30% of its range, and comes back at exactly the level it had.
  - Screensaver: on battery, hands off: no screensaver, the screen dims, locks and goes dark 5 seconds after the lock. Plugged in it starts at 2.5 minutes; pull the charger while it runs: it ends within a second. `karchy-settings-power set screensaver.battery 150`: it starts on battery too.
- Regional format (D-287, D-288; so far only run in a user namespace with a stand-in locale-gen and pkexec, and drawn offscreen; the same in the integration VM): in Settings › Date & time › Region pick "German (Germany)". No password is asked; `locale -a` lists `de_DE.utf8`, `/etc/locale.gen` has `de_DE.UTF-8 UTF-8` on, and `~/.config/karchy/region.conf` says `format=de_DE.UTF-8`. At once the bar clock, the page's Now and Date rows and the clock panel's calendar follow it: the German order and separators with English names (D-287 (5): "3. December", the bar still "Thursday"), and the calendar starts on Monday. Open a new terminal: `locale` shows LC_TIME, LC_NUMERIC, LC_MONETARY, LC_MEASUREMENT and LC_PAPER as de_DE.UTF-8 and LANG en_US.UTF-8; `date` writes the German order with English names; `printf "%'"'"'.2f\n" 1234.5` writes `1.234,50`. Sign out and in: the same, and Settings › Storage writes sizes with a comma ("25,5 GB"), as does `karchy-format-size 25460000000`. SSH in: `locale` shows the same five. Set First day of week to Sunday: the calendar starts on Sunday at once; click the calendar's "W": back to Monday and the page follows. Pick "English (United States)": the file is gone, a new terminal's LC_TIME is en_US.UTF-8, and the calendar starts on Sunday. The names follow the language (D-339), and karchy ships English only, so on a VM the other-language path is checked by hand only with a made-up language (an `fr` entry with `namesModifier: french` in `/usr/share/karchy/default/i18n/locales.json`, then `karchy-language fr`: `ls /usr/lib/locale` shows `de_DE.utf8@french`, and a new terminal's `date` writes "jeudi 3 décembre" in the German order while `region.conf` still says `format=de_DE.UTF-8`). Before updating a VM that has `weekStartDay` in shell.json (click "W" on the old shell), check that the update moves it to `region.conf` and out of shell.json.
- Low battery and dimming (D-162, D-172; so far only run against stand-ins, a made-up backlight and a UPower without a battery, and the shutdown order in a VM without a backlight). For the short times: `karchy-settings-power set screenOff.battery 60`, `lock.battery 60`, `dim.battery 30`; put them back afterwards with "Back to karchy's defaults".
  - Plugged in by default: Settings › Power shows "Dim my screen" 30 seconds before on battery and Never plugged in; plugged in with `screenOff.ac 60`, hands off: the screen goes off at 60 s without dimming first.
  - Dim, then come back: on battery, hands off for 30 s: the screen dims to about 10% (`karchy brightness display`); move the pointer: it is back at exactly the level it had (`brightnessctl get` before and after). `karchy-shell idle status` shows `dimAfter` and `dimmed`.
  - Dim, then dark: leave it past 60 s: the lock screen appears dim, the screen goes off 5 s later; press a key: the lock screen lights at the old level with no dim flash first. The same with the lock at Never (the idle service turns the screen off). This is the one place the backlight is written while the screen is off.
  - Already dark: set the brightness to 5% and wait: nothing changes at the dim time. A video playing: no dimming.
  - Brightness keys: while dimmed, press brightness up once: the level is the old one plus a step, not 15%. Brightness down: the old one minus a step.
  - Charger: with "Screen brightness" 40% on battery and 100% plugged in, let it dim plugged in and pull the charger without touching the keyboard: it goes to 40%, and stays there after a key press. With both at "Don't change": pulling the charger puts the old level back.
  - Sleep: with `sleep.battery 90`, let it dim, lock and sleep; wake it: not dim. Close the lid while dimmed (without touching the keys first), open it: not dim.
  - No row without a backlight is only checked on the made-up desktop.
  - The reboot case (D-172): set the brightness to 60% (`brightnessctl get` notes the raw level), let it dim, and without touching anything run `sudo systemctl reboot` from another machine over SSH (or `systemctl reboot` typed blind after the dim, which ends the dim first; SSH is the real test). After the boot the screen is at the 60% level from the start, at the greeter too, with no key pressed: `brightnessctl get` equals the level before, `/var/lib/karchy/brightness-dim/` is empty, and `journalctl -b -1 -u 'karchy-backlight-dim@*'` shows its stop before `systemd-backlight@backlight:amdgpu_bl*` saved. The same with `sudo systemctl poweroff`.
  - A level set since stays across a reboot: let it dim, set 30% over SSH with `brightnessctl set 30%`, reboot over SSH: it comes up at 30%.
  - Leftover after a forced reset: let it dim, then hold the power button until it is off. Turn it on: the screen comes up at the level systemd last saved (not the dim one); `/var/lib/karchy/brightness-dim/` is empty once the boot is done. Then, as a check of the boot pass, put a note back by hand: `printf '%s 60000 %s %s\n' amdgpu_bl1 "$(brightnessctl get)" old > /var/lib/karchy/brightness-dim/$UID` (device name and levels as on this machine: the second number is the level now, the first one higher) and reboot: it comes up at the first number. The driver's rounding of the saved level is what this checks; note the `brightnessctl get` before and after.
  - The critical battery while dimmed: "Critical battery action" Shut down and `criticalBattery.level 20` with warnings at 30 and 25, on a battery just above 20%, hands off so it dims: it powers off; on the charger, start it: not dim. Put the settings back.
  - Logout while dimmed: not reachable by hand (a logout needs the keyboard, which undims); `systemctl --user stop graphical-session.target` over SSH while dimmed: the greeter is at the old level.
  - Power source across a shutdown: "Screen brightness" 40% on battery and 100% plugged in. Plugged in, shut down; pull the charger; start: after login the screen is at 40%. Start again on battery without a change: the level is the one it had at shutdown, not set again.
  - Power saver by default: on a fresh profile (no choice made), run down to the first warning: `powerprofilesctl get` says `power-saver`. With "Automatic Power saver" Off it stays.
  - No screensaver when low: at or under the first warning on battery the screensaver does not start at its time (the screen still dims and locks); plugged in at the same charge it does; above the level on battery it does.
  - Critical battery: "Critical battery level" 4% and back to 3%: `/etc/UPower/UPower.conf.d/60-karchy-settings.conf` appears and goes, no password is asked, `systemctl status upower` shows a fresh start each time, and the battery in the bar keeps its reading and its "on battery" state through it, with no new battery warning and no change of power mode or brightness. "Critical battery action" Shut down: `busctl call org.freedesktop.UPower /org/freedesktop/UPower org.freedesktop.UPower GetCriticalAction` says `PowerOff`; back to Hibernate: `Hibernate`. The page refuses "Critical battery at" 5% with the second warning at 5% (it is not in the list), and `karchy-settings-power set criticalBattery.level 5` says why.
  - The level itself, once: with "Low battery warning" 30%, "Second warning" 25% and "Critical battery level" 20% (`karchy-settings-power set battery.low 30`, `battery.critical 25`, `criticalBattery.level 20`) on a battery just above 20%, run on battery: about 20 s after 20% it hibernates and resumes with the session. Put the three back.
- Stay Awake on: the screen stays on past the idle times; off: it locks again. Do Not Disturb on: a chat notification stays off screen.
- Sleep with a share open: open a NAS share in Files, play a file from it in mpv, close the lid on Wi-Fi: it sleeps, and the share opens again after wake. After wake, `ip -4 addr` shows an address.
- Disk warnings: `sudo smartd -q onecheck` with `-M test` appended to the DEVICESCAN line in `/etc/smartd.conf` shows a "Disk warning test" notification per disk.
- Share a whole screen and a single window from a call in Brave; the picker lists both.
- Steam at the panel's scale is neither tiny nor blurry; one Proton game runs, and the screen doesn't lock while it is fullscreen.
- KDE Connect pairs with a phone on the trusted home network and not on an untrusted one.
- Boot a snapshot: the notice names it; "Restore this snapshot" restores it.
- Fingerprint: Settings › Security shows Fingerprint with "Set up…"; after enrolling there the row reads "Set up", the lock screen and polkit prompts take it, sudo asks for the password; Remove puts the password back.
- Settings › Keybindings on the laptop's own keyboard: change a binding, capture a media key (it is saved by keycode) and a Super combination; the key caps match what is printed on the keys.
- A USB4 dock: Ethernet and USB behind it work (bolt).
- Suspend with a VM running.
- Charge limit (D-285; so far only run against a made-up battery and a stand-in `framework_tool`): Settings › Power › Battery shows "Charge limit" 100%. `karchy-settings-power status | jq .chargeLimit` is true and `/usr/lib/karchy/charge-limit status` says `method=framework` (the kernel's charge-control driver does not load on Framework, `03-framework-readiness.md` row 15, so `/sys/class/power_supply/BAT1/charge_control_end_threshold` does not exist). Set 80% on the page with no password prompt: `sudo framework_tool --charge-limit` reports `Maximum 80%`, `/etc/karchy/charge-limit` holds 80, and plugged in above 80% the battery stops charging: the page's top line and the bar's panel say "Plugged in, not charging" and the panel's Charge limit 80%. Reboot (the BIOS puts its own limit back at every boot): `framework_tool --charge-limit` says 80 again after login (`journalctl -b -u karchy-charge-limit` shows the run). Suspend and wake, then hibernate and wake: still 80. Set 100%: `framework_tool` reports 100, the file is gone, and the battery charges to full. With Secure Boot on, the same works (`/dev/cros_ec` exists; port I/O would be refused under lockdown).
- The charge at the top of Settings › Power (D-286): unplugged it reads the same percentage and time left as the bar's power panel, and both move together as the battery drains (no faster than UPower's own updates, about every 30 s to 2 min); plug in: "Charging, … until full" within a few seconds; full or held at the limit: "Fully charged" or "Plugged in, not charging".
- The disk-password splash appears at the panel's own resolution, sharp, with the box in the middle; a wrong password says so; the desktop follows without text in between. With `plymouth.enable=0` the text prompt is readable, and no kernel or boot message prints over it (quiet boot).
- A 2880x1920 panel (13.5-inch, or any screen Plymouth takes for high-resolution; D-173): the disk-password splash and the shutdown splash are sharp and use the large pictures (the mark 192 pixels high), the same as a boot with `plymouth.force-scale=1` added in the Limine editor; with `plymouth.force-scale=2` they are doubled and blurred. `grep DeviceScale /etc/plymouth/plymouthd.conf` shows `DeviceScale=1`.
- Settings › Storage (D-104): the NVMe drive shows health, wear and temperature; the figures at the top of each volume move within seconds while a large file is copied, and `systemctl list-timers` shows no storage timer (D-123); an expansion-card or USB drive mounts, unmounts and ejects from the page.
