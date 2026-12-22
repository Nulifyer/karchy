# Security pass

Status: blocked
Owner: coordinating agent; the user decides what to fix
Repository: karchy
Base: the pass read `0e300623`
Project: [PLAN.md](../PLAN.md)
Request source: user, 2026-12-15: "do a security pass over this project and this system host is running karchy but not the latest nightly. this is findings only at this time"; 2026-12-16: "go ahead" to the numbered fixes.

## Goal
A ranked list of security findings for karchy and the desktop it runs on, each with evidence, and the fixes the user approved.

## Acceptance checks
- [x] The repository and the desktop are reviewed, each finding re-read in the code.
- [x] The approved fixes (S1, S2, S5, S6, F1, F2, F5, F6, P1 to P4, C1, L1, V1, V3, N1) are on main, each with a test, and published.
- [ ] The user has done, or declined, the two steps under Current state.
- [ ] What rests on inference is confirmed or refuted in a throwaway VM (T2, T3, T5, T7 and T9 below).

## Scope
In: the whole repository, and the installed system on the desktop, read-only.
Out: Omarchy's own packages, Quickshell and Hyprland internals, T3 Code (its LAN address is the user's intent).

## Current state
Phase: fixes shipped; the rest is the user's, or tests nobody has asked for.
Dependencies: the user.
Integration: done.
Next action: the user (1) narrows the `gh` token on the desktop, which can publish to both channels (S2, S3), and (2) runs `gh secret set KARCHY_SIGNING_KEY --env release` with the key's backup, where the NAS is mounted (GitHub gives no secret back, so an agent can't copy it). The environment is limited to `main` and `v*` since 2026-12-22. Once a nightly has been signed from it, an agent deletes the repository secret, which a workflow on any pushed branch can read until then (S1).

## Decisions
| Decision | Reason | Evidence |
|---|---|---|
| No signing key is made or rotated, and no leak drill is prepared (S4) | user, 2026-12-16 | `../archive/security-pass-2026-12-15.md` › Decisions |
| `net=user` stays a VM's default; `net=passt` leaves out this computer's services | user, 2026-12-16 | D-371 |
| The password card has no "who asked" line | the kernel names python3 for the real asker and an impostor alike | archive, same section |
| The full-control prompt doesn't name the account | user, 2026-12-16: one person per computer | archive › Risks |

## Findings
| Finding | Evidence | Status |
|---|---|---|
| S3: the release gates show that things run, not what changed; the desktop's `gh` token skips them | archive › Findings | open, the user's |
| F3: Files runs a program on double-click when its execute bit is set, and on exFAT and NTFS every file has it | same | open, not in the approved list |
| F4: Extract replaces an existing file without asking and checks no free space | same | open, not in the approved list |
| N2: encrypted DNS falls back to the network's DNS after two failures | same | by design; the fallback is shown now |
| N3: the VPN guard has an output hook only, so forwarded VM or container traffic may leave with it closed | same | inferred, see T9 |
| V2, P5, P6, F7, L2, H2 to H5: low or informational | same | V2's container labels fixed as C1; the others open |

## Changes
| Path or artifact | Change | Verification |
|---|---|---|
| main, `de008d16..230d8c34` | the approved fixes | per commit in the archive › Changes |

## Risks and unknowns
- T2: how long polkit keeps an approval, from Quick install to a second program within 5 minutes.
- T3: what the prompt socket catches while `sudo -v` is being typed, and how its card compares with a real one.
- T5: the passwordless helpers under hostile process state (closed fds, file size limits), with `pacman -Qkk` after.
- T7: the lock with a lid close and suspend on a stopped shell, and a shell killed while locked.
- T9: the VPN guard with a forwarded veth in a network namespace.
- Not reviewed: `install/disks.sh`, Secure Boot and limine set-up, `karchy-printing`, Settings pages other than Network, Users, Security and Appearance, the tray, agent screens.
