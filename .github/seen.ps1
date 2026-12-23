# What a person really sees when they download Klubok.msi with Edge in Russian, then open it: pictures and the words on the screen.
param([Parameter(Mandatory)][string]$Url, [Parameter(Mandatory)][string]$What)
$ErrorActionPreference = "Continue"
New-Item -ItemType Directory -Force out | Out-Null
Add-Type -AssemblyName System.Windows.Forms, System.Drawing, UIAutomationClient, UIAutomationTypes
Add-Type @"
using System; using System.Runtime.InteropServices;
public static class Mouse {
  [DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y);
  [DllImport("user32.dll")] public static extern void mouse_event(uint f, int x, int y, uint d, UIntPtr e);
  public static void Click(int x, int y) { SetCursorPos(x, y); System.Threading.Thread.Sleep(400); mouse_event(2,0,0,0,UIntPtr.Zero); mouse_event(4,0,0,0,UIntPtr.Zero); }
}
"@
$A = [System.Windows.Automation.AutomationElement]
$n = 0
function Shot($name) {
  $script:n++
  $b = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds
  $i = New-Object System.Drawing.Bitmap $b.Width, $b.Height
  $g = [System.Drawing.Graphics]::FromImage($i); $g.CopyFromScreen(0, 0, 0, 0, $i.Size)
  $i.Save("$PWD/out/$n-$name.png"); $g.Dispose(); $i.Dispose()
}
$cache = New-Object System.Windows.Automation.CacheRequest
foreach ($p in $A::NameProperty, $A::ControlTypeProperty, $A::BoundingRectangleProperty, $A::IsOffscreenProperty) { $cache.Add($p) }
$all = [System.Windows.Automation.Condition]::TrueCondition
# Asked for in one go: property by property, a page takes minutes.
function Tree {
  $c = $cache.Activate()
  try {
    foreach ($w in $A::RootElement.FindAll("Children", $all)) {
      try {
        foreach ($e in $w.FindAll("Subtree", $all)) {
          $k = $e.Cached
          if ($k.Name -and -not $k.IsOffscreen) { [pscustomobject]@{ Win = $w.Cached.Name; Type = $k.ControlType.ProgrammaticName -replace "ControlType."; Name = $k.Name; R = $k.BoundingRectangle } }
        }
      } catch {}
    }
  } finally { $c.Dispose() }
}
function Words($name) { Shot $name; $script:t = @(Tree); $t | ForEach-Object { "$($_.Type) | $($_.Name)" } | Set-Content -Encoding utf8 "out/$n-$name.txt"; Write-Host "$(Get-Date -Format HH:mm:ss) $n $name : $($t.Count) texts" }
function Press($pattern, $last) {
  $hit = @($t | Where-Object { $_.Name -match $pattern -and $_.Type -match "Button|MenuItem|Hyperlink|Text|ListItem" })
  if (-not $hit) { Write-Host "NOT FOUND $pattern"; return $false }
  $x = if ($last) { $hit[-1] } else { $hit[0] }
  $r = $x.R
  Write-Host "press [$($x.Type)] $($x.Name)"
  [Mouse]::Click([int]($r.X + $r.Width / 2), [int]($r.Y + $r.Height / 2)); Start-Sleep 3
  return $true
}
if ($What -eq "yandex") {
  curl.exe -sSL -m 90 -o "$env:TEMP\y.exe" "https://browser.yandex.ru/download?os=win&full=1"
  $sign = Get-AuthenticodeSignature "$env:TEMP\y.exe"
  Write-Host "$(Get-Date -Format HH:mm:ss) $($sign.Status) $($sign.SignerCertificate.Subject)"
  if ($sign.Status -ne "Valid") { exit 1 }
  Start-Process "$env:TEMP\y.exe" "--silent --do-not-launch-chrome --lang=ru"
  $exe = $null
  foreach ($i in 1..45) { Start-Sleep 2; $exe = Get-ChildItem "$env:LOCALAPPDATA\Yandex\YandexBrowser\Application\browser.exe", "$env:ProgramFiles\Yandex\YandexBrowser\Application\browser.exe", "${env:ProgramFiles(x86)}\Yandex\YandexBrowser\Application\browser.exe" -ErrorAction SilentlyContinue | Select-Object -First 1; if ($exe) { break } }
  Start-Sleep 8
  Write-Host "$(Get-Date -Format HH:mm:ss) Yandex $($exe.FullName) $($exe.VersionInfo.ProductVersion)"
  if (-not $exe) { Words "no-browser"; exit 1 }
  Get-Process browser -ErrorAction SilentlyContinue | Stop-Process -Force
  Start-Process $exe.FullName "--lang=ru --no-first-run --force-renderer-accessibility --start-maximized about:blank"
  Start-Sleep 12
  Words "started"
  Start-Process $exe.FullName "--lang=ru $Url"
  foreach ($i in 1..4) { Start-Sleep 8; Words "download-$i" }
  Get-ChildItem "$env:USERPROFILE\Downloads" -ErrorAction SilentlyContinue | ForEach-Object { Write-Host "$($_.Name) $($_.Length)" }
  exit 0
}
if ($What -eq "edge") {
$edge = "${env:ProgramFiles(x86)}\Microsoft\Edge\Application\msedge.exe"
Write-Host "Windows $([Environment]::OSVersion.Version) Edge $((Get-Item $edge).VersionInfo.ProductVersion)"
New-Item -Force "HKLM:\SOFTWARE\Policies\Microsoft\Edge" | Out-Null
Set-ItemProperty "HKLM:\SOFTWARE\Policies\Microsoft\Edge" HideFirstRunExperience 1 -Type DWord
Start-Process $edge "--lang=ru --no-first-run --force-renderer-accessibility --start-maximized --user-data-dir=$env:TEMP\e about:blank"
Start-Sleep 8
Start-Process $edge "--lang=ru --user-data-dir=$env:TEMP\e $Url"
Start-Sleep 25
Words "downloaded"
# The warning's row shows its buttons under the mouse only.
$row = $t | Where-Object { $_.Name -match "Klubok.*msi" } | Select-Object -Last 1
if ($row) { $r = $row.R; foreach ($d in 40, 60, 80) { [Mouse]::SetCursorPos([int]($r.X + $d), [int]($r.Y + $r.Height / 2)) | Out-Null; [Mouse]::mouse_event(1, 1, 0, 0, [UIntPtr]::Zero); Start-Sleep 1 }; Words "hover" }
if (Press "^(Дополнительные действия|Другие действия)" $true) { Words "menu" }
if (Press "^(Сохранить|Оставить)$" $true) { Words "keep" }
if (Press "Open menu$" $true) { Words "arrow" }
if (Press "^Все равно сохранить" $true) { Words "kept" }
$file = Get-ChildItem "$env:USERPROFILE\Downloads" -ErrorAction SilentlyContinue | Sort-Object LastWriteTime | Select-Object -Last 3
$file | ForEach-Object { Write-Host "$($_.Name) $($_.Length)" }
exit 0
}
# The blue screen: the same file, marked as coming from the Internet, opened from the Explorer.
curl.exe -sSL -m 60 -o "$PWD\Klubok.msi" $Url
Set-Content "$PWD\Klubok.msi" -Stream Zone.Identifier -Value "[ZoneTransfer]`r`nZoneId=3`r`nHostUrl=$Url"
Set-ItemProperty "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer" SmartScreenEnabled "Warn"
Remove-ItemProperty "HKLM:\SOFTWARE\Policies\Microsoft\Windows\System" EnableSmartScreen -ErrorAction SilentlyContinue
if ($What -match "russian") {
  if ($What -match "pack") { Install-Language ru-RU | Out-Null; Write-Host "$(Get-Date -Format HH:mm:ss) pack installed"
    # Wherever the words are kept, in case the picture stays in English.
    $marks = "в любом случае", "Система Windows защитила", "Система Windows предотвратила"
    foreach ($d in "$env:WINDIR\System32\ru-RU", "$env:WINDIR\SystemApps", "$env:WINDIR\ru-RU", "$env:WINDIR\SystemResources") {
      foreach ($f in [IO.Directory]::EnumerateFiles($d, "*", "AllDirectories")) {
        try { $b = [IO.File]::ReadAllBytes($f) } catch { continue }
        if ($b.Length -gt 30MB) { continue }
        foreach ($t in [Text.Encoding]::Unicode.GetString($b), [Text.Encoding]::Unicode.GetString($b, 1, $b.Length - 1), [Text.Encoding]::UTF8.GetString($b)) {
          foreach ($m in $marks) { $i = $t.IndexOf($m, [StringComparison]::OrdinalIgnoreCase); if ($i -ge 0) { "$f | $($t.Substring([Math]::Max(0, $i - 150), [Math]::Min(500, $t.Length - [Math]::Max(0, $i - 150))) -replace '[\x00-\x1f]', ' ')" | Add-Content -Encoding utf8 out/found.txt } }
        }
      }
    }
    Write-Host "$(Get-Date -Format HH:mm:ss) searched"
  }
  Set-WinUserLanguageList ru-RU -Force; Set-WinUILanguageOverride ru-RU; Set-Culture ru-RU; Set-WinSystemLocale ru-RU; Set-WinHomeLocation 203
  Set-ItemProperty "HKCU:\Control Panel\Desktop" PreferredUILanguages "ru-RU" -Type MultiString
  # The privacy page of a new Windows covers the screen on some machines.
  Get-Process WWAHost, UserOOBEBroker, WebExperienceHostApp, smartscreen, explorer -ErrorAction SilentlyContinue | Stop-Process -Force
  Start-Sleep 5
}
if (-not (Get-Process explorer -ErrorAction SilentlyContinue)) { Start-Process explorer; Start-Sleep 5 }
# Through the Explorer, like a double click, and without waiting for the answer.
Start-Process explorer.exe "$PWD\Klubok.msi"
Start-Sleep 12
Words "opened"
if (Press "^(More info|Подробнее|Дополнительно|Дополнительные сведения)$" $false) { Words "blue-more" }
Get-Process | Where-Object { $_.ProcessName -match "smartscreen|msiexec" } | ForEach-Object { Write-Host "$($_.ProcessName) $($_.Id)" }
exit 0
