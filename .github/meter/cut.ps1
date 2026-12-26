# How much does Klubok use compared with what the person downloads? One known file, then rest, then rest after the network went away.
param([string]$Version, [int]$User, [string]$Node, [int]$Cut = 60, [string]$New = '')
$ErrorActionPreference = "Stop"
$id = $env:METER_ID.Substring(0, 34) + $User.ToString("x2")
$dir = "$PWD"
# By number: once the tunnel is up, nobody but the tunnel answers for names.
$ip = (Resolve-DnsName $Node -Type A | Where-Object { $_.IPAddress } | Select-Object -First 1).IPAddress
function WaitFor([scriptblock]$t, [int]$s) { for ($i = 0; $i -lt $s * 2; $i++) { if (& $t) { return $true }; Start-Sleep -Milliseconds 500 }; $false }
function Up { (Get-NetAdapter Klubok -ErrorAction SilentlyContinue).Status -eq "Up" }
$net = Get-NetIPConfiguration | Where-Object { $_.IPv4DefaultGateway } | Select-Object -First 1
$card = $net.InterfaceAlias
function Shot($name) {
  Start-Sleep 12 # both counters write a little later
  $a = Get-NetAdapterStatistics $card; $b = Get-NetAdapterStatistics Klubok -ErrorAction SilentlyContinue
  Write-Host "SHOT $((Get-Date).ToUniversalTime().ToString('HH:mm:ss')) $name | up=$(Up) card=$($a.ReceivedBytes)/$($a.SentBytes) klubok=$($b.ReceivedBytes)/$($b.SentBytes)"
  Get-Content "$dir\meter.txt" | Select-Object -First 16 | ForEach-Object { Write-Host "PROG $_" }
}
Invoke-WebRequest "https://github.com/tiberium121/klubok/releases/download/v$Version/Klubok.msi" -OutFile k.msi
$p = Start-Process msiexec "/i k.msi /qn /norestart" -Wait -PassThru; Write-Host "installed $Version ($($p.ExitCode))"
if ($New) {
  $at = (Get-ChildItem "$env:ProgramFiles\Klubok" -Recurse -Filter klubok-engine.exe | Select-Object -First 1).FullName
  Stop-Service KlubokEngine -Force -ErrorAction SilentlyContinue
  Invoke-WebRequest "https://github.com/tiberium121/klubok/releases/download/$New/klubok-engine.exe" -OutFile $at
  Write-Host "installed the engine $New $((Get-FileHash $at).Hash.Substring(0, 12))"
}
$one = { param($n) @{ remarks = $n; dns = @{ servers = @("1.1.1.1"); queryStrategy = "UseIPv4" }; inbounds = @()
  outbounds = @(
    @{ tag = "proxy"; protocol = "vless"; settings = @{ vnext = @(@{ address = $ip; port = 443; users = @(@{ id = $id; encryption = "none" }) }) }
       streamSettings = @{ network = "ws"; security = "tls"; tlsSettings = @{ serverName = $Node }; wsSettings = @{ path = "/m"; host = $Node } } },
    @{ tag = "direct"; protocol = "freedom" })
  routing = @{ rules = @(@{ type = "field"; network = "tcp,udp"; outboundTag = "proxy" }) } } }
$body = ConvertTo-Json -Compress -Depth 12 -InputObject @("France", "Germany", "Poland", "Sweden", "Netherlands", "Bulgaria", "Denmark", "Austria", "Finland" | ForEach-Object { & $one $_ })
$engine = (Get-ChildItem "$env:ProgramFiles\Klubok" -Recurse -Filter klubok-engine.exe | Select-Object -First 1).FullName
$parsed = ((@{ op = "parse"; body = $body } | ConvertTo-Json -Compress) | & $engine call | Select-Object -First 1 | ConvertFrom-Json).result
$safe = [regex]::Replace($parsed.Replace("\", "\\"), "[^\x20-\x7e]", { "\u{0:x4}" -f [int][char]$args[0].Value })
$settings = "$env:APPDATA\Klubok\settings.properties"; New-Item -ItemType Directory -Force (Split-Path $settings) | Out-Null
@("onboarded=true", "connectOnOpen=true", "autostartAsked=true", "firstKeyConnected=true", "updatedAt=$([DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds())", "key=https://subscription.example.invalid/test", "parsed=$safe") | Set-Content $settings -Encoding ascii
function Reach { curl.exe -s -m 8 -o NUL -w "%{http_code} %{time_total}" --resolve "${Node}:443:$ip" "https://$Node/m" }
if ($Cut -eq 0) { # only: does it connect the first time, and how fast?
  # Nothing touches the server before the app does. The real first opening is the first one only.
  for ($k = 1; $k -le 2; $k++) {
    $t = Get-Date; Start-Process "$env:ProgramFiles\Klubok\Klubok.exe"; $ok = WaitFor { Up } 90
    Write-Host "FIRST $Version try $k connected=$ok after $([math]::Round(((Get-Date) - $t).TotalSeconds, 1)) s $((Get-Content $settings | Where-Object { $_ -like 'lastError*' }) -join '') reach: $(Reach)"
    Get-Process Klubok -ErrorAction SilentlyContinue | Stop-Process -Force; Restart-Service KlubokEngine -Force; Start-Sleep 4
  }
  Stop-Service KlubokEngine -Force; exit 0
}
Start-Process "$env:ProgramFiles\Klubok\Klubok.exe"
if (-not (WaitFor { Up } 90)) { Get-Content $settings | Where-Object { $_ -like "last*" }; throw "not connected" }
Start-Sleep 25
function See($what) {
  $r = (Get-NetRoute -DestinationPrefix "0.0.0.0/0" -ErrorAction SilentlyContinue | Sort-Object { $_.RouteMetric + $_.InterfaceMetric } | ForEach-Object { "$($_.InterfaceAlias)/$($_.NextHop)/$($_.RouteMetric + $_.InterfaceMetric)" }) -join " "
  $t = try { $c = [Net.Sockets.TcpClient]::new(); if ($c.ConnectAsync($ip, 443).Wait(5000)) { "open" } else { "silent" } } catch { "refused" } finally { $c.Dispose() }
  $w = try { (Invoke-WebRequest "https://www.gstatic.com/generate_204" -TimeoutSec 8 -UseBasicParsing).StatusCode } catch { "none" }
  $n = curl.exe -s -m 8 -o NUL -w "%{http_code}" --resolve "${Node}:443:$ip" "https://$Node/m"
  Write-Host "SEE $((Get-Date).ToUniversalTime().ToString('HH:mm:ss')) $what | tunnel=$(Up) server=$t/$n web=$w service=$((Get-Service KlubokEngine).Status) $((Get-Content $settings | Where-Object { $_ -like 'lastError*' }) -join '') | $r"
}
function Reopen { Get-Process Klubok -ErrorAction SilentlyContinue | Stop-Process -Force; Start-Sleep 2; Start-Process "$env:ProgramFiles\Klubok\Klubok.exe"; WaitFor { Up } 60 | Out-Null; Start-Sleep 20 }
Get-NetAdapter | ForEach-Object { Write-Host "CARD $($_.Name) | $($_.InterfaceDescription) | $($_.Status) | $($_.ifIndex)" }
See "before"
Start-Process pwsh "-NoProfile -Command Disable-NetAdapter -Name '$card' -Confirm:`$false; Start-Sleep $Cut; Enable-NetAdapter -Name '$card' -Confirm:`$false" -WindowStyle Hidden
Start-Sleep ($Cut + 20)
Get-NetAdapter | ForEach-Object { Write-Host "CARD $($_.Name) | $($_.Status) | $($_.ifIndex)" }
for ($i = 0; $i -lt 6; $i++) { See "after the cut"; Start-Sleep 25 }
Reopen; See "app opened again"
if (-not (Up)) { Restart-Service KlubokEngine -Force; Start-Sleep 3; Reopen; See "service started again" }
Get-Process Klubok -ErrorAction SilentlyContinue | Stop-Process -Force; Stop-Service KlubokEngine -Force; Start-Sleep 5
See "Klubok stopped"
