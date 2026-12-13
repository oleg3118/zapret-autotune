# install.ps1 - install the zapret-win autopilot on Windows.
# Prereq: the Flowseal zapret-discord-youtube bundle is already extracted into -Root
#   (must contain bin\winws2.exe, bin\WinDivert.dll, lua\, lists\, general*.bat, service.bat).
# Run in an ELEVATED PowerShell:
#   powershell -ExecutionPolicy Bypass -File install.ps1
param(
  [string]$Root = 'C:\zapret',
  [string]$DefaultStrategy = 'general (FAKE TLS AUTO).bat'
)
$ErrorActionPreference = 'Stop'
$here = $PSScriptRoot

$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin) { throw 'Run this in an elevated (Administrator) PowerShell.' }

if (-not (Test-Path (Join-Path $Root 'bin\winws2.exe'))) {
  throw "zapret bundle not found at $Root (need bin\winws2.exe). Download the Flowseal zapret-discord-youtube release there first (see README)."
}

Copy-Item (Join-Path $here 'win_autopilot.ps1') (Join-Path $Root 'win_autopilot.ps1') -Force
if (-not (Test-Path (Join-Path $Root 'current.txt')))   { Set-Content (Join-Path $Root 'current.txt') $DefaultStrategy -Encoding ASCII }
if (-not (Test-Path (Join-Path $Root 'dns_cache.json'))) { '{"www.youtube.com":"142.251.152.4"}' | Set-Content (Join-Path $Root 'dns_cache.json') -Encoding ASCII }

$tr = "powershell -NoProfile -ExecutionPolicy Bypass -File $Root\win_autopilot.ps1"
& schtasks /create /tn zapret-autopilot /tr $tr /sc onstart /ru SYSTEM /rl highest /f | Out-Null
# also (re)start now so it takes effect without waiting for a reboot
& schtasks /end /tn zapret-autopilot 2>$null | Out-Null
& schtasks /run /tn zapret-autopilot | Out-Null

Write-Host ""
Write-Host "Installed scheduled task 'zapret-autopilot' (SYSTEM, at startup)."
Write-Host "Strategy: $DefaultStrategy   (edit $Root\current.txt to change)"
Write-Host "Log:      $Root\autopilot.log"
Write-Host "Stop:     schtasks /end /tn zapret-autopilot ; taskkill /IM winws2.exe /F"
