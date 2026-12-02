# Each person's migrations

A change that alters files in a person's home or their user units ships a migration here in the same commit (D-198). Each person runs it once, as themselves, at login (`karchy-migrate.service`) and in their own `karchy update`, so it never uses `sudo`.

- **Name:** `<unix time>-<what it does>.sh`, the time it was written (`date +%s`), so the names sort and run in the order they were written.
- **Idempotent:** it may meet files that are already new.
- **Both parts:** a change that also alters the computer ships one in `../machine/` under the same name. A person's part must work whether or not the computer's part has run yet.

A new account marks every migration shipped at the time as done without running it (`karchy-migrate baseline`, and the marks in `/etc/skel`). Once every karchy computer has run a migration it can be deleted (D-235). The rules: `docs/maintenance.md` › Changes pacman can't make.
