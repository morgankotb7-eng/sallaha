# Live tests on a real PC for the paths that cannot be faked by the unit suite:
#   1. print.queue  : a real stuck (paused) print job of the current user on a local printer, cancelled by the playbook
#   2. drives.reconnect : a real persistent mapping (HKCU\Network) that is not connected, reconnected by the playbook
#   3. StatsSharePath : unreachable share is non-fatal; a reachable path receives one JSON line
# Everything it creates is removed at the end; the default printer and its Windows setting are restored.
# Uses the INSTALLED program and config, a throw-away state file, and answers 'yes' to consent itself.
# Results: <kit>\_results\extras.txt
param([switch]$SkipPrinter, [switch]$SkipDrives, [switch]$SkipStats)
$ErrorActionPreference = 'Continue'
$root = Split-Path -Parent $PSScriptRoot
$outDir = Join-Path $root '_results'; New-Item -ItemType Directory $outDir -Force | Out-Null
$out = Join-Path $outDir 'extras.txt'
"Sallaha live extras $(Get-Date -Format s) user=$env:USERNAME host=$env:COMPUTERNAME" | Out-File $out -Encoding utf8
function Note([string]$m) { $m | Out-File $out -Append -Encoding utf8 }

$app = Join-Path $env:LOCALAPPDATA 'Programs\Sallaha'
if (-not (Test-Path (Join-Path $app 'Sallaha.ps1'))) { $app = Join-Path $root 'app'; Note "installed copy not found, using kit app folder" }
Import-Module (Join-Path $app 'src\Sallaha.Core.psm1') -Force
Import-Module (Join-Path $app 'src\Sallaha.Platform.psm1') -Force
$cfgRes = Import-SallahaConfig -Path (Join-Path $app 'config\sallaha.config.json')
$cfg = $cfgRes.Config
Note "config valid=$($cfgRes.Valid) dryRun=$($cfg.DryRun) enabled=$(@($cfg.EnabledFixes) -join ',')"
$cfg.DryRun = $false
$paths = Get-SallahaPaths
$plat = New-SallahaPlatform
$pbs = Import-SallahaPlaybooks -Dir (Join-Path $app 'src\playbooks')
$yes = { param($pb, $diag) 'yes' }
function Run-Pb([string]$id) {
    $ctx = New-SallahaContext -Config $cfg -Paths $paths -Platform $plat -State (Read-SallahaState -Path '') -Interactive
    $r = Invoke-SallahaPlaybook -Playbook $pbs[$id] -Context $ctx -ConsentProvider $yes -Interactive
    Note ("  result: " + $r.State)
    if ($r.Diagnosis -and $r.Diagnosis.Findings) { Note ("  findings: " + (@($r.Diagnosis.Findings) -join ' | ')) }
    Note ("  states: " + (@($r.History | ForEach-Object { $_.to }) -join ' > '))
    if ($r.Error) { Note ("  error: " + $r.Error) }
    return $r
}

# ------------------------------------------------------------------ 1. printer
if (-not $SkipPrinter) {
    Note ''; Note '[1] print.queue with a real paused job'
    $regPath = 'HKCU:\Software\Microsoft\Windows NT\CurrentVersion\Windows'
    $origLegacy = (Get-ItemProperty $regPath -Name LegacyDefaultPrinterMode -ErrorAction SilentlyContinue).LegacyDefaultPrinterMode
    $printers = @(& $plat.GetPrinters)
    Note ("  printers: " + (@($printers | ForEach-Object { "$($_.Name)$(if ($_.Default) {'(default)'})$(if ($_.WorkOffline) {'(offline)'})" }) -join '; '))
    $orig = (@($printers | Where-Object { $_.Default }) | Select-Object -First 1).Name
    $target = @('Microsoft Print to PDF', 'Microsoft XPS Document Writer') | Where-Object { $n = $_; @($printers | Where-Object { $_.Name -eq $n }).Count -gt 0 } | Select-Object -First 1
    $child = $null
    if (-not $target) { Note '  SKIP: no local virtual printer' }
    else {
        try {
            Note "  original default='$orig' legacyMode='$origLegacy' test printer='$target'"
            Note ("  set default to test printer: " + (& $plat.SetDefaultPrinter $target))
            $helper = Join-Path $PSScriptRoot 'Live-PrintJob.ps1'
            $child = Start-Process powershell.exe -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-WindowStyle', 'Hidden', '-File', ('"' + $helper + '"'), '-Printer', ('"' + $target + '"')) -PassThru
            $job = $null
            for ($i = 0; $i -lt 30 -and -not $job; $i++) { Start-Sleep 1; $job = @(Get-PrintJob -PrinterName $target -ErrorAction SilentlyContinue | Where-Object { $_.UserName -eq $env:USERNAME }) | Select-Object -First 1 }
            if (-not $job) { Note '  no job appeared in 30 s (driver kept it in the app); cannot test the cancel path' }
            else {
                Note "  job $($job.Id) status='$($job.JobStatus)'"
                try { $cj = @(Get-CimInstance Win32_PrintJob -Filter ("JobId=" + $job.Id) | Where-Object { ([string]$_.Name).StartsWith($target + ',') }); $pr = $cj | Invoke-CimMethod -MethodName Pause -ErrorAction Stop; Note "  paused the job as the user via Win32_PrintJob (no admin): rc=$($pr.ReturnValue)" } catch { Note "  pause failed: $($_.Exception.Message)" }
                Start-Sleep 2
                Note ("  job status now: " + (@(Get-PrintJob -PrinterName $target -ID $job.Id -ErrorAction SilentlyContinue).JobStatus))
                $r = Run-Pb 'print.queue'
                $after = @(Get-PrintJob -PrinterName $target -ErrorAction SilentlyContinue | Where-Object { $_.Id -eq $job.Id })
                $left = @($after | Where-Object { [string]$_.JobStatus -notmatch 'Deleting' }).Count
                Note ("  job after fix: " + $(if ($after) { [string]$after[0].JobStatus } else { 'gone' }))
                if ($child -and -not $child.HasExited) { Stop-Process -Id $child.Id -Force; Start-Sleep 3 }
                Note ("  job after the printing app stopped: " + $(if (@(Get-PrintJob -PrinterName $target -ErrorAction SilentlyContinue | Where-Object { $_.Id -eq $job.Id }).Count) { 'STILL THERE' } else { 'gone' }))
                Note ("  PRINT TEST: " + $(if ($r.State -eq 'Fixed' -and $left -eq 0) { 'PASS' } else { 'FAIL' }))
            }
        } catch { Note "  ERROR: $($_.Exception.Message)" }
        finally {
            if ($child -and -not $child.HasExited) { try { Stop-Process -Id $child.Id -Force } catch { } }
            foreach ($j in @(Get-CimInstance Win32_PrintJob -ErrorAction SilentlyContinue | Where-Object { $_.Owner -eq $env:USERNAME -and ([string]$_.Name).StartsWith($target + ',') })) { try { $j | Remove-CimInstance } catch { } }
            if ($orig) { Note ("  restore default '$orig': " + (& $plat.SetDefaultPrinter $orig)) }
            if ($null -eq $origLegacy) { Remove-ItemProperty $regPath -Name LegacyDefaultPrinterMode -ErrorAction SilentlyContinue }
            else { Set-ItemProperty $regPath -Name LegacyDefaultPrinterMode -Value $origLegacy }
            $nowDef = (@(& $plat.GetPrinters | Where-Object { $_.Default }) | Select-Object -First 1).Name
            Note "  default printer now='$nowDef' (expected '$orig')"
            Remove-Item (Join-Path $env:TEMP 'sallaha-printtest.out') -ErrorAction SilentlyContinue
        }
    }
}

# ------------------------------------------------------------------ 2. mapped drive
if (-not $SkipDrives) {
    Note ''; Note '[2] drives.reconnect with a real persistent mapping that is not connected'
    $dom = $env:USERDNSDOMAIN
    if (-not $dom) { Note '  SKIP: not on a domain' }
    else {
        # a share the user can reach: the domain NETLOGON share (office network / VPN), otherwise Microsoft's public
        # read-only Sysinternals WebDAV share (needs the WebClient service), only as a test target
        $remote = $null
        foreach ($cand in @("\\$dom\NETLOGON", "\\$env:COMPUTERNAME\print`$", '\\localhost\print$', '\\live.sysinternals.com\tools')) { if (Test-Path -LiteralPath $cand) { $remote = $cand; break } }
        if (-not $remote) { $remote = "\\$dom\NETLOGON" }
        $letter = @('S', 'T', 'U', 'V', 'W', 'Q') | Where-Object { -not (Test-Path ($_ + ':\')) -and -not (Test-Path ("HKCU:\Network\" + $_)) } | Select-Object -First 1
        $reach = Test-Path -LiteralPath $remote
        Note "  share '$remote' reachable as the user: $reach ; test letter $letter"
        if (-not $letter) { Note '  SKIP: no free letter' }
        else {
            try {
                $k = "HKCU:\Network\$letter"
                New-Item -Path $k -Force | Out-Null
                New-ItemProperty -Path $k -Name RemotePath -Value $remote -PropertyType String -Force | Out-Null
                New-ItemProperty -Path $k -Name UserName -Value '' -PropertyType String -Force | Out-Null
                New-ItemProperty -Path $k -Name ProviderName -Value 'Microsoft Windows Network' -PropertyType String -Force | Out-Null
                New-ItemProperty -Path $k -Name ProviderType -Value 131072 -PropertyType DWord -Force | Out-Null
                New-ItemProperty -Path $k -Name ConnectionType -Value 1 -PropertyType DWord -Force | Out-Null
                New-ItemProperty -Path $k -Name DeferFlags -Value 4 -PropertyType DWord -Force | Out-Null
                Note ("  before: " + (@(& $plat.GetMappedDrives | ForEach-Object { "$($_.Letter)=$($_.Remote) connected=$($_.Connected)" }) -join '; '))
                $r = Run-Pb 'drives.reconnect'
                                $con = Test-Path ($letter + ':\')
                Note "  drive $letter`: connected after fix: $con"
                Note ("  DRIVE TEST: " + $(if (($reach -and $r.State -eq 'Fixed' -and $con) -or (-not $reach -and $r.State -ne 'Fixed')) { 'PASS' } else { 'FAIL' }))
                # failure path: a share that does not exist -> one attempt, no prompt, backoff recorded, no crash
                $bad = "\\$dom\SallahaNoSuchShare"
                $k2 = 'HKCU:\Network\' + (@('R', 'P', 'O') | Where-Object { -not (Test-Path ($_ + ':\')) -and -not (Test-Path ("HKCU:\Network\" + $_)) } | Select-Object -First 1)
                $l2 = Split-Path $k2 -Leaf
                New-Item -Path $k2 -Force | Out-Null
                New-ItemProperty -Path $k2 -Name RemotePath -Value $bad -PropertyType String -Force | Out-Null
                New-ItemProperty -Path $k2 -Name ProviderType -Value 131072 -PropertyType DWord -Force | Out-Null
                New-ItemProperty -Path $k2 -Name ConnectionType -Value 1 -PropertyType DWord -Force | Out-Null
                Remove-Item "HKCU:\Network\$letter" -Recurse -ErrorAction SilentlyContinue   # only the bad one is "disconnected" now? (S is connected, so it is skipped anyway)
                Note "  failure path: $l2 -> $bad"
                $sw = [Diagnostics.Stopwatch]::StartNew()
                $r2 = Run-Pb 'drives.reconnect'
                Note "  took $([int]$sw.Elapsed.TotalSeconds) s"
                Note ("  DRIVE FAILURE-PATH TEST: " + $(if ($r2.State -ne 'Fixed') { 'PASS (not reported as fixed)' } else { 'FAIL' }))
            } catch { Note "  ERROR: $($_.Exception.Message)" }
            finally {
                foreach ($l in @($letter, $l2)) {
                    if (-not $l) { continue }
                    $null = & net.exe use ($l + ':') /delete /y 2>&1
                    Remove-Item ("HKCU:\Network\" + $l) -Recurse -ErrorAction SilentlyContinue
                }
                Note ("  cleanup: mappings left = " + (@(& $plat.GetMappedDrives).Count))
            }
        }
    }
}

# ------------------------------------------------------------------ 3. stats channel
if (-not $SkipStats) {
    Note ''; Note '[3] StatsSharePath'
    $fake = @{ PlaybookId = 'temp.cleanup'; State = 'Fixed'; RunId = 'live-test' }
    $c1 = @{} + $cfg; $c1.StatsSharePath = "\\$env:COMPUTERNAME\SallahaNoSuchShare"
    $sw = [Diagnostics.Stopwatch]::StartNew()
    $a = Write-SallahaStatRecord -Config $c1 -Result $fake -Mail 'skipped:test'
    Note "  unreachable share -> '$a' in $([int]$sw.Elapsed.TotalSeconds) s (must be error:..., not a crash)"
    $dir = Join-Path $env:TEMP 'sallaha-stats-test'; New-Item -ItemType Directory $dir -Force | Out-Null
    $c2 = @{} + $cfg; $c2.StatsSharePath = $dir
    $b = Write-SallahaStatRecord -Config $c2 -Result $fake -Mail 'skipped:test'
    $line = Get-Content (Join-Path $dir ($env:COMPUTERNAME + '.jsonl')) -ErrorAction SilentlyContinue | Select-Object -Last 1
    Note "  reachable folder -> '$b'; line: $line"
    try { $o = $line | ConvertFrom-Json; Note ("  STATS TEST: " + $(if ($a -like 'error:*' -and $b -eq 'written' -and $o.playbook -eq 'temp.cleanup') { 'PASS' } else { 'FAIL' })) } catch { Note '  STATS TEST: FAIL (bad JSON)' }
    Remove-Item $dir -Recurse -Force -ErrorAction SilentlyContinue
}
Note ''; Note "DONE $(Get-Date -Format s)"
