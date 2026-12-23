# What Edge or Yandex Browser really write in Russian about an unknown file. Reads their own word files.
param([Parameter(Mandatory)][string]$What)
$ErrorActionPreference = "Continue"
New-Item -ItemType Directory -Force out | Out-Null
if ($What -eq "edge") {
  $edge = Get-Item "${env:ProgramFiles(x86)}\Microsoft\Edge\Application\msedge.exe"
  Write-Host "Edge $($edge.VersionInfo.ProductVersion)"
  Get-ChildItem $edge.Directory -Recurse -Include "ru.pak*", "en-US.pak*" | ForEach-Object { Write-Host "$($_.FullName) $($_.Length)"; Copy-Item $_.FullName "out/$($_.Directory.Name)-$($_.Name)" }
}
if ($What -eq "yandex") {
  curl.exe -sSL -m 90 -o y.exe "https://browser.yandex.ru/download?os=win&full=1"
  $s = Get-AuthenticodeSignature y.exe
  Write-Host "$((Get-Item y.exe).Length) $($s.Status) $($s.SignerCertificate.Subject)"
  if ($s.Status -ne "Valid") { exit 1 }
  7z x y.exe -oy1 -y | Select-Object -Last 3
  Get-ChildItem y1 -Recurse -Include *.7z, *.packed.7z, *.exe | ForEach-Object { 7z x $_.FullName "-oy2\$($_.BaseName)" -y | Out-Null }
  Get-ChildItem y1, y2 -Recurse -ErrorAction SilentlyContinue -Include "ru.pak*", "en-US.pak*" | ForEach-Object { Write-Host "$($_.FullName) $($_.Length)"; Copy-Item $_.FullName "out/$($_.Name)" }
  Get-ChildItem y1, y2 -Recurse -Depth 3 -ErrorAction SilentlyContinue | Select-Object -First 40 | ForEach-Object { Write-Host "$($_.FullName) $($_.Length)" }
}
