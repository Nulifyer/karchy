# Containers and Virtual machines: states, cleanup and flow polish

Owner: coordinating agent (thread of 2026-12-13). Two workers return to this owner: Containers (main checkout) and Virtual machines (own worktree, commits cherry-picked onto main).
Request (user, 2026-12-13): "Have fable review the visuals of the container and VM windows we made under different States of compose or single containers. It feels like it needs some Polish in the user flows and features. You can investigate Podman desktop for what it offers." After the review: "Fable can review the existing bar panels on the main screen. Also I like these ideas. Approved." The approval covers every item of Fable's review, including the problem mark on the bar icon (a bar-module change, which AGENTS.md reserves for the user).

Decision: D-361.

Review and evidence (outside the repo, session scratchpad; copy what a commit needs into `out/`):
- Fable's review: `/tmp/claude-1000/-home-kyle-Projects-karchy/9c891af5-2341-4eb4-be25-382de62a81e8/scratchpad/fable-review.md` (windows, then "Bar panels").
- Competitor research: same folder, `research-podman-docker-desktop.md`.
- Screenshots: same folder, `shots/` (`c/` Containers, `v/` VMs, `p/` bar panels live).
- Staged test state on kdesk (Podman, rootless): Compose projects `review-shop` (3/3 up), `review-blog` (web up, migrate exit 1, worker `restart: always` exiting 2 every ~3 s), `review-worker` (0/2, stopped); singles `review-site` (port 8094), `review-unhealthy` (health cmd false), `review-paused`, `review-created`, `review-oom` (exit 137), `review-batch` (exit 0); volume `review-orphan`. The user's own containers (`juiced-kdesk`) and projects (`blog-dev`, `docreader`, `docreader-demo`) are theirs: read only.

## Scope

Containers (`bin/karchy-containers`, `shell/plugins/containers/`):
1. Real state from one inspect per list read: health (healthy/unhealthy/starting), restart count and restarting, exit code, OOMKilled. Words: "Unhealthy", "Restarting", "Failed … (exit code N)", "Out of memory", "Stopped". A crash and a clean stop differ in icon or colour, not only text. 137 without OOMKilled is not "Forced to stop" by a person: say what happened ("Killed (exit code 137)").
2. `unpause`: a paused container's switch and primary button read Resume and run `unpause` (Podman and Docker both have it).
3. Images and Volumes as compact rows sorted by size, with a header total, All / Unused, and "Remove unused…" (one confirmation listing count and size). `<none>` images read "Untagged" with the short ID.
4. Prune moves out of the images list into a header action "Clean up…" whose confirmation states what goes and how much space returns.
5. Sidebar grouped by Compose project (`Model.group` exists), single containers apart; a scrollbar when the list overflows.
6. Projects page: live projects before Down ones; "2 of 3 running · 1 failed"; each project lists its services (link to the container page); home shown as `~`; the hard-coded "Up" (`Window.qml:996`) goes through I18n.
7. Logs: streamed (no 3-second re-read), monospace, filling the page's height, Copy and Find.
8. Container details: command, mounts, environment (values hidden behind a reveal), restart policy, ports.
9. Problem mark: the bar icon and the panel show when a container is unhealthy, restarting or failed since it last ran; wording per Fable's "Bar panels" section.
10. The panel's states agree with the window's (same Model functions).

Virtual machines (`bin/karchy-vm`, `shell/plugins/vms/`):
1. The list (window and panel) follows events instead of the 2-second timers (`vms/Window.qml:372`, `vms/Panel.qml:201`; AGENTS.md: long-running code reacts to events). Live CPU/memory figures may sample only while the page shows them, as Containers' stats stream does (D-265).
2. VM page: "Usage" for "Now"; settings split into Hardware and Advanced; one "Shut down to change settings." line; Grow and Choose… beside their values; Boot once from ISO moves to the ISO row; "QEMU, PID" leaves the first screen.
3. New VM: ISO first, filling name and system from the ISO's name when the user hasn't typed them; even row spacing; Name field a sensible width; "Starts with an empty disk" when no ISO.
4. Snapshots: a dated name filled in (Take snapshot works at once), newest first, and the restore confirmation offers to snapshot the current state first.
5. Restart (running VM) and Clone (stopped VM).
6. The panel's "Still running: it ignored the shutdown" state: check it is accurate and clears; per Fable's "Bar panels" section.

Out: a run-image form, an OS download list, pods, networks, Kubernetes.

## Acceptance

- Each scope item visible in `tools/shell-render` (offscreen, `--real` against the staged state for Containers, stand-ins plus real VMs for VMs), pictures saved, and the live window checked once on a hidden workspace of kdesk.
- `tests/containers-command.sh`, `bun tests/containers-model.js`, `tests/karchy-vm.sh` extended for the new fields, verbs and functions; `tools/i18n-check`; `tests/agent-skills.sh`; `karchy commands --check`.
- `skills/karchy-containers`, `skills/karchy-vms`, `docs/components.md`, the commands' headers and `default/i18n/en/*.json` updated in the same commits.
- `tools/checks` passes before any push.

## State (2026-12-13)

On main, not pushed, f1bec9ec..HEAD: every scope item above, then a busy/progress/result pass the user added ("Also consider button state, spinners, and indicators"): each action spins at once, the item says what is under way ("Starting…", "Shutting down… 0:23"), done only once the engine or `karchy vm` list shows it, a failure stays on its item with the reason and Try again, a result for another item is reported where the person is. `karchy vm` records busy and failed actions in `$XDG_RUNTIME_DIR/karchy-vm` (no home files). Shared changes: `shell/Commons/Color.qml` status colours clear 4.5:1 on a selected sidebar row (every theme), `shell/Ui/Button.qml` trailing-icon gap, `shell/Ui/BarIconButton.qml` `iconCenterX/Y`.

Checked: `tools/checks --commit a75363c1` 23/23; area tests (containers-command 41, karchy-vm 138, both model tests, i18n, agent-skills 194, busy-check, style-check); offscreen renders in `out/shell-render/containers-polish/` and `out/shell-render/vms-polish/` (both with `busy/`).

Not checked: the bar panels and bar dots (layer-shell, can't render offscreen; the containers panel's Try again isn't reachable by its h/l keys), real engine timing of done-on-next-read, a successful VM restart, a real 90-second "Didn't shut down".

Live on kdesk (2026-12-13, the checkout's shell run in place of the installed one): the Containers panel failed to load (two handlers set twice, from the busy pass), fixed in 11fe16a6; then the bar's amber dot, "8 running, 2 with problems" with the restarting and unhealthy containers first, and on a throwaway VM "Shutting down… 0:07" with the switch's spinner, then "Didn't shut down" with the VM icon's dot. The user chose "Running problems only" for the Containers dot (03b8ca6d). `tests/vm-smoke.sh` now fails on a shell plugin that doesn't load. Pushed to main at 2e3966fa; CI's checks (VM job included) and the nightly release passed on 41de82aa. Then the VMs panel's header counts VMs with a problem in the dot's colour and lists them first in their section, as Containers' does (e3bb8d2d; model test and qmllint, not seen live).

## Next action

None open. Left on kdesk for the user: the staged `review-*` containers, Compose projects and volume (removals were blocked here).
