---
name: Stable release
about: The checks before the next stable release (docs/releasing.md). Stable waits while this is open.
title: "Stable release after <current stable tag>"
labels: release-hold
---

**Stable does not change while this issue is open.** Closing it releases: the bot moves stable to nightly's commit once nightly has gone 7 days without a change.

**Result:** in progress
<!-- Agents keep this line current. "Ready to release: every step done, nothing open." or "Not ready: <what is open>." -->

- **Maintainer:** read the Result line. Close the issue to release, or leave it open to wait.
- **Agents:** do each step as `docs/releasing.md` › The stable release pass says, tick it, and put its evidence in one comment. A skipped step stays unticked, with the reason. Don't close the issue.

Stable now: 
Candidate (nightly's commit): 

- [ ] 1. Scope: what changed since stable
- [ ] 2. Translations
- [ ] 3. The update from stable, in a VM
- [ ] 4. README and docs, tried as written
- [ ] 5. Release notes, docs and skills
- [ ] 6. Fresh install and footprint (when the installer or the package set changed; otherwise say neither changed)
