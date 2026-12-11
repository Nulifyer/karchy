# Releasing

How much checking a change gets before it reaches people, by where it goes. Nightly takes every push to main once its checks pass; stable takes nightly's newest commit once nightly has gone 7 days without a change (D-228). The mechanics, tags, the promotion bot and its issues are in `docs/maintenance.md` › Releases. This file is what people and agents do around them (D-347).

| Where it goes | Who runs it | What it gets |
| --- | --- | --- |
| nightly, every push to main | whoever pushes | [Every push](#every-push): the change's own checks, its tests, and a VM run when it changes how a machine updates or boots |
| stable, the next patch version | the maintainer, with agents doing the steps | [The stable release pass](#the-stable-release-pass), tracked in a release issue that holds the promotion until it is closed |
| stable at once ("Promote now") | the maintainer | [The urgent path](#the-urgent-path): the update checked in a VM, the rest in the next pass |
| a minor or major version (`0.2.0`) | the maintainer, tagged by hand | [A new minor or major version](#a-new-minor-or-major-version): the full pass, plus the real machines |

Nightly runs on real computers too, the maintainer's among them, so "lighter" means fewer checks across the whole release, not untested changes.

## Every push

What AGENTS.md asks of every change, which `checks.yml` enforces where it can:

- One logical change per commit, with a `type(scope): sentence` subject; `checks.yml` passes (`commit-subjects`, the tests, `lint` for shellcheck and the config files' validators, `root` for code root runs, `tools/i18n-check`). `tools/checks` runs all of `checks.yml` but the VM job on this computer, each job on a clean environment with a home of its own, in about a minute and a half, and the pre-push hook runs it on the commit being pushed (`git config core.hooksPath .githooks`, once per clone). A push goes out only once it passes there.
- The tests of the area changed run and pass; a new behaviour has a test.
- A UI change is reviewed against the `frontend-design` skill and seen in an offscreen render (`tools/shell-render`), in the default theme at least.
- New interface text goes through the catalogs (`I18n.t`, `karchy-i18n`). The other languages may lack it: until it is translated it shows in English, which is fine on nightly.
- A change that touches root's code gets the root surface review of D-337 (`tests/root-surface.py`'s allowlist changes only with a reason).
- On main, `checks.yml`'s `vm` job installs the commit in a VM and updates nightly as published to it (`tests/vm-smoke.sh`, `docs/maintenance.md` › Releases); nightly waits for it.
- **A VM run before the push** when the change alters how a machine updates or starts: a migration (run it twice in the VM: the second run changes nothing), a retired or demoted package, a change to `karchy update`, the boot path (Limine, mkinitcpio, Plymouth, greetd, the session start), or the installer. Nightly machines take it within the hour.
- Docs, skills and `docs/maintenance.md` rows in the same commit as the behaviour they describe.

## The stable release pass

### Open the release issue

Right after a promotion, or as soon as main has something stable doesn't, open an issue from the **Stable release** template (Issues › New issue). It carries the `release-hold` label, so the daily promotion waits while it is open. Its checklist is this section; tick an item only when it was done on the candidate, with its evidence in a comment (AGENTS.md's evidence rule: a skipped item stays unticked, with the reason).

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

Note in the issue each area that changed, and these in particular, which decide the depth of the rest: migrations (`migrations/`), the package set (`packaging/pkgbuilds/*`, `default/karchy/retired-packages`), code root runs (`system/`, `/usr/lib/karchy` helpers, polkit rules, sudoers), the installer, the boot path, `karchy update` itself, and pinned or rebuilt upstream versions (`docs/maintenance.md`'s table).

### 2. Translations

Every language karchy ships besides English is complete and current for the candidate. While `default/i18n/` holds English alone, this step is the first item.

- `tools/i18n-check` passes and its baseline (`tools/i18n-check.baseline`) didn't grow.
- `tools/i18n-coverage --summary` lists, per language in `default/i18n/`, what is missing (English added it), stale (English changed since it was translated: the old translation says the old thing), unstamped and wrong; `tools/i18n-coverage` lists each string. The pass leaves every language at all of its strings translated and current, with no error.
- Translated by an agent per language from `tools/i18n-coverage --todo <code>`, as `docs/development.md` › Fixing a translation says: placeholders (`%1`), plural forms (`plural.jq`), the language's glossary (`tools/i18n-glossary/<code>.tsv`) and the terms its catalog already uses; then `tools/i18n-coverage --stamp <code>`, `--check` and `--glossary <code>` (a term said otherwise is looked at, not changed blindly). Then `tests/languages.sh`, and Settings rendered in German (long words) and in each other script its languages use (CJK, for Japanese and Chinese) at the narrow width, looking for cut-off or overflowing text.

### 3. Updating from stable

The release's real path: a machine on `$S` takes `karchy update`. The updater that runs is `$S`'s, so this is the only way to see what machines will see.

In a VM installed from `$S` (keep one with a snapshot per release: `tools/vm snap stable-<version>`):

1. Make the person's setup not the default first: another theme, an edited keybinding, a Do not disturb priority app, another regional format, a saved Wi-Fi network, a container and a VM if those areas changed. A release must keep what people set.
2. Point it at nightly, which holds `$C`, without changing channel: as root, change `repo-stable` to `repo-nightly` on the `Server` line of `/etc/pacman.d/karchy-server`. Then run `karchy update` in a terminal and keep the output. `karchy channel set nightly` would install `$C` itself, and the update after it would be `$C`'s updater, not `$S`'s.
3. Check, from the output and the guest:
   - The retired packages listed are removed, and nothing else; demoted ones stay, explicit.
   - Each new machine and user migration ran once and logged success; `karchy update` again runs none and installs nothing.
   - No `.pacnew` left in `/etc` for a file karchy manages (`find /etc -name '*.pacnew'`).
   - Restart: the disk password screen, sign-in, the desktop, the shell with no QML errors (`journalctl --user -b | grep -iE 'qml|quickshell'`), Hyprland with no config errors (`hyprctl configerrors`).
   - What step 1 set is still set.
4. When migrations or the package set changed, also update from the stable release before `$S` (machines skip releases) and boot the pre-update snapshot from the boot menu once, to see the way back works.

### 4. A fresh install

The installer and first start on the candidate, as `.agents/TESTING.md` › Full checks does it: a new VM, the installer form, the first start, then the Milestone 1 checklist's items for the areas that changed. With the installer or the package set changed, the whole checklist.

### 5. User flows and the UI/UX pass

For each surface that changed (from step 1), as a person meets it:

- Walk the flow end to end in the VM: what someone wants to do, from where they'd start (the menu, the bar, Settings' search), to done, including the wrong answer, the cancel and the empty state. The flows already written down in `.agents/TESTING.md` and the task records are run again where their area changed.
- Review it against the `frontend-design` skill and AGENTS.md's UI rules: Windows' wording and layout unless karchy behaves differently, sparse text, no "not yet" wording, keyboard only (Tab, Esc, Enter), tooltips on icon-only controls.
- Look at it in the default theme, a light theme, a contrast theme (Settings › Accessibility), at the narrow width, and in a translated language when karchy ships one.
- Compare with `$S`: render the same pages from both and put them side by side in the issue. Anything that got worse is fixed or is the maintainer's call.
- Retake the pictures in `docs/screenshots` (`tools/readme-shots`), the README's demo (`tools/readme-demo`) and the theme previews (`tools/theme-previews`) when what they show changed.

### 6. Root surface and security

- `git diff "$S" "$C" -- tests/root-surface.allow` and every change to code root runs, read by an independent reviewer (another agent or model than the one that wrote it), with what it found in the issue.
- Nothing new writes into a person's home as root, or runs code from `$KARCHY_PATH` as root (D-50, D-55).

### 7. Footprint

`tools/footprint` in the updated VM, compared with `$S`'s in `docs/evidence/footprint/`: idle memory, disk, installed packages, units, boot time. A new package in the base or memory up by more than a few percent is named in the issue with why; the base stays small (AGENTS.md).

### 8. Docs, skills and the release notes

- `tools/release-notes --previous "$S" "$C"` read as a person will: every line says what karchy does now; a subject that reads wrong gets a line in `.github/release-notes-overrides`.
- Known issues are stated as plain facts with what to do instead.
- The docs, the skills (`tests/agent-skills.sh`) and `docs/maintenance.md`'s rows match the candidate.

### 9. Sign-off

The maintainer reads the issue and closes it. Closing lifts the hold: the bot promotes once nightly has gone 7 days without a change. When the last pushes of the pass were translations or text alone, the maintainer may instead promote the checked commit at once (Actions › promote › Run workflow, "Promote now", with the commit). Then open the next release's issue.

Agents do the steps and report in the issue; they don't close it, remove its label, or promote (AGENTS.md › Delivery).

## The urgent path

A fix that can't wait a week (a security fix, a machine that won't start): checks pass, step 3's update from `$S` in a VM (update, restart, desktop up), and a short release notes read. Then "Promote now" with the commit. The rest of the pass happens in the next release's issue, which stays open.

## A new minor or major version

The whole pass with every step, whatever changed, plus:

- `.agents/TESTING.md` › On the real machines, on both machines, after updating them to the candidate.
- A fresh install from the candidate's ISO on real hardware.
- Release notes written by a person above the generated list.
- The tag is the maintainer's (`docs/maintenance.md` › Releases).

## Evidence

The release issue holds the evidence: command output, screenshots, the footprint report and the reviewer's findings, or links to them. Pictures that stay with the release (footprint trends, docs screenshots) are committed under `docs/evidence/` and `docs/screenshots/`.
