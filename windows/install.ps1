# install.ps1 - installer for the zapret-win autopilot.
#
# AUTO (one command, from a NORMAL PowerShell - it self-elevates):
#   $u='https://raw.githubusercontent.com/oleg3118/zapret-autotune/main/windows/install.ps1'
#   $f="$env:TEMP\za-install.ps1"; iwr -useb $u -OutFile $f
#   Start-Process powershell -Verb RunAs -ArgumentList "-NoProfile","-ExecutionPolicy","Bypass","-File","`"$f`""
#
# MANUAL (bundle already extracted into -Root; just wires the autopilot):
#   iwr -useb <the same raw url> -OutFile install.ps1
#   powershell -ExecutionPolicy Bypass -File .\install.ps1 -Root D:\zapret
#
# If no zapret bundle is present under -Root, it downloads the latest Flowseal release
# (zip) from GitHub and extracts it, then drops win_autopilot.ps1, seeds current.txt /
# dns_cache.json and registers the 'zapret-autopilot' scheduled task (SYSTEM, at startup).
param(
  [string]$Root = '',                 # default: <SystemDrive>\zapret  (NOT hardcoded to C:)
  [string]$DefaultStrategy = 'general (FAKE TLS AUTO).bat',
  [string]$BundleUrl = '',            # optional: direct zip URL; otherwise the latest release is resolved
  [string]$Tag = '',                  # optional: pin a release tag, e.g. 2.0.0
  [switch]$Reinstall,                 # re-download the bundle even if it already exists
  [switch]$NoStart
)
$ErrorActionPreference = 'Stop'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

$repoRaw  = 'https://raw.githubusercontent.com/oleg3118/zapret-autotune/main/windows'
$flowRepo = 'Flowseal/zapret-discord-youtube'

function Info($m){ Write-Host "[*] $m" }
function Die($m){ Write-Host "[x] $m" -ForegroundColor Red; exit 1 }

# --- admin ---
$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin) { Die 'Run in an ELEVATED (Administrator) PowerShell.' }

# --- resolve Root: never assume C: exists (uses the real SystemDrive; -Root overrides) ---
if (-not $Root) { $Root = Join-Path $env:SystemDrive 'zapret' }
$qualifier = Split-Path -Qualifier $Root
if ($qualifier -and -not (Test-Path $qualifier)) { Die "Drive '$qualifier' does not exist (pass -Root <path> on an existing drive)." }
Info "Install target: $Root"

# --- ensure the zapret bundle is present ---
$haveBundle = Test-Path (Join-Path $Root 'bin\winws2.exe')
if ($haveBundle -and -not $Reinstall) {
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
    # built-in fallback: .NET ZipFile (no external archiver needed)
    Info "Expand-Archive unavailable -> using .NET ZipFile"
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    [System.IO.Compression.ZipFile]::ExtractToDirectory($zip, (Join-Path $tmp 'x'))
  }
  # locate the dir that actually contains bin\winws2.exe (handles a nested top-level folder)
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

# --- seed config ---
if (-not (Test-Path (Join-Path $Root 'current.txt')))    { Set-Content (Join-Path $Root 'current.txt') $DefaultStrategy -Encoding ASCII }
if (-not (Test-Path (Join-Path $Root 'dns_cache.json'))) { '{"www.youtube.com":"142.251.152.4"}' | Set-Content (Join-Path $Root 'dns_cache.json') -Encoding ASCII }

# --- register the persistent SYSTEM task ---
$tr = "powershell -NoProfile -ExecutionPolicy Bypass -File `"$Root\win_autopilot.ps1`""
& schtasks /create /tn zapret-autopilot /tr $tr /sc onstart /ru SYSTEM /rl highest /f | Out-Null
if (-not $NoStart) {
  & schtasks /end /tn zapret-autopilot 2>$null | Out-Null
  & schtasks /run /tn zapret-autopilot | Out-Null
}

Write-Host ""
Write-Host "==========================================================" -ForegroundColor Green
Write-Host " zapret-autotune installed" -ForegroundColor Green
Write-Host "   root     : $Root"
Write-Host "   strategy : $DefaultStrategy   (edit current.txt to change)"
Write-Host "   task     : 'zapret-autopilot' (SYSTEM, at startup)"
Write-Host "   log      : $Root\autopilot.log"
Write-Host "   stop     : schtasks /end /tn zapret-autopilot ; taskkill /IM winws2.exe /F"
Write-Host "==========================================================" -ForegroundColor Green
