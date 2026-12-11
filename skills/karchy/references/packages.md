# Updates, packages and Quick install

Read this before you install, remove or update software, change the release channel, or explain what an update did.

## Where software comes from

- Install software with pacman from the configured repositories: `[karchy]`, `[cachyos]`, Arch and `[omarchy]`.
- pacman takes a package from the first repository in `/etc/pacman.conf` that has its name. Adding a repository is a system-level change; put it after Arch's and CachyOS's, so it can't replace their packages.
- Hyprland is the distribution's: CachyOS's tuned build where CachyOS is configured, otherwise Arch's. karchy's window titlebars (`karchy-hyprland-titlebars`) are compiled on the computer for the Hyprland installed, by a pacman hook, and support the Hyprland versions the package depends on. Do not install `hyprland-git` or another Hyprland outside that range: pacman refuses it, and forcing it turns the titlebars off.
- Use paru for an AUR package only when no configured repository carries the software.
- Do not use `curl | bash` installers, mise, or Flatpak for system software. Do not suggest them as the first choice.
- Never run `pacman -Sy <package>` alone. A refresh without the full upgrade is a partial upgrade. Use `karchy update`, or `pacman -S` against the databases already synced.

## The AUR rules

An AUR package runs a stranger's build script with the user's rights.

- Prefer a package from a signed repository. Check with `pacman -Si <name>` before you look at the AUR.
- Accept an AUR package only when it is well kept: many votes, a current maintainer, not flagged out of date. Quick install applies that rule to its own list (100 or more votes).
- Prefer the `-bin` build when Arch has no package. Build from source only when no `-bin` exists.
- Let the user read paru's review of the build files. Do not pass `--skipreview` or `--noconfirm` to paru for a new AUR package.
- Run paru in a terminal with the user present. `karchy-pkg-install` is the interactive picker: one list, repository packages first, then the AUR, each row marked with its source. Offline it says so and shows no list.

## Updating

`karchy update` (`karchy-update`) is the only update path. It runs these steps:

1. Checks without root and shows the plan: the karchy release change, each package with old and new version, the download size, Arch news since the last update, and whether a restart is needed.
2. Asks once, then asks for the password once. Before asking, it waits for another install that holds pacman's lock and names it.
3. Takes one important restore point, `Before update: …`, then installs keyrings and runs the full `pacman -Syu`. Its own pacman and paru runs skip snap-pac's snapshots. After a transaction that changes Hyprland, the titlebars' hook compiles the plugin for it (about 10 seconds). When the repositories have a Hyprland series that karchy's window titlebars don't support (`pacman -Qi karchy-hyprland-titlebars` lists the range, such as `hyprland>=0.57` and `hyprland<0.58`), the update holds Hyprland, hyprpm and what needs their new versions (`--ignore`, worked out by `karchy-update-hold`) and says "Hyprland stays at 0.57.2 until karchy's window titlebars support Hyprland 0.58.0; the rest is updated." The update after karchy publishes titlebars for that series takes them. Don't force them with a bare `pacman -Syu`: it stops on the titlebars' dependency.
4. Removes core packages karchy has retired, when nothing else needs them.
5. Updates AUR packages with paru.
6. Lists `.pacnew` files and runs karchy's migrations: the computer's as root, then the user's own. It runs them even when there is nothing to install. It restarts the shell only when the shell's files, Quickshell or Qt changed; the karchy windows that were open come back.

From the password on, the update holds a logind block inhibitor for shutdown and sleep ("Installing updates"). A restart, shut down or sleep that does not ignore it is refused, and the power menu asks first. Quick install holds one too ("Installing apps", "Removing apps"). `karchy-system-installing` lists what holds one, and `karchy-system-installing wait` returns when they end.

- `karchy-update --plan` prints the plan as JSON and installs nothing. Use it to answer "what would an update change?".
- `karchy-update --saved-plan` prints the last check's plan (`~/.local/state/karchy/update-plan.json`) while no package has changed since, else nothing. Its `checked` says how old it is; run `--plan` for a current answer.
- `karchy-update -y` skips the question and paru's review. Use it only when the user asks for an unattended update.
- `karchy-update --confirmed <checked>` is the Updates window's Install: no question when the plan is still the one with that `checked` time (`~/.local/state/karchy/update-plan.json`). The window checks again before it runs this when its list is more than a minute old, and shows a changed list instead of installing it. Do not use it yourself; the user agrees in the window. Running `karchy-update --plan` yourself replaces that saved plan, so the window's Install then asks again in the terminal.
- Every run reads the package lists again after the password and installs from them, as `pacman -Syu` must. A package published after the check (or after the window's) is installed too, and the terminal names it under "Published since the check". So when a user sees more packages in the terminal than the window listed, that is the cause.
- `karchy-update --status` prints the run in progress or the last result as JSON (`state`: running, done, failed, cancelled, stopped or none; `stepId` and `step`, the step's id and its English name; `message`, in the person's language, and `messageId`, `migrationsFailed` when a migration failed; `restart`). It reads `$XDG_RUNTIME_DIR/karchy/update.json`. `karchy-update --focus` brings the running update's terminal forward.
- Exit status: 0 done, 130 cancelled (or another update was already running), 1 failed.
- `karchy updates` opens the Updates window, which shows the same plan and follows an update while it runs.
- If the plan lists Arch news, tell the user to read it before the update. Arch announces manual steps there.
- After the update, report `.pacnew` files and tell the user to merge them with `pacdiff -s`. Do not merge them without the user.
- If the summary says a restart is needed, say so. The running kernel's modules are gone after a kernel update. After an NVIDIA driver update the summary also warns that apps opened before the restart run without the graphics card (`karchy-hw-nvidia-stale` exits 0 while that holds: the libraries on disk are not the version of the loaded module).
- `karchy-update-check` only checks. It writes `~/.local/state/karchy/updates.json` for the bar. It announces a new karchy release once and takes the announcement back when that release is installed. It also lists the firmware updates fwupd already knows of (`firmware` in that file, from `karchy-update-firmware-list`; fwupd's own `fwupd-refresh.timer` fetches the metadata, so the check adds no network traffic), which the bar's updates icon and the Updates window show; they are never announced.
- Two more announcements, once each and taken back when they end (D-232). "karchy's updates have stopped arriving": the channel's `release` file (`curl -fsSL "$(sed -n 's/^Server *= *//p' /etc/pacman.d/karchy-server)/release"`) has a `PUBLISHED` time 14 or more days old. Arch's updates still arrive; nothing on the machine needs fixing; point the user at github.com/Nulifyer/karchy/actions. "Hyprland's update is held back": the update has held Hyprland back for 3 days or more. `~/.local/state/karchy/update-hold` records when each held package was first held. Don't lift the hold; it ends by itself once karchy's titlebars support the new series. `karchy-update --plan` carries both: `held.long`, `held.since`, `held.days`, and `quiet` (null, or `channel`, `published`, `days`, `message`). `karchy-update-notices` works them out; it is not for running by hand.

- `karchy-update-history` prints the updates this computer installed as JSON, newest first: when, every package with its old and new version, the karchy release before and after, the restore point from before the update with its date and description, whether it still exists and, when it is gone, why, and `undone` when the system has since gone back to before it. It reads `/var/log/pacman.log`, needs no root and changes nothing. Use it to answer "what did the last update change?". The Updates window shows the same under "Update history" (`karchy updates history` opens there).

An update is a large change that already takes its own restore point. If an update breaks the system, read `snapshots.md`.

## Release channels

`karchy channel` (`karchy-channel`) shows the channel. `karchy channel set <stable|nightly>` changes it: it installs that channel's version of every karchy package, older or newer, runs the migrations as an update does, and reloads the desktop.

- nightly gets every change once its checks pass; stable gets nightly once nightly has gone a week without a change.
- The channel covers only karchy's own packages. Arch and CachyOS packages are the same on every channel.
- `/etc/pacman.d/karchy-server` names the channel's repository. Do not edit it by hand.
- A channel change installs that channel's version of every karchy package, also when it is older, then reloads the desktop. Treat it as a large change and get the user's agreement first.
- `karchy version` shows the installed release and channel.

## Installing and removing packages

| Need | Command |
| --- | --- |
| Install named repo packages without questions | `karchy-pkg-add <packages...>` |
| Remove named packages when installed | `karchy-pkg-drop <packages...>` |
| Test whether packages are installed | `karchy-pkg-present <packages...>`, `karchy-pkg-missing <packages...>` |
| Let the user pick packages, from the repositories or the AUR | `karchy-pkg-install [search]` (interactive; repository packages are listed first, AUR rows say so; `--aur` lists only the AUR; words start the list searched for them) |
| Let the user pick packages to remove | `karchy-pkg-remove` (interactive) |

`karchy-pkg-add` and `karchy-pkg-drop` use sudo. Run them in a terminal with the user present. `karchy-pkg-drop` removes with `pacman -Rns`, so it also removes unneeded dependencies and config files.

## Quick install

Quick install is the catalog of apps and karchy features. The catalog is `/usr/share/karchy/default/karchy/quick-install.json`.

- `karchy-quick-install` opens the window. `karchy-quick-install window <search>` opens it with a search, `karchy-quick-install window @<category id>` at a category.
- Each app names its `category`. Most categories also list `groups`, what their apps are for ("Coding agents", "Run models on this computer"), and an app of such a category names one in `group`; the window shows them as headings. List one group with `jq -r '.apps[] | select(.category == "ai" and .group == "agents") | .id' <catalog>`.
- The window opens on Popular: each category's five most popular apps. Under each heading the apps are listed most popular first, and a search weighs how well an app matches with how popular it is. `popularity` is an estimate of the share of Arch computers, in percent, where someone chose the app, from Arch's pkgstats; the window counts a terminal tool's at three tenths. To suggest the usual choice of a kind, sort a group by it: `jq -r '[.apps[] | select(.group == "email")] | sort_by(-.popularity) | .[].name' <catalog>`.
- `kind` says what an app is: `window` (a desktop app), `terminal` (a command or terminal program; the window tags it Terminal) or `system` (drivers, fonts, services: nothing to run). `description` is one line for a person.
- The catalog's `builtIn` lists what karchy already has (Settings pages, Files, Updates, screenshots, the clipboard history), each with the command that opens it (`open`). A search in the window shows those above the apps. When the user asks to install something karchy already does, point them there instead.
- An app's icon is the icon theme's (`icon`: a Papirus name, or `karchy-*` for karchy's own apps, which the karchy package installs) or, when neither has one for it, `/usr/share/karchy/default/karchy/quick-install-icons/<id>.png`.
- Display languages aren't in the catalog file: the window adds a "Display languages" category (id `display-languages`; "Languages" is the programming languages) with one entry per `karchy-lang-<code>` package the repositories have, id `lang-<code>`, and no such category when they have none. `karchy-quick-install status` lists them under `languages`. Installing or removing one runs `karchy-language add|remove <code>` in the terminal; choosing the language is Settings › Language & region or `karchy language <code>`. In a search they come after every app.
- `karchy-quick-install status` prints which catalog apps are installed, as JSON, with who is asking (`you`) and, under `setup`, the installed apps that aren't set up for that person yet.
- An app is installed for everyone on the computer, but its groups (`setup.groups`), Podman's ID ranges and its user services (`setup.userServices`) are each person's. The person who installs the app gets them. For anyone else the window shows "Set up for me" on that app (`karchy-quick-install apply setup <id>...`, run inside the person's desktop session). Groups and ranges need an administrator's password in the shell's dialog; a standard user picks the administrator there. User services are turned on without a password.
- The groups `docker` and `libvirt` amount to root. A standard user who installs Docker or Virtual Machine Manager in the window is warned before the install starts ("Adding Kid to docker gives them full control of this computer. An administrator has to approve it."), and the password dialog says the same to the administrator who approves: that one approval installs the app and adds the person to the group. Cancel in the warning installs nothing. A standard user who didn't install the app gets the group through "Set up for me", with the same warning and dialog. An administrator sees neither warning. Don't work around this with `usermod` or `gpasswd`: tell the user what the group gives and let them decide.
- `karchy-quick-install install <id>` in a terminal uses `sudo`, so it works for an administrator only. A standard user installs in the window, where an administrator approves.
- A new group applies from the person's next sign-in. Until then the app's details say "Sign out and back in to finish". Podman's ID ranges apply at once.
- `karchy-quick-install install <id>` and `remove <id>` work in a terminal for one catalog id. They also apply the entry's declared setup: multilib, the 32-bit graphics driver, services, groups, kernel modules to load and firewall ports.
- An entry that lists several packages is installed as one package, `karchy-app-<id>` (for example `karchy-app-lutris`). It has no files and depends on the entry's packages, so `remove <id>` also removes what came with the app, unless something else needs it or the user installed it by name. `pacman -R` on one of those parts is refused while the app is installed; remove the app instead.
- An entry's `conflicts` are packages the app can't be installed beside. Install refuses while one is installed and names the app it belongs to: Docker is refused beside `podman-docker`, which is part of Podman. Remove that app first.
- An AUR entry builds its AUR packages with paru (the first package, or the ones its `aur` list names: DroidCam and its kernel module `v4l2loopback-dc-dkms`); the rest come with its `karchy-app-<id>` package.
- Such an app counts as installed when `karchy-app-<id>` is installed, or when its first package was installed by hand.
- Prefer a catalog id over raw package names when the catalog has the app. Find the id with `jq '.apps[] | select(.name | test("<name>"; "i")) | .id' <catalog>`.
- Proton-CachyOS (`proton-cachyos`) installs its tool in `/usr/share/steam/compatibilitytools.d`, where Steam finds it at its next start. Installing it, or Steam while it is installed, also makes it the default for the person installing ("Run other titles with" in Steam's Settings › Compatibility): `karchy-steam-proton sync`, which writes `CompatToolMapping` "0" in Steam's `config.vdf`. It replaces Valve's Proton there but keeps another tool the person chose (GE-Proton), and a game set to its own tool keeps it. With Steam open, the setting is written when Steam exits, since Steam rewrites that file on exit. Removing it from Quick install sets Steam back to its own Proton. Anyone else on the computer picks it in Steam's Settings › Compatibility, or runs `karchy-steam-proton sync`.
- karchy features are catalog entries with a `feature` script: `podman` (karchy's Podman setup), `vms` (Virtual machines, with QEMU), `printing` and `input-cjk` (Chinese, Japanese and Korean typing). Install them with `karchy-quick-install install <id>` or the window, not by package name, so that their setup runs.
- Chinese, Japanese and Korean typing (`input-cjk`, package `karchy-input-cjk`) is fcitx5 with Pinyin, Mozc, Hangul and Chewing and the Noto CJK fonts. Alt+` goes to the next input method in the list, the keyboard included (Pinyin, Mozc, Hangul, then the keyboard again): fcitx5's key, not a karchy binding; Ctrl+Space stays the apps'. With one input method left in the list (remove the others in Input Method Settings) Alt+` turns it on and off. karchy's defaults are in `/etc/xdg/fcitx5/config` and `conf/` (`classicui.conf`, the theme; `clipboard.conf` and `unicode.conf`, which keep Ctrl+; and Ctrl+Alt+Shift+U the apps'; Ctrl+Shift+U types a character by its code); a person's own `~/.config/fcitx5/config` replaces them, and fcitx5-configtool (Settings › Input › Input Method Settings…) writes it. Each person's list is `~/.config/fcitx5/profile`: `karchy-input-method prepare` writes it when missing and keeps its first keyboard on the person's first layout, at every fcitx5 start, so change layouts in Settings › Input, not in fcitx5. fcitx5 runs as the user unit `app-org.fcitx.Fcitx5@autostart.service`. GTK and Qt 6 apps type through Wayland's text-input as they are; X11 apps read `XMODIFIERS` (with `QT_IM_MODULE`, from `/usr/share/uwsm/env.d/50-karchy-input-cjk`) when they start, so one opened before the install types CJK once restarted.
- The category `karchy` holds karchy's own apps and add-ons: `containers` (the Containers window, package `karchy-containers-app`, which works with Podman or Docker and installs neither), `vms` and `karchy-project-picker`.
- An app marked `required` cannot be removed.

The window installs repo apps through the root helper `/usr/lib/karchy/app-packages`, which asks for the administrator's password and accepts catalog ids only. A standard account's install of an app with `docker` or `libvirt` goes through `/usr/lib/karchy/app-access-full-control install` instead, whose dialog says it gives full control of the computer. "Set up for me" goes through `/usr/lib/karchy/app-access` (and `/usr/lib/karchy/app-access-full-control grant` for `docker` or `libvirt` on a standard account), which gives the person who asks, and nobody else, what the catalog declares for an installed app. `/usr/lib/karchy/app-access needs` prints what the person running it lacks, as JSON, and needs no root. Do not call the helpers' other verbs directly.

## Core packages, apps and retired packages

- Core packages are the dependencies of `karchy`, `karchy-desktop`, `karchy-settings` and the meta-packages. karchy owns that set. Do not remove a core package, even when the user does not use it. An update can bring it back or break on its absence.
- The apps a fresh install adds (the catalog's `default` entries) belong to the user. Remove them when the user asks. An update never reinstalls them.
- `/usr/share/karchy/default/karchy/retired-packages` lists core packages karchy dropped. `karchy update` removes one only when it is installed as a dependency and nothing needs it. A copy the user installed explicitly stays.
- `karchy-package-retire plan` shows what the next update would remove or keep.
- The update summary names other orphans and leaves them. Remove them only when the user agrees: Settings › Storage › Cleanup recommendations lists them as "Unneeded packages" (`karchy-storage-cleanup`, see `storage.md`).

## Migrations

A migration is a script that changes what pacman cannot: files in the home folder, or files in `/etc` that the package no longer owns. There are two kinds.

- The computer's (`/usr/share/karchy/migrations/machine`) run once per computer, as root, in step 6 of every `karchy update` and after `karchy channel set`. Their marks are in `/var/lib/karchy/migrations/`. A standard user's update cannot run them; an administrator's does.
- Each person's (`/usr/share/karchy/migrations/user`) run as that person at each login (`karchy-migrate.service`) and in their own `karchy update` or `karchy channel set`. Their marks are in `~/.local/state/karchy/migrations/`.
- `karchy-migrate status` lists each migration as done or pending; the computer's are shown as `machine/<name>`.
- A failed migration does not stop the update. Its output is in `<marks>/<name>.log`; the computer's logs need root to read. The next update runs it again, and a person's also runs at the next login.
- Do not mark a migration done by hand, and do not run `karchy-migrate baseline` on an installed system. It marks every migration done without running it.

## Mirrors and firmware

- A mirror in the middle of a sync can fail an update with `failed retrieving file '<package>.sig' from <mirror>`: pacman asks for a signature only where the package came from. `karchy update` gets round it by itself (it repeats the step with that mirror last, in a copy of the mirror lists; `/etc` stays as it is). For a bare `pacman` that fails this way: `sudo pacman -Syu 2>&1 | tee /tmp/out`, then `conf=$(karchy-mirrors-demote --config </tmp/out)` and `sudo pacman --config "$conf" -Syu`. Or wait an hour and try again.
- `karchy-mirrors.timer` ranks Arch mirrors each week (`karchy-mirrors-rank`, as root). The old list stays as `/etc/pacman.d/mirrorlist.karchy-backup`. If downloads fail after a ranking, restore that file.
- `karchy-update-firmware` updates device firmware with fwupd (the Updates window's Firmware part runs it; `karchy updates firmware` opens there). It fetches fwupd's metadata, then asks about each update: Update (fwupd shows the release notes and asks once more), Not now, or Skip this version. It uses sudo and can require a restart, which it asks about once at the end. Treat it as a large change: get the user's agreement and keep a laptop on AC power. On a Framework Laptop 13 AMD, advise skipping BIOS 3.20: owners have reported boards that no longer start after it (Framework community thread 84031).
- A skipped version is a line `<device id> <version>` in `~/.local/state/karchy/firmware-skipped`, per person. The bar and the Updates window stop showing it until a newer version arrives; `karchy-update-firmware` still offers it, marked as skipped before. Delete the line to have it shown again. `karchy-update-firmware-list [--all]` prints what fwupd offers as JSON without root or network (`--all` keeps skipped versions); `karchy-update-check --firmware` reads it again into `updates.json`.
