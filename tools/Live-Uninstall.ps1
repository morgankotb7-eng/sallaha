<# Live check of the v4 uninstaller on this laptop: uninstall (with backup) -> everything gone -> restore -> back.
   The final install step of V4Check.cmd installs the new version again afterwards. Output: _results\uninstall-v4.txt #>
$ErrorActionPreference = 'Continue'
$root = Split-Path -Parent $PSScriptRoot
$out = Join-Path $root '_results\uninstall-v4.txt'
"Sallaha v4 uninstall/restore check $(Get-Date -Format s)" | Out-File $out -Encoding utf8
function Note([string]$s) { ('{0:HH:mm:ss}  {1}' -f (Get-Date), $s) | Out-File $out -Append -Encoding utf8 }
$inst = Join-Path $env:LOCALAPPDATA 'Programs\Sallaha'; $lnk = Join-Path $env:APPDATA 'Microsoft\Windows\Start Menu\Programs\Sallaha.lnk'
if (-not (Test-Path (Join-Path $inst 'Sallaha.ps1'))) { Note 'SKIP Sallaha is not installed'; exit 0 }
$un = Join-Path $root 'uninstall.ps1'   # the v4 uninstaller from this kit
$o = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $un 2>&1
$o | ForEach-Object { Note ("  uninstall: $_") }
Start-Sleep -Seconds 5
$bk = @(Get-ChildItem $env:TEMP -Directory -Filter 'Sallaha-uninstall-*' | Sort-Object LastWriteTime -Descending | Select-Object -First 1)
Note ("after uninstall: program={0} shortcut={1} data={2} backup={3}" -f (Test-Path $inst), (Test-Path $lnk), (Test-Path (Join-Path $env:LOCALAPPDATA 'Sallaha')), $(if ($bk) { $bk[0].FullName } else { 'none' }))
if (-not $bk) { Note 'FAIL no backup folder'; exit 1 }
$o = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $bk[0].FullName 'uninstall.ps1') -Restore $bk[0].FullName 2>&1
$o | ForEach-Object { Note ("  restore: $_") }
$ver = ''; try { $ver = (Get-Content (Join-Path $inst 'version.json') -Raw | ConvertFrom-Json).version } catch { }
Note ("after restore: program={0} version={1} shortcut={2} data={3}" -f (Test-Path (Join-Path $inst 'Sallaha.ps1')), $ver, (Test-Path $lnk), (Test-Path (Join-Path $env:LOCALAPPDATA 'Sallaha\logs')))
Remove-Item -LiteralPath $bk[0].FullName -Recurse -Force -ErrorAction SilentlyContinue   # this test's own backup
Note 'DONE'
