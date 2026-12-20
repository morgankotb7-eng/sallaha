<# Live check of the v4 share features on the real laptop: update with rollback, rollout rings, kill switch, no-code playbooks.
   Safe by design:
   - runs a separate copy of Sallaha in %TEMP%\SallahaUpdLive with its own data folder (LOCALAPPDATA points there for this run)
   - the "share" is a temp folder; packages are built from this kit (the real update share is never touched)
   - the test copy runs in DryRun: no fix changes anything on the PC; no request, no e-mail
   - the installed Sallaha is asked to exit for the run (only one Sallaha per user can run) and is started again at the end
   Steps:
     A  IT publishes 4.0.1 for the pilot ring -> the app updates itself from the share, the new version starts and reports ready
     B  IT points the ring back to 4.0.0 -> the app goes back to 4.0.0
     C  IT publishes a broken 4.0.2 that never starts -> automatic rollback to 4.0.0, and 4.0.2 is not tried again on this PC
     D  a 4.0.3 package changed after it was published (hash mismatch) -> refused, nothing installed
     E  kill switch: one fix killed from rollout.json -> that fix is disabled, others still run; killAll -> every fix disabled
     F  no-code playbook: a template alone is not offered; once IT puts it in approved\ it is offered and runs (dry run only)
   Usage: powershell -NoProfile -STA -ExecutionPolicy Bypass -File tools\Live-Update.ps1
   Output: _results\live-update.txt (+ _results\live-update-logs\) #>
param([int]$WaitSec = 240)
$ErrorActionPreference = 'Continue'
$root = Split-Path -Parent $PSScriptRoot
New-Item -ItemType Directory (Join-Path $root '_results') -Force | Out-Null
$OutFile = Join-Path $root '_results\live-update.txt'
"Sallaha v4 live update/rollout check $(Get-Date -Format s) host=$env:COMPUTERNAME PS=$($PSVersionTable.PSVersion)" | Out-File $OutFile -Encoding utf8
$script:Ok = 0; $script:Fail = 0
function Note([string]$s) { ('{0:HH:mm:ss}  {1}' -f (Get-Date), $s) | Out-File $OutFile -Append -Encoding utf8 }
function Check([bool]$ok, [string]$what) { if ($ok) { $script:Ok++; Note "     OK   $what" } else { $script:Fail++; Note "     FAIL $what" } }

Import-Module (Join-Path $root 'app\src\Sallaha.Core.psm1') -Global -Force -DisableNameChecking
Import-Module (Join-Path $root 'app\src\Sallaha.Ops.psm1') -Global -Force -DisableNameChecking

$realLad = $env:LOCALAPPDATA
$started = Get-Date
$T = Join-Path $env:TEMP 'SallahaUpdLive'
$lad = Join-Path $T 'Local'; $prog = Join-Path $lad 'Programs\Sallaha'; $data = Join-Path $lad 'Sallaha'
$share = Join-Path $T 'share'; $upd = Join-Path $share 'updates'

function Test-Running { $m = $null; if ([System.Threading.Mutex]::TryOpenExisting(('Local\Sallaha.' + $env:USERNAME), [ref]$m)) { $m.Dispose(); return $true }; return $false }
function Wait-Until([scriptblock]$Cond, [int]$Sec) { $d = (Get-Date).AddSeconds($Sec); while ((Get-Date) -lt $d) { if (& $Cond) { return $true }; Start-Sleep -Seconds 2 }; return [bool](& $Cond) }
function Stop-Sallaha([string]$Script) {
    if (-not (Test-Running)) { return $true }
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $Script -Stop | Out-Null
    return (Wait-Until { -not (Test-Running) } 30)
}
function Start-TestApp {
    $env:LOCALAPPDATA = $lad
    Start-Process -FilePath 'powershell.exe' -WindowStyle Hidden -ArgumentList @('-NoProfile', '-STA', '-ExecutionPolicy', 'Bypass', '-WindowStyle', 'Hidden', '-File', ('"' + (Join-Path $prog 'Sallaha.ps1') + '"'), '-Show')
}
function Restart-TestApp { [void](Stop-Sallaha (Join-Path $prog 'Sallaha.ps1')); Start-TestApp }
function Get-Ver { try { return [string](Read-SallahaJson -Path (Join-Path $prog 'version.json')).version } catch { return '?' } }
function Get-ReadyVer { try { return [string](Read-SallahaJson -Path (Join-Path $data 'ready.json')).version } catch { return '' } }
function Count-Event([string]$Name) {
    $n = 0
    foreach ($f in @(Get-ChildItem -LiteralPath (Join-Path $data 'logs') -Filter '*.jsonl' -File -ErrorAction SilentlyContinue)) {
        try { $n += ([regex]::Matches([IO.File]::ReadAllText($f.FullName), ('"event":"' + [regex]::Escape($Name) + '"'))).Count } catch { }
    }
    return $n
}
function Set-Rollout([string]$Target, [string[]]$KillFixes = @(), [bool]$KillAll = $false) {
    $r = [ordered]@{ version = 1; killAll = $KillAll; killFixes = @($KillFixes); rings = @(@{ name = 'pilot'; hosts = @([string]$env:COMPUTERNAME) }); targets = @{ pilot = $Target } }
    [IO.File]::WriteAllText((Join-Path $share 'rollout.json'), ($r | ConvertTo-Json -Depth 5))
}
function New-Package([string]$Ver, [string]$Mode = 'good') {
    $dst = Join-Path $upd $Ver
    Copy-Item -Path (Join-Path $root 'app') -Destination $dst -Recurse -Force
    Remove-Item -LiteralPath (Join-Path $dst 'config\sallaha.config.json') -Force
    [IO.File]::WriteAllText((Join-Path $dst 'version.json'), ('{ "version": "' + $Ver + '" }'))
    if ($Mode -eq 'broken') {
        # this build cannot start (it never writes ready.json); -Stop still works so the test can clean up
        $f = Join-Path $dst 'Sallaha.ps1'; $t = [IO.File]::ReadAllText($f)
        $i = $t.IndexOf("`$ErrorActionPreference = 'Stop'")
        $t = $t.Substring(0, $i) + "if (-not (`$SelfTest -or `$Stop)) { throw 'live test: deliberately broken build' }`r`n" + $t.Substring($i)
        [IO.File]::WriteAllText($f, $t, (New-Object Text.UTF8Encoding($false)))
    }
    [void](New-SallahaUpdateManifest -Dir $dst -Version $Ver)
    if ($Mode -eq 'tampered') { Add-Content -LiteralPath (Join-Path $dst 'src\Sallaha.Ops.psm1') -Value '# changed after publishing' }
    return (Test-SallahaUpdatePackage -Dir $dst -ExpectVersion $Ver)
}
function Invoke-Worker([hashtable]$Job) {
    # the real worker script, run the same way the window runs it (own runspace with the app's modules), in this test's data folder
    $env:LOCALAPPDATA = $lad
    $Job.Lang = 'en'; $Job.Origin = 'home'; $Job.DryRun = $true
    $iss = [System.Management.Automation.Runspaces.InitialSessionState]::CreateDefault()
    $iss.ImportPSModule([string[]]@((Join-Path $prog 'src\Sallaha.Core.psm1'), (Join-Path $prog 'src\Sallaha.Platform.psm1'), (Join-Path $prog 'src\Sallaha.Checks.psm1'), (Join-Path $prog 'src\Sallaha.Ops.psm1')))
    $rs = [runspacefactory]::CreateRunspace($iss); $rs.ApartmentState = 'STA'; $rs.Open()
    $sync = [hashtable]::Synchronized(@{})
    $ps = [powershell]::Create(); $ps.Runspace = $rs
    [void]$ps.AddScript([IO.File]::ReadAllText((Join-Path $prog 'src\Sallaha.Worker.ps1'))).AddArgument($Job).AddArgument($sync).AddArgument($prog)
    try { [void]$ps.Invoke() } catch { Note "     worker threw: $($_.Exception.Message)" }
    $ps.Dispose(); $rs.Dispose()
    return $sync.Result
}

try {
    # ---------------------------------------------------------------- setup
    $inst = Join-Path $realLad 'Programs\Sallaha\Sallaha.ps1'
    $script:WasRunning = Test-Running
    if ($script:WasRunning) { Check (Stop-Sallaha $inst) 'installed Sallaha exited for the run' }
    if (Test-Path $T) { Remove-Item $T -Recurse -Force }
    New-Item -ItemType Directory $prog, $data, $upd, (Join-Path $share 'nocode\approved') -Force | Out-Null
    Copy-Item -Path (Join-Path $root 'app\*') -Destination $prog -Recurse -Force
    $cp = Join-Path $prog 'config\sallaha.config.json'
    $cj = [IO.File]::ReadAllText($cp, [Text.Encoding]::UTF8) | ConvertFrom-Json
    $cj.DryRun = $true; $cj.SendAutoFixedEmails = $false; $cj.HelpdeskMailbox = 'servicedesk@company.example'; $cj.Language = 'en'
    $cj | Add-Member -NotePropertyName TicketTeams -NotePropertyValue @() -Force
    foreach ($kv in @(@('AllowLocalSharePaths', $true), @('RolloutPath', $share), @('UpdateSharePath', $upd), @('NoCodePlaybooksPath', (Join-Path $share 'nocode')))) { $cj | Add-Member -NotePropertyName $kv[0] -NotePropertyValue $kv[1] -Force }
    [IO.File]::WriteAllText($cp, ($cj | ConvertTo-Json -Depth 8), (New-Object Text.UTF8Encoding($true)))
    [IO.File]::WriteAllText((Join-Path $data 'prefs.json'), ((@{ PrivacyAccepted = '1'; AcceptedAt = (Get-Date).ToString('o') }) | ConvertTo-Json))
    foreach ($v in @(@('4.0.0', 'good'), @('4.0.1', 'good'), @('4.0.2', 'broken'), @('4.0.3', 'tampered'))) {
        $c = New-Package $v[0] $v[1]
        if ($v[1] -eq 'tampered') { Check (-not $c.Ok) "package $($v[0]) ($($v[1])) fails the check: $($c.Reason)" } else { Check $c.Ok "package $($v[0]) ($($v[1])) built with manifest ($($c.Count) files)" }
    }
    Note "test copy: $prog (version $(Get-Ver)); share: $share"

    # ---------------------------------------------------------------- A: update from the share
    Note 'step A: ring pilot -> 4.0.1'
    Set-Rollout '4.0.1'; $d0 = Count-Event 'update-done'
    Start-TestApp
    $okA = Wait-Until { (Get-ReadyVer) -eq '4.0.1' -and (Count-Event 'update-done') -gt $d0 } $WaitSec
    Check $okA "updated and the new version reported ready (ready=$(Get-ReadyVer))"
    Check ((Get-Ver) -eq '4.0.1') "program folder is 4.0.1 (is $(Get-Ver))"
    Check ([string](Read-SallahaJson -Path ($prog + '.prev\version.json')).version -eq '4.0.0') 'previous version kept as Sallaha.prev'
    $cfgNow = Read-SallahaJson -Path $cp
    Check ([string]$cfgNow['UpdateSharePath'] -eq $upd -and [bool]$cfgNow['DryRun']) 'local config was kept (not replaced by the package)'
    Check (Test-Running) 'new version is running'

    # ---------------------------------------------------------------- B: IT rolls the ring back
    Note 'step B: ring pilot -> 4.0.0 (IT rolls the ring back)'
    Set-Rollout '4.0.0'; $d0 = Count-Event 'update-done'
    Restart-TestApp
    $okB = Wait-Until { (Get-ReadyVer) -eq '4.0.0' -and (Count-Event 'update-done') -gt $d0 } $WaitSec
    Check $okB "went back to 4.0.0 (ready=$(Get-ReadyVer))"
    Check ((Get-Ver) -eq '4.0.0') "program folder is 4.0.0 (is $(Get-Ver))"

    # ---------------------------------------------------------------- C: broken version -> automatic rollback, no retry loop
    Note 'step C: ring pilot -> 4.0.2 (a build that cannot start)'
    Set-Rollout '4.0.2'; $rb0 = Count-Event 'update-rolled-back'
    Restart-TestApp
    $okC = Wait-Until { (Count-Event 'update-rolled-back') -gt $rb0 } ($WaitSec + 120)
    Check $okC 'updater rolled back by itself when 4.0.2 never reported ready'
    Check ((Get-Ver) -eq '4.0.0') "program folder is back to 4.0.0 (is $(Get-Ver))"
    Check (Wait-Until { (Get-ReadyVer) -eq '4.0.0' } 60) "the previous version started again (ready=$(Get-ReadyVer))"
    Check (Test-SallahaUpdateBlocked -Path (Join-Path $data 'update-blocked.json') -Version '4.0.2') '4.0.2 remembered as failed on this PC'
    $s0 = Count-Event 'update-skipped'; $u0 = Count-Event 'update-start'
    Restart-TestApp
    Check (Wait-Until { (Count-Event 'update-skipped') -gt $s0 } 120) 'next check skips 4.0.2 (no reinstall loop)'
    Start-Sleep -Seconds 5
    Check ((Count-Event 'update-start') -eq $u0 -and (Get-Ver) -eq '4.0.0') "no new update started; still $(Get-Ver)"

    # ---------------------------------------------------------------- D: tampered package refused
    Note 'step D: ring pilot -> 4.0.3 (package changed after publishing)'
    Set-Rollout '4.0.3'; $b0 = Count-Event 'update-package-bad'; $u0 = Count-Event 'update-start'
    Restart-TestApp
    Check (Wait-Until { (Count-Event 'update-package-bad') -gt $b0 } 120) 'tampered package refused (hash mismatch logged)'
    Start-Sleep -Seconds 5
    Check ((Count-Event 'update-start') -eq $u0 -and (Get-Ver) -eq '4.0.0') "nothing installed; still $(Get-Ver)"
    [void](Stop-Sallaha (Join-Path $prog 'Sallaha.ps1'))

    # ---------------------------------------------------------------- E: kill switch from rollout.json
    Note 'step E: kill switch'
    Set-Rollout '4.0.0' @('outlook.restart')
    $r = Invoke-Worker @{ Kind = 'checks'; Housekeeping = $false; KnownTopics = @() }
    Check ($r -and $r.Ok -and $r.Ring -eq 'pilot') "checks ran, this PC is in ring '$($r.Ring)'"
    Check (-not $r.KillSwitch) 'killFixes alone does not stop every fix'
    $p = Invoke-Worker @{ Kind = 'playbook'; PlaybookId = 'outlook.restart'; Interactive = $false; PreConsent = $true }
    Check ($p.Result.State -eq 'Disabled') "killed fix outlook.restart -> $($p.Result.State)"
    $p = Invoke-Worker @{ Kind = 'playbook'; PlaybookId = 'teams.cache'; Interactive = $false; PreConsent = $true }
    Check ($p.Result.State -ne 'Disabled' -and $p.Result.State) "other fix teams.cache still runs (dry run) -> $($p.Result.State)"
    Set-Rollout '4.0.0' @() $true
    $r = Invoke-Worker @{ Kind = 'checks'; Housekeeping = $false; KnownTopics = @() }
    Check ([bool]$r.KillSwitch) 'killAll turns the kill switch on'
    $p = Invoke-Worker @{ Kind = 'playbook'; PlaybookId = 'teams.cache'; Interactive = $false; PreConsent = $true }
    Check ($null -eq $p.Result -or $p.Result.State -eq 'Disabled') "with killAll teams.cache -> $(if ($p.Result) { $p.Result.State } else { 'not run' })"
    Set-Rollout '4.0.0'
    $p = Invoke-Worker @{ Kind = 'playbook'; PlaybookId = 'outlook.restart'; Interactive = $false; PreConsent = $true }
    Check ($p.Result.State -ne 'Disabled') "kill lifted: outlook.restart runs again (dry run) -> $($p.Result.State)"

    # ---------------------------------------------------------------- F: no-code playbook approved on the share
    Note 'step F: no-code playbook'
    $r = Invoke-Worker @{ Kind = 'checks'; Housekeeping = $false; KnownTopics = @() }
    Check (@($r.NoCode | ForEach-Object { $_.Id }) -notcontains 'nc.edge-cache') 'template alone is not offered'
    Copy-Item (Join-Path $root 'app\config\nocode\nc.edge-cache.json') (Join-Path $share 'nocode\approved\') -Force
    $r = Invoke-Worker @{ Kind = 'checks'; Housekeeping = $false; KnownTopics = @() }
    Check (@($r.NoCode | ForEach-Object { $_.Id }) -contains 'nc.edge-cache') "approved no-code playbook offered: [$(@($r.NoCode | ForEach-Object { $_.Id }) -join ',')]"
    $edgeCache = Join-Path $realLad 'Microsoft\Edge\User Data\Default\Cache'
    $before = Test-Path -LiteralPath $edgeCache
    $p = Invoke-Worker @{ Kind = 'playbook'; PlaybookId = 'nc.edge-cache'; Interactive = $false; PreConsent = $true }
    $hist = @($p.Result.History | ForEach-Object { [string]$_.Detail }) -join ' | '
    Check ($p.Result.State -eq 'DryRunDone') "no-code dry run -> $($p.Result.State)"
    Note "     plan: $hist"
    Check ((Test-Path -LiteralPath $edgeCache) -eq $before -and @(Get-ChildItem (Join-Path $data 'quarantine') -ErrorAction SilentlyContinue).Count -eq 0) 'dry run changed nothing (Edge cache in place, quarantine empty)'
    $bad = Join-Path $share 'nocode\approved\nc.bad.json'
    [IO.File]::WriteAllText($bad, '{ "id": "nc.bad", "title": { "en": "Bad", "ar": "x" }, "topics": ["x"], "steps": [ { "do": "moveToQuarantine", "path": "C:\\Windows\\System32" } ] }')
    $r = Invoke-Worker @{ Kind = 'checks'; Housekeeping = $false; KnownTopics = @() }
    Check (@($r.NoCode | ForEach-Object { $_.Id }) -notcontains 'nc.bad') 'unsafe no-code file (system folder) is refused'
    Check ((Count-Event 'nocode-invalid') -ge 1) 'refusal logged for IT'
    $chain = Test-SallahaAuditChain -Path (Join-Path $data 'audit.log')
    Check ($chain.Ok) "audit chain intact after all steps ($($chain.Count) entries)"
}
catch { Note "ERROR $($_.Exception.Message) at $($_.InvocationInfo.ScriptLineNumber)"; $script:Fail++ }
finally {
    try { [void](Stop-Sallaha (Join-Path $prog 'Sallaha.ps1')) } catch { }
    $env:LOCALAPPDATA = $realLad
    $ld = Join-Path $root '_results\live-update-logs'
    if (Test-Path $ld) { Remove-Item $ld -Recurse -Force }
    New-Item -ItemType Directory $ld -Force | Out-Null
    Copy-Item (Join-Path $data 'logs\*') $ld -ErrorAction SilentlyContinue
    Copy-Item (Join-Path $data 'audit.log'), (Join-Path $share 'rollout.json') $ld -ErrorAction SilentlyContinue
    # only what this run made: the test folder and the updater's temp copies started during the run
    Get-ChildItem $env:TEMP -Directory -Filter 'Sallaha-update-*' -ErrorAction SilentlyContinue | Where-Object { $_.CreationTime -ge $started } | Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
    if (Test-Path $T) { Remove-Item $T -Recurse -Force -ErrorAction SilentlyContinue }
    if ($script:WasRunning) {
        Start-Process -FilePath 'powershell.exe' -WindowStyle Hidden -ArgumentList @('-NoProfile', '-STA', '-ExecutionPolicy', 'Bypass', '-WindowStyle', 'Hidden', '-File', ('"' + $inst + '"'))
        Note "installed Sallaha started again: $(Wait-Until { Test-Running } 30)"
    }
    Note "RESULT $($script:Ok) OK, $($script:Fail) FAIL"
    Note 'DONE'
}
