<# One double-click check of v4 on this laptop (V4Check.cmd). Order: tests -> self-test -> live UI (EN, AR, dark, one
   reversible real fix + Undo, Undo + Try again) -> share features (update/rollback, rings, kill switch, no-code) -> uninstall/restore -> install the new version in place of the old one -> install check.
   Nothing is e-mailed; requests are never submitted. Results: _results\*.txt, screenshots: docs\screenshots\v4-*.jpg #>
$ErrorActionPreference = 'Continue'
$root = Split-Path -Parent $PSScriptRoot
$out = Join-Path $root '_results'
New-Item -ItemType Directory $out -Force | Out-Null
Get-ChildItem $root -Recurse -File | Unblock-File -ErrorAction SilentlyContinue
$ps = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
function Step([string]$s) { ('{0:HH:mm:ss}  {1}' -f (Get-Date), $s) | Out-File (Join-Path $out 'v4-progress.txt') -Append -Encoding utf8 }
Remove-Item (Join-Path $out 'v4-progress.txt'), (Join-Path $out 'v4-done.txt') -Force -ErrorAction SilentlyContinue
Step 'tests'
& $ps -NoProfile -ExecutionPolicy Bypass -File (Join-Path $root 'tests\Run-Tests.ps1') *>&1 | Out-File (Join-Path $out 'tests-v4.txt') -Encoding utf8
"exit=$LASTEXITCODE" | Out-File (Join-Path $out 'tests-v4.txt') -Encoding utf8 -Append
Step 'self-test'
& $ps -NoProfile -ExecutionPolicy Bypass -File (Join-Path $root 'app\Sallaha.ps1') -SelfTest *>&1 | Out-File (Join-Path $out 'selftest-v4.txt') -Encoding utf8
$inst = Join-Path $env:LOCALAPPDATA 'Programs\Sallaha\Sallaha.ps1'
if (Test-Path $inst) { & $ps -NoProfile -ExecutionPolicy Bypass -File $inst -Stop | Out-Null }
foreach ($a in @(@('-Lang', 'en', '-Theme', 'light'), @('-Lang', 'ar-EG', '-Theme', 'light'), @('-Lang', 'en', '-Theme', 'dark'), @('-Lang', 'ar-EG', '-Theme', 'dark'))) {
    Step ('ui ' + ($a -join ' '))
    $p = Start-Process -FilePath $ps -ArgumentList (@('-NoProfile', '-STA', '-ExecutionPolicy', 'Bypass', '-File', ('"' + (Join-Path $root 'tools\Live-UIv4.ps1') + '"')) + $a) -PassThru -WindowStyle Hidden
    if (-not $p.WaitForExit(600000)) { try { $p.Kill() } catch { }; Step '  ui run timed out' }
}
Step 'ui real fix (Teams cache to quarantine, only when Teams is closed; reversible) + undo'
$p = Start-Process -FilePath $ps -ArgumentList @('-NoProfile', '-STA', '-ExecutionPolicy', 'Bypass', '-File', ('"' + (Join-Path $root 'tools\Live-UIv4.ps1') + '"'), '-Lang', 'en', '-RealFix') -PassThru -WindowStyle Hidden
if (-not $p.WaitForExit(600000)) { try { $p.Kill() } catch { }; Step '  real-fix run timed out' }
Step 'ui undo + Try again (real no-code fix on a test folder in %TEMP%, one file held open)'
$p = Start-Process -FilePath $ps -ArgumentList @('-NoProfile', '-STA', '-ExecutionPolicy', 'Bypass', '-File', ('"' + (Join-Path $root 'tools\Live-UIv4.ps1') + '"'), '-Lang', 'en', '-UndoRetry') -PassThru -WindowStyle Hidden
if (-not $p.WaitForExit(600000)) { try { $p.Kill() } catch { }; Step '  undo-retry run timed out' }
Step 'share features: update + rollback, rings, kill switch, no-code (test copy in %TEMP%, dry run)'
$p = Start-Process -FilePath $ps -ArgumentList @('-NoProfile', '-STA', '-ExecutionPolicy', 'Bypass', '-File', ('"' + (Join-Path $root 'tools\Live-Update.ps1') + '"')) -PassThru -WindowStyle Hidden
if (-not $p.WaitForExit(900000)) { try { $p.Kill() } catch { }; Step '  share-features run timed out' }
Step 'uninstall / restore'
& $ps -NoProfile -ExecutionPolicy Bypass -File (Join-Path $root 'tools\Live-Uninstall.ps1') | Out-Null
Step 'install v4 in place of the old one'
Remove-Item -LiteralPath (Join-Path $env:LOCALAPPDATA 'Sallaha\ready.json') -Force -ErrorAction SilentlyContinue   # only the fresh start may answer the install check
& $ps -NoProfile -ExecutionPolicy Bypass -File (Join-Path $root 'install.ps1') -NoAutostart -Config (Join-Path $root 'app\config\sallaha.config.json') *>&1 | Out-File (Join-Path $out 'update-v4.txt') -Encoding utf8
Step 'install check'
& $ps -NoProfile -ExecutionPolicy Bypass -File (Join-Path $root 'tools\Check-InstallV4.ps1') | Out-Null
Step 'done'
'DONE' | Out-File (Join-Path $out 'v4-done.txt') -Encoding utf8
