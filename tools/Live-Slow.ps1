<# Animation and window under heavy CPU load (simulates a slow or busy PC) on this laptop. LiveSlow.cmd runs it.
   Starts 2 CPU burners per logical processor (each stops by itself after 8 minutes), runs the normal live UI check (EN, light, motion on)
   while the PC is saturated, then stops only the burners it started. Nothing on the PC is changed; results: _results\slow-load.txt and _results\ui-v4-slow.txt
   What it proves: every check of the normal run still passes, the page fade ends at opacity 1, the Health number ends on its real value,
   and how much longer the run takes than the same run without load (the "normal" time is read from _results\ui-v4-en.txt). #>
param([int]$PerCore = 2, [switch]$NoMotion, [string]$Tag = 'slow')
$ErrorActionPreference = 'Continue'
$root = Split-Path -Parent $PSScriptRoot
$out = Join-Path $root '_results'; New-Item -ItemType Directory $out -Force | Out-Null
$log = Join-Path $out ("slow-load-$Tag.txt")
function Say([string]$s) { ('{0:HH:mm:ss}  {1}' -f (Get-Date), $s) | Out-File $log -Append -Encoding utf8 }
Remove-Item $log -Force -ErrorAction SilentlyContinue
$ps = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
function CpuLoad { try { [int](Get-CimInstance Win32_Processor | Measure-Object -Property LoadPercentage -Average).Average } catch { -1 } }
$n = [Environment]::ProcessorCount
Say ("variant $Tag : burners per core=$PerCore, motion off=$($NoMotion.IsPresent)"); Say ("logical processors: $n; CPU load before: " + (CpuLoad) + '%')
$burners = @()
for ($i = 0; $i -lt ($PerCore * $n); $i++) {
    $burners += Start-Process -FilePath $ps -ArgumentList @('-NoProfile', '-WindowStyle', 'Hidden', '-Command', '$e = (Get-Date).AddMinutes(8); while ((Get-Date) -lt $e) { $x = 1 + 1 }') -PassThru -WindowStyle Hidden
}
Start-Sleep -Seconds 6
Say ("burners started: $($burners.Count); CPU load with burners: " + (CpuLoad) + '%')
try {
    $env:SALLAHA_LIVE_TAG = $Tag; if ($NoMotion) { $env:SALLAHA_NO_MOTION = '1' }
    $t0 = Get-Date
    $p = Start-Process -FilePath $ps -ArgumentList @('-NoProfile', '-STA', '-ExecutionPolicy', 'Bypass', '-File', ('"' + (Join-Path $root 'tools\Live-UIv4.ps1') + '"'), '-Lang', 'en', '-Theme', 'light') -PassThru -WindowStyle Hidden
    if (-not $p.WaitForExit(480000)) { try { $p.Kill() } catch { }; Say 'UI run timed out after 8 minutes' }
    $secs = [int]((Get-Date) - $t0).TotalSeconds
    Say ("UI run under load took $secs s; CPU load right after: " + (CpuLoad) + '%')
} finally {
    foreach ($b in $burners) { try { if (-not $b.HasExited) { $b.Kill() } } catch { } }
    Remove-Item Env:\SALLAHA_LIVE_TAG -ErrorAction SilentlyContinue; Remove-Item Env:\SALLAHA_NO_MOTION -ErrorAction SilentlyContinue
}
Say 'burners stopped'
$r = Join-Path $out ("ui-v4-$Tag.txt"); $base = Join-Path $out 'ui-v4-en.txt'
if (Test-Path $r) {
    $txt = Get-Content $r -Raw
    $ok = ([regex]::Matches($txt, '\sOK\s')).Count; $bad = ([regex]::Matches($txt, '\sFAIL\s')).Count
    Say "checks under load: $ok OK, $bad FAIL"
    foreach ($k in 'health number settled', 'page fade finished', 'nothing clipped', 'motion on=') { $m = [regex]::Match($txt, "(?m)^.*$k.*$"); if ($m.Success) { Say ('  ' + $m.Value.Trim()) } }
    if (Test-Path $base) {
        $tb = Get-Content $base; $f = ($tb | Select-Object -Skip 1 -First 1) -replace '\s.*', ''; $l = ($tb | Where-Object { $_ -match '^\d\d:\d\d:\d\d' } | Select-Object -Last 1) -replace '\s.*', ''
        try { Say ('normal run (no load) took ' + [int]([datetime]::Parse($l) - [datetime]::Parse($f)).TotalSeconds + ' s (from ui-v4-en.txt)') } catch { }
    }
} else { Say 'no result file written' }
Say 'DONE'
