# Security pass, 2026-12-15

Status: complete (the fixes are on main and in nightly; what is left is the user's, under Risks and unknowns)
Owner: Fable session of 2026-12-15 (coordinator); the user owns every decision on what to fix
Repository: /home/kyle/Projects/karchy
Base: discovery read `0e300623`; `ab02048d` landed during the pass (its `karchy-vm-drive` was read, the rest was not)
Project: `.agents/PLAN.md`
Request source: user, 2026-12-15: "do a security pass over this project and this system host is running karchy but not the latest nightly. this is findings only at this time", with VMs, containers, Sonnet agents for discovery and an Opus council allowed, and the council to "review the cohesive design of karchy and if anything else should be reviewed or tested further based on recent agent chats and git changes".

## Goal

A ranked list of security findings for the karchy repository and for the host kdesk, each with evidence, and a council's view of the design and of what to review or test next. From 2026-12-16, the fixes the user approved (see Decisions).

## Acceptance checks

- [x] Repository reviewed by area, with the unreviewed areas named
- [x] Host kdesk reviewed read-only
- [x] Leads re-read in the code by the coordinator before they count as findings
- [x] Council of three Opus reviewers consulted on design and on further review and testing
- [x] User has decided which findings to act on (2026-12-16, see Decisions)
- [x] The approved fixes are made, each with a test that fails without it, and `tools/checks` passes on them
- [x] The update from nightly to the fixed build runs in a VM (the pacman.conf migration)
- [ ] Findings that rest on inference confirmed or refuted in a throwaway VM (list under Risks and unknowns)

## Scope

In: the whole repository at the base above; the installed system on kdesk (karchy 0.2.0.r36.g24146a39, nightly channel).
Out: any change to the repository or the host; Omarchy's own packages (omasnap, tzupdate, ttfx); Quickshell and Hyprland internals; T3 Code.

## Current state

Phase: the fixes are on main (`de008d16..230d8c34`, 22 commits, pushed 2026-12-16) and nightly has published them; see Changes.
Dependencies: none.
Integration: `tools/checks --commit HEAD` passes; `tests/vm-smoke.sh --update` (nightly as published, then `karchy update` to this build) passed 22 of 22 on 2026-12-16. On GitHub: checks run 49858950468 passed on `230d8c34`, and release run 49861222925 published nightly through the three steps (5 packages); `karchy.db` and three of the new packages downloaded from `repo-nightly` verify against `packaging/keyring/karchy.gpg`. The daily rebuild of both channels (run 49856839153) also passed through them.
Next action: the user's own steps (the `gh` token on kdesk, the `release` environment for the signing key) and the open decisions under Risks and unknowns.

How the pass ran: nine Sonnet readers (root helpers; root services, network and sign-in; update, CI and installer; shell QML; `bin/` in two halves; native C++; the live host; the GTK 3 modules and prompt clients), then the coordinator re-read the cited code, then three Opus reviewers (privilege and trust; supply chain and recovery; component quality and tests). Nothing was exploited on the host and no VM test ran. The agents' raw reports were in a session scratch folder and are not kept; this file holds what was verified.

## Decisions

| Decision | Reason | Evidence |
| --- | --- | --- |
| Severity is judged for a single-user desktop whose main attacker is a process running as the user (an app, a package, an agent), then hostile content, network, supply chain, physical access | It is how the machine is used; agents drive this desktop daily | User's requests of 2026-12-06 to 12-15 |
| A lead counts as a finding only after the coordinator read the cited lines | Discovery ran on a cheaper model | Status column below |
| Fix S1 (the signing key out of the build), S2 (a tag meets main's gate), F1, F2, P2, P1, C1, F5, F6, P3, L1, V1's wording, P4, V3, S5, N1, S6 | User, 2026-12-16: "go ahead" and "okay" to each numbered fix | The user's reply to "what actual fixes should be made?" |
| No signing key is made or rotated, and nothing is prepared for a leaked key | User, 2026-12-16: "we won't be creating the signing key right now", "a leaked key? I don't think it is a problem right now" | Same reply |
| `net=user` stays the default and stays available for a VM; the skills say what it reaches | User, 2026-12-16: "sometimes code does need to share the host connection, for instance if it uses the host vpn connection so we need to note the default but not the hard limit" | Same reply |
| Every issue the automation opens is four lines (what happened, what it means, next, closes) with the log folded | User, 2026-12-16: an issue must be "easy to understand and not super verbose so that I can quickly assess" it, with its next action | `packaging/ci/issue`, the table in `docs/maintenance.md` › When something reports |
| The password card has no "who asked" line | Both programs that reach the prompt socket are Python scripts (`karchy-pinentry`, `karchy-prompter`), and the keyring and SSH agent ask through a service two steps away, so the kernel's word on the peer is "python3" for the real ones and for an impostor alike. The card's own look and fixed heading are what tell it from the administrator's | `head -1 bin/karchy-pinentry bin/karchy-prompter`; Quickshell 0.3.2's `SocketServer` gives no peer credentials |
| A VM network that keeps the internet and blocks this computer's own services is not built | It needs `passt`, a package the VMs app doesn't install; a new package is the user's to approve. QEMU's user network can block everything (`restrict=on`) or nothing | Measured in an Alpine guest, 2026-12-16 |

## Findings

Status: V = the coordinator read the code or ran the read-only command. C = a council member or reader checked it and the coordinator did not. I = rests on an inference that a test would settle.

### Release and supply chain

| Finding | Evidence | Status |
| --- | --- | --- |
| S1 high. The package signing key and a `contents: write` token are in the environment of all build code and of jobs that never sign. `release.yml` sets `KARCHY_SIGNING_KEY` and `GH_TOKEN` at workflow level and passes both into the build container; `publish` imports the key before `packaging/build` runs `pacman -Su` from rolling Arch and then makepkg with the whole environment. The token is repository-wide, so a nightly build can overwrite `repo-stable`. The secret is repository-level with no environment, so a workflow on any pushed branch can read it. | `.github/workflows/release.yml:58-66`, jobs at `:69-189`; `packaging/ci/publish:52,57`; `packaging/build:427-444` | V (workflow), C (script lines) |
| S2 high with S1. Any process running as the user on kdesk can publish. `gh` is signed in with `repo` and `workflow` scopes; `main` has no branch protection and no rulesets; a pushed `v*` tag publishes stable with no checks or hold; the last 200 commits are unsigned. One command from an agent or a compromised package reaches both channels, and this machine at its next update. | `gh auth status`; `gh api repos/Nulifyer/karchy/branches/main/protection` (404), `.../rulesets` (`[]`); `release.yml:91-106`; `git log -200 --pretty=%G?` | V |
| S3 medium. The release gates check that things run, not what changed. The 7-day soak has gated no release: v0.1.1 was a "Promote now", v0.2.0 was tagged by hand at 2026-12-12 01:04Z while release-hold issue #30 (opened 23:10Z the day before) was open; it is still open. Stable is rebuilt from source, so its packages are not the ones nightly ran. | `git for-each-ref refs/tags`; `gh issue view 30`; `packaging/build:443` | V (tags, issue), C (rebuild) |
| S4 medium. No written response to a leaked signing key. `maintenance.md:119` points to `packaging/keyring/README.md`, which covers making a key. It says the private key has a NAS backup (line 13) and that it "lives nowhere else" (line 17). A rotation has to be signed by the key being replaced; no revocation certificate is prepared; an old ISO stops working after a rotation. | `packaging/keyring/README.md:13,17,26`; `docs/maintenance.md:119` | V (docs), C (rotation mechanics) |
| S5 medium, design. `[omarchy]` and the CachyOS repositories come before `[karchy]` in `pacman.conf` and their keys are fully trusted, so either can replace a karchy package by name or by `replaces=`. karchy needs three or four packages from `[omarchy]` (omasnap, ttfx, omarchy-speedtest, tzupdate) and trusts 473. No check looks for a name collision. No karchy name is shadowed today. | `install/base.sh:215-232`; `/etc/pacman.conf` on kdesk; `pacman -Sl omarchy`; `pacman -Sl \| awk '$2 ~ /^karchy/ && $1 != "karchy"'` (empty) | V |
| S6 low. Installer and ISO: `karchy.config=http://...` is downloaded and sourced as root; the ISO has a same-origin sha256 and no signature; the stock-ISO path clones `main`, not stable, and takes its trust anchors from the clone. | `packaging/iso/airootfs/usr/local/bin/karchy-iso-start:53-58`; `install/form.sh:556`; `docs/installing.md:183`; `install/base.sh:88-93` | V (first), C (rest) |

### Privilege and prompts

| Finding | Evidence | Status |
| --- | --- | --- |
| P1 medium. Any process of the user can raise the shell's full-screen password card with its own words and receives what is typed. The prompt socket checks no peer, the card shows no requester, uses the polkit card's colours, takes the keyboard at once and has no settle delay (the polkit card waits 800 ms), so the end of a password being typed elsewhere can land in it. `karchy-prompter` gives any session-bus caller the same card. | `shell/plugins/prompts/Service.qml:28,88-111`; `PromptModel.js:37-58`; `PasswordCard.qml:19,30-32`; `PolkitAgent.qml:76,169,237`; `bin/karchy-prompter:99-104,203-226` | V (shell), C (prompter) |
| P2 medium-low. Quick install's prompt says "Install or remove apps you picked in Quick install." For an administrator the same approval adds the account to `docker` or `libvirt`, which is lasting root without a password. Any process can raise that prompt (`pkexec /usr/lib/karchy/app-packages install docker`). The full-control wording is shown to standard accounts only. | `system/polkit/actions/org.karchy.app-packages.policy:16,21`; `system/packages/app-access:92,280-282` | V |
| P3 low. `locale-generate` needs no password for any local user and installs a temp file over `/etc/locale.gen` without checking its writes (`set -uo pipefail`, no `-e`). Run under `trap '' XFSZ; ulimit -f 5` it installs a truncated file, and `locale-gen` removes the compiled locales. Running the helper again without the limit rebuilds them. One call per locale also lets any user enable every locale. | `system/datetime/locale-generate:44,88-101`; `org.karchy.locale-generate.policy:23`; `nm -D /usr/bin/pkexec` (no setrlimit); `/etc/pam.d/polkit-1` | V (code), I (through pkexec) |
| P4 low. The agent skill says more than the code does: "administrator's password, every time" for Quick install (the action is `auth_admin_keep`), and "The dialog names the action it is for" (the socket card names what the caller wrote). `Security.js:52` cites `docs/notifications.md`, which is not in the repository. | `skills/karchy/references/privilege.md:30,45`; `shell/plugins/notifications/Security.js:52` | V |
| P5 info. Who skips the password differs by mechanism: any active local user (locale-generate, account-profile, wireguard-status), wheel in a local active session (polkit rules), wheel in any session including SSH (the sudo rule). The browser colour has both a sudo rule and a polkit action. | `system/polkit/rules.d/*`; `system/sudoers.d/karchy-theme-browser`; `org.karchy.policy` | V |
| P6 info. Notification hints `karchy-exec-argv` and `karchy-actions` from any session-bus sender run an argv on click and stay in history; app name, icon and link text are the sender's. Nothing in the base crosses a boundary with them today. | `shell/plugins/notifications/Security.js:52-75`; `shell/Commons/Util.qml:102` | V |

No passwordless path to root code was found. All 20 pkexec helpers were read: fixed PATH, absolute paths, anchored validation, nothing read from a path a user can write. `tests/root-surface.py` enforces those rules.

### VMs, containers and agents

| Finding | Evidence | Status |
| --- | --- | --- |
| V1 medium, design. The skills send untrusted code to a VM, and the VM's network is unrestricted QEMU user networking: the guest reaches the host's loopback services through 10.0.2.2 and the whole local network. The VMs skill says "nothing on the host or the local network reaches the guest", which is true inbound only. On kdesk the guest would reach a database container on 127.0.0.1:21433 and T3 Code on 3773. `net=none` exists. | `bin/karchy-vm:483,579-584`; `skills/karchy-where-to-run/SKILL.md:3,53`; `skills/karchy-vms/SKILL.md:125` | V (code, skills), I (reach from a guest) |
| V2 medium-low. Container labels are trusted. `karchy ports` prints the Compose project label, process names, folders and full command lines raw: terminal escapes, forged rows, text an agent reads as instructions. A running container's labels overwrite a remembered Compose project's folder and files, and a later Start runs `compose -f <that file> up -d`. Needs a hostile image. | `bin/karchy-ports:196-236`; `bin/karchy-containers:243-250,509-531` | V (code); a reader ran both with a stand-in engine |
| V3 low. Text from outside reaches agents with no rule that it is data: window titles (`karchy window close <words>` matches titles), container labels, guest output from `karchy vm exec`. No skill says so. | `bin/karchy-desktop:390,412,445`; `bin/karchy-vm-drive:319-411`; `skills/` | C |

### Files, Task manager and the GTK 3 modules

| Finding | Evidence | Status |
| --- | --- | --- |
| F1 medium. Trash on a plugged-in drive is trusted. Restore accepts an absolute `Path=` from a drive's `.trashinfo` and does not normalise `..`, makes the parent folders and moves the file there (for example `~/.config/autostart/x.desktop`); it asks only when the destination exists. The Trash specification allows absolute paths in the home trash only. Nothing checks the owner, a symlink or the sticky bit of a drive's trash folder; Empty Trash follows a symlinked `.Trash-<uid>`. | `native/files/src/fileops.cpp:497-509,883-926,937-947`; `entry.cpp:203-240,294-329` | V |
| F2 medium. Two parsers read the same `.trashinfo`. The list uses a plain parser because "QSettings ... reads a comma as a list"; Restore and its lookup use QSettings. A name with a comma, `;` or backslash is listed with the right location and restored to another one (a reviewer's Qt probe: `a,b.txt` gives an empty path, `x;y.txt` gives `x`). | `entry.cpp:210`; `fileops.cpp:498,527` | V (the two parsers), C (probe) |
| F3 low-medium. Files runs a program, or launches an executable `.desktop`, on double-click when the execute bit is set. Drives are mounted with udisks' defaults, so on exFAT and NTFS every file has the bit. | `shell/plugins/files/Explorer.qml:526-531`; `Model.js:472-482`; `native/files/src/automount.cpp` (no mount options) | V |
| F4 low. Extract replaces an existing file with a folder entry without asking; no free-space check. Archive path, symlink and hardlink escapes are blocked (tested by a reader against libarchive 3.8.11). | `fileops.cpp:1460-1607` | C |
| F5 low. Task manager: `KeyedRows::apply` reads and writes past its rows when the new list repeats a key that is present. A reader's ASAN harness crashed there; whether the unit model can produce a repeated pid key is not shown. | `native/task-manager/src/keyedrows.h:62-86` | C, I |
| F6 low. GTK 3 modules (1,691 lines of C in every GTK 3 app): an answer whose `button` is not a number selects button 0, often the destructive one; a picker reply that does not parse is taken as Accept; a path that is not UTF-8 turns the pick into a silent cancel; a shell that is alive but not answering leaves the app's dialog waiting with input grabbed (timeout `G_MAXINT`). The real shell sends none of the bad answers; another process of the user can take the `org.karchy.FilePicker` name (`AllowReplacement`). An `-fanalyzer` and ASAN build gave no memory warnings. No sanitizer runs in CI. | `native/files/gtk3/karchy-message-dialog.c:486-493`; `karchy-file-chooser.c:600-611,668-673,821`; `native/files/src/filepicker.cpp:58-59` | V (button parse, timeout), C (rest) |
| F7 info. 85 QML `Text` elements leave `textFormat` at AutoText and show unit descriptions and process names; the media popup fetches an MPRIS `artUrl` by itself. Remote image loads through rich text are inferred, not run. | `shell/plugins/task-manager/ServicesPage.qml:298-349`; `shell/plugins/services/media/BarWidget.qml:141` | C, I |

### Network, VPN and lock

| Finding | Evidence | Status |
| --- | --- | --- |
| N1 low-medium, design. A trusted network is recognised by profile UUID, gateway MAC, name and security type. On an open, shared-key or wired network all of them can be copied. A trusted verdict opens the LocalSend and KDE Connect ports on that interface, starts avahi, puts DNS back on the network's servers, and in VPN Auto mode takes the tunnel and the guard down. | `bin/karchy-trusted-networks:150-160`; `system/vpn/policy:410-418`; `bin/karchy-localsend-firewall:23-31` | V (verdict), C (consequences) |
| N2 low-medium. Encrypted DNS ships with `fallback=yes`: after two failed lookups the link uses the network's DNS until it reconnects, with a journal line and nothing on screen. Blocking TCP 853 is enough. | `bin/karchy-network-dns:81,396-420` | V |
| N3 low. VPN guard: `mode off` and `portal-pause` need no password for a wheel session (by design); the table has an output hook only, so forwarded VM or container traffic may leave with the guard closed; UDP 123 and 67 are allowed to any address. `system/vpn/guard` and `policy` have no test. | `system/polkit/rules.d/50-karchy-vpn.rules`; `system/vpn/guard:238-254`; `grep -rl 'vpn/guard' tests` (only `root-surface.allow`) | V (rule, no tests), C (guard), I (forwarding) |
| L1 low for the code, none for assurance. A lock can fail without anyone knowing: `karchy-system-lock` ignores the shell's answer and exits 0 with a hung shell; lid close ends in `\|\| true`; the sleep lock gives up after 12 s, sleeps unlocked and says so in a notification on the unlocked screen. No test runs either script, and 1 of 7 lock fixes since 12-01 touched a test. | `bin/karchy-system-lock:8`; `bin/karchy-system-sleep-lock:11,97-130`; `bin/karchy-system-lid-close:18`; `grep -rl karchy-system-lock tests` (none) | V |
| L2 info. Second local user only: `/run/lock/karchy-update` is 0666 (blocks updates); `/tmp/karchy-update-db-$UID` is predictable. `nethogs` has network capabilities for wheel. Fingerprint approves polkit prompts (D-79). Emergency shell needs no password once the disk is unlocked. | `system/tmpfiles.d/karchy.conf:3,6`; `bin/karchy-update:390`; `system/pacman/settings-hooks/95-karchy-nethogs.hook:17`; `system/systemd/sulogin.conf:6` | C |

### Host kdesk (read-only, 2026-12-15)

| Finding | Evidence | Status |
| --- | --- | --- |
| H1 medium until checked. T3 Code listens on `0.0.0.0:3773`; local ufw rules allow it from 192.168.50.0/24 and 192.168.2.0/24 (comments "t3-code", "t3-code-vpn"). Whether it asks a remote client to sign in was not tested. A VM guest reaches it too (V1). | `ss -tulpn`; `/etc/ufw/user.rules` | V |
| H2 low. sshd on every address, ufw `limit` from anywhere, keys only, one authorised key. | `ss`; `/etc/ufw/user.rules`; `/etc/ssh/sshd_config.d/10-karchy-hardening.conf` | V (listener, rule), C (config) |
| H3 low. After the disk passphrase the session signs in by itself, and on AC the idle lock and screen-off are 0. Secure Boot is off. | `/etc/greetd/config.toml`; `~/.config/karchy/power.json:3-4`; `bootctl status` | V (power.json), C (rest) |
| H4 quality. 1,075 core dumps since 2026-12-06: Brave 787 (nearly all on 12-07), xdg-desktop-portal-hyprland 197 (126 on 12-15), localedef 28, quickshell 17, Hyprland 5. | `coredumpctl list` | V |
| H5 info. `kernel.kptr_restrict=0`, `kexec_load_disabled=0`, `rp_filter=0`; `~/.local/bin` is first in PATH; avahi runs on the current Wi-Fi. | `sysctl`; `echo $PATH` | C |
| Clean. `pacman -Qkk` on every karchy package: no altered file. Nothing under `/usr/share/karchy`, `/usr/lib/karchy`, the polkit or hook folders is writable by a user. All 26 setuid files are packaged. Home is 0700. Dev mode is off. Disk and data disk are LUKS. 0 pending updates by the local database. The host is 7 commits behind `ab02048d`; none is a security fix. Git history has no secret (3,120 commits, test fixtures only). sudo has `secure_path`. | reader's commands; `sudo -n -l` | C, V (sudo) |

### Council: design

- The password is the only barrier against a process running as the user, and that process can collect it (P1) or skip it by publishing a package (S2). The helpers themselves are narrow and well checked. The weak points are the edges: who is asking, what the prompt says, and what the user's own tools may do.
- One pattern is behind F1, F2, V2, P6, F5 and F6: data written by another party (a drive, an image, a bus sender, `/proc`, a guest) goes into a general parser or a trusted path, and the specification of the thing being replaced was not the test's reference.
- Fixes land without tests where the bugs are: 392 of 718 commits since 12-01 are fixes, 35% of those touch `tests/`. The tests are offscreen models and scripts with stand-ins; `vm-smoke.sh` checks that services run. `karchy vm click/type/exec/screenshot` and the two-output guest are the base for scripted VM scenarios.
- Assurance by component: none for the lock scripts and the VPN guard; thin for Files' drive and Trash path, the GTK 3 modules, the VM manager, Containers, notifications; good for task-manager function, trusted-network logic, the updater. Keep all of them; the GTK 3 modules are the riskiest to own.

## Changes

On main, one commit each, oldest first. "Fails without" means the named test was run against the code before the change.

| Finding | Commit subject | Verification |
| --- | --- | --- |
| F1, F2 | fix(files): a trashed file goes back only where its drive's Trash says it came from | `tests/files-native.sh` 155 pass; 11 of its Trash-on-drives cases fail without |
| F6 | fix(files): the GTK 3 modules take only a well-formed answer, and fall back to GTK's dialog when Files doesn't take the pick | `tests/files-native.sh`, `tests/prompts-gtk3.sh` 39 pass |
| F6 | test(files): the GTK 3 modules run their tests under ASan and UBSan | `tests/files-native-sanitizers.sh` 58 + 39 checks; checks.yml job `gtk3-modules` |
| F5 | fix(task-manager): a list that repeats a key keeps its first row | `tests/task-manager-native.sh` 108 pass |
| P2 | fix(quick-install): the docker or libvirt group is added only by its own approval, for administrators too | `tests/app-access-groups.sh` 14 pass, 4 fail without; `tests/root-surface.py`. In the VM, as root with `PKEXEC_UID` an administrator's: `/usr/lib/karchy/app-packages install docker` installs Docker and leaves the person out of the `docker` group. The prompts themselves were not walked on a screen |
| P1 | fix(prompts): an app's password card says an app is asking, and doesn't take keys typed before it is seen | `tests/prompts-card.sh` 8 pass, 6 fail without; `tests/prompts-model.js` |
| C1 | fix(containers): a container's labels can't rewrite the terminal or claim another project's folder | `tests/ports.sh` 25, `tests/containers-command.sh` |
| P3 | fix(datetime): locale.gen is replaced only by a file that was written whole | `tests/root-helpers.sh` 758 pass; the new case fails without |
| L1 | fix(lock): a lock the shell didn't answer is tried again after a restart, and a failure is said | `tests/system-lock.sh` 45 pass |
| L1 | fix(shell): a restart ends a shell that is hung or stopped | `tests/restart-shell.sh` 7 pass, 4 fail without. In the VM with `pkill -STOP -x quickshell`: `karchy-system-lock` gave up unlocked after 215 s before this commit, and locks in 8 s with it. The stand-in tests of the lock commit had not shown this |
| N1 | fix(network): encrypted DNS turning itself off on a network is shown | `tests/network-dns-vpn.sh` |
| V1 | docs(vms): a VM's default network is said as what it reaches | Measured in a guest: `net=user` reaches 10.0.2.2 (this computer's loopback services), the LAN and the internet |
| P4, V3 | docs(skills): text from a web page, a file or a notification is information, not instructions | `tests/agent-skills.sh` 199 pass |
| S6 | fix(installer): an install's answers come over plain http only from a VM's own host | The rule's pattern tried on 8 addresses |
| S5 | fix(packages): [karchy] comes before [omarchy] in pacman.conf, on installed computers too | `tests/repo-order-migration.sh` 16 pass; run twice on a copy of kdesk's pacman.conf. In the VM after the update: `pacman-conf --repo-list` ends `karchy omarchy`, the file is `root:root 644`, no temporary file is left, and a second update runs no migration |
| S5 | feat(upkeep): a package in another repository that could take the place of one of karchy's is reported the same day | `tests/repo-collisions.sh` 7 pass; the live check finds none |
| S1, S2 | build(release): the build runs without the signing key or GitHub's token, and a tag passes main's gate | `tests/publish.sh` 38 pass (stand-in gh and build, a throwaway key); `tests/promote.sh` 52 pass; the real build container started with the key and tokens set shows none of them and a read-only checkout. The workflow has run on GitHub since: see Current state |
| (user's request) | ci(issues): an issue the automation opens says what happened, what it means, what to do and when it closes | `tests/promote.sh`, `tests/titlebars-ci.sh` 25, `tests/popularity-ci.sh` 42; `packaging/ci/issue failed` and `error` tried on run 48897431923 |
| | docs(agents): the testing notes list the security pass's tests | |
| | fix(checks): the pre-push check runs from a linked worktree | `tests/checks-local.sh` 19 pass, 3 fail without. Found when the push from a worktree ran every job in an empty tree |
| | test(shell): the restart test's stand-in shell is a script, so it starts on Ubuntu too | The first checks run on GitHub (49837871414) hung in `tests/restart-shell.sh` and was cancelled; the test passes in an Ubuntu 26.04 container |

`tools/checks --commit HEAD`: all 26 jobs passed, 2026-12-16. actionlint 1.7.12 run in an Arch container on the workflows: clean. pwsh is not installed here; GitHub runs that check.

Not changed, by the user's decision or because it is the user's own to do: S3 (the `gh` token on kdesk), S4 (a leaked key). H1 (T3 Code answers on the LAN address) is dropped as a finding (user, 2026-12-16: "t3code on lan is okay that is how my phone connects to it, this system only stay on this network, lets drop that issue").

Omarchy since v4.5.0 was reviewed read-only by a Sonnet reader on 2026-12-16 (base `ac2690cd7`, head `quattro` `007f56cdf`, newest tag v4.6.1). 343 of 606 mapped files changed upstream; about a dozen diffs were read in full and the rest screened by commit subject. Nothing was applied. Worth taking: `mktemp -d` in `karchy-menu-select` and `karchy-menu-images` (`ec17b203f`), the GitHub username check in `karchy-setup-security-sshd` (`2d9c60fbc`), `wtype -- "$text"` in `karchy-clipboard-paste-text` (`4574aa8bb`), the exact `--private` match in `karchy-launch-browser` (`0f333bfe8`), the name checks in `karchy-webapp-remove` and `karchy-remove-launcher-entry`. Worth adapting: no `eval` in `karchy-launch-or-focus*` (`ec17b203f`), scratch files unlinked in `karchy-disk-speedtest` (`8ebf3896e`), the plugin registry's id and entry-point checks (`0810fdb90`). The captive portal's isolated browser profile (`6dbbcd884`) is new behaviour and the user's to approve. `[omarchy]` has titlebars 0.7.4; karchy's PKGBUILD follows 0.7.2.

## Risks and unknowns

Open decisions, the user's:

- Decided 2026-12-16 (D-371): a VM's network has `net=passt`, which keeps the internet and the local network and leaves out this computer's own services.
- Dropped by the user, 2026-12-16: naming the account in the full-control prompt. On a one-person computer it is always that person.
- Which of Omarchy's changes since v4.5.0 to take (list under Changes).
- Decided 2026-12-16: the password card takes typing 250 ms after it shows (was 800 ms; the user: too long for their typing).

Tests that would settle what rests on inference, in the council's order:

- T1 (done 2026-12-16: a `net=user` guest reaches this computer's loopback services at 10.0.2.2, its LAN address and the LAN; T3 Code's page answers on 127.0.0.1:3773 and on the LAN address without credentials; whether its API takes commands unpaired was not tried). Guest to host: in a `net=user` VM, `curl 10.0.2.2:3773` and `10.0.2.2:21433`; then whether T3 Code can be driven without credentials (settles V1, H1).
- T2 (the helper's side is settled, see P2 under Changes; the polkit prompts were not walked). How long polkit keeps an approval: approve a real Quick install, then within 5 minutes run `pkexec /usr/lib/karchy/app-packages install docker` from `systemd-run --user`. A missing prompt raises P2 to high.
- T3. The prompt socket: send a password request during `sudo -v` typing in a VM and see what is caught; compare screenshots with a real `pkexec` card (P1).
- T4 (settled by the fix: the build container shows neither the key nor a token). Key exposure: a scratch PKGBUILD whose `build()` runs `env | grep -c KARCHY_SIGNING; gpg -K`, built through `packaging/container/run` with a throwaway key (S1). Whether a nightly job's token can write another release: a throwaway repository.
- T5. Passwordless helpers under hostile process state in a VM: `trap '' XFSZ; ulimit -f 1`, closed fds 0 to 2; then `pacman -Qkk` and a diff of `/etc` (P3).
- T6 (done, in `tests/files-native.sh` with bind mounts in a user namespace). Trash conformance fixture in `tests/files-native.sh`: a loop-mounted ext4 with `.Trash-1000/info` holding comma, `;`, backslash, absolute and `..` paths and a symlinked trash folder; the list and Restore agree and nothing lands outside the drive (F1, F2).
- T7 (done for a stopped shell and `karchy-system-lock`, which found the restart fix; the lid close, suspend and a shell killed while locked were not run in a VM). Lock under failure in a VM: SIGSTOP quickshell, close the lid, suspend; kill the shell while locked (L1).
- T8 (done, `tests/files-native-sanitizers.sh` and `tests/task-manager-native/keyedrows.cpp`). GTK 3 modules under ASAN with truncated JSON, a missing socket, a 1 MB reply, a non-numeric button (F6). Duplicate keys in `task-manager-native/checks.qml` under ASAN (F5).
- T9. VPN guard ruleset in a network namespace, with a forwarded veth (N3). A key rotation drill in a VM (S4). A local repository before `[karchy]` with `replaces=(karchy-settings)` (S5).

Not reviewed: `install/disks.sh`, Secure Boot and limine setup; `karchy-printing`; Settings pages other than Network, Users, Security and Appearance; the tray; the agent-screen work in progress; whether xdg-desktop-portal filters `SaveFiles` names before Files sees them.

Refuted: `sudo karchy-mirrors-demote` by bare name in dev mode (kdesk's sudo has `secure_path`).
