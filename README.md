<div align="center">

<img src="assets/banner.svg" alt="zapret-autotune" width="820">

<br/>

**Self re-tuning of a working DPI-bypass strategy for [zapret](https://github.com/bol-van/zapret).**
Because the provider keeps changing its DPI — a strategy that worked yesterday may not work today.

<br/>

![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)
![Platform](https://img.shields.io/badge/platform-Linux%20%7C%20Windows-2ea44f.svg)
![Bash](https://img.shields.io/badge/shell-bash-4EAA25?logo=gnu-bash&logoColor=white)
![Python](https://img.shields.io/badge/python-3.x-3776AB?logo=python&logoColor=white)
![PowerShell](https://img.shields.io/badge/powershell-5.1%2B-5391FE?logo=powershell&logoColor=white)
![PRs Welcome](https://img.shields.io/badge/PRs-welcome-brightgreen.svg)

[![CI](https://github.com/oleg3118/zapret-autotune/actions/workflows/ci.yml/badge.svg)](https://github.com/oleg3118/zapret-autotune/actions/workflows/ci.yml)

<sub>Русская версия — **[README.ru.md](README.ru.md)**</sub>

</div>

---

## ✨ What it does

- 🔍 **Health-probe the real path** — a canary that fetches `www.youtube.com` over the *direct*
  connection (not through Tor/WARP), forcing IPv4 and resolving via **DoH** with a cache + builtin
  fallback IPs. No more false "it's blocked" from a poisoned DNS or a proxy env var.
- 🔁 **Auto re-tune** — when the current zapret strategy stops bypassing (2 bad checks in a row),
  it sweeps the available `.bat` strategies, applies the first working one, and remembers it.
- 🛡️ **Provider-outage aware** — if the physical internet is down it does **not** thrash the
  service; it just waits and resumes when the link is back.
- 🐧 **Linux** (`nfqws`, systemd timer) and 🪟 **Windows** (`winws2`, SYSTEM scheduled task) —
  same idea, native to each.

## 📚 Table of contents

- [Why](#-why) · [How it works](#-how-it-works) · [Repository layout](#-repository-layout)
- [Requirements](#-requirements) · [Install — Windows](#-install-windows) · [Update](#-updating-an-existing-installation) · [Install — Linux](#-install-linux)
- [Configuration](#-configuration) · [Manage & uninstall](#-manage-uninstall) · [Example output](#-example-output) · [FAQ](#-faq)
- [Limitations](#-limitations-disclaimer) · [Credits](#-credits) · [License](#-license)

## 🎯 Why

Static DPI-bypass is a lottery. Provider DPI boxes get retrained and a fixed strategy flips
between working and broken. The value isn't the "one magic strategy" — it's **adapting on the
fly**: canary → detect degradation → sweep strategies → apply the best. That's what mobile clients
like ByeByeDPI do; this project does it for the **host**.

## ⚙️ How it works

```mermaid
flowchart TD
    T(["⏱ timer / task · every 2 min"]) --> G{"Base internet up?<br/>TCP 1.1.1.1:443"}
    G -- no --> W["skip · wait for provider"] --> T
    G -- yes --> C["🩺 Canary: DoH + curl --resolve<br/>www.youtube gate · majority 2/3"]
    C --> H{"healthy?"}
    H -- yes --> R["reset miss counter"] --> T
    H -- no --> M["miss++"]
    M --> M2{"miss ≥ 2?"}
    M2 -- no --> T
    M2 -- yes --> S["🔁 sweep strategies<br/>restart service per .bat"]
    S --> A["✅ apply best working ·<br/>remember per network"] --> T
```

1. **Canary** (`linux/canary.py` / `windows/win_autopilot.ps1`) probes a small set of domains over
   the direct path and judges *"YouTube works?"* by **majority of 3** requests to
   `www.youtube.com` at a DoH-resolved IP.
2. **Autopilot** — Linux runs `autopilot.sh run` from a systemd timer every 2 min; Windows runs a
   persistent loop under a scheduled task. On **2 consecutive** failures → **sweep** → apply.
3. **Outage guard** — a cheap `base_online()` (TCP to `1.1.1.1:443` / `8.8.8.8:53`) prevents
   pointless re-tuning and service thrash while the provider is down.

## 🗂 Repository layout

```text
zapret-autotune/
├── linux/
│   ├── canary.py            # health probe (python3 + curl, no other deps)
│   ├── autopilot.sh         # run | check | tune
│   ├── install.sh           # installs systemd unit + 2-min timer
│   ├── uninstall.sh         # removes the timer/units (--purge to delete files)
│   ├── dtest                # manual direct-path test (strips proxy, DoH)
│   ├── config.example       # ZAPRET_DIR / SVC / THRESH / PROBE_TO
│   ├── dns_cache.example.json
│   └── systemd/             # dpi-autopilot.service + .timer
├── windows/
│   ├── win_autopilot.ps1    # persistent loop (keep-alive + canary + sweep)
│   ├── install.ps1          # auto/manual installer (downloads bundle + registers task)
│   └── update.ps1           # update an existing install (runs install.ps1 -Update)
├── docs/ARCHITECTURE.md     # deeper design notes
└── assets/banner.svg
```

## 📋 Requirements

- A ready **zapret bundle with `.bat` strategies**:
  - Linux — [Sergeydigl3/zapret-discord-youtube-linux](https://github.com/Sergeydigl3/zapret-discord-youtube-linux)
    (`nfqws` + `zapret-latest/*.bat` + `zapret_discord_youtube` service).
  - Windows — [Flowseal/zapret-discord-youtube](https://github.com/Flowseal/zapret-discord-youtube)
    (`winws2` + WinDivert + strategies).
- **Linux:** `python3`, `curl`, root (systemd).
- **Windows:** PowerShell + built-in `curl.exe`, Administrator (WinDivert driver).

## 🔄 Updating an existing installation

If the program is already installed, updating it is just as easy — one line from a **normal**
PowerShell (the installer asks for elevation itself):

```powershell
irm https://raw.githubusercontent.com/oleg3118/zapret-autotune/main/windows/update.ps1 | iex
```

The update stops the running task/engine, downloads the latest Flowseal bundle, replaces
`win_autopilot.ps1`, then re-registers the task and starts it again. Your state is preserved:
`current.txt` (the chosen strategy), `dns_cache.json`, `autopilot.log` and `_run.bat` are
never overwritten, and bypass keeps working on the same strategy after the update.

Need a pinned bundle version or a custom folder? Download the installer to a file and run it
with `-Update` plus the parameters you need:

```powershell
iwr -useb https://raw.githubusercontent.com/oleg3118/zapret-autotune/main/windows/install.ps1 -OutFile install.ps1
powershell -ExecutionPolicy Bypass -File .\install.ps1 -Update -Root D:\zapret -Tag 2.0.0
```

> Re-running the plain install one-liner has the same effect — an existing bundle is detected
> and refreshed. `-Update` just makes the intent explicit and stops the running service first.

## 🐧 Install — Linux

```bash
# 1) set up & start zapret itself (example):
git clone https://github.com/Sergeydigl3/zapret-discord-youtube-linux.git ~/zapret-discord-youtube-linux
cd ~/zapret-discord-youtube-linux && ./service.sh    # pick/install a strategy

# 2) install the autopilot:
git clone https://github.com/oleg3118/zapret-autotune.git ~/zapret-autotune
cd ~/zapret-autotune
ZAPRET_DIR=~/zapret-discord-youtube-linux ./linux/install.sh

# 3) verify:
~/dpi-autopilot/autopilot.sh check                                  # healthy=True?
systemctl list-timers dpi-autopilot.timer                          # ticking every 2 min
dtest -o /dev/null -w '%{http_code} %{remote_ip}\n' https://www.youtube.com/
tail -f ~/dpi-autopilot/autopilot.log
```

`install.sh` copies the scripts to `~/dpi-autopilot` (override `INSTALL_DIR`), renders the systemd
units with the real path, enables the timer, and drops `dtest` into `/usr/local/bin`.

## 🪟 Install — Windows

> **No archiver needed.** The installer downloads the `.zip` and extracts it with Windows' built-in
> `Expand-Archive` (fallback: .NET `ZipFile`). No WinRAR / 7-Zip required.
>
> **The path is not hardcoded to `C:`.** Default target is `<SystemDrive>\zapret` — i.e. `D:\zapret`
> if the system drive isn't C:. Override with `-Root`, e.g. `-Root "$env:ProgramFiles\zapret"`.

### ⚡ Auto install — one command

From a **normal** (non-elevated) PowerShell, run a single line — it asks for elevation itself
(click **Yes** at the UAC prompt), then resolves & downloads the latest Flowseal bundle,
extracts it with built-in tools, installs the autopilot and registers the task:

```powershell
irm https://raw.githubusercontent.com/oleg3118/zapret-autotune/main/windows/install.ps1 | iex
```

Custom location or pinned version — download the file first, then pass `-Root` / `-Tag`:

```powershell
iwr -useb https://raw.githubusercontent.com/oleg3118/zapret-autotune/main/windows/install.ps1 -OutFile install.ps1
powershell -ExecutionPolicy Bypass -File .\install.ps1 -Root "$env:ProgramFiles\zapret" -Tag 2.0.0
```

### 🧰 Manual install — you already have the bundle

```powershell
# 1) download the Flowseal release .zip and "Extract All" (Explorer handles .zip natively)
#    to e.g. D:\zapret  -> should contain bin\winws2.exe, bin\WinDivert.dll, lua\, lists\, *.bat

# 2) fetch the installer and point it at that folder (it reuses the existing bundle):
iwr -useb https://raw.githubusercontent.com/oleg3118/zapret-autotune/main/windows/install.ps1 -OutFile install.ps1
powershell -ExecutionPolicy Bypass -File .\install.ps1 -Root D:\zapret

# 3) verify:
Get-Content D:\zapret\autopilot.log -Tail 5    # cycle# healthy=True ...
# stop:  schtasks /end /tn zapret-autopilot ; taskkill /IM winws2.exe /F
```

`install.ps1` seeds `current.txt` / `dns_cache.json` and registers the `zapret-autopilot` scheduled
task (SYSTEM, at startup) which survives reboots and SSH disconnects. Re-run with `-Reinstall` to
refresh the bundle; `-Tag <ver>` pins a Flowseal release.

> The starter strategy is ISP-dependent. On the author's ISP `general (FAKE TLS AUTO).bat` works
> (plain `general.bat` does **not**). The autopilot will sweep regardless.

## 🧹 Manage & uninstall

**Windows** (elevated PowerShell, via `install.ps1`):

```powershell
... -File .\install.ps1 -Status             # task state + winws2 + last log lines
... -File .\install.ps1 -Stop               # disable + stop  (won't return on reboot)
... -File .\install.ps1 -Start              # enable + start
... -File .\install.ps1 -Uninstall          # remove task, stop engine, keep files
... -File .\install.ps1 -Uninstall -Purge   # also delete the bundle folder
```

**Linux** (systemd):

```bash
sudo systemctl stop  dpi-autopilot.timer    # stop auto-tuning (zapret keeps its current strategy)
sudo systemctl start dpi-autopilot.timer    # resume
./linux/uninstall.sh                        # remove timer/units, keep files
./linux/uninstall.sh --purge                # also delete ~/dpi-autopilot and /usr/local/bin/dtest
```

## 🔧 Configuration

| Where | Setting | Meaning |
|-------|---------|---------|
| `~/dpi-autopilot/config` (Linux) | `ZAPRET_DIR` | path to the zapret bundle (with `conf.env`) |
| | `SVC` | zapret systemd unit (default `zapret_discord_youtube.service`) |
| | `THRESH` | consecutive unhealthy checks before sweeping (default `2`) |
| | `PROBE_TO` | per-request probe timeout, seconds (default `8`) |
| `<root>\current.txt` (Windows; default `<SystemDrive>\zapret`) | — | starter strategy (`.bat` name) |
| `canary.py` / `win_autopilot.ps1` | `builtin` IPs | DoH-blocked fallback IPs — update per region/ISP |

If you're in another region/ISP, refresh the `builtin` IP map and `dns_cache*.json` — they are
region-specific and age over time.

## 🧪 Example output

```text
$ ~/dpi-autopilot/autopilot.sh check
[2026-12-13 13:33:50] check: healthy=True ok=11/7 yt=1 avg=350ms

$ python3 canary.py --group youtube --group general
  OK   www.youtube.com                          code=200  404ms 142.251.152.4
  OK   i.ytimg.com                              code=200  211ms 142.251.147.6
  OK   www.google.com                           code=200  299ms 142.251.156.119
  OK   example.com                              code=200  173ms 104.20.23.154
  => 8/8 ok (need 5), YT(gate)=1, avg 404ms, healthy=True
```

```text
Windows · C:\zapret\autopilot.log
[2026-12-13 13:17:18] cycle#1 healthy=True ok=6/5 gate=True avg=444ms
[2026-12-13 13:01:01] winws2 down -> relaunch general (FAKE TLS AUTO).bat
```

## ❓ FAQ

**Why judge by `www.youtube.com` and not `manifest.googlevideo.com`?** A `404` there means the host
is *reachable*, not that playback works. `www.youtube.com` at a real DoH IP is a much more honest signal.

**Will it fight my watchdog / restart loops?** No. During a provider outage `base_online()` is false,
so it neither sweeps nor restarts the service — it just waits.

**Checks are slow / time out.** Some ISPs block the DoH endpoints (`cloudflare-dns.com`,
`dns.google`). The probe uses a cache + builtin IPs so it still works; refresh the cache when you can.

**Does it change the strategy while everything is fine?** No — it only tunes after `THRESH`
consecutive failures and applies the best *working* candidate.

## ⚠️ Limitations & disclaimer

- The health signal is heuristic (`www.youtube.com` gate + latency). For unusual DPI (QUIC-only,
  video-only throttling) tune the thresholds/domains.
- `builtin` IPs and the upstream strategy list age — that's the "on the fly" part.
- This is a tool for **personal bypass on your own network**. Use it lawfully in your jurisdiction.

## 🙏 Credits

This project is glue on top of other people's excellent work. Huge thanks to:

- **[bol-van/zapret](https://github.com/bol-van/zapret)** — the `nfqws` (Linux) / `winws2` (Windows)
  DPI-desync engines and the Lua core. Without it there is nothing to tune.
- **[Flowseal/zapret-discord-youtube](https://github.com/Flowseal/zapret-discord-youtube)** —
  curated `.bat` strategy set + WinDivert packaging for Windows.
- **[Sergeydigl3/zapret-discord-youtube-linux](https://github.com/Sergeydigl3/zapret-discord-youtube-linux)** —
  the Linux port (systemd service `zapret_discord_youtube`, `zapret-latest/*.bat`, nftables glue).
- **[romanvht/ByeByeDPI](https://github.com/romanvht/ByeByeDPI)** and
  **[FershAni/ByeByeDPI-Plus](https://github.com/FershAni/ByeByeDPI-Plus)** — the mobile clients
  whose on-the-fly strategy selection inspired this host-side autopilot.

If upstream strategies or the desync engines change, keep them updated here too.

## 📄 License

[MIT](LICENSE) © vertu (oleg3118)
