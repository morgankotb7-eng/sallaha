<#
  Pilot PC: collects what IT needs after a pilot week into ONE zip on the Desktop. Read-only (changes nothing).
  Takes: Sallaha version, the read-only self-test, the logs (event names, playbook ids, results; never what the user
  typed), the audit-chain check and the PC facts. Leaves out on purpose: saved requests (queue.json) and the ticket
  text files in reports\, because those hold what the user wrote.
  Usage (double-click CollectPilot.cmd, or): powershell -NoProfile -ExecutionPolicy Bypass -File tools\Collect-PilotResults.ps1
#>
$ErrorActionPreference = 'Continue'
$prog = Join-Path $env:LOCALAPPDATA 'Programs\Sallaha'; $data = Join-Path $env:LOCALAPPDATA 'Sallaha'
$stamp = (Get-Date).ToString('yyyyMMdd-HHmm')
$work = Join-Path $env:TEMP ("Sallaha-pilot-$env:COMPUTERNAME-$stamp")
New-Item -ItemType Directory -Path $work -Force | Out-Null
$sum = New-Object System.Collections.ArrayList
[void]$sum.Add("PC: $env:COMPUTERNAME   user: $env:USERNAME   collected: $(Get-Date -Format 'yyyy-MM-dd HH:mm')")
try { [void]$sum.Add('Sallaha version: ' + (Get-Content (Join-Path $prog 'version.json') -Raw | ConvertFrom-Json).version) } catch { [void]$sum.Add('Sallaha is not installed in ' + $prog) }
try { [void]$sum.Add('Windows: ' + (Get-CimInstance Win32_OperatingSystem -OperationTimeoutSec 10).Caption) } catch { }
try { $d = Get-CimInstance Win32_DesktopMonitor -OperationTimeoutSec 10 | Select-Object -First 1; Add-Type -AssemblyName System.Windows.Forms; $sc = [System.Windows.Forms.Screen]::PrimaryScreen; [void]$sum.Add(('Screen: {0}x{1}' -f $sc.Bounds.Width, $sc.Bounds.Height)) } catch { }
try { $lp = (Get-ItemProperty 'HKCU:\Control Panel\Desktop\WindowMetrics' -Name AppliedDPI -ErrorAction Stop).AppliedDPI; [void]$sum.Add(('Display scaling: {0} %' -f [math]::Round($lp / 96 * 100))) } catch { }
try { $t = (Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize' -Name AppsUseLightTheme -ErrorAction Stop).AppsUseLightTheme; [void]$sum.Add('Windows app theme: ' + $(if ($t -eq 0) { 'dark' } else { 'light' })) } catch { }
if (Test-Path (Join-Path $prog 'Sallaha.ps1')) {
    $st = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $prog 'Sallaha.ps1') -SelfTest 2>&1
    $st | Set-Content -LiteralPath (Join-Path $work 'selftest.txt') -Encoding UTF8
    try {
        Import-Module (Join-Path $prog 'src\Sallaha.Core.psm1') -Force -DisableNameChecking; Import-Module (Join-Path $prog 'src\Sallaha.Ops.psm1') -Force -DisableNameChecking
        $ac = Test-SallahaAuditChain -Path (Join-Path $data 'audit.log'); [void]$sum.Add(('Audit log: ok={0} entries={1} {2}' -f $ac.Ok, $ac.Count, $ac.Reason))
    } catch { [void]$sum.Add('Audit log check failed: ' + $_.Exception.Message) }
}
if (Test-Path (Join-Path $data 'logs')) { Copy-Item -Path (Join-Path $data 'logs') -Destination (Join-Path $work 'logs') -Recurse -Force }
foreach ($f in @('state.json', 'ready.json', 'prefs.json', 'audit.log', 'ui-state.json')) { if (Test-Path (Join-Path $data $f)) { Copy-Item (Join-Path $data $f) (Join-Path $work $f) } }
# counts from the local logs (same numbers the IT console shows, for this PC only)
$fixed = 0; $failed = 0; $fbYes = 0; $fbNo = 0
foreach ($lf in @(Get-ChildItem (Join-Path $data 'logs') -Filter 'sallaha-*.jsonl' -ErrorAction SilentlyContinue)) {
    foreach ($l in [IO.File]::ReadAllLines($lf.FullName)) {
        if ($l -match '"event":"transition"' -and $l -match '"to":"Fixed"') { $fixed++ }
        if ($l -match '"event":"transition"' -and $l -match '"to":"(RolledBack|RollbackFailed)"') { $failed++ }
        if ($l -match '"event":"feedback"' -and $l -match '"answer":"yes"') { $fbYes++ }
        if ($l -match '"event":"feedback"' -and $l -match '"answer":"no"') { $fbNo++ }
    }
}
[void]$sum.Add(("This PC: {0} fixes worked, {1} did not, 'did it work?' yes={2} no={3}" -f $fixed, $failed, $fbYes, $fbNo))
$sum | Set-Content -LiteralPath (Join-Path $work 'summary.txt') -Encoding UTF8
$zip = Join-Path ([Environment]::GetFolderPath('Desktop')) ("Sallaha-pilot-$env:COMPUTERNAME-$stamp.zip")
Compress-Archive -Path (Join-Path $work '*') -DestinationPath $zip -Force
Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue
$sum
"`nSaved: $zip   (send this file to IT; it holds no text you typed)"
