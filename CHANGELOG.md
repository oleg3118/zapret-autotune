# Changelog

All notable changes to this project are documented here.
The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [1.0.0] - 2026-12-13

### Added
- **Linux autopilot** (`autopilot.sh` + `canary.py` + systemd timer): health-probe the
  real direct path and auto re-tune the zapret `.bat` strategy when it stops bypassing.
- **Windows autopilot** (`win_autopilot.ps1` + `install.ps1`): persistent loop that keeps
  `winws2` alive, health-checks via DoH, and sweeps strategies; installs a SYSTEM scheduled
  task that survives reboots and SSH disconnects.
- Provider-outage guard (`base_online`): never re-tunes while the physical internet is down.
- DoH health probe with on-disk cache **and** builtin fallback IPs (works even when the ISP
  poisons `1.1.1.1` or blocks `cloudflare-dns.com`).
- `refresh-on-fail`: when the gate fails on a cached IP, re-resolve once and retry (Google
  video IPs flap).
- `dtest` helper — manual direct-path test that strips proxy env and forces DoH.
- `linux/install.sh` — copies scripts, generates systemd units with the real path, enables the timer.
- `windows/install.ps1` — **one-command installer**: resolves & downloads the latest Flowseal release
  `.zip`, extracts it with built-in `Expand-Archive` (fallback .NET `ZipFile`, no WinRAR/7-Zip), drops
  the autopilot, seeds config and registers the SYSTEM task. Path defaults to `<SystemDrive>\zapret`
  (not hardcoded to `C:`), overridable with `-Root` (e.g. `$env:ProgramFiles\zapret`); `-Tag` pins a
  release, `-Reinstall` refreshes the bundle.
- Management: Windows `install.ps1 -Status | -Start | -Stop | -Uninstall [-Purge]`;
  Linux `linux/uninstall.sh [--purge]` + `systemctl stop/start dpi-autopilot.timer`.
- Documentation: bilingual README (EN / RU), `docs/ARCHITECTURE.md`, CI (shellcheck +
  `py_compile` + PowerShell parse), issue/PR templates.

[1.0.0]: https://github.com/oleg3118/zapret-autotune/releases/tag/v1.0.0
