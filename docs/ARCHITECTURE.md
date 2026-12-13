# Architecture

`zapret-autotune` is deliberately small: a **probe** and a **loop that reacts to it**. This
document covers the design decisions and the failure modes that shaped them.

## Components

| Platform | Probe | Orchestrator | Trigger |
|----------|-------|--------------|---------|
| Linux  | `linux/canary.py` | `linux/autopilot.sh` | systemd timer, every 2 min (`run`) |
| Windows| `windows/win_autopilot.ps1` (Canary) | same file, persistent loop | SYSTEM scheduled task, at startup |

Both share the same model:

```
loop:
  ensure bypass engine is alive          (winws2 / nfqws)
  if base internet down  -> wait         (do NOT touch the service)
  score = canary()
  if healthy             -> miss = 0
  else                   -> miss++
      if miss >= THRESH  -> sweep strategies, apply best, miss = 0
```

## The canary (why it looks like that)

A naive check (`curl https://youtube.com`) lies in several common ways. The probe defends against
each:

1. **Proxy env leak.** Setups often export `ALL_PROXY=socks5h://127.0.0.1:9050` (Tor). A curl in
   that env never touches the DPI path, so it reports success even when the bypass is dead. The
   probe **strips** all proxy vars (`--noproxy '*'` + cleared env) and forces `-4`.
2. **Poisoned DNS.** Plain `1.1.1.1` is frequently spoofed. The probe resolves via **DoH**
   (`cloudflare-dns.com` → `dns.google` → `dns.quad9.net`), caches answers to `dns_cache.json`,
   and if DoH is blocked falls back to **builtin** IPs compiled into the script.
3. **Stale cached IP.** Individual Google video IPs flap — one works, its neighbour is throttled.
   If the gate fails on a cached IP the probe **re-resolves once** (`force`) and retries
   (`refresh-on-fail`).
4. **Wrong signal.** `manifest.googlevideo.com` returning `404` means *reachable*, not *working*.
   The gate is `www.youtube.com` judged by **majority of 3** requests to the resolved IP
   (`curl --resolve www.youtube.com:443:<ip>`).

### Scoring

```
judged  = probes that actually resolved (dns_fail excluded)
ok      = judged where HTTP >= 200
need    = ceil(0.6 * |judged|)
avg     = mean latency of ok probes
healthy = (gate ok) and (ok >= need) and (avg < 5000ms) and (|judged| > 0)
```

`gate` is the majority-of-3 result for `www.youtube.com`.

## The outage guard

`base_online()` opens a plain TCP connection to `1.1.1.1:443`, `8.8.8.8:53`, `77.88.8.8:443`.
If none answer, the provider is down and the loop **skips** — no sweep, no service restart. This
prevents pointless churn (and log spam) during an outage and means the system self-heals when the
link returns.

## Tuning (sweep)

When `miss >= THRESH`:

1. Re-check `base_online()`; abort if it dropped.
2. Iterate candidate `.bat` strategies (fake-tls family first, then the rest), for each:
   apply → wait for the engine → `canary()`. Stop at the first *healthy* one.
3. Apply the best candidate (healthy, or highest `ok` as a fallback).
4. Persist the choice: `conf.env` (`strategy=...`) on Linux, `current.txt` on Windows, plus a
   `network-key → strategy` line in `state/memory.txt` (Linux).

## OS specifics — the parts that bite

**Linux.** The engine is the `zapret_discord_youtube` systemd service; applying a strategy means
editing `conf.env` and `systemctl restart`. nftables (`inet zapretunix`, queue 220) does the
desync. No special launch quirks.

**Windows.** This is where most bugs live:

- `winws2.exe` must load the **WinDivert** driver → needs Administrator / SYSTEM.
- The stock strategy `.bat` runs `start "... " /min winws2.exe <lua args>`. In a non-interactive
  (session 0) context this fails — no window station. Preparatory `_run.bat` strips `start … /min`
  and the slow `call service.bat check_updates` line.
- `start /b` starts `winws2` but **re-attaches to the caller's console** and tears down an SSH
  session. So the autopilot launches via **WMI `Win32_Process.Create`** (detached, survives SSH
  drop, works as SYSTEM).
- `.ps1` bodies are kept **ASCII**: Windows PowerShell 5.1 decodes non-ASCII bytes as the OEM code
  page and chokes (even inside string literals).

## State & files

| Path | Purpose |
|------|---------|
| `dns_cache.json` | persisted DoH results (fast, offline-friendly) |
| `linux config` | `ZAPRET_DIR` / `SVC` / `THRESH` / `PROBE_TO` |
| `state/miss` | consecutive-failure counter (Linux) |
| `state/memory.txt` | `network-key → chosen strategy` history (Linux) |
| `autopilot.log` | human-readable log (both platforms) |
| `Windows current.txt` | current strategy |

## Failure modes considered

- **DoH blocked** → builtin IPs; probe still works for the known domains.
- **Base internet down** → guard skips; no churn.
- **All strategies fail** (ISP hard-blocked everything) → applies highest-`ok` fallback, keeps
  logging; recovers on the next successful sweep.
- **Engine crash** → keep-alive relaunches it before probing.
- **Duplicate loops** → task scheduler won't double-start while Running; kill stray
  `powershell *win_autopilot*` if manual runs stacked.
