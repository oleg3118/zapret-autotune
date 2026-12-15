# install.ps1 - installer / manager for the zapret-win autopilot.
#
# INSTALL - one command, from a NORMAL (non-elevated) PowerShell:
#   irm https://raw.githubusercontent.com/oleg3118/zapret-autotune/main/windows/install.ps1 | iex
#   The script re-launches itself elevated (UAC prompt - click "Yes"), then downloads the
#   latest Flowseal zapret bundle, installs the autopilot and registers a SYSTEM task.
#   Custom path/version: download the file first, then run it with -Root / -Tag (see README).
#
# INSTALL - manual (bundle already extracted into -Root):
#   powershell -ExecutionPolicy Bypass -File .\install.ps1 -Root D:\zapret
#
# UPDATE - already installed (keeps current.txt / dns_cache.json / autopilot.log / _run.bat,
# refreshes the bundle + autopilot, restarts the task):
#   irm https://raw.githubusercontent.com/oleg3118/zapret-autotune/main/windows/update.ps1 | iex
#   (update.ps1 is a thin bootstrapper: it downloads the latest install.ps1 and runs it -Update)
#
# MANAGE (elevated PowerShell):
#   ... -File .\install.ps1 -Status
#   ... -File .\install.ps1 -Stop          # disable + stop (won't return on reboot)
#   ... -File .\install.ps1 -Start         # enable + run
#   ... -File .\install.ps1 -Uninstall     # remove task, stop engine; keep files
#   ... -File .\install.ps1 -Uninstall -Purge   # also delete the bundle folder
param(
  [string]$Root = '',                 # default: <SystemDrive>\zapret  (NOT hardcoded to C:)
  [string]$DefaultStrategy = 'general (FAKE TLS AUTO).bat',
  [string]$BundleUrl = '',            # optional: direct zip URL; otherwise the latest release is resolved
  [string]$Tag = '',                  # optional: pin a release tag, e.g. 2.0.0
  [switch]$Reinstall,                 # re-download the bundle even if it already exists
  [switch]$Update,                    # update an existing install: refresh bundle+autopilot, keep user state files
  [switch]$NoStart,                   # install without starting the task now
  [switch]$Status,                    # show task / engine / last log, then exit
  [switch]$Start,                     # enable + start the task, then exit
  [switch]$Stop,                      # disable + stop task and engine, then exit
  [switch]$Uninstall,                 # remove task + stop engine, then exit
  [switch]$Purge                      # with -Uninstall: also delete the Root folder
)
$ErrorActionPreference = 'Stop'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

$TASK     = 'zapret-autopilot'
$repoRaw  = 'https://raw.githubusercontent.com/oleg3118/zapret-autotune/main/windows'
$flowRepo = 'Flowseal/zapret-discord-youtube'

function Info($m){ Write-Host "[*] $m" }
function Ok($m){ Write-Host "[ok] $m" -ForegroundColor Green }
function Die($m){ Write-Host "[x] $m" -ForegroundColor Red; exit 1 }

# --- admin: self-elevate (so the one-liner works from a normal PowerShell) ---
$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin) {
  # `irm ... | iex` has no script file / $PSScriptRoot, so download ourselves to TEMP and
  # re-launch elevated, forwarding every parameter. Guard env var prevents an elevate loop.
  if ($env:ZA_ELEVATED -eq '1') { Die 'Administrator rights are required, but elevation did not take effect. Please run PowerShell as Administrator and retry.' }
  Info 'Not running as Administrator - requesting elevation (click "Yes" in the UAC prompt)...'
  $self = Join-Path $env:TEMP 'za-install.ps1'
  try { Invoke-WebRequest -Uri 'https://raw.githubusercontent.com/oleg3118/zapret-autotune/main/windows/install.ps1' -OutFile $self -UseBasicParsing } catch { Die "Could not download the installer for elevation: $($_.Exception.Message)" }
  $fargs = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$self`"")
  if ($Root)           { $fargs += @('-Root', "`"$Root`"") }
  if ($DefaultStrategy -ne 'general (FAKE TLS AUTO).bat') { $fargs += @('-DefaultStrategy', "`"$DefaultStrategy`"") }
  if ($BundleUrl)      { $fargs += @('-BundleUrl', "`"$BundleUrl`"") }
  if ($Tag)            { $fargs += @('-Tag', $Tag) }
  if ($Reinstall)      { $fargs += '-Reinstall' }
  if ($Update)         { $fargs += '-Update' }
  if ($NoStart)        { $fargs += '-NoStart' }
  if ($Status)         { $fargs += '-Status' }
  if ($Start)          { $fargs += '-Start' }
  if ($Stop)           { $fargs += '-Stop' }
  if ($Uninstall)      { $fargs += '-Uninstall' }
  if ($Purge)          { $fargs += '-Purge' }
  $env:ZA_ELEVATED = '1'
  try { Start-Process powershell -Verb RunAs -ArgumentList $fargs -Wait } catch { Die "Elevation was cancelled or failed: $($_.Exception.Message)" }
  Ok 'Elevated installer finished. See the elevated window for details.'
  return
}

# --- resolve Root (never assume C:) ---
if (-not $Root) { $Root = Join-Path $env:SystemDrive 'zapret' }

# ============================ MANAGEMENT ACTIONS ============================
if ($Status) {
  $t = Get-ScheduledTask -TaskName $TASK -ErrorAction SilentlyContinue
  Write-Host ("[*] task '{0}': {1}" -f $TASK, $(if ($t) { "State=$($t.State)" } else { 'NOT installed' }))
  $p = Get-Process winws2 -ErrorAction SilentlyContinue
  Write-Host ("[*] winws2     : " + $(if ($p) { "running pid=$($p.Id)" } else { 'not running' }))
  $log = Join-Path $Root 'autopilot.log'
  if (Test-Path $log) { Write-Host '[*] last log:'; Get-Content $log -Tail 3 }
  return
}
if ($Stop) {
  Info 'Stopping (disable task + kill engine)...'
  & schtasks /change /tn $TASK /disable 2>$null | Out-Null
  & schtasks /end /tn $TASK 2>$null | Out-Null
  & taskkill /IM winws2.exe /F 2>$null | Out-Null
  Ok "stopped - won't return on reboot. Resume with -Start"
  return
}
if ($Start) {
  Info 'Starting...'
  & schtasks /change /tn $TASK /enable 2>$null | Out-Null
  & schtasks /run /tn $TASK 2>$null | Out-Null
  Ok 'started - the loop launches winws2 within ~2s'
  return
}
if ($Uninstall) {
  Info 'Uninstalling...'
  & schtasks /end /tn $TASK 2>$null | Out-Null
  & taskkill /IM winws2.exe /F 2>$null | Out-Null
  & schtasks /delete /tn $TASK /f 2>$null | Out-Null
  Ok "task removed, engine stopped"
  if ($Purge) {
    if (Test-Path $Root) { Remove-Item -Recurse -Force $Root -ErrorAction SilentlyContinue; Ok "removed $Root" }
  } else {
    Write-Host "[i] files kept in $Root (re-run with -Purge to delete)"
  }
  Ok 'uninstalled'
  return
}
# ===========================================================================

# --- validate Root drive for install ---
$qualifier = Split-Path -Qualifier $Root
if ($qualifier -and -not (Test-Path $qualifier)) { Die "Drive '$qualifier' does not exist (pass -Root <path> on an existing drive)." }
Info "Install target: $Root"

# --- ensure the zapret bundle is present ---
$haveBundle = Test-Path (Join-Path $Root 'bin\winws2.exe')
$wantDownload = $Reinstall -or $Update -or -not $haveBundle
if ($Update) {
  if (-not $haveBundle) { Die "Nothing to update: no zapret bundle in $Root. Run a plain install first (see README), or use -Reinstall." }
  Info "Update mode: refreshing bundle + autopilot in $Root (your current.txt / dns_cache.json / autopilot.log / _run.bat are kept)"
  # Stop the running loop/engine and disable the task while files are replaced,
  # so nothing is overwritten from under a running process. Re-enabled/started at the end.
  & schtasks /end /tn $TASK 2>$null | Out-Null
  & taskkill /IM winws2.exe /F 2>$null | Out-Null
}
if ($haveBundle -and -not $wantDownload) {
  Info "zapret bundle already present, reusing ($Root)"
} else {
  if (-not $BundleUrl) {
    Info "Resolving latest $flowRepo release..."
    try {
      $relUri = if ($Tag) { "https://api.github.com/repos/$flowRepo/releases/tags/$Tag" }
                else       { "https://api.github.com/repos/$flowRepo/releases/latest" }
      $rel = Invoke-RestMethod -Uri $relUri -Headers @{ 'User-Agent' = 'zapret-autotune' } -UseBasicParsing
      $asset = $rel.assets | Where-Object { $_.name -like '*.zip' } | Select-Object -First 1
      if (-not $asset) { Die "No .zip asset in release '$($rel.tag_name)'." }
      $BundleUrl = $asset.browser_download_url
      Info "Release $($rel.tag_name) -> $($asset.name)"
    } catch { Die "Could not resolve release: $($_.Exception.Message)" }
  }

  $tmp = Join-Path $env:TEMP ("za-bundle-" + [guid]::NewGuid().ToString('N'))
  New-Item -ItemType Directory -Force -Path $tmp | Out-Null
  $zip = Join-Path $tmp 'bundle.zip'
  Info "Downloading bundle..."
  Invoke-WebRequest -Uri $BundleUrl -OutFile $zip -UseBasicParsing
  Info "Extracting..."
  try {
    Expand-Archive -Path $zip -DestinationPath (Join-Path $tmp 'x') -Force -ErrorAction Stop
  } catch {
    Info "Expand-Archive unavailable -> using .NET ZipFile"
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    [System.IO.Compression.ZipFile]::ExtractToDirectory($zip, (Join-Path $tmp 'x'))
  }
  $winws = Get-ChildItem (Join-Path $tmp 'x') -Recurse -Filter 'winws2.exe' -File |
           Where-Object { $_.Directory.Name -eq 'bin' } | Select-Object -First 1
  if (-not $winws) { Die "Bundle did not contain bin\winws2.exe." }
  $src = Split-Path $winws.Directory.FullName -Parent   # bundle root (the dir that contains 'bin')
  New-Item -ItemType Directory -Force -Path $Root | Out-Null
  Info "Copying bundle -> $Root"
  Copy-Item -Path (Join-Path $src '*') -Destination $Root -Recurse -Force
  Remove-Item -Recurse -Force $tmp -ErrorAction SilentlyContinue
}
if (-not (Test-Path (Join-Path $Root 'bin\winws2.exe'))) { Die "Install failed: bin\winws2.exe missing in $Root." }

# --- place the autopilot script (local sibling if present, else download) ---
$apLocal = if ($PSScriptRoot) { Join-Path $PSScriptRoot 'win_autopilot.ps1' } else { $null }
$apDest  = Join-Path $Root 'win_autopilot.ps1'
if ($apLocal -and (Test-Path $apLocal)) {
  Copy-Item $apLocal $apDest -Force
} else {
  Info "Fetching win_autopilot.ps1 from repo..."
  Invoke-WebRequest -Uri "$repoRaw/win_autopilot.ps1" -OutFile $apDest -UseBasicParsing
}

# --- seed config (never overwrite user state on update / re-run) ---
if (-not (Test-Path (Join-Path $Root 'current.txt')))    { Set-Content (Join-Path $Root 'current.txt') $DefaultStrategy -Encoding ASCII }
if (-not (Test-Path (Join-Path $Root 'dns_cache.json'))) { '{"www.youtube.com":"142.251.152.4"}' | Set-Content (Join-Path $Root 'dns_cache.json') -Encoding ASCII }

# --- register the persistent SYSTEM task ---
$tr = "powershell -NoProfile -ExecutionPolicy Bypass -File `"$Root\win_autopilot.ps1`""
& schtasks /create /tn $TASK /tr $tr /sc onstart /ru SYSTEM /rl highest /f | Out-Null
if (-not $NoStart) {
  & schtasks /change /tn $TASK /enable 2>$null | Out-Null
  & schtasks /end /tn $TASK 2>$null | Out-Null
  & schtasks /run /tn $TASK | Out-Null
}

Write-Host ""
Write-Host "==========================================================" -ForegroundColor Green
$mode = if ($Update) { 'updated' } else { 'installed' }
$curStrategy = $DefaultStrategy
$curFile = Join-Path $Root 'current.txt'
if (Test-Path $curFile) { $tmpCur = (Get-Content $curFile -Raw -ErrorAction SilentlyContinue); if ($tmpCur) { $curStrategy = $tmpCur.Trim() } }
Write-Host " zapret-autotune $mode" -ForegroundColor Green
Write-Host "   root     : $Root"
Write-Host "   strategy : $curStrategy   (edit current.txt to change)"
Write-Host "   task     : '$TASK' (SYSTEM, at startup)"
Write-Host "   log      : $Root\autopilot.log"
Write-Host "   manage   : -Status | -Start | -Stop | -Update | -Uninstall [-Purge]"
Write-Host "==========================================================" -ForegroundColor Green
