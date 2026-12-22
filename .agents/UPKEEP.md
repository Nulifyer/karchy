karchy has no package manifest: run `tools/repos-check nightly` and `packaging/ci/titlebars try`, and review the pins below. `docs/maintenance.md` › Register says when each item needs work and what to do; items a check reports by itself are only there.

| Item | Path | Version | Checked | Check for new | Note |
| --- | --- | --- | --- | --- | --- |
| Titlebars plugin | packaging/pkgbuilds/karchy-hyprland-titlebars/ | 0.7.4 | 2026-12-21 | Omarchy's hyprbars fork, tags | Register 2: `karchy.patch` is made again by hand |
| bees fork | packaging/pkgbuilds/karchy-bees/ | v0.11_karchy4 | 2026-12-21 | Zygo/bees master | Register 4 |
| Build container image | packaging/container/Containerfile | base-devel 20261113.0.624902 | 2026-12-21 | Docker Hub, archlinux tags | behind: 20261220.0.641360; every build updates it first, so it can wait |
| Omarchy's keys | packaging/keyring/omarchy.gpg, install/base.sh | 40DFB630 and 0C370F6E | 2026-12-21 | the `omarchy-keyring` package | Register 8 |
| CachyOS key and mirror list | packaging/keyring/cachyos.gpg, install/cachyos-mirrorlist | as shipped | 2026-12-21 | `cachyos-keyring`, `cachyos-mirrorlist` | Register 8 |
| guget and sqlgo | packaging/pkgbuilds/guget/, packaging/pkgbuilds/sqlgo/ | 1.12.0 and 0.10.0 | 2026-12-21 | their GitHub releases | Register 18; guget 2.0.0 is a prerelease |
| ShellCheck | .github/workflows/checks.yml | 0.11.0 | 2026-12-21 | koalaman/shellcheck releases | behind: 0.12.0, whose new warnings need fixes in several scripts; pinned in two jobs |
| Check runner image | tools/checks.d/ubuntu.Containerfile | Node 24.24.0, PowerShell 7.6.11 | 2026-12-21 | GitHub's runner image release | Register 35 |
| Discord colour map | default/themed/vesktop.css.tpl | 484 variables | 2026-12-21 | Discord's stylesheet | Register 19 |
| OpenCode and Codex themes | default/themed/opencode.json.tpl, default/themed/codex.tmTheme.tpl | OpenCode 2.6.7, Codex 0.179.0 | 2026-12-21 | their sources | Register 30 |
| Brave policy and setting names | system/browser/browser-memory-policy, bin/karchy-network-captive-portal | brave-origin 1.101.67 | 2026-12-21 | the installed browser's strings | Register 33 and 34 |
| polkit password check | system/pam.d/karchy-polkit-auth | pambase 20260616 | 2026-12-21 | `/etc/pam.d/system-auth` | Register 20: only `authtok_err=die` differs |
| Icon font codepoints | system/fonts/ | Nerd Fonts 3.5.1 | 2026-12-21 | `tools/karchy-glyph-font --check` | Register 15; read with `fc-query` this time |
| Dimmed screen at shutdown | system/systemd/system/karchy-backlight-dim@.service | systemd 262.3 | 2026-12-21 | `systemd-backlight@.service` | Register 21 |
