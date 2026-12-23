# The computer was switched off, or slept: does Klubok come back by itself the next day?
param([Parameter(Mandatory)][string]$New, [Parameter(Mandatory)][string]$Xray)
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
function StartNode { $script:node = Start-Process $Xray "run -c node.json" -PassThru -NoNewWindow }
function StopNode { Stop-Process $script:node -Force -ErrorAction SilentlyContinue }
function Windows { @(Get-Process Klubok -ErrorAction SilentlyContinue | Where-Object { $_.MainWindowHandle -ne 0 }).Count }
function CloseApp { Get-Process Klubok -ErrorAction SilentlyContinue | Stop-Process -Force; Start-Sleep 1 }
function Settings([string[]]$more) {
  @("onboarded=true", "autostartAsked=true", "firstKeyConnected=true", "updatedAt=$([DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds())", "key=$key", "parsed=$safe") + $more |
    Set-Content $settings -Encoding ascii
}
function SwitchOff { CloseApp; Stop-Service KlubokEngine -Force; WaitFor { -not (Up) } 20 | Out-Null; Clear-Content access.log -ErrorAction SilentlyContinue }
function LikeWindows { # exactly the line Windows holds, started as Windows starts it
  $line = (Get-ItemProperty "HKCU:\Software\Microsoft\Windows\CurrentVersion\Run").Klubok
  Invoke-CimMethod Win32_Process -MethodName Create -Arguments @{ CommandLine = $line } | Out-Null
}
Add-Type -Namespace Win -Name Freeze -MemberDefinition '[DllImport("ntdll.dll")] public static extern int NtSuspendProcess(IntPtr h); [DllImport("ntdll.dll")] public static extern int NtResumeProcess(IntPtr h);'
$exe = "$env:ProgramFiles\Klubok\Klubok.exe"
$settings = "$env:APPDATA\Klubok\settings.properties"
$key = "https://subscription.example.invalid/test"
Invoke-WebRequest "https://github.com/tiberium121/klubok/releases/download/v$New/Klubok.msi" -OutFile "$New.msi"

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


# 1. Day one: connected once, which installs the service, then the answer « yes » to opening with the computer.
StartNode
$p = Start-Process msiexec "/i $New.msi /qn /norestart" -Wait -PassThru
Check "$New installed (exit $($p.ExitCode))" ($p.ExitCode -eq 0)
$engine = (Get-ChildItem "$env:ProgramFiles\Klubok" -Recurse -Filter klubok-engine.exe | Select-Object -First 1).FullName
$parsed = ((@{ op = "parse"; body = $body } | ConvertTo-Json -Compress) | & $engine call | Select-Object -First 1 | ConvertFrom-Json).result
$safe = [regex]::Replace($parsed.Replace("\", "\\"), "[^\x20-\x7e]", { "\u{0:x4}" -f [int][char]$args[0].Value })
New-Item -ItemType Directory -Force (Split-Path $settings) | Out-Null
Settings "connectOnOpen=true"
Start-Process $exe
Check "connects on the first day" (WaitFor { Up } 60)
java .github/Run.java $exe
$line = (Get-ItemProperty "HKCU:\Software\Microsoft\Windows\CurrentVersion\Run").Klubok
Check "Windows holds the quoted path: $line" ($line -eq "`"$exe`" --background")

# 2. The next day: Windows starts the service, then the line. Nobody touches anything.
SwitchOff
Settings "connectOnOpen=false"
Start-Service KlubokEngine
LikeWindows
Check "the next day it connects by itself" (WaitFor { Up } 60)
Start-Sleep 5
Check "without a window" ((Windows) -eq 0)
$answer = Page
Check "a page opens ($answer)" ($answer -eq 204)
Check "through the node" (WaitFor { (Get-Content access.log -ErrorAction SilentlyContinue | Out-String) -match "gstatic" } 10)
LikeWindows
Start-Sleep 8
Check "started quietly twice, still no window" ((Windows) -eq 0)
Start-Process $exe
Check "a double click shows the window" (WaitFor { (Windows) -gt 0 } 20)

# 3. Asleep for 45 seconds; the server went away meanwhile, then came back.
$all = @(Get-Process Klubok)
$all | ForEach-Object { [Win.Freeze]::NtSuspendProcess($_.Handle) | Out-Null }
StopNode
Start-Sleep 45
$all | ForEach-Object { [Win.Freeze]::NtResumeProcess($_.Handle) | Out-Null }
$from = Get-Date
$gone = WaitFor { -not (Up) } 150
Check "awake, it notices the dead server ($([int]((Get-Date) - $from).TotalSeconds) s, six minutes before)" $gone
$answer = Page
Check "the network works meanwhile ($answer)" ($answer -eq 204)
Start-Sleep 20
StartNode
$from = Get-Date
$back = WaitFor { Up } 240
Check "and comes back by itself ($([int]((Get-Date) - $from).TotalSeconds) s after the server)" $back

# 4. No service any more: a quiet start must not bring up Windows' question (it would be answered yes here, and install it).
SwitchOff
sc.exe delete KlubokEngine | Out-Null
Settings "connectOnOpen=false"
LikeWindows
Start-Sleep 40
Check "no question asked by itself" (-not (Get-Service KlubokEngine -ErrorAction SilentlyContinue))
Check "and it says why ($((Get-Content $settings | Where-Object { $_ -like 'lastError=*' }) -join ''))" ((Get-Content $settings | Out-String) -match "lastError=service_not_ready")

# 5. Signed out: nothing opens.
CloseApp
"onboarded=true" | Set-Content $settings -Encoding ascii
LikeWindows
Start-Sleep 15
Check "without a key it does not stay open" (@(Get-Process Klubok -ErrorAction SilentlyContinue).Count -eq 0)
CloseApp
StopNode
if ($failed.Count) { Write-Host "`n$($failed.Count) echec(s)"; exit 1 }
