# Someone connected pays in advance in the browser and comes back to Klubok: when does the new date show?
param([string]$Version, [int]$Lag = 0, [int]$X = 0, [int]$Y = 0)
$ErrorActionPreference = "Stop"
New-Item -ItemType Directory -Force out | Out-Null
Add-Type -AssemblyName System.Windows.Forms, System.Drawing
Add-Type @"
using System; using System.Runtime.InteropServices;
public static class W {
  [StructLayout(LayoutKind.Sequential)] public struct R { public int L, T, Rr, B; }
  [DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y);
  [DllImport("user32.dll")] public static extern void mouse_event(uint f, int x, int y, uint d, UIntPtr e);
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out R r);
  [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
  [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint p);
  [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int c);
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern void keybd_event(byte k, byte s, uint f, UIntPtr e);
  public static void Click(int x, int y) { SetCursorPos(x, y); System.Threading.Thread.Sleep(400); mouse_event(2,0,0,0,UIntPtr.Zero); mouse_event(4,0,0,0,UIntPtr.Zero); }
}
"@
$n = 0
function Shot($name) { $script:n++; $b = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds; $i = New-Object System.Drawing.Bitmap $b.Width, $b.Height; $g = [System.Drawing.Graphics]::FromImage($i); $g.CopyFromScreen(0, 0, 0, 0, $i.Size); $i.Save("$PWD/out/$n-$name.png"); $g.Dispose(); $i.Dispose() }
function Now { "{0:n1}" -f ([DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds() / 1000) -replace ",", "" }
function WaitFor([scriptblock]$t, [int]$s) { for ($i = 0; $i -lt $s * 5; $i++) { if (& $t) { return $true }; Start-Sleep -Milliseconds 200 }; $false }
function Up { (Get-NetAdapter Klubok -ErrorAction SilentlyContinue).Status -eq "Up" }
function Front { $p = 0; [W]::GetWindowThreadProcessId([W]::GetForegroundWindow(), [ref]$p) | Out-Null; (Get-Process -Id $p).ProcessName }
$settings = "$env:APPDATA\Klubok\settings.properties"
function Date { $l = Get-Content $settings | Where-Object { $_ -like "userInfo=*" }; if ($l -match "expire\\?=(\d+)") { [long]$Matches[1] } else { 0 } }

Invoke-WebRequest "https://github.com/tiberium121/klubok/releases/download/v$Version/Klubok.msi" -OutFile k.msi
Invoke-WebRequest "https://github.com/XTLS/Xray-core/releases/download/v26.11.9/Xray-windows-64.zip" -OutFile node.zip; Expand-Archive node.zip node
$net = Get-NetIPConfiguration | Where-Object { $_.IPv4DefaultGateway } | Select-Object -First 1
$p = Start-Process msiexec "/i k.msi /qn /norestart" -Wait -PassThru; Write-Host "installed $Version ($($p.ExitCode))"
$address = $net.IPv4Address[0].IPAddress; $id = "11111111-2222-4333-8444-555555555555"
@{ log = @{ loglevel = "warning" }
  inbounds = @(@{ port = 9443; listen = "0.0.0.0"; protocol = "vless"; settings = @{ clients = @(@{ id = $id }); decryption = "none" } })
  dns = @{ servers = @("https://1.1.1.1/dns-query"); queryStrategy = "UseIPv4" }
  outbounds = @(@{ tag = "out"; protocol = "freedom"; settings = @{ domainStrategy = "UseIPv4" }; streamSettings = @{ sockopt = @{ interface = $net.InterfaceAlias } } }, @{ tag = "names"; protocol = "dns" })
  routing = @{ rules = @(@{ type = "field"; port = "53"; outboundTag = "names" }) } } | ConvertTo-Json -Depth 9 | Set-Content node.json
Start-Process (Resolve-Path node/xray.exe).Path "run -c node.json" -WindowStyle Hidden
ConvertTo-Json -Compress -Depth 12 -InputObject @(@{ remarks = "France"; dns = @{ servers = @("1.1.1.1"); queryStrategy = "UseIPv4" }; inbounds = @()
  outbounds = @(@{ tag = "proxy"; protocol = "vless"; streamSettings = @{ network = "tcp"; security = "none" }
       settings = @{ vnext = @(@{ address = $address; port = 9443; users = @(@{ id = $id; encryption = "none" }) }) } }, @{ tag = "direct"; protocol = "freedom" })
  routing = @{ rules = @(@{ type = "field"; network = "tcp,udp"; outboundTag = "proxy" }) } }) | Set-Content key.json -Encoding ascii
Start-Process python ".github/meter/shop.py" -RedirectStandardOutput shop.txt -RedirectStandardError shop-err.txt -WindowStyle Hidden
Start-Sleep 2
New-Item -ItemType Directory -Force (Split-Path $settings) | Out-Null
@("onboarded=true", "connectOnOpen=true", "autostartAsked=true", "firstKeyConnected=true", "key=http://127.0.0.1:8088/key") | Set-Content $settings -Encoding ascii
Start-Process "$env:ProgramFiles\Klubok\Klubok.exe"
# The first opening only reads the key; the person's app has had it for long.
WaitFor { (Date) -gt 0 } 30 | Out-Null; Start-Sleep 2; Get-Process Klubok | Stop-Process -Force; Start-Sleep 2; Start-Process "$env:ProgramFiles\Klubok\Klubok.exe"
Write-Host "connected: $(WaitFor { Up } 60)"; Start-Sleep 8
$before = Date; Shot "before"
$h = (Get-Process Klubok | Where-Object { $_.MainWindowHandle -ne 0 } | Select-Object -First 1).MainWindowHandle
$r = New-Object W+R; [W]::GetWindowRect($h, [ref]$r) | Out-Null
Write-Host "window $($r.L),$($r.T) $($r.Rr),$($r.B) front=$(Front) date=$before readings=$((Select-String '/key' shop.txt).Count)"
# Off before the end: the node goes away with the test, and the machine could not send its results.
function Off { Get-Process Klubok -ErrorAction SilentlyContinue | Stop-Process -Force; Stop-Service KlubokEngine -Force; WaitFor { -not (Up) } 20 | Out-Null; Start-Sleep 3 }
if (-not $X) { Off; Get-Content shop.txt; exit 0 }
[W]::Click($r.L + $X, $r.T + $Y); $opened = WaitFor { Select-String '/cabinet' shop.txt -Quiet } 25
Start-Sleep 6; Write-Host "$(Now) payment page opened: $opened, front=$(Front)"; Shot "shop"
$quiet = (Select-String '/key' shop.txt).Count
Invoke-WebRequest "http://127.0.0.1:8088/paid?$Lag" -UseBasicParsing | Out-Null; Start-Sleep 3
Write-Host "$(Now) paid (known by the site after $Lag s), readings since: $((Select-String '/key' shop.txt).Count - $quiet)"
[W]::keybd_event(18, 0, 0, [UIntPtr]::Zero); [W]::ShowWindow($h, 9) | Out-Null; [W]::SetForegroundWindow($h) | Out-Null; [W]::keybd_event(18, 0, 2, [UIntPtr]::Zero)
$t = Get-Date; Start-Sleep 1; Write-Host "$(Now) back in Klubok, front=$(Front)"
$ok = WaitFor { (Date) -gt $before } 70
Write-Host "RESULT $Version lag=$Lag new date in the app: $ok after $([int]((Get-Date) - $t).TotalSeconds) s, still connected: $(Up)"
Start-Sleep 2; Shot "after"; Off; Get-Content shop.txt
exit 0
