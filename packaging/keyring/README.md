# karchy signing key (public half)

`cachyos.gpg` and `omarchy.gpg` are the public keys of the `[cachyos]` and
`[omarchy]` repositories, shipped so the installer doesn't depend on a key
server (it trusts only the fingerprints pinned in `install/base.sh`). They only
start an install off: with them the installer fetches `cachyos-keyring` and
`omarchy-keyring`, and the packages' keys are used from then on, as on an
installed machine. `omarchy.gpg` holds both keys Omarchy trusts:
the one that signs today and the one made 2026-12-03 to follow it. They come
from the `cachyos-keyring` and `omarchy-keyring` packages;
refresh them, and the fingerprints, if either project replaces its key
(`tools/repos-check`, run daily, reports when they stop working).
`karchy-keyring` packages only karchy's own files.

Created 2026-11-14: ed25519, fingerprint `70BC96FE5BD73CD9006C46D6BB27EDD9081A7977`, no expiry. The private half is the `KARCHY_SIGNING_KEY` secret of the GitHub environment `release`, with one backup on the NAS at `/mnt/homelab/backups/karchy/karchy-signing-key.asc`. The steps below are for replacing it.

CI signs every package and database of the `[karchy]` repositories with one
gpg key (D-61). Only its public half belongs here; the private half is the
secret `KARCHY_SIGNING_KEY` of the GitHub environment `release`, which only
`main` and the `v*` tags can read.

One-time setup, on a machine you trust:

```bash
gpg --quick-generate-key "karchy package signing" ed25519 sign never
fpr=$(gpg --list-keys --with-colons "karchy package signing" | awk -F: '/^fpr/ { print $10; exit }')
gpg --export "$fpr" >packaging/keyring/karchy.gpg
printf '%s:4:\n' "$fpr" >packaging/keyring/karchy-trusted
: >packaging/keyring/karchy-revoked
gpg --export-secret-keys --armor "$fpr"   # into `gh secret set KARCHY_SIGNING_KEY --env release`, then
                                          # store a backup offline and delete it from this machine
```

Set the repository variable `KARCHY_SIGNING_KEY_ID` to the fingerprint. With
`karchy.gpg` here, `packaging/build` builds `karchy-keyring`, and the installer
trusts the key straight from this folder (it ships with the installer).
