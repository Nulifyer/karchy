# Project records

These files hold karchy's agreed goal, decisions, status, checks, task ledgers and upkeep list. Git holds the past.

Read `AGENTS.md` in the repository root first, then these in order, and stop once you have what the work needs:

1. `PLAN.md`: goal, scope, boundaries and phases.
2. `DECISIONS.md`: the binding choices, one line each. `reference/decisions.md` has each one in full; read an entry there before changing what it decides (`grep '| D-217 ' .agents/reference/decisions.md`).
3. `STATUS.md`: verified state, active tasks and the next action.
4. `TESTING.md`: how to prove a change works.
5. `UPKEEP.md`: the by-hand items to recheck and when they were last checked. `docs/maintenance.md` › Register says what to do about each.
6. Only the ledger in `work/` for your task.

Before changing an area, search these files for it, for example `grep -ri titlebar .agents --include='*.md'`.

Other folders: `reference/` holds facts later work relies on (decisions in full, checks by area, checks on real hardware), `research/` the studies decisions cite, and `archive/` closed work, read only for a question about the past.

## Maintenance rules

- Each fact lives in one file. A project file names a task in one line and links its ledger in `work/`; the ledger holds the task's goal, checks, state and local decisions.
- Edit in place: replace stale lines, and never add a section per date, session or release. What was built and checked belongs in the commit message, not in `STATUS.md`.
- `STATUS.md` keeps its sections: Project state, Active tasks (link, owner, status), Next action, Blockers, Verification.
- A ledger keeps its template's sections in order, and its `Status:` is exactly `active`, `blocked`, `complete` or `dropped`. When it closes, its lasting decisions move to `DECISIONS.md` and it moves to `archive/`.
- One line per decision in `DECISIONS.md`, with the next free D-number: code, tests and docs cite these numbers, so they never change. The specification goes to the docs that own the area. A replaced decision moves to Superseded decisions as one line.
- In `UPKEEP.md`, `Version` is what is in use. A newer version found but not taken goes in `Note` as `behind: <version>`.
- A check only real hardware can make goes in `reference/hardware-checks.md`; take the line out once it passed.
- Keep user-added sections.
- Commits and pushes follow `AGENTS.md` › Delivery.
