# Installs a published Klubok.msi over an older published one and checks that the settings are kept.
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

# 1. The old version, with the key as its own engine stores it, connected.
$p = Start-Process msiexec "/i $Old.msi /qn /norestart" -Wait -PassThru
Check "$Old installed (exit $($p.ExitCode))" ($p.ExitCode -eq 0)
$engine = (Get-ChildItem "$env:ProgramFiles\Klubok" -Recurse -Filter klubok-engine.exe | Select-Object -First 1).FullName
$parsed = ((@{ op = "parse"; body = $body } | ConvertTo-Json -Compress) | & $engine call | Select-Object -First 1 | ConvertFrom-Json).result
Check "the engine of $Old reads the key" (-not [string]::IsNullOrEmpty($parsed))
$safe = [regex]::Replace($parsed.Replace("\", "\\"), "[^\x20-\x7e]", { "\u{0:x4}" -f [int][char]$args[0].Value })
New-Item -ItemType Directory -Force (Split-Path $settings) | Out-Null
@("onboarded=true", "connectOnOpen=true", "updatedAt=$([DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds())", "key=$key", "parsed=$safe") |
  Set-Content $settings -Encoding ascii
Start-Process $exe
Check "$Old connects with it" (WaitFor { Up } 60)
Start-Sleep 8

# 2. The update, with the command the app itself uses, over the connected app.
$p = Start-Process msiexec "/i `"$PWD\$New.msi`" /passive /norestart" -Wait -PassThru
Check "$New installed over it (exit $($p.ExitCode))" ($p.ExitCode -in 0, 3010)
Start-Sleep 5
$shown = @(Get-ItemProperty HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*, HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\* -ErrorAction SilentlyContinue |
  Where-Object DisplayName -like "Klubok*" | ForEach-Object DisplayVersion)
Check "one Klubok, version $($shown -join ', ')" ($shown.Count -eq 1 -and $shown[0] -like "$New*")
$answer = Page
Check "the network works right after the update ($answer)" ($answer -eq 204)
$kept = Get-Content $settings
Check "the key is still there" (($kept | Out-String).Replace("\:", ":") -match [regex]::Escape("key=$key"))
Get-Process Klubok -ErrorAction SilentlyContinue | Stop-Process -Force
WaitFor { -not (Up) } 20 | Out-Null
Clear-Content access.log -ErrorAction SilentlyContinue

# 3. Opened again: connected with the key of before.
Start-Process $exe
Check "$New connects with the key of $Old" (WaitFor { Up } 60)
Start-Sleep 10
$answer = Page
Check "a page opens through the tunnel ($answer)" ($answer -eq 204)
# The node writes its journal a moment after the page.
$seen = WaitFor { (Get-Content access.log -ErrorAction SilentlyContinue | Out-String) -match "gstatic" } 10
Check "and it went through the node" $seen
if (-not $seen) {
  Get-Content access.log -ErrorAction SilentlyContinue | Select-Object -Last 20
  Write-Host "adapter up: $(Up)  $((Get-Content $settings | Where-Object { $_ -like 'lastError=*' }) -join '')"
  Get-CimInstance Win32_Process -Filter "Name like 'Klubok%'" | ForEach-Object { Write-Host "$($_.Name) $($_.CreationDate) parent $($_.ParentProcessId)" }
  Get-CimInstance Win32_Process -Filter "Name = 'msiexec.exe'" | ForEach-Object { Write-Host "msiexec $($_.CreationDate)" }
  Get-WinEvent -FilterHashtable @{ LogName = "System"; ProviderName = "Service Control Manager"; StartTime = (Get-Date).AddMinutes(-2) } -ErrorAction SilentlyContinue |
    Where-Object { $_.Message -like "*Klubok*" } | ForEach-Object { Write-Host "$($_.TimeCreated.ToString('HH:mm:ss')) $($_.Message.Split("`n")[0])" }
  # What a person does next: opens it again.
  Get-Process Klubok -ErrorAction SilentlyContinue | Stop-Process -Force
  Stop-Service KlubokEngine -Force -ErrorAction SilentlyContinue
  Clear-Content access.log -ErrorAction SilentlyContinue
  Start-Process $exe
  WaitFor { Up } 40 | Out-Null
  Start-Sleep 10
  Check "a second try works ($(Page), $((Get-Content access.log | Out-String) -match 'gstatic'))" (Up)
}
# The service keeps the tunnel when the app is killed: stopped first, or the machine has no network once the node is gone.
Get-Process Klubok -ErrorAction SilentlyContinue | Stop-Process -Force
Stop-Service KlubokEngine -Force
Check "the tunnel goes away with the service" (WaitFor { -not (Up) } 20)
Stop-Process $node -Force -ErrorAction SilentlyContinue
$answer = Page
Check "and the network is back ($answer)" ($answer -eq 204)
if ($failed.Count) { Write-Host "`n$($failed.Count) echec(s)"; exit 1 }
