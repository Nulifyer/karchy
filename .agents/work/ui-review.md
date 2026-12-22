# UI flow review: the user's answers

Status: blocked
Owner: coordinating agent
Repository: karchy (`shell/`, `bin/karchy-settings-*`)
Base: main
Project: [PLAN.md](../PLAN.md)
Request source: user, 2026-12-02: a review of every user flow on every screen, then an audit against the `frontend-design` skill, then "the rest seem fine, lets do that" (D-253, D-261, D-268).

## Goal
Every flow on every screen works and reads the way people expect, with the features the user approved from the review built.

## Acceptance checks
- [x] The fixes and all approved features (D-254 to D-269) are on main, checked in a VM and published on nightly.
- [ ] The user has answered the questions under Risks and unknowns, and each answer that changes something is built.
- [ ] Secure Boot set-up and "Restart into firmware settings" have run on real firmware.

## Scope
In: the open questions below, and what the answers change.
Out: accessibility beyond text size (user: low priority; later built as D-341), and what D-253 rejected.

## Current state
Phase: built; waiting for the user.
Dependencies: the user's answers; a computer with real firmware.
Integration: done for everything built.
Next action: ask the user the questions below, a few at a time, each with a picture of the screen it is about.

## Decisions
| Decision | Reason | Evidence |
|---|---|---|
| Features and answers so far | the user's | D-253 to D-269 in `../reference/decisions.md` |

## Findings
| Finding | Evidence | Status |
|---|---|---|
| In a Settings question, the pointer resting on a button decides which button is selected until it moves | `../archive/ui-review-2026-12-02.md` | open, small |
| In Files, picking another sort key keeps the direction, so Downloads then Name gives Z to A, as Explorer does | same | open, may stay |

## Changes
| Path or artifact | Change | Verification |
|---|---|---|
| main | three waves, 2026-12-02 and 12-03 | per stream in `../archive/ui-review-2026-12-02.md` |

## Risks and unknowns
Questions for the user. What is built stands until answered:
- Printers: a printer that cups-browsed added comes back seconds after Remove on a trusted network. The page reads its state when opened and after each action, not live. Is that enough?
- Startup apps: terminal apps are left out of Add. Keep?
- Low disk: warnings under 5% and 2 GB, then under 1% and 500 MB, the second through Do not disturb. Right levels?
- Welcome: it floats in front while Try opens things behind it. Reworked since (D-373); still wanted this way?
- Settings search: Ctrl+F, and results replace the page list, as in GNOME, rather than a dropdown as in Windows. Keep?
- Keyboard layouts: the switch key is Left Alt + Left Shift, and the sign-in screen starts with the install's layout. Keep?
- Keybindings: should a note say why Super+Left is on two actions?
- The bar's panel says "Display" and the Settings page "Displays". Keep both?
- The administrator's password card names the action's publisher ("The systemd Project"), since polkit doesn't say which program asked. Enough?
- Secondary text on a selected row is held to 4.5:1, which in low-contrast themes puts it close to body text. Keep, or hold it only on hover and focus fills?
- Containers: the log scrolls in a box inside the page. Show it in full at the page's end instead?
- Image picker: should Browse… and Delete theme… have keys?
- Secure Boot: Set up and Enroll ask nothing first. Keep?
- Reminders: Snooze is 5 minutes with no choice of times. Keep?

Not run: Docker as the Containers engine, a private SSH theme address, a key's removal from the agent in a desktop session, firmware restart where logind answers "challenge" or "na".
