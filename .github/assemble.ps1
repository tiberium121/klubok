# Assembles the installer of a new version: same runtime as the version before, new application files.
param([Parameter(Mandatory)][string]$New, [Parameter(Mandatory)][string]$Base, [Parameter(Mandatory)][string]$Parts, [string]$Out = "msi")
$ErrorActionPreference = "Stop"
function Stop-If([bool]$wrong, $why) { if ($wrong) { throw $why } }

$releases = "https://github.com/tiberium121/klubok/releases/download"
Invoke-WebRequest "$releases/v$Base/Klubok.msi" -OutFile base.msi
Expand-Archive $Parts parts
# An administrative installation only unpacks the files.
$p = Start-Process msiexec "/a base.msi /qn TARGETDIR=`"$PWD\unpacked`"" -Wait -PassThru
Stop-If ($p.ExitCode -ne 0) "unpacking the base failed: $($p.ExitCode)"
$image = (Get-ChildItem unpacked -Recurse -Filter Klubok.exe | Select-Object -First 1).DirectoryName
$app = "$image\app"
Get-ChildItem $app -Recurse -Force -File | Where-Object { $_.Length -lt 3MB -or $_.Name -like "*klubok*" } | Select-Object Name, Length | Format-Table | Out-String | Write-Host

foreach ($name in "desktop", "shared-desktop", "updates-desktop") {
  $old = @(Get-ChildItem $app -File | Where-Object { $_.Name -match "^$name(-[0-9a-f]{16,})?\.jar$" })
  Stop-If ($old.Count -ne 1) "expected one $name jar, found $($old.Name -join ', ')"
  # The old name stays: the launcher's list of jars is not touched.
  Copy-Item "parts\$name.jar" $old[0].FullName -Force
}
$engine = @(Get-ChildItem $image -Recurse -File -Filter klubok-engine.exe)
Stop-If ($engine.Count -ne 1) "expected one engine, found $($engine.Count)"
Copy-Item "parts\klubok-engine.exe" $engine[0].FullName -Force
$cfg = "$app\Klubok.cfg"
$text = [IO.File]::ReadAllText($cfg)
Stop-If (-not $text.Contains($Base)) "the version is not in Klubok.cfg"
[IO.File]::WriteAllText($cfg, $text.Replace($Base, $New))
$xml = "$app\.jpackage.xml"
if (Test-Path $xml) { [IO.File]::WriteAllText($xml, [IO.File]::ReadAllText($xml).Replace($Base, $New)) }

Invoke-WebRequest "https://github.com/wixtoolset/wix3/releases/download/wix3112rtm/wix311-binaries.zip" -OutFile wix.zip
Stop-If ((Get-FileHash wix.zip).Hash -ne "2C1888D5D1DBA377FC7FA14444CF556963747FF9A0A289A3599CF09DA03B9E2E") "WiX is not the file expected"
Expand-Archive wix.zip wix
$env:PATH = "$PWD\wix;$env:PATH"
& "$env:JAVA_HOME\bin\jpackage.exe" --type msi --app-image $image --dest $Out --name Klubok --app-version $New --vendor Klubok --description Klubok `
  --win-menu --win-menu-group Klubok --win-shortcut --win-upgrade-uuid 1cda735b-ae2c-43cd-9f54-01b707a1f47b --resource-dir "$PSScriptRoot\wix" --icon "$PSScriptRoot\Klubok.ico"
Stop-If ($LASTEXITCODE -ne 0) "jpackage failed: $LASTEXITCODE"
Get-FileHash "$Out\Klubok-$New.msi" | Format-List | Out-String | Write-Host
