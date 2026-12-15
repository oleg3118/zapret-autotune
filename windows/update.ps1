# update.ps1 - one-line updater bootstrapper for an EXISTING zapret-autotune install.
#
# From a NORMAL (non-elevated) PowerShell:
#   irm https://raw.githubusercontent.com/oleg3118/zapret-autotune/main/windows/update.ps1 | iex
#
# What it does: downloads the latest install.ps1 from this repo and runs it with -Update,
# which stops the running task/engine, refreshes the zapret bundle (latest Flowseal release)
# and win_autopilot.ps1, re-registers the SYSTEM task and starts it again.
# Your state files are preserved: current.txt (chosen strategy), dns_cache.json,
# autopilot.log and _run.bat are never overwritten by an update.
# All logic (including self-elevation via UAC) lives in install.ps1 -Update.
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
$ErrorActionPreference = 'Stop'
$tmp = Join-Path $env:TEMP 'za-update-install.ps1'
Invoke-WebRequest -Uri 'https://raw.githubusercontent.com/oleg3118/zapret-autotune/main/windows/install.ps1' -OutFile $tmp -UseBasicParsing
& powershell -NoProfile -ExecutionPolicy Bypass -File $tmp -Update
