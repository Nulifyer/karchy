# Project status

Updated: 2026-12-21

## Project state

Phase: 4 and 5, real hardware (`PLAN.md`). karchy is released: v0.3.0 is on stable (2026-12-19), and nightly takes every push to main. The desktop and the laptop both run it.

Verified: installs, updates from nightly and from stable, sign-in and the shell, by `checks.yml`'s VM job on each commit on main. Everything in `docs/components.md` is built; Settings, Files, Task manager, Quick install, the VMs and Containers apps and agent screens are karchy's own. English is the only language shipped; six translations wait on the branch `t3/language-packs`, local to this checkout (D-349).

Not verified: most of what only real hardware shows, in `reference/hardware-checks.md`.

## Active tasks

- [Omarchy changes pulled in by hand](work/omarchy-pull.md), coordinating agent, active
- [Files: performance pass](work/files-search-performance.md), coordinating agent, active
- [UI flow review: the user's answers](work/ui-review.md), coordinating agent, blocked
- [Security pass](work/security-pass.md), coordinating agent, blocked

## Next action

The coordinator measures karchy's start-up (the Omarchy task's next step), unless the user picks the Files performance pass first.

## Blockers

- The user: questions in the UI review, security, Omarchy and Files tasks, the signing key's move into the `release` environment, and the hardware checks on the laptop and the desktop.
- GitHub leftovers for the user: the `probe` workflow, active with no file in the repository, and the `ci-clock` stack on the Portainer server (D-227; not checked from here).

## Verification

The gates in `TESTING.md` pass on main: `tools/checks` runs before every push, and GitHub's `checks` run with its VM job after it. `gh run list --branch main` shows the revision it last passed at.
