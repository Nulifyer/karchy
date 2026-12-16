# Releasing

How much checking a change gets before it reaches people, by where it goes. Nightly takes every push to main once its checks pass; stable takes nightly's newest commit once nightly has gone 7 days without a change (D-228). The mechanics, tags, the promotion bot and its issues are in `docs/maintenance.md` › Releases. This file is what people and agents do around them (D-347).

| Where it goes | Who runs it | What it gets |
| --- | --- | --- |
| nightly, every push to main | whoever pushes | [Every push](#every-push): the change's own checks, its tests, and a VM run when it changes how a machine updates or boots |
| stable, the next patch version | the maintainer, with agents doing the steps | [The stable release pass](#the-stable-release-pass), tracked in a release issue that holds the promotion until it is closed: the update from stable, the README and docs tried as written, the release notes |
| stable at once ("Promote now") | the maintainer | [The urgent path](#the-urgent-path): the update checked in a VM, the rest in the next pass |
| a minor or major version (`0.2.0`) | the maintainer, or an agent with the maintainer's go-ahead, tagged by hand | [A new minor or major version](#a-new-minor-or-major-version): the stable pass and the full review, in VMs |

The deep checks happen before nightly, change by change: each UI change is reviewed and walked when it is made, each change to root's code is read when it is made, and each change to how a machine updates or starts runs in a VM before its push. Nightly then runs on real computers for at least a week, the maintainer's among them. A stable release adds only what nightly can't show: the update from the stable release people have, the README and docs as a newcomer follows them, and the notes they read.

## Every push

What AGENTS.md asks of every change, which `checks.yml` enforces where it can:

- One logical change per commit, with a `type(scope): sentence` subject; `checks.yml` passes (`commit-subjects`, the tests, `lint` for shellcheck and the config files' validators, `root` for code root runs, `tools/i18n-check`). `tools/checks` runs all of `checks.yml` but the VM job on this computer, each job on a clean environment with a home of its own, in about a minute and a half, and the pre-push hook runs it on the commit being pushed (`git config core.hooksPath .githooks`, once per clone). A push goes out only once it passes there.
- The tests of the area changed run and pass; a new behaviour has a test.
- A UI change is reviewed against the `frontend-design` skill and seen in an offscreen render (`tools/shell-render`), in the default theme at least; a changed flow is walked end to end, including the cancel, the wrong answer and the empty state. No later pass looks at it again before a patch release.
- New interface text goes through the catalogs (`I18n.t`, `karchy-i18n`). The other languages may lack it: until it is translated it shows in English, which is fine on nightly.
- A change that touches root's code gets the root surface review of D-337 (`tests/root-surface.py`'s allowlist changes only with a reason).
- On main, `checks.yml`'s `vm` job installs the commit in a VM and updates nightly as published to it (`tests/vm-smoke.sh`, `docs/maintenance.md` › Releases); nightly waits for it.
- **A VM run before the push** when the change alters how a machine updates or starts: a migration (run it twice in the VM: the second run changes nothing), a retired or demoted package, a change to `karchy update`, the boot path (Limine, mkinitcpio, Plymouth, greetd, the session start), or the installer. Nightly machines take it within the hour.
- Docs, skills and `docs/maintenance.md` rows in the same commit as the behaviour they describe.

## The stable release pass

### Open the release issue

Right after a promotion, or as soon as main has something stable doesn't, open an issue from the **Stable release** template (Issues › New issue). It carries the `release-hold` label, so the daily promotion waits while it is open. Its checklist is this section; tick an item only when it was done on the candidate, with its evidence in one comment per step (AGENTS.md's evidence rule: a skipped item stays unticked, with the reason). Keep the issue's **Result** line current, because it is what the maintainer reads first: "Ready to release: every step done, nothing open." or "Not ready:" and what is open.

Set the two ends:

```sh
S=$(git tag --list 'v[0-9]*' --sort=-v:refname | grep -v -- -rc | head -1)   # stable now
C=$(gh release download repo-nightly -p release -O - | sed -n 's/^COMMIT=//p')  # the candidate: nightly's commit
git log --oneline "$S..$C"
```

Pushes made during the pass (translations, fixes) move the candidate. Do the steps that push first (translations, then fixes found on the way), and the checks that look at the result (update, install, UI) on the last candidate. A fix pushed after those checks is checked again on its own: the steps its area touches, not the whole pass.

### 1. Scope

Read what changed and decide which steps have work to do:

```sh
tools/release-notes --previous "$S" "$C"          # what people will read
git diff --stat "$S" "$C" -- shell bin system config default install packaging migrations
```

Note in the issue each area that changed, and these in particular, which decide the depth of step 3 and whether step 6 applies: migrations (`migrations/`), the package set (`packaging/pkgbuilds/*`, `default/karchy/retired-packages`), the installer, the boot path, `karchy update` itself, and pinned or rebuilt upstream versions (`docs/maintenance.md`'s table).

### 2. Translations

Every language karchy ships besides English is complete and current for the candidate. While `default/i18n/` holds English alone, `tools/i18n-check` passing is the whole step.

- `tools/i18n-check` passes and its baseline (`tools/i18n-check.baseline`) didn't grow.
- `tools/i18n-coverage --summary` lists, per language in `default/i18n/`, what is missing (English added it), stale (English changed since it was translated: the old translation says the old thing), unstamped and wrong; `tools/i18n-coverage` lists each string. The pass leaves every language at all of its strings translated and current, with no error.
- Translated by an agent per language from `tools/i18n-coverage --todo <code>`, as `docs/development.md` › Fixing a translation says: placeholders (`%1`), plural forms (`plural.jq`), the language's glossary (`tools/i18n-glossary/<code>.tsv`) and the terms its catalog already uses; then `tools/i18n-coverage --stamp <code>`, `--check` and `--glossary <code>` (a term said otherwise is looked at, not changed blindly). Then `tests/languages.sh`, and Settings rendered in German (long words) and in each other script its languages use (CJK, for Japanese and Chinese) at the narrow width, looking for cut-off or overflowing text.

### 3. Updating from stable

The release's real path: a machine on `$S` takes `karchy update`. The updater that runs is `$S`'s, so this is the only way to see what machines will see.

In a VM installed from `$S` (keep one with a snapshot per release: `tools/vm snap stable-<version>`):

1. Make the person's setup not the default first: another theme, an edited keybinding, another regional format, and whatever the changed areas keep (a saved Wi-Fi network, a container, a VM). A release must keep what people set.
2. Point it at nightly, which holds `$C`, without changing channel: as root, change `repo-stable` to `repo-nightly` on the `Server` line of `/etc/pacman.d/karchy-server`. Then type `karchy update` in a terminal, as the docs say, and keep the output. `karchy channel set nightly` would install `$C` itself, and the update after it would be `$C`'s updater, not `$S`'s.
3. Check, from the output and the guest:
   - The retired packages listed are removed, and nothing else; demoted ones stay, explicit.
   - Each new machine and user migration ran once and logged success; `karchy update` again runs none and installs nothing.
   - No `.pacnew` left in `/etc` for a file karchy manages (`find /etc -name '*.pacnew'`).
   - Restart: the disk password screen, sign-in, the desktop, the shell with no QML errors (`journalctl --user -b | grep -iE 'qml|quickshell'`), Hyprland with no config errors (`hyprctl configerrors`).
   - What step 1 set is still set.
4. When migrations or the package set changed, also update from the stable release before `$S` (machines skip releases) and boot the pre-update snapshot from the boot menu once, to see the way back works.

### 4. The README and docs, as written

On the VM step 3 updated, a smoke review as someone new to karchy meets it: read the README and the guides under "Using karchy" in `docs/README.md` (installing, using, recovery, keybindings), and try what they tell a person to do, exactly as written:

- Every command they give runs and does what the text says, typed the way a person types it (`karchy update`, `karchy channel`, `karchy channel set stable`, not the binary behind it). A command for another computer (the README's theme lines) is run where it says: on Windows in Windows Terminal with PowerShell, and in a Linux terminal, with `repo-stable` in the address changed to `repo-nightly` so it fetches the candidate.
- Every place they send people (a menu entry, a Settings page, a key) is where the text says and is called what the text calls it.
- The pictures (`docs/screenshots`, the README's demo, the theme previews) still show what people see; those that don't are retaken (`tools/readme-shots`, `tools/readme-demo`, `tools/theme-previews`). Pictures taken on a VM that came from nightly show nightly's version: retake them on stable after the promotion.

What doesn't work as written is fixed, in karchy or in the text, before sign-off.

### 5. The release notes, docs and skills

- `tools/release-notes --previous "$S" "$C"` read as a person will: every line says what karchy does now; a subject that reads wrong gets a line in `.github/release-notes-overrides`.
- Known issues are stated as plain facts with what to do instead.
- The docs, the skills (`tests/agent-skills.sh`) and `docs/maintenance.md`'s rows match the candidate.

### 6. When the installer or the package set changed

Only then, as step 1 decides:

- A fresh install of the candidate, as `.agents/TESTING.md` › Full checks does it: a new VM, the installer form, the first start, then the Milestone 1 checklist's items for the areas that changed (all of it when the installer changed).
- `tools/footprint` in the updated VM, compared with `$S`'s in `docs/evidence/footprint/`: a new package in the base or memory up by more than a few percent is named in the issue with why; the base stays small (AGENTS.md).

### 7. Sign-off

The maintainer reads the issue and closes it. Closing lifts the hold: the bot promotes once nightly has gone 7 days without a change. When the last pushes of the pass were fixes the pass checked again, translations or text, the maintainer may instead promote the checked commit at once (Actions › promote › Run workflow, "Promote now", with the commit). Then open the next release's issue.

Agents do the steps and report in the issue; they don't close it, remove its label, or promote (AGENTS.md › Delivery).

## The urgent path

A fix that can't wait a week (a security fix, a machine that won't start): checks pass, step 3's update from `$S` in a VM (update, restart, desktop up), and a short release notes read. Then "Promote now" with the commit. The rest of the pass happens in the next release's issue, which stays open.

## A new minor or major version

The stable pass with every step, whatever changed, then the full review below, plus:

- An introduction above the generated list: what the version brings since the last minor or major version, in a few lines, and what someone on the release before has to do, if anything. An agent may write it.
- The tag, by hand, once the maintainer has closed the release issue, on a commit nightly has published: `git tag -a v0.2.0 -m "karchy 0.2.0" <commit>` and `git push origin v0.2.0`, by the maintainer or by an agent with the maintainer's go-ahead (`docs/maintenance.md` › Releases). A tag publishes only when its commit is on main, its checks passed and no issue is labelled `release-hold`, so a tag pushed while the release issue is open waits: its run fails, says which issue holds it, and is run again once the issue is closed. Once the release page is written, the introduction goes above its list (`gh release edit`).

Real computers are nightly's: the maintainer runs nightly, and a version is made from what nightly has been, so a release has no hardware pass of its own (D-357).

### The full review

What each change already had before nightly, done again across the whole release, since changes meet each other only there:

- **A fresh install** of the candidate and the whole Milestone 1 checklist (`.agents/TESTING.md` › Full checks).
- **User flows and the UI/UX pass:** each surface that changed since the last minor version walked end to end in the VM, from where a person would start (the menu, the bar, Settings' search) to done, including the wrong answer, the cancel and the empty state; reviewed against the `frontend-design` skill and AGENTS.md's UI rules; seen in the default theme, a light theme, a contrast theme (Settings › Accessibility), at the narrow width, and in a translated language when karchy ships one; rendered from the candidate and from the last release side by side in the issue. Anything that got worse is fixed or is the maintainer's call.
- **Root surface and security:** `git diff` of `tests/root-surface.allow` and every change to code root runs, read by an independent reviewer (another agent or model than the one that wrote it), with what it found in the issue. Nothing new writes into a person's home as root, or runs code from `$KARCHY_PATH` as root (D-50, D-55).
- **Footprint:** `tools/footprint` compared with the last release's in `docs/evidence/footprint/`: idle memory, disk, installed packages, units, boot time, each change named with its reason.

## Evidence

The release issue holds the evidence: command output, screenshots, the footprint report and the reviewer's findings, or links to them. Pictures that stay with the release (footprint trends, docs screenshots) are committed under `docs/evidence/` and `docs/screenshots/`.
