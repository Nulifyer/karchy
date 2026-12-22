# Packaging

`pkgbuilds/` holds the PKGBUILDs for karchy's packages; `build` turns this repository into a `[karchy]` pacman repository for one release channel (D-51 to D-53, D-61).

| Package | What it is |
|---|---|
| `karchy` | The desktop: commands, Quickshell shell, Hyprland layer, theme engine, menu (`/usr/share/karchy`, `/usr/bin/karchy*`), and `/usr/share/karchy/release` (version, channel, commit) |
| `karchy-settings` | System defaults, lock-screen PAM, sudo rules, session units, starter configs in `/etc/skel` |
| `karchy-themes` | Themes and wallpapers |
| `karchy-hyprland-titlebars` | Native: Omarchy's titlebar plugin as patched source, with a pacman hook that compiles it on the machine for the installed Hyprland; depends on the Hyprland series it builds against (D-60, D-227) |
| `karchy-files` | Native: Files' QML module (`native/files`, D-206), the file manager the `karchy-files` window runs on; a `karchy-desktop` dependency; its version is the UTC time `native/files` last changed |
| `karchy-keyring` | The public signing key; built once `keyring/karchy.gpg` exists (see `keyring/README.md`) |
| `karchy-desktop` | Meta: the above plus the session, services, fonts and apps |
| `karchy-laptop` | Meta: what a machine with a battery adds |
| `karchy-nvidia` | Meta: NVIDIA drivers for both kernels |
| `karchy-nvidia-580xx` | Meta: NVIDIA's 580 legacy driver for both kernels (Maxwell, Pascal, Volta); provides and conflicts with `karchy-nvidia` |
| `karchy-vm` | Meta: SPICE and QEMU guest agents, for a VM |
| `karchy-bees` | Native: bees, the btrfs deduplicator, built from a pinned tag of karchy's fork Nulifyer/bees (D-85); provides and conflicts with Arch's `bees`; a `karchy-settings` dependency; `karchy-bees.service` runs it (D-86) |
| `karchy-project-picker` | Add-on (D-106): the project picker overlay and its Ctrl+Alt+P binding, built from `addons/project-picker`; offered in Quick install › karchy |
| `karchy-containers-app` | karchy's own app (D-164): the Containers window's launcher entry and its agent skill; depends on `karchy` and on no container engine; offered in Quick install › karchy. Replaces `karchy-containers` |
| `karchy-agent-screen` | Native: karchy's own app (D-367): what agent screens run on (`sway`, `at-spi2-core`), the recorder (`native/agent-screen`), their agent skill and a daily cleanup timer; the command, `karchy agent screen`, is in `karchy`; offered in Quick install › karchy |
| `karchy-podman` | Optional feature (D-67, D-164): karchy's rootless Podman setup with `podman-docker` and `docker-compose`, the user socket and `DOCKER_HOST`; installed by Quick install › System › Podman (`karchy-feature-podman`). Replaces `karchy-containers` |
| `karchy-printing` | Optional feature (D-67): the cups-browsed user and sandbox drop-in, ipp-usb; installed by Quick install › System › Printers & scanners |
| `karchy-input-cjk` | Optional feature (D-344): fcitx5 with its Chinese, Japanese and Korean engines and the Noto CJK fonts as dependencies; karchy's fcitx5 defaults in `/etc/xdg/fcitx5`, the session's `QT_IM_MODULE` and `XMODIFIERS` (`/usr/share/uwsm/env.d`), and a drop-in for fcitx5's autostart unit; installed by Quick install › Fonts › Chinese, Japanese and Korean typing |
| `guget`, `sqlgo` | Native: the user's own tools, repackaged from a pinned GitHub release's `linux_amd64` binary with its checksum (D-155); offered in Quick install › Developer tools and › Databases & APIs |
| `karchy-lang-<code>` | A display language (D-343): its three catalogs in `/usr/share/karchy/default/i18n/<code>/`; depends on `karchy`, which carries English only. All made by one PKGBUILD, `pkgbuilds/karchy-lang`, from the folders under `default/i18n/`; Settings › Language & region offers the language once it is installed |
| `karchy-app-<id>` | Meta, one per Quick install app of several packages (D-150): no files, depends on the app's packages, so pacman removes them with the app. All made by one PKGBUILD, `pkgbuilds/karchy-apps`, from `default/karchy/quick-install.json` |

## Channels and versions (D-61)

| Channel | Gets | Versions | Repository |
|---|---|---|---|
| stable | nightly's newest, once unchanged for 7 days, one patch version per promotion (D-228) | `3.0.0`, `3.0.1` | GitHub release `repo-stable` |
| nightly | every push to main whose checks pass | `3.0.1.r12.gabc1234` | `repo-nightly` |

Versions come from git tags (`v3.0.0`) through `git describe`, in pacman's ordering: a nightly `3.0.1.r12.g…` sits between `3.0.1` and the next release, which the promotion bot tags on a commit nightly already had, so a nightly build is always newer than the stable releases before it. The release candidates' old tags (`v0.1.0-rc.N`, from the rc channel retired in D-231) stay: until `v0.1.0` exists, nightly's version counts from the newest of them (`0.1.0rc25.r12.g…`, which sorts below `0.1.0`). Users pick a channel in the installer or in the Updates window (`karchy channel set <channel>`). Only karchy's packages follow the channel; Arch, CachyOS and AUR packages update through pacman and paru as usual, all in one `karchy update`.

Within a channel every package is rebuilt and compared by content hash with the repository's copy; only packages whose contents changed take the new version, so an update downloads what changed (`karchy` always changes: it carries the release file). Native packages and packages built from another repository compute their own version (`# karchy:version-cmd=`) and rebuild when it changes: for `karchy-bees` when its `pkgver` is moved to a new tag, for `karchy-files` when `native/files` changes, for `karchy-hyprland-titlebars` when its `pkgver` (`.karchy<n>`) goes up. A version command that prints nothing skips the package.

The add-ons (`karchy-project-picker`) are built from this repository like `karchy` and take its version.

A package whose folder in `pkgbuilds/` is deleted is taken out of each channel's repository by that channel's next full build, so a renamed or split package doesn't stay installable beside the ones that replace it (`karchy-containers`, D-164).

`pkgbuilds/karchy-apps` makes several packages (`# karchy:split=karchy-app-`). It reads the catalog, which the build puts beside it (`# karchy:beside=`), so an app's packages are written down once. Each `karchy-app-<id>` is compared and versioned on its own, so a release that changes one entry publishes one small package; an entry that stops being several packages has its package taken out of the repository.

`pkgbuilds/karchy-lang` splits the same way (`# karchy:split=karchy-lang-`): one `karchy-lang-<code>` for each folder under `default/i18n/` besides `en`. While there are none it makes no package, and the build skips it.

## Building

```sh
packaging/build                                   # dev channel from the working tree, into out/repo-dev
packaging/build --channel stable --version 0.1.0  # a local stand-in for a release
packaging/build --ref main                        # package a commit instead of the working tree
packaging/build karchy-themes                     # only some packages
packaging/build --native karchy-hyprland-titlebars   # the titlebars package (source, build script, hook)
packaging/ci/titlebars try                        # that package's hook compiling the plugin against Arch's Hyprland, in a container
```

Releasing bees: tag `v<version>` on the fork's `karchy` branch (Nulifyer/bees) and push it, then in `pkgbuilds/karchy-bees/PKGBUILD` set `pkgver` and `_commit` to the tag's commit (`git rev-parse v<version>^{commit}`). Versions use `_` where a tag would use `-` (`0.11_karchy1`). It is a native package: `packaging/build --native karchy-bees`.

Releasing guget or sqlgo into `[karchy]`: in `pkgbuilds/<name>/PKGBUILD` set `pkgver` to the GitHub release's tag without the `v` and `sha256sums` to the `linux_amd64` line of that release's `checksums.txt`. Each channel publishes it with its next build (`packaging/build --native guget sqlgo` locally).

`tools/vm repo` serves `out/` so test VMs reach `http://10.0.2.2:8090/repo-<channel>`; `tests/vm-install.conf` installs from `dev`.

## Build container

Builds run in a fresh container of `container/Containerfile`, removed when the build ends: `packaging/build` and `packaging/iso/build` start one themselves, and CI runs `ci/publish` in one. Every build, here or in CI, starts from the same files: stock Arch, pinned by image digest, with the build tools and Arch's own makepkg settings. Nothing comes from the machine running it, such as a CachyOS `makepkg.conf` that compiles for that machine's CPU.

- `container/run [--writable] [--volume DIR] [--env NAME] [--iso] [--refresh] -- COMMAND` runs a command in one (`--help`). It needs rootless podman. Your account is the container's `builder`, so files it writes belong to you. The checkout is mounted read-only at its own path, with `out/` writable. In a git worktree, the repository it belongs to (`git rev-parse --git-common-dir`) is mounted read-only too, so a build there packages the same files and takes the same version as in a plain checkout; git inside can't commit or check out there, even with `--writable`.
- The image is built the first time and tagged with the Containerfile's hash, so a changed Containerfile builds a new one. `--refresh` rebuilds it with the current tools.
- Downloaded packages stay in the podman volume `karchy-build-pkg-cache`.
- Native builds (`--native`) upgrade the container's packages first, so they build against Arch as it is that day.
- The image build, native builds and the ISO build each install Arch's current keyring before any other package, so the pinned base keeps verifying packages signed by newer packagers.
- To move the base image forward, put a new digest in the Containerfile (its comment says how). That is rarely needed (docs/maintenance.md, item 7).

## Publishing

`.github/workflows/release.yml` runs `ci/publish` in the build container, one job per channel so each repository has one writer at a time. `ci/publish` downloads the channel's repository from its GitHub release, builds with `--native --sign`, and uploads only new and changed files, packages before the database. The channel's `release` file says what it holds (`VERSION`, `CHANNEL`, `COMMIT`) and when it last published (`PUBLISHED`, UTC; the daily rebuild moves it too), which machines check to say when their channel has published nothing for 14 days (D-232). Tags `vX.Y.Z` publish stable (the daily `.github/workflows/promote.yml` makes these tags and starts this workflow on them, `ci/promote`, D-228; docs/maintenance.md › Releases), each with a release page: `.github/release-notes.md`'s install and update steps, then what is new and fixed since the release before, from commit subjects (`tools/release-notes`; `.github/release-notes-overrides` fixes a subject for the notes), and the ISO with its checksum, built in the build container by `.github/workflows/iso.yml` (which can also rebuild an existing release's ISO by hand); pushes to main publish nightly once that commit's `checks` workflow has passed (a `workflow_run` trigger; an older commit finishing after a newer one is left out); a daily run rebuilds each channel's native packages from that channel's released commit. The daily `.github/workflows/upkeep.yml` builds the titlebars against Arch's current Hyprland (`ci/titlebars daily`): a newer Hyprland series they build against moves their range on main (one commit, then `checks` started on it, so nightly takes it), and a failure opens an issue (docs/maintenance.md item 2). The version always comes from the pushed tag. After each publish the channel's tag `repo-<channel>` is moved to the commit it published, so it says what the channel holds; the release, and the address machines use, keep their names.

Each full publish also puts karchy's themes for other computers in the channel's release: `share-themes/build` renders every theme for the apps that run outside karchy (Alacritty, kitty, Ghostty, foot, Helix, Neovim, micro, btop, VS Code, Discord through Vesktop or Vencord, Obsidian) with karchy's own renderer, `bin/karchy-theme-set-templates`, and makes `karchy-themes.tar.gz` and `.zip` (the same files, one for each system, with a VS Code extension of every theme and each theme's colours in `colors.tsv`, which the scripts draw the theme with in the terminal before it is chosen) and the two scripts that install them, `karchy-themes.sh` for Linux and `karchy-themes.ps1` for Windows. People run the script straight from the release (README › Its themes on other computers), so a theme there is the channel's: `share-themes/build --channel` sets each script to fetch the themes of the channel it is published with. `tests/share-themes.sh` checks the build and both scripts.

`.github/workflows/upkeep.yml` runs `ci/upkeep` every day: `tools/repos-check` (karchy still installs from the live repositories) and `tools/catalog-check`. A failure that lasts into its third day becomes one issue, closed again when the checks pass (docs/maintenance.md).

Before the first run: the signing key (`keyring/README.md`), the `KARCHY_SIGNING_KEY` secret in GitHub's environment `release`, and the `KARCHY_SIGNING_KEY_ID` variable.
