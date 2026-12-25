# How much does Klubok use compared with what the person downloads? One known file, then rest, then rest after the network went away.
param([string]$Version, [int]$User, [string]$Node, [int]$Rest = 20)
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
dotnet build .github/meter -c Release -o built -v q --nologo | Select-Object -Last 3
pip install -q selenium
Invoke-WebRequest "https://github.com/tiberium121/klubok/releases/download/v$Version/Klubok.msi" -OutFile k.msi
$p = Start-Process msiexec "/i k.msi /qn /norestart" -Wait -PassThru; Write-Host "installed $Version ($($p.ExitCode))"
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
$meter = Start-Process "$dir\built\meter.exe" "$dir\meter.txt" -PassThru -WindowStyle Hidden
if (-not (WaitFor { Test-Path "$dir\meter.txt" } 40)) { throw "no meter" }
Start-Process "$env:ProgramFiles\Klubok\Klubok.exe"
if (-not (WaitFor { Up } 90)) { Get-Content $settings | Where-Object { $_ -like "last*" }; throw "not connected" }
Start-Sleep 25
Shot "0 connected"
if (-not (Up)) { Get-Content $settings | Where-Object { $_ -like "last*" }; throw "the connection did not hold" }
python .github/meter/get.py
if ($LASTEXITCODE) { throw "no file" }
Shot "1 after the file"
for ($i = 1; $i -le $Rest / 5; $i++) { Start-Sleep 288; Shot "2 rest $($i * 5) min" }
# The network goes away for a minute, as when a laptop changes Wi-Fi; done by a program of its own, this one has no network meanwhile.
Start-Process pwsh "-NoProfile -Command Disable-NetAdapter -Name '$card' -Confirm:`$false; Start-Sleep 60; Enable-NetAdapter -Name '$card' -Confirm:`$false" -WindowStyle Hidden
Start-Sleep 120
$from = Get-Date
$back = WaitFor { Up } 300
Write-Host "network came back, tunnel up by itself: $back ($([int]((Get-Date) - $from).TotalSeconds) s)  $((Get-Content $settings | Where-Object { $_ -like 'last*' }) -join ' ')"
if (-not $back) { # what the person does then: opens it again
  Get-Process Klubok -ErrorAction SilentlyContinue | Stop-Process -Force; Start-Sleep 2
  Start-Process "$env:ProgramFiles\Klubok\Klubok.exe"
  Write-Host "opened again, tunnel up: $(WaitFor { Up } 120)"
  Start-Sleep 25
}
Shot "3 after the cut"
for ($i = 1; $i -le $Rest / 5; $i++) { Start-Sleep 288; Shot "4 rest after the cut $($i * 5) min" }
Get-Process Klubok -ErrorAction SilentlyContinue | Stop-Process -Force; Stop-Service KlubokEngine -Force
Stop-Process $meter -Force
