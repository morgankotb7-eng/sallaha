<# One double-click check of v4.1 on this laptop (V41Check.cmd), about 10 minutes. Order:
   1. all tests  2. raw read-only probe of the three new Windows reads (devices, pending restart, Office Click-to-Run)
   3. live UI in English and Arabic (dry run, own temp data) with screenshots of the new device and updates cards
   4. install this version in place of the installed one (UpdateInstalled)  5. install check.
   Nothing is e-mailed, no request is submitted, nothing is launched, nothing on the PC is changed.
   Results: _results\v41-*.txt   Screenshots: docs\screenshots\v4-devices-*.jpg, v4-updates-*.jpg #>
$ErrorActionPreference = 'Continue'
$root = Split-Path -Parent $PSScriptRoot
$out = Join-Path $root '_results'
New-Item -ItemType Directory $out -Force | Out-Null
Get-ChildItem $root -Recurse -File | Unblock-File -ErrorAction SilentlyContinue
$ps = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
$prog = Join-Path $out 'v41-progress.txt'
function Step([string]$s) { ('{0:HH:mm:ss}  {1}' -f (Get-Date), $s) | Out-File $prog -Append -Encoding utf8 }
Remove-Item $prog, (Join-Path $out 'v41-done.txt') -Force -ErrorAction SilentlyContinue

Step 'tests'
& $ps -NoProfile -ExecutionPolicy Bypass -File (Join-Path $root 'tests\Run-Tests.ps1') *>&1 | Out-File (Join-Path $out 'v41-tests.txt') -Encoding utf8
"exit=$LASTEXITCODE" | Out-File (Join-Path $out 'v41-tests.txt') -Encoding utf8 -Append

Step 'probe (read-only)'
$probe = Join-Path $out 'v41-probe.txt'
& $ps -NoProfile -ExecutionPolicy Bypass -Command @"
Import-Module '$root\app\src\Sallaha.Core.psm1' -Force -DisableNameChecking
Import-Module '$root\app\src\Sallaha.Platform.psm1' -Force -DisableNameChecking
`$p = New-SallahaPlatform
'--- problem devices (raw, all classes)'
try { `$raw = @(& `$p.GetProblemDevices); foreach (`$d in `$raw) { '{0} | class={1} | code={2} | hw={3} | compat={4}' -f `$d.Name, `$d.Class, `$d.Code, `$d.HardwareId, (@(`$d.CompatibleIds) -join ',') } ; 'count=' + `$raw.Count } catch { 'ERROR ' + `$_.Exception.Message }
'--- shown to the user (after filtering)'
try { foreach (`$d in @(Select-SallahaProblemDevices -Devices `$raw)) { '{0} | {1} | {2} | kind={3}' -f `$d.Name, `$d.Class, `$d.Reason, `$d.Kind } } catch { 'ERROR ' + `$_.Exception.Message }
'--- pending restart'
try { `$r = & `$p.GetPendingRestart; 'pending={0} reasons={1} unknown={2}' -f `$r.Pending, (@(`$r.Reasons) -join ','), `$r.Unknown } catch { 'ERROR ' + `$_.Exception.Message }
'--- office click-to-run'
try { `$o = & `$p.GetOfficeC2R; 'present={0} client={1} version={2} managed={3}' -f `$o.Present, `$o.Client, `$o.Version, `$o.Managed } catch { 'ERROR ' + `$_.Exception.Message }
"@ *>&1 | Out-File $probe -Encoding utf8

$inst = Join-Path $env:LOCALAPPDATA 'Programs\Sallaha\Sallaha.ps1'
if (Test-Path $inst) { & $ps -NoProfile -ExecutionPolicy Bypass -File $inst -Stop | Out-Null }
foreach ($a in @(@('-Lang', 'en', '-Theme', 'light'), @('-Lang', 'ar-EG', '-Theme', 'light'))) {
    Step ('ui ' + ($a -join ' '))
    $p = Start-Process -FilePath $ps -ArgumentList (@('-NoProfile', '-STA', '-ExecutionPolicy', 'Bypass', '-File', ('"' + (Join-Path $root 'tools\Live-UIv4.ps1') + '"')) + $a) -PassThru -WindowStyle Hidden
    if (-not $p.WaitForExit(600000)) { try { $p.Kill() } catch { }; Step '  ui run timed out' }
}

Step 'install this version (UpdateInstalled)'
if (Test-Path (Join-Path $env:LOCALAPPDATA 'Sallaha\ready.json')) { Remove-Item (Join-Path $env:LOCALAPPDATA 'Sallaha\ready.json') -Force -ErrorAction SilentlyContinue }
& $ps -NoProfile -ExecutionPolicy Bypass -File (Join-Path $root 'install.ps1') -NoAutostart -Config (Join-Path $root 'app\config\sallaha.config.json') *>&1 | Out-File (Join-Path $out 'v41-update.txt') -Encoding utf8
& $ps -NoProfile -ExecutionPolicy Bypass -File (Join-Path $root 'tools\Check-InstallV4.ps1') *>&1 | Out-File (Join-Path $out 'v41-install-check.txt') -Encoding utf8
Step 'done'
'done' | Out-File (Join-Path $out 'v41-done.txt') -Encoding utf8
