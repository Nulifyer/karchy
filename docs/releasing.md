# Releasing

How a change reaches people. Nightly takes every push to main once its checks pass; stable takes nightly when the maintainer says it is ready (D-381). The mechanics, tags, the promotion bot and its issues are in `docs/maintenance.md` › Releases.

| Where it goes | When | What it gets |
| --- | --- | --- |
| nightly | every push to main | [Every push](#every-push): the change's own checks and tests, and `checks.yml`, whose VM job installs the commit and updates both nightly and stable as published to it |
| stable, the next patch version | the maintainer's word: "Promote now", or by itself once nightly has gone 7 days without a change | Nothing more: nightly's checks, the maintainer's use of nightly, and the VM job's update from stable are the release's checks |
| a minor or major version (`0.3.0`) | the maintainer's word | The same, plus a tag by hand and a few lines above the release notes |

The checks happen change by change, before nightly: each UI change is reviewed and walked when it is made, each change to root's code is read when it is made, each change to how a machine updates or starts runs in a VM before its push, and on main every commit is installed fresh and updated from both nightly and stable in VMs before nightly publishes it. The maintainer runs nightly every day. A release is that commit, moved to stable: it has no checklist of its own and no release issue.

## Every push

What AGENTS.md asks of every change, which `checks.yml` enforces where it can:

- One logical change per commit, with a `type(scope): sentence` subject; `checks.yml` passes (`commit-subjects`, the tests, `lint` for shellcheck and the config files' validators, `root` for code root runs, `tools/i18n-check`). `tools/checks` runs all of `checks.yml` but the VM job on this computer, each job in a container of what GitHub runs it on ([Working on karchy](development.md#the-checks-before-a-push)), in about 3 minutes (the first time, and once a week, about 3 more to make the runner image), and the pre-push hook runs it on the commit being pushed (`git config core.hooksPath .githooks`, once per clone). A push goes out only once it passes there.
- The tests of the area changed run and pass; a new behaviour has a test.
- A UI change is reviewed against the `frontend-design` skill and seen in an offscreen render (`tools/shell-render`), in the default theme at least; a changed flow is walked end to end, including the cancel, the wrong answer and the empty state.
- New interface text goes through the catalogs (`I18n.t`, `karchy-i18n`). A language that lacks it shows English until it is translated (`tools/i18n-coverage --todo <code>`, `docs/development.md` › Fixing a translation).
- A change that touches root's code gets the root surface review of D-337 (`tests/root-surface.py`'s allowlist changes only with a reason).
- **A VM run before the push** when the change alters how a machine updates or starts: a migration (run it twice in the VM: the second run changes nothing), a retired or demoted package, a change to `karchy update`, the boot path (Limine, mkinitcpio, Plymouth, greetd, the session start), or the installer.
- Docs, skills and `docs/maintenance.md` rows in the same commit as the behaviour they describe. A command the docs tell people to type is typed as the docs say it.
- On main, `checks.yml`'s `vm` job runs `tests/vm-smoke.sh` three ways side by side: a fresh install of the commit, nightly as published updated to it, and stable as published (installed by stable's own installer) updated to it with `karchy update`, as stable's machines will be when the commit is promoted. Each signs in and checks the system, the shell and Hyprland; the updates also check that every migration ran once, that no `.pacnew` is left, and that a second update has nothing to do. Nightly waits for all three.

## Stable

When the maintainer finds nightly ready, stable takes it: Actions › promote › Run workflow with "Promote now" (nightly's newest commit, or one given), or an agent runs it with the maintainer's go-ahead. Without that, the daily run moves stable once nightly has gone 7 days without a change. Either way the commit's `checks` must have passed, VM job included.

Something wrong that must not reach stable: open an issue for it and label it `release-hold`. That stops the daily run and any tag pushed by hand until the issue is closed or loses the label ("Promote now" goes past it).

After a promotion, pictures taken on nightly that show its version (`docs/screenshots`, the README's demo) can be retaken on stable (`tools/readme-shots`, `tools/readme-demo`).

## A new minor or major version

The maintainer says which commit (usually what nightly holds) becomes `vX.Y.0`. Then, by the maintainer or an agent with the maintainer's go-ahead:

1. Read `tools/release-notes --previous <stable tag> <commit>` as a person will: a subject that reads wrong, or a line about the checks or tools alone, gets a line in `.github/release-notes-overrides`, pushed before the tag.
2. Tag the commit, which nightly has published and whose checks passed: `git tag -a vX.Y.0 -m "karchy X.Y.0" <commit>` and `git push origin vX.Y.0`. `release.yml` publishes it, writes the release page and builds the ISO.
3. Put a few lines above the generated list (`gh release edit`): what the version brings since the last minor or major version, and what someone on the release before has to do, if anything.

The bot's later promotions carry on from the new version as its patch releases.
