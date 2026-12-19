# Working on karchy

For people who change karchy: running it from a checkout, checking a change before a push, building its packages and its ISO, and testing an install in a virtual machine. To install or use karchy, see [Installing karchy](installing.md) and [Using karchy](using.md).

Related pages: [Architecture](architecture.md) for how the repository, the packages and the shell fit together, [Packaging](../packaging/README.md) for how the packages are built and published, and [Maintenance](maintenance.md) for what keeps an installed machine current.

## A new clone

Two settings, once per clone:

```sh
git config core.hooksPath .githooks                                    # checks run before each push
git config --add remote.origin.fetch '+refs/tags/repo-*:refs/tags/repo-*'  # repo-nightly and repo-stable follow GitHub
```

`repo-nightly` and `repo-stable` are tags that move to each channel's commit every time it publishes. A plain `git fetch` never moves a tag it already has, so without the second line the history shows them where they were when the clone was made.

## Dev mode

To try changes on one machine without building packages, clone karchy and point `KARCHY_PATH` at it in `/etc/karchy.conf`:

```sh
KARCHY_PATH=/home/you/Projects/karchy
```

The session then runs the shell, Hyprland layer and commands from the checkout after the next sign-in. Anything root runs still uses the packaged copy in `/usr/share/karchy` (D-55).

## The checks before a push

`tools/checks` runs `.github/workflows/checks.yml` on this computer, every job but the VM one, and the pre-push hook runs it on each commit you push (turn the hook on once per clone with `git config core.hooksPath .githooks`). A push goes out only when the checks pass.

Each job runs in a container of what GitHub runs it on, with rootless podman, so a check that passes here passes on GitHub:

- A `runs-on: ubuntu-latest` job runs in an image of GitHub's Ubuntu runner (`tools/checks.d/ubuntu.Containerfile`). The image is Ubuntu's own with the runner's Debian packages, from the list GitHub publishes for each runner image, plus the runner's node and PowerShell, its `runner` user with sudo, and its environment, `CI=true` included. It has nothing the runner lacks, so a test that needs a program only this computer has fails here too. Unprivileged user namespaces are refused until a step turns off AppArmor's restriction, as on the runner.
- A job with `container:` runs in that image, pulled again for each run, as root.
- The steps that prepare a runner (`apt-get install`, `pacman -S`, the pinned shellcheck's download) run as written.
- A container that a job starts itself (`tools/keyring-check`, the agent screens) runs through a podman service on this computer.

The Ubuntu image is made the first time, in about 3 minutes, and again once a week or when its files change. It takes about 3 GB. The images and the packages the steps download are kept in `~/.cache/karchy-checks`, which every checkout and worktree shares.

`tools/checks --list` names each job with its image and steps, and what stays with GitHub (the VM job, and `uses:` steps such as the caches). `tools/checks JOB...` runs only those jobs, and `--commit REV` checks a commit instead of the working tree. A failed step prints its last 60 lines; each job's log is in `out/checks/<job>.log`. What a test skipped is listed after the results under "not checked here".

`tools/runner-check` runs on GitHub every day (the upkeep workflow) and reports when the runner no longer matches the image: another Ubuntu version, a dropped package, a different user, node or PowerShell. `tools/runner-check --refresh` writes the package list again from the newest runner image (`docs/maintenance.md`, item 35).

## Building the packages

`packaging/build` builds the packages from the checkout, uncommitted changes included, into `out/repo-dev`. [Packaging](../packaging/README.md) has the options, the channels and the build container.

## Building the ISO

The karchy ISO is the Arch Linux ISO (archiso's `releng` profile) with the installer on it, so it doesn't fetch the installer first. It still downloads the packages, from the same repositories: `[karchy]` for the channel picked in the form, Arch's, and `[cachyos]` and `[omarchy]`, which the installer adds as it does on the Arch ISO. karchy's signing key is in the live system's keyring from boot.

`packaging/iso/build` copies `releng`, adds `packaging/iso/` (the autostart, a `karchy-install` command, `gum` for the form, the boot menu's name "karchy installer", and the default theme's colours for the BIOS menu; the UEFI menu, systemd-boot, has no colours to set) and the working tree's installer (`install/`, `bin/`, `system/`, `packaging/keyring/`, uncommitted changes included), and writes `out/iso/karchy-<date>-x86_64.iso` with a `.sha256`:

```sh
packaging/iso/build                # as your user; needs podman
```

The build runs in a fresh container of karchy's build environment, removed afterwards (see [Build container](../packaging/README.md#build-container)). mkarchiso runs there without root, in archiso's user-namespace mode, so nothing needs sudo. The first build downloads about 1 GiB of packages; later builds reuse the container's package cache.

To try an ISO in a VM, boot it with `KARCHY_VM_ISO`, and hand it the VM test answers through the repository server:

```sh
packaging/build
cp tests/vm-install.conf out/
tools/vm repo                      # leave running
tools/vm new --name isotest
KARCHY_VM_ISO=out/iso/karchy-….iso tools/vm run --name isotest --iso
# at the boot menu: e, End, then add  karchy.config=http://10.0.2.2:8090/vm-install.conf  and Enter
# when it says karchy is installed: tools/vm stop --name isotest, then run it without --iso
```

## Testing in a VM

Build the packages from the checkout (uncommitted changes included) and serve them to the VM:

```sh
packaging/build                   # builds the packages into out/repo-dev
tools/vm repo                     # leave running: serves out/ at http://10.0.2.2:8090
tools/vm fetch
tools/vm new --name inst
tools/vm run --name inst --iso
# in the VM:
mkdir -p /root/karchy
mount -t 9p -o trans=virtio,version=9p2000.L,ro share /root/karchy
/root/karchy/install/karchy-install --config /root/karchy/tests/vm-install.conf
# then stop the VM and boot it without --iso
```

The test VMs are `karchy vm`'s, the same QEMU/KVM setup as the Virtual machines window's, kept in `~/VMs` with every other VM, so the window and the VMs panel show them and whether they run (D-384). `tools/vm` marks each VM it makes with a `.tools-vm` file and works only on those, so it never replaces, drives or deletes one of your own; a test VM left in `~/.local/state/karchy-vm` by an older `tools/vm` moves to `~/VMs` at its first use. `tools/vm` makes, starts, stops and snapshots them through the checkout's `bin/karchy-vm`, opens their screen in spicy (`--headless` doesn't), shares the checkout read-only as the shared folder `share` (an installed karchy guest mounts it at `/mnt/karchy`), and turns on 3D (virgl) where this machine has a render node (`KARCHY_VM_GL=0` turns it off). `type`, `key`, `click`, `drag` and `exec` go to the VM's QMP and guest agent sockets. To change a test VM's settings, use `bin/karchy-vm set <vm> <key> <value>`, or the window. The same commands can run the unattended install from the host:

```sh
tools/vm exec 'mkdir -p /root/karchy && mount -t 9p -o trans=virtio,version=9p2000.L,ro share /root/karchy && KARCHY_UI=plain /root/karchy/install/karchy-install --config /root/karchy/tests/vm-install.conf'
```

To test an update, change the checkout, run `packaging/build` again and run `karchy update` in the VM. Only the packages whose contents changed get new versions.

Then `tools/vm stop` and `tools/vm run --headless`; `tools/vm unlock` types the disk password once the boot asks for it. `tests/vm-smoke.sh` does all of this and checks the result, as CI's `vm` job does before nightly: with `tools/vm repo` running, `packaging/ci/dev-repo` (this commit on top of nightly's repository), then `tests/vm-smoke.sh` for a fresh install or `tests/vm-smoke.sh --update` for nightly updated to the build. Its results are in `out/vm-smoke/<vm>/`.

To measure a release's footprint (memory at idle, disk, packages, services, boot), run `tools/footprint` as root in the VM after the desktop has been idle for about 13 minutes, and compare it with the last one in `docs/evidence/footprint/`, whose README has the whole run.

### On a Proxmox host

Local VMs draw with virgl on this machine's GPU, or in software where it has no render node. With `--pve <ssh-target>` (or `KARCHY_VM_PVE`), `tools/vm` drives a VM on a Proxmox VE host instead, with VirGL (`vga: virtio-gl`) rendering on the host's GPU. The host must accept `ssh <ssh-target>` as root with a key and have `libgl1` and `libegl1` installed. The VM is the Proxmox VM named `karchy-<name>`, tagged `temp`; it boots with an empty CD drive unless started with `run --iso`.

The guest is on the host's LAN bridge, so it can't see `10.0.2.2`. Instead, `repo` serves `out/` on this machine's loopback and opens an SSH reverse tunnel into the guest, through the Proxmox host. The guest reads the repository at `http://127.0.0.1:8090`, and this machine's firewall stays closed. `ssh`, `push` and `repo` sign in with a throwaway key (`~/.local/state/karchy-vm/pve/`), which the guest agent installs for root along with starting sshd and, until the next reboot, an iptables rule that lets the Proxmox host through the installed system's ufw. Rerun `repo` after each guest reboot.

```sh
pve="tools/vm --pve root@pve --name test"
packaging/build
$pve fetch                  # current Arch ISO into the host's local ISO storage, checked
$pve new                    # 8 cores, 8 GiB, 48 GiB on local-zfs, VirGL; --vmid N to choose the ID
$pve run --iso              # watch it in the Proxmox web UI's console
$pve push                   # once the ISO has booted: copies the checkout to /root/karchy
$pve repo                   # leave running
$pve ssh /root/karchy/install/karchy-install --config /root/karchy/tests/pve-install.conf
$pve stop && $pve run       # boots the installed system; type karchy-test at the disk prompt
```

`screenshot`, `type`, `key`, `click`, `drag`, `exec [--user]`, `stop`, `status` and `snap`/`restore`/`snapshots` work as they do locally. Screenshots come from the VM's VNC socket (QMP `screendump` has nothing to dump once the guest shows a VirGL frame), and need `gvnccapture` (gtk-vnc) on this machine. `define` and `destroy` aren't offered: change or delete the VM in the Proxmox web UI.

## Interface text and translations

karchy's interface is English (D-49), written so a language package can translate it (Adding a language, below). karchy ships English alone; its translations are kept on the `t3/language-packs` branch while the English text settles (D-349). The shell reads its words with `I18n.t("area.key")` (`I18n.tn` for a count) from `default/i18n/en/shell.json`; a JavaScript model reads them through `shell/Commons/Words.js` (`Words.t("files.trash", "Trash")`, `Words.tn(key, count, one, other)`, `Words.fill`), which answers its English in tests. Commands read theirs with `karchy-i18n area.key` from `en/cli.json`, and the menu's rows are retitled from `en/menu.json`, which names each row of `default/karchy/karchy-menu.jsonc` as the menu does. A new string goes into the catalog with its code; a sentence stays whole in one key with `%1`-style holes, since other languages order words differently.

`tools/i18n-check` (in CI) fails on English written straight into a QML display property (`text:`, `title:`, `tooltipText:`, `placeholderText:`, `info:`, `accessibleName:` and the like) or into a command's notification or prompt, on a key the code reads that `en/*.json` lacks, and on a key there that nothing reads. A string that stays as written in every language (a brand, an example) goes into `tools/i18n-check.allow`; one line is let through by an `i18n: ignore` comment on it. `tools/i18n-check.baseline` holds English that predates the check, and it is empty: new English goes into the catalog (`tools/i18n-check --baseline` rewrites the list). `tools/i18n-check --list` prints every literal it sees.

### Adding a language

A language is a package of its own, `karchy-lang-<code>` (D-343), so the base stays English and small. To add one:

1. Give it an entry in `default/i18n/locales.json`: `name` (its own name, "Français"), `englishName`, `formatLocale` (Qt's, `fr-FR`), `locale` (glibc's, `fr_FR.UTF-8`), `decimal`, `zeroDigit`, `namesModifier` (the lowercase word its month-name twins are named by, unique among the languages, `french`, D-339), `direction: "rtl"` for a right-to-left script, and `packages`, what the package depends on besides karchy (`["noto-fonts-cjk"]` for Chinese, Japanese and Korean). An entry without a folder changes nothing: `karchy-language list` shows installed languages only. Omarchy's `default/i18n/locales.json` has the first six fields for its 49 languages.
2. Start `default/i18n/<code>/` from Omarchy's translation where it has one: `tools/i18n-seed --omarchy <checkout> <code>` with an Omarchy checkout at the release `vendor/upstream.tsv` names (v4.5.0) makes the three catalogs and takes each Omarchy translation whose English is karchy's word for word (karchy renamed many keys, so it matches the text, the same key first). Each catalog then gets its row in `vendor/upstream.tsv` (`git -C <checkout> rev-parse HEAD:default/i18n/<code>/shell.json` is the blob). Omarchy is MIT-licensed like karchy, which asks that its copyright notice stays with what is copied: `LICENSE` carries it for the parts taken from Omarchy at v4.5.0 (each language package installs `LICENSE`), so strings taken from a later Omarchy widen that line to the version they come from. Without Omarchy, the catalogs start as `{}`.
3. Give it a glossary, `tools/i18n-glossary/<code>.tsv`: one term a line, the English term, a tab, the word Windows 11 uses in the language, a tab, its source (Microsoft's terminology search has them), macOS's or GNOME's where Windows has none, and the language's style line at the top.
4. Translate it as Fixing a translation (below) says, all of `tools/i18n-coverage --todo <code>` at once. Plural entries carry the CLDR forms the language uses (`--todo` names them; `default/i18n/plural.jq` and `shell/Commons/Plural.js` know each language's rules).
5. `tools/i18n-check` and `tools/i18n-coverage --check` check the folder; `tests/languages.sh` builds every language's package and shows the whole path with its test-only French. `packaging/build` then makes `karchy-lang-<code>` from the folder (`packaging/pkgbuilds/karchy-lang`, a split PKGBUILD), and the `karchy` package leaves the folder out.

Once its package is in the repositories, Settings › Language & region › Display language lists it, marked "Not installed" (picking it adds it), and `karchy language add <code>` adds it. Installed, the language shows in Settings › Language & region › Display language and `karchy language`; picking it compiles its glibc locale through the regional format's root helper (no password at the computer). Removed, whoever had it reads English again, and their choice stays saved for a reinstall.

### Fixing a translation

A language's text is three JSON files in `default/i18n/<code>/`: `shell.json` (the shell: bar, panels, Settings and the other windows), `cli.json` (notifications and the commands' prompts) and `menu.json` (the menu's rows: `{"row": {"label": ..., "description": ...}}`). Each has English's keys (`default/i18n/en/`) with the language's text; a key it lacks shows in English. To fix one:

1. Find the text: `grep -rn "the wrong words" default/i18n/<code>/`, or the English: `grep -rn "Display language" default/i18n/en/` gives the key.
2. Change the value. Keep its placeholders (`%1`, `%2`: the same ones, in any order) and, for an entry of forms (`{"one": ..., "other": ...}`), the forms the language uses. Keep the words of the language's glossary (`tools/i18n-glossary/<code>.tsv`: the terms Windows 11 uses) and the ones the catalog already uses for the same thing.
3. `tools/i18n-coverage --stamp <code>` records the English each changed string was translated from (in `translated-from.json` beside the catalogs, for maintainers; no package installs it), so a later change to that English shows the string as stale. A string whose English changed but whose translation still fits is stamped by name: `tools/i18n-coverage --stamp <code> shell:network.title`.
4. `tools/i18n-coverage --check <code>` (placeholders, forms, keys English doesn't have, empty strings, a Windows share such as `\\nas\media` kept as it is) and `tools/i18n-coverage --glossary <code>` (strings that are a glossary term and say something else, for review).
5. A pull request with the change: `fix(i18n): <what reads better now>`. A screenshot helps: `tools/shell-render --home <dir> settings shot:1100x800` with `<dir>/.config/karchy/language` holding the code draws Settings in the language from the checkout.

`tools/i18n-coverage` alone prints, per language, how much is translated and current, then every missing, stale, unstamped or wrong string (`--summary` for the counts, `--json` for agents); `--todo <code>` is the JSON a translator works from: each string to do with its English, its current translation if any, why, and an entry's forms.

## The pictures in the README and the docs

`docs/screenshots/` is retaken by `tools/readme-shots`, in a test VM updated to the release, so the pictures follow the desktop without anyone arranging windows by hand. Its header has the whole run. It gives the VM a generic processor and model name, fills the home with made-up files, takes each picture on the Framework's screen (2256x1504 at scale 1.6) and compresses it. Look at every picture before committing it: nothing of the computer the VM runs on may be in one.

The README's demo, `docs/screenshots/demo.webp`, is recorded by `tools/readme-demo` in the same VM and home: a tour of about a minute, with an app or two on each of five workspaces (Files on Disk usage and a terminal, Settings found from the menu, Quick install, Task manager, Containers and Virtual machines), then two theme changes (Everforest along the picker's colour wheel, Tokyo Night by its name) and the workspace overview. It is typed, pressed and clicked as a person would, and a line under the screen names each scene and the keys that start it. What it clicks on the bar, in a window or in a panel is found by its name, where it is at that moment, with the reader of agent screens; a menu's rows tell no names, so Disk usage is chosen in Files' View menu with the arrow keys. Setup installs Podman, Containers and Virtual machines in the guest and starts a made-up Compose project. The demo is an animated WebP of the screen's own pixels, 1440 wide at 12 frames a second. The VM draws without 3D for it (`KARCHY_VM_GL=0`), so QEMU can save the screen 12 times a second. karchy leaves animations off on such a desktop, and the recording turns them on, as a computer with a graphics card has them. It also keeps a full-size still of each scene in `out/readme-demo/`. Its header has the whole run.

## The themes' backgrounds and previews

Each theme's karchy background (`backgrounds/karchy.webp`; `2-karchy.webp` in flexoki-light, `06-karchy.webp` in lupine) is drawn by `tools/theme-brand-backgrounds`: the name from `logo.txt` on the theme's `background` colour, the stem in its `accent` and the rest in its `foreground`, 3840x2160. Run it after changing the logo or a theme's colours, and commit what it writes; `--variant mark` or `both` draws the mark instead of, or above, the name, and `--compare <dir>` writes all three for a theme to look at. The files keep their names, because a chosen background is remembered by its path. It also repaints the name in rose-pine's `3-karchy-plants.webp`.

Each theme's `preview.png`, which the theme picker shows, is retaken by `tools/theme-previews` in a test VM, with `tools/readme-shots`' made-up home and generic hardware: a terminal with fastfetch and Files above the logo of the theme's karchy background, btop below it, 2304x1296. Its header has the whole run. Retake them when the desktop's look changes enough to notice in a thumbnail, and look at each before committing it.

A change to a packaged background reaches a theme that is in use only through a migration: the theme in use is a copy in the home (`~/.local/state/karchy/current/theme`), made when it was chosen. The migration copies each new picture into that copy, except where the person has a picture of the same name in `~/.config/karchy/themes/<theme>/backgrounds`, and redraws the desktop with `karchy-shell -q background setInstant <path>` when it shows one of them. The last one is in git history: `git log --diff-filter=D -- migrations/user/1796094758-theme-backgrounds-say-karchy.sh`.

## How parts of the install work

Details the install guide leaves out.

### The installer's screens

The installer's screens use karchy's default theme and its console font. On the Linux console it loads both itself, so they look the same from the stock Arch ISO and from the karchy ISO. When its output is not a terminal (a pipe, a file) or `KARCHY_UI=plain` is set, it prints one timestamped line per step instead, as the log has them. While the installer is on the screen the kernel's own messages are kept off it; the errors among them are at the end of `/var/log/karchy-install.log`.

**Restart now** restarts at once, without the live system's usual shutdown (the installed system is already unmounted and closed by then), so a stick pulled out too early doesn't leave the computer stuck on read errors.

### Secure Boot

What the setup does (D-31), in the installer and in `karchy secureboot setup`. The steps for a person are in [Installing karchy](installing.md#secure-boot).

- sbctl creates karchy's own keys and enrolls them together with Microsoft's. Microsoft's keys are needed for GPU firmware (option ROMs) and for booting Windows.
- Limine's EFI binary is signed, and the BLAKE2 hash of `limine.conf` is enrolled into it. Kernels and initramfs files aren't signed: `limine.conf` lists each file's hash, and Limine refuses any file that doesn't match. With a hash enrolled and Secure Boot on, Limine's config editor is disabled.
- After each kernel, initramfs or snapshot change, limine's hooks update the hashes, re-enroll and re-sign. karchy's `95-karchy-limine-fallback` hook keeps the firmware's fallback copy (`EFI/BOOT/BOOTX64.EFI`) identical to the signed binary.

If a firmware update clears the keys, the machine still boots, without Secure Boot. At login a notification offers to enroll the keys again (`karchy-secureboot enroll`).

### Saved passwords and how each person gets in

Saved passwords (the keyring) keep working when people are added or removed and when automatic login is turned on or off, and nothing ever asks for a keyring password (D-142). The rule: a person's keyring is locked with their login password whenever the login screen is how they get in. Only automatic login keeps a random key for it in `/etc/credstore` (D-57), because no password is typed there; the disk password is the lock.

- **Automatic sign-in turned off, or a second person added.** The first person's keyring changes from its key to their sign-in password at their next sign-in at the sign-in screen, by itself, and the key is deleted. From then on nobody else can open it: not a standard user, and not an administrator either, who could read the key before. A person added now never gets a key.
- **Automatic sign-in turned on again** (one person left). While nobody has signed in since it was turned off, it is on at once. Otherwise the page says "Starts after you next sign in at the sign-in screen": that sign-in gives the keyring a new key, and the computer signs in by itself from the next start.
- **Without disk encryption** the sign-in password opens each keyring from the first login, as before (D-131).
- **A password reset by an administrator** can't give the keyring the new password. That person's saved passwords stay locked, a notification says so at their next sign-in, and Settings › Security › Saved passwords › Reset… erases them so apps can save again ([Recovery](recovery.md#someone-cant-sign-in)). A password changed by its owner (Settings › Security, or `passwd`) changes the keyring's with it.
