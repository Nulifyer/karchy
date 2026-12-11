# Stable release 0.1.1 (the pass after v0.1.0)

Request (user, 2026-12-11): finish getting nightly right (the themes scripts for other computers work from the README's line), then "sync that over to a new stable". Chosen: the full stable release pass (`docs/releasing.md`), and the agent runs "Promote now" with the checked commit once the pass passes (user's go-ahead in this session); the user closes the issue.
Tracker: https://github.com/Nulifyer/karchy/issues/29 (label `release-hold`). Evidence goes there as comments.
Owner: this session (Claude, T3 thread on karchy main).

## Ends

- `$S` = `v0.1.0` (`f46c5eb6`, 2026-12-02). No stable release before it, so step 3's "release before `$S`" is not applicable.
- `$C` = nightly's commit; `452d6ab5` (share-themes channel fix) once published. Any fix pushed during the pass moves it.

## Scope (step 1)

582 commits. Changed: 15 migrations (5 machine, 10 user), `compsize` retired, packages (karchy, -desktop, -settings, -files, -vm, -laptop, -hyprland-titlebars, -containers-app, new -task-manager, -input-cjk, -lang), 68 files under `system/`, the installer (9 files), `karchy-update`, `tests/root-surface.allow`. Only English in `default/i18n/`.

## Acceptance

Every item of #29 ticked with evidence, or unticked with the reason, then Promote now on the checked commit. Plus: the README's Windows and Linux theme lines work once stable has them (re-run in `guget-win11` after promotion).

## Resources

- `~/VMs/karchy-stable` snapshot `stable-0.1.0-fresh` (a fresh 0.1.0 install) for step 3; take `pre-update` before updating.
- `~/VMs/guget-win11` snapshot `before-karchy-themes`; pwsh 7.7.1 and portable Windows Terminal in `C:\kt`; job server `~/.cache/claude-guget-win/server.py` + `winjob.sh`; typing through QMP: scratchpad `qtype.py`.
- `tools/vm` VMs in `~/.local/state/karchy-vm` for the fresh install (step 4).

## State (2026-12-11, done)

Completed: the user closed #29.

- Promoted fb3b7fda as v0.1.1 (stable repo, release notes, ISO). The README's theme lines from stable work on Windows 11 (Windows Terminal, PowerShell 7, VS Code themed) and Linux (Debian container, Alacritty themed).
- Fixes from the pass: `karchy channel set` runs migrations (d8e7fb2d); Power fields (27cf629b), Storage card (c37388e6), switch alignment (5f058888), Sharing wrap (230ad0f2), Printers focus (328e8b74); notes (df0f151c, 0da000c2).
- Found after promotion: `karchy update` typed bare printed its usage in 0.1.1 (35ddcd1b split args forms inside brackets). Fixed in b20b12ad with `tests/karchy-dispatch.sh`; on nightly as 0.1.1.r3.g637582f3. Reaching stable is the user's call (Promote now, or the quiet week).
- Docs screenshots retaken on 0.1.1 stable (637582f3); updates.png kept, as the VM's history showed the nightly hop.
- The stable pass is now the light one (18f82ce3, D-356): the README and docs run as written is its new step 4.
- Left with the user: the locale-generate polkit action open to any active account (review finding 4); UI items 5-15 in #29. UI renders with host data stay in `out/release-0.1.1/ui/`, off GitHub.
