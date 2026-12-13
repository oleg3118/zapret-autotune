# Contributing

Thanks for your interest! This is a small, focused tool. Contributions are welcome.

## What helps most

- **New/updated strategies** that actually bypass DPI on your ISP — but since they're
  upstream (Flowseal / bol-van), a better path is to contribute the strategy up there and
  open an issue here only if the autopilot logic needs to change.
- **ISP/region data**: report which strategy works for you and the `builtin` IPs that are
  current, so the defaults can be refreshed. Use the bug template.
- **Bug reports** with real log lines (`autopilot.log`, `canary.py --json` output) and your
  OS / zapret bundle version.

## Ground rules

- Keep scripts dependency-light: Linux = `bash` + `python3` + `curl`; Windows = PowerShell +
  built-in `curl.exe`. No new heavy dependencies.
- Everything in the Linux scripts must pass `shellcheck -S warning`, `python3 -m py_compile`;
  every `.ps1` must parse with the PowerShell language parser (CI enforces this).
- Keep the health-probe honest: it must test the **direct** path (no proxy env), force
  IPv4, and use DoH — a probe that goes through Tor/WARP lies.
- `.ps1` bodies must stay **ASCII** (Windows PowerShell 5.1 chokes on non-ASCII even in
  strings).

## Workflow

1. Fork, branch, make the change.
2. Run locally:
   ```bash
   shellcheck -S warning linux/*.sh linux/dtest
   python3 -m py_compile linux/canary.py
   ```
3. Open a PR — the template asks for the essentials.
