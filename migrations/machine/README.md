# The computer's migrations

A change that alters files in `/etc` beyond what the package itself replaces, the boot partition, system units or package install reasons ships a migration here in the same commit (D-198). `karchy update` runs each one once per computer, as root, from the packaged `/usr/share/karchy/migrations/machine`; it touches no home and doesn't use `sudo`.

- **Name:** `<unix time>-<what it does>.sh`, the time it was written (`date +%s`), so the names sort and run in the order they were written.
- **Idempotent:** it may meet files that are already new.
- **Both parts:** a change that also alters each person's home ships one in `../user/` under the same name.

A fresh install marks every migration shipped with it as done without running it (`karchy-migrate baseline --machine`). Once every karchy computer has run a migration it can be deleted (D-235). The rules: `docs/maintenance.md` › Changes pacman can't make.
