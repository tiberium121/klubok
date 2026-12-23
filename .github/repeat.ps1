# Connects several times with each of two published versions on the same machine: does one of them fail more often?
param([Parameter(Mandatory)][string]$Old, [Parameter(Mandatory)][string]$New, [Parameter(Mandatory)][string]$Xray)
$ErrorActionPreference = "Stop"
$failed = @()
function Check($name, [bool]$ok) {
  if ($ok) { Write-Host "OK     $name" } else { Write-Host "ECHEC  $name"; $script:failed += $name }
}
function WaitFor([scriptblock]$test, [int]$seconds) {
  for ($i = 0; $i -lt $seconds * 2; $i++) { if (& $test) { return $true }; Start-Sleep -Milliseconds 500 }
  return $false
}
function Up { (Get-NetAdapter Klubok -ErrorAction SilentlyContinue).Status -eq "Up" }
function Page { try { (Invoke-WebRequest "https://www.gstatic.com/generate_204" -TimeoutSec 20 -UseBasicParsing).StatusCode } catch { "$_" } }
$exe = "$env:ProgramFiles\Klubok\Klubok.exe"
$settings = "$env:APPDATA\Klubok\settings.properties"
$key = "https://subscription.example.invalid/test"
foreach ($v in $Old, $New) { Invoke-WebRequest "https://github.com/tiberium121/klubok/releases/download/v$v/Klubok.msi" -OutFile "$v.msi" }

$net = Get-NetIPConfiguration | Where-Object { $_.IPv4DefaultGateway } | Select-Object -First 1
$address = $net.IPv4Address[0].IPAddress
$id = "11111111-2222-4333-8444-555555555555"
@{ # a throwaway node on this machine
  log = @{ loglevel = "warning"; access = "$PWD\access.log" }
  inbounds = @(@{ port = 9443; listen = "0.0.0.0"; protocol = "vless"; settings = @{ clients = @(@{ id = $id }); decryption = "none" } })
  dns = @{ servers = @("https://1.1.1.1/dns-query"); queryStrategy = "UseIPv4" }
  outbounds = @(
    @{ tag = "out"; protocol = "freedom"; settings = @{ domainStrategy = "UseIPv4" }; streamSettings = @{ sockopt = @{ interface = $net.InterfaceAlias } } },
    @{ tag = "names"; protocol = "dns" })
  routing = @{ rules = @(@{ type = "field"; port = "53"; outboundTag = "names" }) }
} | ConvertTo-Json -Depth 9 | Set-Content node.json
$node = Start-Process $Xray "run -c node.json" -PassThru -NoNewWindow
$body = ConvertTo-Json -Compress -Depth 12 -InputObject @(@{
  remarks = "France"
  dns = @{ servers = @("1.1.1.1"); queryStrategy = "UseIPv4" }
  inbounds = @()
  outbounds = @(
    @{ tag = "proxy"; protocol = "vless"; streamSettings = @{ network = "tcp"; security = "none" }
       settings = @{ vnext = @(@{ address = $address; port = 9443; users = @(@{ id = $id; encryption = "none" }) }) } },
    @{ tag = "direct"; protocol = "freedom" })
  routing = @{ rules = @(@{ type = "field"; network = "tcp,udp"; outboundTag = "proxy" }) }
})

# The two versions one after the other, each with a key and a fresh start every time.
foreach ($v in $Old, $New) {
  $p = Start-Process msiexec "/i `"$PWD\$v.msi`" /qn /norestart" -Wait -PassThru
  Get-Process Klubok -ErrorAction SilentlyContinue | Stop-Process -Force
  $engine = (Get-ChildItem "$env:ProgramFiles\Klubok" -Recurse -Filter klubok-engine.exe | Select-Object -First 1).FullName
  $parsed = ((@{ op = "parse"; body = $body } | ConvertTo-Json -Compress) | & $engine call | Select-Object -First 1 | ConvertFrom-Json).result
  $safe = [regex]::Replace($parsed.Replace("\", "\\"), "[^\x20-\x7e]", { "\u{0:x4}" -f [int][char]$args[0].Value })
  New-Item -ItemType Directory -Force (Split-Path $settings) | Out-Null
  $good = 0
  for ($i = 1; $i -le 8; $i++) {
    @("onboarded=true", "connectOnOpen=true", "updatedAt=$([DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds())", "key=$key", "parsed=$safe") |
      Set-Content $settings -Encoding ascii
    $from = @(Get-Content access.log -ErrorAction SilentlyContinue).Count
    $t = Get-Date
    Start-Process $exe
    $up = WaitFor { Up } 40
    $after = [int]((Get-Date) - $t).TotalMilliseconds
    # The exit address is asked only once the app calls itself connected.
    $connected = WaitFor { (Get-Content access.log | Select-Object -Skip $from | Out-String) -match "www.cloudflare.com" } 12
    $still = Up
    $why = (Get-Content $settings | Where-Object { $_ -like "lastError=*" }) -join ""
    if ($connected -and $still) { $good++ }
    Write-Host "TRY $v $i up=$up after=${after}ms connected=$connected still=$still $why"
    if (-not $connected) { Get-Content access.log | Select-Object -Skip $from | Where-Object { $_ -match "speed|ovh|1.1.1.1" } | Write-Host }
    Get-Process Klubok -ErrorAction SilentlyContinue | Stop-Process -Force
    Stop-Service KlubokEngine -Force -ErrorAction SilentlyContinue
    WaitFor { -not (Up) } 15 | Out-Null
    Start-Sleep 1
  }
  Write-Host "SUM $v $good of 8"
}
Stop-Process $node -Force -ErrorAction SilentlyContinue
