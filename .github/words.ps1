# What a Russian Windows, Edge and Yandex Browser really write when a file is not known. Reads their own word files.
$ErrorActionPreference = "Continue"
New-Item -ItemType Directory -Force out | Out-Null
Get-ComputerInfo OsName, OsVersion, OsBuildNumber | Format-List
$edge = Get-Item "${env:ProgramFiles(x86)}\Microsoft\Edge\Application\msedge.exe"
Write-Host "Edge $($edge.VersionInfo.ProductVersion)"
Get-ChildItem $edge.Directory -Recurse -Filter "ru*.pak" | ForEach-Object { Write-Host "$($_.FullName) $($_.Length)"; Copy-Item $_.FullName "out/edge-$($_.Directory.Name)-$($_.Name)" }
Get-ChildItem $edge.Directory -Recurse -Filter "en-US.pak" | ForEach-Object { Copy-Item $_.FullName "out/edge-$($_.Directory.Name)-$($_.Name)" }
Write-Host "--- language pack"
try { Install-Language ru-RU -ErrorAction Stop | Out-String | Write-Host } catch { Write-Host "Install-Language: $_" }
Get-ChildItem C:\Windows\System32\ru-RU, C:\Windows\SystemApps, C:\Windows\SystemResources -Recurse -ErrorAction SilentlyContinue |
  Where-Object { $_.Name -match "smartscreen|AppReputation|consent" -or ($_.FullName -match "AppRep" -and $_.Name -match "ru|pri") } |
  ForEach-Object { Write-Host "$($_.FullName) $($_.Length)"; if (-not $_.PSIsContainer) { Copy-Item $_.FullName ("out/" + ($_.FullName -replace "[:\\]+", "_")) } }
Write-Host "--- Yandex"
try {
  Invoke-WebRequest "https://browser.yandex.ru/download?os=win&full=1" -OutFile y.exe -MaximumRedirection 10
  $s = Get-AuthenticodeSignature y.exe
  Write-Host "$((Get-Item y.exe).Length) $($s.Status) $($s.SignerCertificate.Subject)"
} catch { Write-Host "Yandex: $_" }
