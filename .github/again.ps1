# Removes a published Klubok, then installs one again, and checks that the installer goes to its end and the app opens.
param([Parameter(Mandatory)][string]$First, [Parameter(Mandatory)][string]$Then, [switch]$Open)
$ErrorActionPreference = "Stop"
$failed = @()
function Check($name, [bool]$ok) {
  if ($ok) { Write-Host "OK     $name" } else { Write-Host "ECHEC  $name"; $script:failed += $name }
}
function WaitFor([scriptblock]$test, [int]$seconds) {
  for ($i = 0; $i -lt $seconds * 2; $i++) { if (& $test) { return $true }; Start-Sleep -Milliseconds 500 }
  return $false
}
function Shown {
  @(Get-ItemProperty HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*, HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\* -ErrorAction SilentlyContinue |
    Where-Object DisplayName -like "Klubok*" | ForEach-Object DisplayVersion)
}
function Install($version, $how) {
  $p = Start-Process msiexec "/i `"$PWD\$version.msi`" $how /norestart /l*v `"$PWD\$version.log`"" -Wait -PassThru
  Check "$version installed $how (exit $($p.ExitCode))" ($p.ExitCode -in 0, 3010)
  if ($p.ExitCode -notin 0, 3010) { Select-String "$version.log" -Pattern "value 3" -Context 12, 1 | Select-Object -First 1 | Out-String | Write-Host }
}
$folder = "$env:ProgramFiles\Klubok"
foreach ($v in @($First, $Then) | Select-Object -Unique) { Invoke-WebRequest "https://github.com/tiberium121/klubok/releases/download/v$v/Klubok.msi" -OutFile "$v.msi" }

Install $First "/qn"
if ($Open) { Start-Process "$folder\Klubok.exe"; Check "$First opens" (WaitFor { Get-Process Klubok -ErrorAction SilentlyContinue } 30); Start-Sleep 5 }
$p = Start-Process msiexec "/x `"$PWD\$First.msi`" /qn /norestart" -Wait -PassThru
Check "$First removed (exit $($p.ExitCode))" ($p.ExitCode -in 0, 3010)
Write-Host "left behind: folder $(Test-Path $folder), service $((Get-Service KlubokEngine -ErrorAction SilentlyContinue).Status), process $(@(Get-Process Klubok* -ErrorAction SilentlyContinue).Count), shown $((Shown) -join ' ')"

Install $Then "/passive"
$now = @(Shown)
Check "one Klubok, version $($now -join ', ')" ($now.Count -eq 1 -and $now[0] -like "$Then*")
Get-Process Klubok -ErrorAction SilentlyContinue | Stop-Process -Force
Start-Process "$folder\Klubok.exe"
Start-Sleep 12
Check "$Then opens and stays open" ($null -ne (Get-Process Klubok -ErrorAction SilentlyContinue))
if ($failed.Count) { Write-Host "`n$($failed.Count) echec(s)"; exit 1 }
