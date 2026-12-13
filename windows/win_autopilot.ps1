# win_autopilot.ps1 - persistent DPI-bypass autopilot for zapret-win (winws2) on Windows.
# One loop: keep winws2 alive with the current strategy, health-check via DoH+curl, and
# when the strategy stops bypassing YouTube, sweep candidates and apply the best.
# Launch is done via WMI Win32_Process.Create (detached - see Launch()), which survives
# ssh drop and works under a SYSTEM scheduled task (unlike start /min or start /b).
param([switch]$Once, [int]$MaxCycles = 0, [string]$Root = '')
$ErrorActionPreference = 'SilentlyContinue'
if (-not $Root) { if ($PSScriptRoot) { $Root = $PSScriptRoot } else { $Root = Join-Path $env:SystemDrive 'zapret' } }
$root = $Root
$curl = "$env:SystemRoot\System32\curl.exe"
$tk   = "$env:SystemRoot\System32\taskkill.exe"
$doh  = 'https://cloudflare-dns.com/dns-query'
$logf = "$root\autopilot.log"
$cachef = "$root\dns_cache.json"
$curf = "$root\current.txt"
$GATE = 'www.youtube.com'

function Log($m){ $line = "[{0}] {1}" -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $m; Add-Content -Path $logf -Value $line; Write-Host $line }
function Bad-ip($ip){ try{ $o=($ip -split '\.')|%{[int]$_} }catch{return $true}; if($o.Count -ne 4){return $true}; if($o[0] -in 0,10,127,80){return $true}; if($o[0]-eq 192 -and $o[1]-eq 168){return $true}; if($o[0]-eq 172 -and $o[1]-ge 16 -and $o[1]-le 31){return $true}; return $false }

$script:persist = @{}
if (Test-Path $cachef) { try { (Get-Content $cachef -Raw | ConvertFrom-Json).PSObject.Properties | %{ $script:persist[$_.Name]=$_.Value } } catch {} }
# builtin fallback IPs: used when DoH is blocked and there is no cache entry (many RU ISPs
# block cloudflare-dns.com and poison 1.1.1.1). Update if you change region/ISP.
$builtin = @{
  'www.youtube.com'='142.251.152.4'; 'youtube.com'='64.233.164.190'; 'i.ytimg.com'='142.251.147.6';
  'manifest.googlevideo.com'='172.217.19.238'; 'discord.com'='162.159.135.232';
  'www.google.com'='142.251.156.119'; 'example.com'='104.20.23.154'; 'cloudflare.com'='104.16.132.229'
}
function Save-Cache(){ try { $script:persist | ConvertTo-Json -Compress | Set-Content -Path $cachef -Encoding ASCII } catch {} }

function DoH($name){
  if ($script:persist.ContainsKey($name) -and $script:persist[$name]) { return $script:persist[$name] }
  if ($builtin.ContainsKey($name)) { return $builtin[$name] }
  foreach ($base in @($doh,'https://dns.google/dns-query','https://dns.quad9.net/dns-query')) {
    try {
      $r = Invoke-RestMethod -Uri ("{0}?name={1}&type=A" -f $base,$name) -Headers @{accept='application/dns-json'} -TimeoutSec 4
      $a = $r.Answer | Where-Object { $_.type -eq 1 -and -not (Bad-ip $_.data) } | Select-Object -First 1
      if ($a) { $script:persist[$name]=$a.data; Save-Cache; return $a.data }
    } catch {}
  }
  return $null
}

function Probe($domain,$timeout){
  $ip = DoH $domain
  if (-not $ip) { return @{domain=$domain;code=-1;ok=$false;dnsfail=$true;ms=0} }
  for ($a=0; $a -lt 2; $a++) {
    $c = & $curl -s -o NUL -4 --resolve ("{0}:443:{1}" -f $domain,$ip) --max-time $timeout -w "%{http_code} %{time_total}" ("https://{0}/" -f $domain) 2>$null
    $p = "$c".Trim() -split '\s+'
    $code = [int]$p[0]
    if ($code -ne 0) { return @{domain=$domain;code=$code;ok=($code -ge 200);dnsfail=$false;ms=[int]([double]$p[1]*1000)} }
  }
  return @{domain=$domain;code=0;ok=$false;dnsfail=$false;ms=$timeout*1000}
}

function Canary(){
  $doms = @('www.youtube.com','youtube.com','i.ytimg.com','manifest.googlevideo.com','discord.com','www.google.com','example.com')
  $res = @(); foreach ($d in $doms) { $res += (Probe $d 8) }
  $judged = $res | Where-Object { -not $_.dnsfail }
  $ok = ($judged | Where-Object {$_.ok}).Count
  $tot = $judged.Count
  $need = [math]::Ceiling($tot*0.6); if ($need -lt 1) { $need=1 }
  $gateOk = $false
  $gip = DoH $GATE
  if ($gip) { $w=0; for ($i=0;$i -lt 3;$i++){ $c=& $curl -s -o NUL -4 --resolve ("${GATE}:443:$gip") --max-time 8 -w "%{http_code}" "https://$GATE/" 2>$null; if ([int]$c -ge 200){$w++} }; $gateOk = ($w -ge 2) }
  $lat = ($judged | Where-Object {$_.ok} | %{$_.ms}); $avg = if ($lat) { [int](($lat | Measure-Object -Average).Average) } else { 0 }
  $healthy = $gateOk -and ($ok -ge $need) -and ($avg -lt 5000) -and ($tot -gt 0)
  return @{healthy=$healthy;ok=$ok;need=$need;tot=$tot;gateOk=$gateOk;avg=$avg}
}

function BaseOnline(){
  foreach ($hp in @('1.1.1.1:443','8.8.8.8:53','77.88.8.8:443')) {
    $h=($hp -split ':')[0]; $p=[int](($hp -split ':')[1])
    try { $c=New-Object Net.Sockets.TcpClient; $ar=$c.BeginConnect($h,$p,$null,$null); if ($ar.AsyncWaitHandle.WaitOne(3000)){ $c.EndConnect($ar); $c.Close(); return $true }; $c.Close() } catch {}
  }
  return $false
}

function KillW(){ & $tk /IM winws2.exe /F 2>$null | Out-Null; Start-Sleep -Milliseconds 400 }
function WaitAlive($sec){ for ($i=0;$i -lt $sec;$i++){ Start-Sleep -Seconds 1; if (Get-Process winws2){ return $true } }; return $false }
function GetCur(){ if (Test-Path $curf) { (Get-Content $curf -Raw).Trim() } else { '' } }
function SetCur($n){ Set-Content -Path $curf -Value $n -Encoding ASCII }

function MakeRun($batname){
  $src = Join-Path $root $batname
  if (-not (Test-Path $src)) { return $false }
  $c = Get-Content -Raw $src
  $c = $c -replace 'start\s+"[^"]*"\s*/min\s+',''
  $c = $c -replace 'call service\.bat check_updates[^\r\n]*',''
  Set-Content -Path "$root\_run.bat" -Value $c -Encoding ASCII
  return $true
}
# WMI Create: detached from the caller (no console hijack, survives ssh drop, works as SYSTEM).
function Launch(){
  $cmdline = "cmd.exe /c $root\_run.bat > $root\w2.log 2>&1"
  try { Invoke-CimMethod -ClassName Win32_Process -MethodName Create -Arguments @{ CommandLine = $cmdline } | Out-Null } catch {}
}
function Apply($batname){ if (-not (MakeRun $batname)) { return $false }; KillW; Launch; [void](WaitAlive 12); return $true }

$candsOrdered = @(
 'general (FAKE TLS AUTO).bat','general (FAKE TLS AUTO ALT).bat','general (FAKE TLS AUTO ALT2).bat',
 'general (FAKE TLS AUTO ALT3).bat','general (FAKE TLS AUTO ALT4).bat','general (ALT14).bat',
 'general (ALT).bat','general (ALT10).bat','general (SIMPLE FAKE).bat','general.bat'
)

function Tune(){
  $cur = GetCur; Log "TUNE start (current=$cur)"
  $sc = Canary; Log ("baseline healthy={0} ok={1}/{2} gate={3}" -f $sc.healthy,$sc.ok,$sc.need,$sc.gateOk)
  if ($sc.healthy) { Log "already healthy"; return }
  $best=$cur; $bestOk=$sc.ok
  $cands = $candsOrdered | Where-Object { (Test-Path (Join-Path $root $_)) }
  $extra = Get-ChildItem "$root\general*.bat" | %{$_.Name} | Where-Object { $candsOrdered -notcontains $_ }
  $cands = @($cands) + @($extra)
  foreach ($b in $cands) {
    if ($b -eq $cur) { continue }
    Log "try $b"; [void](Apply $b)
    $s = Canary; Log ("  -> healthy={0} ok={1} gate={2}" -f $s.healthy,$s.ok,$s.gateOk)
    if ($s.healthy) { $best=$b; $bestOk=$s.ok; Log "FOUND: $b"; break }
    if ($s.ok -gt $bestOk) { $best=$b; $bestOk=$s.ok }
  }
  SetCur $best; [void](Apply $best); Log ("TUNE done: applied=$best ok=$bestOk")
}

if (-not (GetCur)) { SetCur 'general (FAKE TLS AUTO).bat' }
$miss = 0; $cyc = 0
while ($true) {
  $cyc++
  if (-not (Get-Process winws2)) { Log "winws2 down -> relaunch $(GetCur)"; [void](Apply (GetCur)) }
  if (-not (BaseOnline)) { Log 'OFFLINE (provider down) - skip, waiting'; $miss=0 }
  else {
    $sc = Canary; Log ("cycle#{0} healthy={1} ok={2}/{3} gate={4} avg={5}ms" -f $cyc,$sc.healthy,$sc.ok,$sc.need,$sc.gateOk,$sc.avg)
    if ($sc.healthy) { $miss=0 } else { $miss++; Log "unhealthy miss=$miss/2"; if ($miss -ge 2) { Tune; $miss=0 } }
  }
  if ($Once -or ($MaxCycles -gt 0 -and $cyc -ge $MaxCycles)) { break }
  Start-Sleep -Seconds 120
}
