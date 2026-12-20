<#
  Sallaha test suite - no external modules (Windows' built-in Pester 3.4 is too old, and we install nothing).
  Run on Windows:  powershell -NoProfile -ExecutionPolicy Bypass -File tests\Run-Tests.ps1
  Also runs on PowerShell 7 (Linux/macOS) for the pure-logic parts. Uses only temp folders; never touches real caches.
#>
param([switch]$VerboseIntent)
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 2.0
$root = Split-Path -Parent $PSScriptRoot
Import-Module (Join-Path $root 'app\src\Sallaha.Core.psm1') -Force -DisableNameChecking
Import-Module (Join-Path $root 'app\src\Sallaha.Checks.psm1') -Force -DisableNameChecking
Import-Module (Join-Path $root 'app\src\Sallaha.Ops.psm1') -Force -DisableNameChecking   # the window code calls its colour maps (the app imports it globally)

$script:Pass = 0; $script:Fail = 0; $script:Skip = 0; $script:Failures = New-Object System.Collections.ArrayList
function It([string]$Name, [scriptblock]$Body) {
    try { & $Body; $script:Pass++; Write-Host "  ok   $Name" -ForegroundColor Green }
    catch { $script:Fail++; [void]$script:Failures.Add("$Name :: $($_.Exception.Message)"); Write-Host "  FAIL $Name :: $($_.Exception.Message)" -ForegroundColor Red }
}
# a real company name must never appear in what Sallaha shows or writes (kept as character codes so it is not spelled out here)
$script:CompanyLatin = -join ([char[]](106, 117, 104, 97, 121, 110, 97))
function Assert([bool]$Cond, [string]$Msg = 'assertion failed') { if (-not $Cond) { throw $Msg } }
function AssertEq($A, $B, [string]$Msg = '') { if ($A -ne $B) { throw "expected '$B' got '$A' $Msg" } }

$sep = [IO.Path]::DirectorySeparatorChar
# On Windows use %LOCALAPPDATA% (long path): %TEMP% is often an 8.3 short path (C:\Users\MOHAME~1\...) which the guard rejects on purpose.
$base = [IO.Path]::GetTempPath(); if ($env:OS -eq 'Windows_NT' -and $env:LOCALAPPDATA) { $base = Join-Path $env:LOCALAPPDATA 'SallahaTest' }
$tmp = Join-Path $base ('sallaha-test-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
New-Item -ItemType Directory -Path $tmp -Force | Out-Null
$paths = Get-SallahaPaths -LocalAppData (Join-Path $tmp 'Local') -AppData (Join-Path $tmp 'Roaming') -UserProfile (Join-Path $tmp 'Profile')
foreach ($d in @($paths.Logs, $paths.Quarantine, $paths.Reports, (Join-Path $paths.UserProfile 'Documents'))) { New-Item -ItemType Directory -Path $d -Force | Out-Null }

function New-MockPlatform {
    $p = @{}
    $p.Procs = New-Object System.Collections.ArrayList
    $p.GetProcesses = { param([string[]]$Names) @($script:MockProcs | Where-Object { $n = $_.Name; @($Names | Where-Object { $_ -ieq $n }).Count -gt 0 }) }
    $p.StopProcess = { param($Id, $Grace) $script:MockProcs = New-Object System.Collections.ArrayList (,@($script:MockProcs | Where-Object { $_.Id -ne $Id })); $true }
    $p.WaitProcessGone = { param($Names, $T) @($script:MockProcs | Where-Object { $n = $_.Name; @($Names | Where-Object { $_ -ieq $n }).Count -gt 0 }).Count -eq 0 }
    $p.Start = { param($Target, $Arguments) [void]$script:MockStarted.Add("$Target $Arguments"); if ($script:StartAddsProc) { [void]$script:MockProcs.Add($script:StartAddsProc) }; $true }
    $p.PathExists = { param($Path) Test-Path -LiteralPath $Path }
    $p.ListChildren = { param($Path) if (Test-Path -LiteralPath $Path) { @(Get-ChildItem -LiteralPath $Path -Force | ForEach-Object { $_.FullName }) } else { @() } }
    $p.GetDisk = { @{ Drive = 'C:'; FreeGB = $script:MockDiskGB; SizeGB = 256; FreePercent = [math]::Round(100 * $script:MockDiskGB / 256, 1) } }
    $p.GetUptimeDays = { $script:MockUptime }
    $p.GetPrinters = { @($script:MockPrinters) }
    $p.GetMyPrintJobs = { param($Printer) @($script:MockJobs) }
    $p.RemoveMyPrintJob = { param($Printer, $Id) $script:MockJobs = @($script:MockJobs | Where-Object { $_.Id -ne $Id }); $true }
    $p.SetDefaultPrinter = { param($Name) foreach ($x in $script:MockPrinters) { $x.Default = ($x.Name -eq $Name) }; $true }
    $p.GetMappedDrives = { @($script:MockDrives) }
    $p.ReconnectDrive = { param($L, $R) if ($script:DriveReconnectWorks) { foreach ($d in $script:MockDrives) { if ($d.Letter -eq $L) { $d.Connected = $true } }; $true } else { $false } }
    $p.GetNetInfo = { $script:MockNet }
    $p.Ping = { param($T) $true }
    $p.ResolveDns = { param($H) $script:MockDnsOk }
    $p.TcpTest = { param($H, $Port, $T) $script:MockTcpOk }
    $p.OneDriveInfo = { @{ Exe = 'C:\x\OneDrive.exe'; Configured = $true } }
    $p.GetTempFiles = { param($Root) $out = @(); foreach ($f in @(Get-ChildItem -LiteralPath $Root -Recurse -File -Force -ErrorAction SilentlyContinue)) { $out += @{ Path = $f.FullName; Length = $f.Length; Newest = $f.LastWriteTime; Extension = $f.Extension } }; $out }
    $p.TryDeleteFile = { param($Path) try { Remove-Item -LiteralPath $Path -Force -ErrorAction Stop; $true } catch { $false } }
    $p.GetDownloadsPath = { $script:MockDownloads }
    $p.ListTopFiles = { param($Root) @(Get-ChildItem -LiteralPath $Root -File -Force -ErrorAction SilentlyContinue | ForEach-Object { @{ Path = $_.FullName; Name = $_.Name; Length = $_.Length; LastWrite = $_.LastWriteTime; Extension = $_.Extension.ToLowerInvariant() } }) }
    $p.GetPasswordExpiry = { $script:PwdCalls++; $script:MockPwd }
    $p.OutlookMailboxStats = { $script:MockMbx }
    $p.OutlookEmptyJunkDeleted = { param($Max) $script:MbxEmptied = $true; @{ Ok = $true; Deleted = 7 } }
    $p.GetProblemDevices = { @($script:MockDevices) }
    $p.GetPendingRestart = { $script:MockRestart }
    $p.GetOfficeC2R = { $script:MockOffice }
    return $p
}
function Reset-Mocks {
    $script:MockProcs = New-Object System.Collections.ArrayList; $script:MockStarted = New-Object System.Collections.ArrayList; $script:StartAddsProc = $null
    $script:MockDiskGB = 100; $script:MockUptime = 1; $script:MockPrinters = @(); $script:MockJobs = @(); $script:MockDrives = @()
    $script:DriveReconnectWorks = $true; $script:MockNet = @{ Gateway = '10.0.0.1'; IP = '10.0.0.5'; Dns = '10.0.0.2'; Interface = 'Ethernet' }
    $script:MockDnsOk = $true; $script:MockTcpOk = $true
    $script:MockPwd = $null; $script:PwdCalls = 0; $script:MockMbx = @{ Running = $false }; $script:MbxEmptied = $false; $script:MockDownloads = ''
    $script:MockDevices = @(); $script:MockRestart = @{ Pending = $false; Reasons = @(); Unknown = $false }
    $script:MockOffice = @{ Present = $false; Client = $null; Version = ''; Managed = $false }
}
function New-TestContext([hashtable]$Over = @{}) {
    $cfg = (Test-SallahaConfig -Config @{ HelpdeskMailbox = 'it@example.com'; InternalHosts = @(@{ Name = 'SAP'; Host = 'sap.example.local'; Port = 3200 }) }).Config
    $cfg.EnabledFixes += 'onedrive.reset'
    foreach ($k in $Over.Keys) { $cfg[$k] = $Over[$k] }
    $ctx = New-SallahaContext -Config $cfg -Paths $paths -Platform (New-MockPlatform) -State (Read-SallahaState -Path '')
    $ctx.VerifyTimeoutSec = 1; $ctx.LongVerifyTimeoutSec = 1; $ctx.PollMs = 50; $ctx.SampleDelayMs = 1
    return $ctx
}
$playbooks = Import-SallahaPlaybooks -Dir (Join-Path $root 'app\src\playbooks')

# =========================================================== 1. intent matching
Write-Host "`n[1] Intent matching" -ForegroundColor Cyan
$vocab = Read-SallahaJson -Path (Join-Path $root 'app\config\vocab.json')
$acc = @{}
foreach ($set in @('intent_cases', 'intent_blind')) {
    $cases = Read-SallahaJson -Path (Join-Path $PSScriptRoot "fixtures\$set.json")
    $ok = 0
    foreach ($c in $cases) {
        $m = Find-SallahaIntent -Text $c.text -Vocab $vocab
        $shown = @($m.Intent); if ($m.Status -eq 'ambiguous') { $shown = @($m.Choices | ForEach-Object { $_.Intent }) }
        if ($shown -contains $c.expect) { $ok++ } elseif ($VerboseIntent -or $true) { Write-Host ("     miss: '{0}' expected {1} got {2} ({3})" -f $c.text, $c.expect, $m.Intent, $m.Status) -ForegroundColor Yellow }
    }
    $acc[$set] = @{ Ok = $ok; Total = @($cases).Count }
    Write-Host ("     {0}: {1}/{2} = {3:N1}%" -f $set, $ok, @($cases).Count, (100.0 * $ok / @($cases).Count))
}
It 'intent accuracy on 66 main sentences >= 90%' { Assert ($acc.intent_cases.Total -eq 66) 'fixture must have 66'; Assert (($acc.intent_cases.Ok / 66) -ge 0.9) }
It 'normalizer folds hamza/ta marbuta/ya/tashkeel/digits' {
    $a = ConvertTo-NormalizedText ([string][char]0x0623 + [char]0x0648 + [char]0x064E + [char]0x062A + [char]0x0644 + [char]0x0648 + [char]0x0643 + ' ' + [char]0x0661 + [char]0x0662)
    AssertEq $a ([string][char]0x0627 + [char]0x0648 + [char]0x062A + [char]0x0644 + [char]0x0648 + [char]0x0643 + ' 12')
}
It 'empty / junk / very long input is unknown, never throws' {
    AssertEq (Find-SallahaIntent -Text '' -Vocab $vocab).Intent 'unknown'
    AssertEq (Find-SallahaIntent -Text '!!!???' -Vocab $vocab).Intent 'unknown'
    $long = ('outlook ' * 500); $m = Find-SallahaIntent -Text $long -Vocab $vocab; Assert ($m.Text.Length -le 300)
}
It 'control chars and bidi overrides are stripped from user text' {
    $s = ConvertTo-SallahaSafeText -Text ("a`0b" + [char]0x202E + "c`r`nd") -SingleLine
    AssertEq $s 'abc d'
}
It 'english typo still matches (fuzzy)' { AssertEq (Find-SallahaIntent -Text 'outlok wont open' -Vocab $vocab).Intent 'outlook' }

# =========================================================== 2. config validation
Write-Host "`n[2] Config validation" -ForegroundColor Cyan
It 'shipped config is valid' { $r = Import-SallahaConfig -Path (Join-Path $root 'app\config\sallaha.config.json'); Assert $r.Valid ($r.Errors -join '; ') }
It 'TicketPortalUrl: https only, no user:password, no spaces or quotes' {
    foreach ($ok in @('https://servicedesk.company.example/app/itdesk/', 'https://sdp.example.com')) { Assert (Test-SallahaPortalUrl $ok) $ok }
    foreach ($bad in @('', 'http://servicedesk.company.example', 'ftp://x.example.com', 'https://user:pw@servicedesk.company.example', 'https://a.example.com/x y', 'javascript:alert(1)', 'servicedesk.company.example', 'https://bad host/')) { Assert (-not (Test-SallahaPortalUrl $bad)) $bad }
    Assert (-not (Test-SallahaConfig -Config @{ TicketPortalUrl = 'http://servicedesk.company.example' }).Valid) 'http must be rejected'
    Assert (Test-SallahaConfig -Config @{ TicketPortalUrl = 'https://servicedesk.company.example/app/itdesk/' }).Valid
    AssertEq (Test-SallahaConfig -Config @{}).Config.TicketPortalUrl '' 'off by default in code; the shipped config sets it'
    $shipped = (Import-SallahaConfig -Path (Join-Path $root 'app\config\sallaha.config.json')).Config
    Assert (Test-SallahaPortalUrl ([string]$shipped.TicketPortalUrl)) 'shipped config points at the portal'
}
It 'portal ticket: opens the https address and copies the text; falls back to e-mail when it cannot open' {
    $script:log = New-Object System.Collections.ArrayList
    $plat = @{ OpenUrl = { param($u) [void]$script:log.Add("open:$u"); $true }; SetClipboard = { param($t) [void]$script:log.Add("clip:$($t.Length)"); $true }; OpenFolder = { param($p) [void]$script:log.Add("folder"); $true } }
    $cfgP = @{ TicketPortalUrl = 'https://sdp.example.com/app/' }
    $r = Open-SallahaPortalTicket -Plat $plat -Cfg $cfgP -Mail @{ AttachmentText = 'hello' } -ReportsDir 'C:\r'
    Assert ($null -ne $r -and $r.Copied) 'portal path used'
    AssertEq ($script:log -join ',') 'clip:5,open:https://sdp.example.com/app/'
    AssertEq (Open-SallahaPortalTicket -Plat $plat -Cfg @{ TicketPortalUrl = '' } -Mail @{ AttachmentText = 'x' }) $null
    $script:log.Clear()
    $plat.OpenUrl = { param($u) $false }
    AssertEq (Open-SallahaPortalTicket -Plat $plat -Cfg $cfgP -Mail @{ AttachmentText = 'x' }) $null
    $plat.OpenUrl = { param($u) $true }; $plat.SetClipboard = { param($t) $false }; $script:log.Clear()
    $r2 = Open-SallahaPortalTicket -Plat $plat -Cfg $cfgP -Mail @{ AttachmentText = 'x' } -ReportsDir 'C:\r'
    Assert ($null -ne $r2 -and -not $r2.Copied) 'opened without copy'; Assert ($script:log -contains 'folder') 'report folder opened when the copy fails'
    $big = Open-SallahaPortalTicket -Plat @{ OpenUrl = { param($u) $true }; SetClipboard = { param($t) $script:len = $t.Length; $true }; OpenFolder = { $true } } -Cfg $cfgP -Mail @{ AttachmentText = ('a' * 9000) }
    AssertEq $script:len 6000
}
It 'portal ticket strings exist in English and Arabic' {
    $en = Read-SallahaJson -Path (Join-Path $root 'app\config\strings.en.json'); $ar = Read-SallahaJson -Path (Join-Path $root 'app\config\strings.ar-EG.json')
    foreach ($k in @('ticket.dialog.previewPortal','ticket.dialog.privacy.portal','ticket.dialog.send.portal','ask.intro.portal','ticket2.portal','ticket2.portal.nocopy','card.title.ticket.portal')) { Assert ($en.ContainsKey($k) -and $ar.ContainsKey($k)) $k }
}
It 'bad email rejected' { Assert (-not (Test-SallahaConfig -Config @{ HelpdeskMailbox = 'not-an-email' }).Valid) }
It 'bad host rejected' { Assert (-not (Test-SallahaConfig -Config @{ InternalHosts = @(@{ Name = 'x'; Host = 'bad host;rm'; Port = 1 }) }).Valid) }
It 'port out of range rejected' { Assert (-not (Test-SallahaConfig -Config @{ InternalHosts = @(@{ Name = 'x'; Host = 'a.b'; Port = 70000 }) }).Valid) }
It 'more than 20 hosts rejected' { $h = @(1..21 | ForEach-Object { @{ Name = "h$_"; Host = "h$_.local"; Port = 80 } }); Assert (-not (Test-SallahaConfig -Config @{ InternalHosts = $h }).Valid) }
It 'secret-looking key rejected' { Assert (-not (Test-SallahaConfig -Config @{ ApiKey = 'x' }).Valid) }
It 'secret-looking value rejected' { Assert (-not (Test-SallahaConfig -Config @{ SiteName = 'password=123' }).Valid) }
It 'interval bounds enforced' { Assert (-not (Test-SallahaConfig -Config @{ CheckIntervalMinutes = 1 }).Valid); Assert (-not (Test-SallahaConfig -Config @{ CheckIntervalMinutes = 999 }).Valid) }
It 'system process in KillableProcesses rejected' { Assert (-not (Test-SallahaConfig -Config @{ KillableProcesses = @('explorer') }).Valid) }
It 'unknown fix id rejected' { Assert (-not (Test-SallahaConfig -Config @{ EnabledFixes = @('format.c') }).Valid) }
It 'non-bool KillSwitch rejected' { Assert (-not (Test-SallahaConfig -Config @{ KillSwitch = 'yes' }).Valid) }
It 'kill-switch UNC must be a listed host' {
    Assert (-not (Test-SallahaConfig -Config @{ CentralKillSwitchPath = '\\evil.com\x' }).Valid)
    Assert ((Test-SallahaConfig -Config @{ CentralKillSwitchPath = '\\fs01.local\it\sallaha'; InternalHosts = @(@{ Name = 'fs'; Host = 'fs01.local'; Port = 445 }) }).Valid)
}
It 'StatsSharePath must be UNC on a listed host' {
    Assert (-not (Test-SallahaConfig -Config @{ StatsSharePath = 'C:\stats' }).Valid)
    Assert (-not (Test-SallahaConfig -Config @{ StatsSharePath = '\\evil.com\s' }).Valid)
    Assert ((Test-SallahaConfig -Config @{ StatsSharePath = '\\fs01.local\it\stats'; InternalHosts = @(@{ Name = 'fs'; Host = 'fs01.local'; Port = 445 }) }).Valid)
}
It 'unknown keys are warnings, not errors' { $r = Test-SallahaConfig -Config @{ Foo = 1 }; Assert $r.Valid; Assert (@($r.Warnings).Count -ge 1) }
It 'broken JSON file -> invalid, not crash' { $bad = Join-Path $tmp 'bad.json'; [IO.File]::WriteAllText($bad, '{ nope'); Assert (-not (Import-SallahaConfig -Path $bad).Valid) }
It 'UTF-8 Arabic strings files load and have the same keys' {
    $ar = Read-SallahaJson -Path (Join-Path $root 'app\config\strings.ar-EG.json'); $en = Read-SallahaJson -Path (Join-Path $root 'app\config\strings.en.json')
    $missing = @($en.Keys | Where-Object { -not $ar.ContainsKey($_) }) + @($ar.Keys | Where-Object { -not $en.ContainsKey($_) })
    Assert ($missing.Count -eq 0) ("key mismatch: " + ($missing -join ','))
    Assert ($ar['app.title'].Length -gt 0)
}
It 'every playbook has title + consent strings' {
    $ar = Read-SallahaJson -Path (Join-Path $root 'app\config\strings.ar-EG.json')
    foreach ($id in $playbooks.Keys) { Assert $ar.ContainsKey("pb.$id") "pb.$id"; Assert $ar.ContainsKey("consent.$id") "consent.$id" }
}
It 'every process a playbook closes is allowed by the SHIPPED config (else the fix always fails)' {
    $shipped = (Import-SallahaConfig -Path (Join-Path $root 'app\config\sallaha.config.json')).Config
    $allowed = @($shipped.KillableProcesses | ForEach-Object { ([string]$_).ToLowerInvariant() })
    $missing = @()
    foreach ($f in Get-ChildItem (Join-Path $root 'app\src\playbooks') -Filter '*.ps1') {
        foreach ($m in [regex]::Matches((Get-Content $f.FullName -Raw), "Stop-SallahaApps[^\r\n]*-Names @\(([^)]*)\)")) {
            foreach ($n in ($m.Groups[1].Value -split ',')) { $n = $n.Trim().Trim("'").ToLowerInvariant(); if ($n -and $allowed -notcontains $n) { $missing += "$($f.Name):$n" } }
        }
    }
    Assert ($missing.Count -eq 0) ("not in KillableProcesses: " + ($missing -join ', '))
}
It 'ticket mail works for a minimal result (no Error / History / Diagnosis keys) under StrictMode' {
    $cfgT = (Import-SallahaConfig -Path (Join-Path $root 'app\config\sallaha.config.json')).Config
    $cfgT.HelpdeskMailbox = 'helpdesk@example.com'
    $m = New-SallahaEmail -Kind Ticket -Result @{ PlaybookId = 'network.report'; RunId = 'r1'; State = 'Healthy' } -Config $cfgT
    Assert ($m.AttachmentText -match 'State history') 'attachment built'
}
It 'print job cancel does not depend on Remove-PrintJob alone (Access denied for standard users on real PCs)' {
    $src = Get-Content (Join-Path $root 'app\src\Sallaha.Platform.psm1') -Raw
    $i = $src.IndexOf('$p.RemoveMyPrintJob'); Assert ($i -ge 0) 'RemoveMyPrintJob missing'
    $body = $src.Substring($i, $src.IndexOf('$p.SetDefaultPrinter') - $i)
    Assert ($body -match 'Win32_PrintJob' -and $body -match 'Remove-CimInstance') 'must delete the Win32_PrintJob instance (works for the job owner)'
    Assert ($body -match 'Owner -eq') 'must only touch the current user''s own jobs'
    $j = $src.IndexOf('$p.GetMyPrintJobs'); Assert ($src.Substring($j, 600) -match 'Deleting') 'jobs already being deleted must not count as stuck'
}
It 'every vocab intent points to an existing playbook and a tile string' {
    $ar = Read-SallahaJson -Path (Join-Path $root 'app\config\strings.ar-EG.json')
    foreach ($k in $vocab.intents.Keys) { Assert $playbooks.ContainsKey($vocab.intents[$k].playbook) $k; if (@('apphung','mailbox','downloads') -notcontains $k) { Assert $ar.ContainsKey("tile.$k") "tile.$k" } }
}

# =========================================================== 3. path guard + quarantine
Write-Host "`n[3] Safety: path guard + quarantine" -ForegroundColor Cyan
$cacheRoot = Join-Path $paths.LocalAppData 'FakeApp\Cache'
$docs = Join-Path $paths.UserProfile 'Documents'
New-Item -ItemType Directory -Path (Join-Path $cacheRoot 'a') -Force | Out-Null
[IO.File]::WriteAllText((Join-Path $cacheRoot 'a\f1.bin'), 'x')
[IO.File]::WriteAllText((Join-Path $docs 'report.docx'), 'important')
$guard = Get-SallahaGuard -Paths $paths -AllowedRoots @($cacheRoot)
$guard.RequireDriveLetter = $false
It 'path under allowed root is ok' { Assert (Test-SallahaSafePath -Path (Join-Path $cacheRoot 'a') -AllowedRoots $guard.AllowedRoots -ForbiddenRoots $guard.ForbiddenRoots).Ok }
It 'the root itself is NOT ok (only children)' { Assert (-not (Test-SallahaSafePath -Path $cacheRoot -AllowedRoots $guard.AllowedRoots).Ok) }
It 'traversal .. rejected' { Assert (-not (Test-SallahaSafePath -Path ($cacheRoot + $sep + '..' + $sep + '..' + $sep + 'x') -AllowedRoots $guard.AllowedRoots).Ok) }
It 'sibling prefix (CacheEvil) rejected' { Assert (-not (Test-SallahaSafePath -Path ($cacheRoot + 'Evil' + $sep + 'x') -AllowedRoots $guard.AllowedRoots).Ok) }
It 'Documents rejected even if listed as allowed' { Assert (-not (Test-SallahaSafePath -Path (Join-Path $docs 'report.docx') -AllowedRoots @($paths.UserProfile) -ForbiddenRoots $guard.ForbiddenRoots).Ok) }
It 'protected extension rejected inside cache' { Assert (-not (Test-SallahaSafePath -Path (Join-Path $cacheRoot 'mail.ost') -AllowedRoots $guard.AllowedRoots).Ok) }
It 'UNC rejected' { Assert (-not (Test-SallahaSafePath -Path '\\server\share\x' -AllowedRoots @('\\server\share')).Ok) }
It '8.3 short name rejected' { Assert (-not (Test-SallahaSafePath -Path (Join-Path $cacheRoot 'MOHAME~1') -AllowedRoots $guard.AllowedRoots).Ok) }
It 'drive letter required when asked' { Assert (-not (Test-SallahaSafePath -Path '/tmp/x/y' -AllowedRoots @('/tmp/x') -RequireDriveLetter).Ok) }
It 'symlink/junction to Documents inside cache is never followed' {
    $link = Join-Path $cacheRoot 'evil-link'
    $made = $false
    try { New-Item -ItemType SymbolicLink -Path $link -Target $docs -ErrorAction Stop | Out-Null; $made = $true } catch {
        try { New-Item -ItemType Junction -Path $link -Target $docs -ErrorAction Stop | Out-Null; $made = $true } catch { } }
    if (-not $made) { Write-Host '     (skipped: cannot create links here)'; return }
    Assert (-not (Test-SallahaSafePath -Path $link -AllowedRoots $guard.AllowedRoots).Ok) 'link itself must be rejected'
    $qd = Join-Path $paths.Quarantine 'linktest'
    $q = Move-SallahaToQuarantine -Items @($link) -QuarantineDir $qd -Guard $guard
    Assert (-not $q.Ok); Assert (Test-Path (Join-Path $docs 'report.docx')) 'document must survive'
    # a folder that CONTAINS a link must also be refused as a whole
    $q2 = Move-SallahaToQuarantine -Items @($cacheRoot) -QuarantineDir $qd -Guard (Get-SallahaGuard -Paths $paths -AllowedRoots @((Split-Path $cacheRoot -Parent)))
    Assert (-not $q2.Ok) 'folder with link inside must be refused'
    [IO.Directory]::Delete($link, $false)   # removes the link only, never the target
}
It 'quarantine moves and restore puts everything back' {
    $item = Join-Path $cacheRoot 'a'
    $qd = Join-Path $paths.Quarantine 'run1'
    $q = Move-SallahaToQuarantine -Items @($item) -QuarantineDir $qd -Guard $guard
    Assert $q.Ok ($q.Failed | ForEach-Object { $_.Reason }); Assert (-not (Test-Path $item)); Assert (@($q.Moved).Count -eq 1)
    Assert (Restore-SallahaQuarantine -Undo $q.Moved); Assert (Test-Path (Join-Path $item 'f1.bin'))
}
It 'restore when the app recreated the folder keeps the original' {
    $item = Join-Path $cacheRoot 'a'
    $q = Move-SallahaToQuarantine -Items @($item) -QuarantineDir (Join-Path $paths.Quarantine 'run2') -Guard $guard
    New-Item -ItemType Directory -Path $item -Force | Out-Null; [IO.File]::WriteAllText((Join-Path $item 'new.bin'), 'n')
    Assert (Restore-SallahaQuarantine -Undo $q.Moved); Assert (Test-Path (Join-Path $item 'f1.bin'))
}
It 'dry-run quarantine changes nothing' {
    $q = Move-SallahaToQuarantine -Items @((Join-Path $cacheRoot 'a')) -QuarantineDir (Join-Path $paths.Quarantine 'run3') -Guard $guard -DryRun
    Assert (Test-Path (Join-Path $cacheRoot 'a\f1.bin')); Assert (@($q.Moved).Count -eq 0)
}
It 'folder containing a .pst is refused whole' {
    $d = Join-Path $cacheRoot 'withpst'; New-Item -ItemType Directory $d -Force | Out-Null; [IO.File]::WriteAllText((Join-Path $d 'archive.pst'), 'p')
    $q = Move-SallahaToQuarantine -Items @($d) -QuarantineDir (Join-Path $paths.Quarantine 'run4') -Guard $guard
    Assert (-not $q.Ok); Assert (Test-Path (Join-Path $d 'archive.pst'))
}

# =========================================================== 4. state machine
Write-Host "`n[4] Playbook state machine" -ForegroundColor Cyan
function New-FakePb([hashtable]$o) {
    $pb = @{ Id = 'temp.cleanup'; TitleKey = 'x'; SilentSafe = $false
             Diagnose = { param($c) @{ NeedsFix = $true; Findings = @('f') } }
             Fix = { param($c, $d) @{ Ok = $true; Undo = @() } }
             Verify = { param($c, $d) $true } }
    foreach ($k in $o.Keys) { $pb[$k] = $o[$k] }
    return $pb
}
$yes = { param($p, $d) 'yes' }; $no = { param($p, $d) 'no' }
function Final($r) { $r.State }
It 'healthy -> Healthy, no fix called' {
    Reset-Mocks; $script:fixCalled = $false
    $r = Invoke-SallahaPlaybook -Playbook (New-FakePb @{ Diagnose = { param($c) @{ NeedsFix = $false; Findings = @() } }; Fix = { param($c, $d) $script:fixCalled = $true; @{ Ok = $true } } }) -Context (New-TestContext) -ConsentProvider $yes
    AssertEq (Final $r) 'Healthy'; Assert (-not $script:fixCalled)
}
It 'consent yes + verify ok -> Fixed' { Reset-Mocks; AssertEq (Final (Invoke-SallahaPlaybook -Playbook (New-FakePb @{}) -Context (New-TestContext) -ConsentProvider $yes)) 'Fixed' }
It 'consent no -> Declined, fix never called' {
    Reset-Mocks; $script:fixCalled = $false
    $r = Invoke-SallahaPlaybook -Playbook (New-FakePb @{ Fix = { param($c, $d) $script:fixCalled = $true; @{ Ok = $true } } }) -Context (New-TestContext) -ConsentProvider $no
    AssertEq (Final $r) 'Declined'; Assert (-not $script:fixCalled)
}
It 'no consent provider -> Declined (safe default)' { Reset-Mocks; AssertEq (Final (Invoke-SallahaPlaybook -Playbook (New-FakePb @{}) -Context (New-TestContext))) 'Declined' }
It 'consent provider throwing -> Declined' { Reset-Mocks; AssertEq (Final (Invoke-SallahaPlaybook -Playbook (New-FakePb @{}) -Context (New-TestContext) -ConsentProvider { throw 'x' })) 'Declined' }
It 'silent-safe runs without consent when allowed' { Reset-Mocks; AssertEq (Final (Invoke-SallahaPlaybook -Playbook (New-FakePb @{ SilentSafe = $true }) -Context (New-TestContext))) 'Fixed' }
It 'silent-safe still asks when AllowSilentFixes=false' { Reset-Mocks; AssertEq (Final (Invoke-SallahaPlaybook -Playbook (New-FakePb @{ SilentSafe = $true }) -Context (New-TestContext @{ AllowSilentFixes = $false }))) 'Declined' }
It 'interactive run always asks, even silent-safe' { Reset-Mocks; AssertEq (Final (Invoke-SallahaPlaybook -Playbook (New-FakePb @{ SilentSafe = $true }) -Context (New-TestContext) -Interactive -ConsentProvider $no)) 'Declined' }
It 'verify fails -> RolledBack + Escalate' {
    Reset-Mocks; $script:rb = $false
    $r = Invoke-SallahaPlaybook -Playbook (New-FakePb @{ Verify = { param($c, $d) $false }; Rollback = { param($c, $u) $script:rb = $true; $true } }) -Context (New-TestContext) -ConsentProvider $yes
    AssertEq (Final $r) 'RolledBack'; Assert $script:rb; Assert $r.Escalate
}
It 'fix throws -> rollback runs -> RolledBack' {
    Reset-Mocks
    $r = Invoke-SallahaPlaybook -Playbook (New-FakePb @{ Fix = { param($c, $d) throw 'boom' }; Rollback = { param($c, $u) $true } }) -Context (New-TestContext) -ConsentProvider $yes
    AssertEq (Final $r) 'RolledBack'; Assert ($r.Error -like '*boom*')
}
It 'rollback fails -> RollbackFailed' {
    Reset-Mocks
    $r = Invoke-SallahaPlaybook -Playbook (New-FakePb @{ Verify = { param($c, $d) $false }; Rollback = { param($c, $u) throw 'rb boom' } }) -Context (New-TestContext) -ConsentProvider $yes
    AssertEq (Final $r) 'RollbackFailed'
}
It 'default rollback restores quarantine Undo' {
    Reset-Mocks
    $item = Join-Path $cacheRoot 'a'
    $pb = New-FakePb @{ Fix = { param($c, $d) $q = Move-SallahaToQuarantine -Items @($item) -QuarantineDir (Join-Path $paths.Quarantine 'sm1') -Guard $guard; @{ Ok = $q.Ok; Undo = $q.Moved } }; Verify = { param($c, $d) $false } }
    $r = Invoke-SallahaPlaybook -Playbook $pb -Context (New-TestContext) -ConsentProvider $yes
    AssertEq (Final $r) 'RolledBack'; Assert (Test-Path (Join-Path $item 'f1.bin')) 'cache restored'
}
It 'diagnose throws -> DiagnoseError, nothing changed' {
    Reset-Mocks; $script:fixCalled = $false
    $r = Invoke-SallahaPlaybook -Playbook (New-FakePb @{ Diagnose = { param($c) throw 'wmi broken' }; Fix = { param($c, $d) $script:fixCalled = $true; @{ Ok = $true } } }) -Context (New-TestContext) -ConsentProvider $yes
    AssertEq (Final $r) 'DiagnoseError'; Assert (-not $script:fixCalled); Assert $r.Escalate
}
It 'dry-run -> DryRunDone, fix never called' {
    Reset-Mocks; $script:fixCalled = $false
    $r = Invoke-SallahaPlaybook -Playbook (New-FakePb @{ Fix = { param($c, $d) $script:fixCalled = $true; @{ Ok = $true } } }) -Context (New-TestContext @{ DryRun = $true }) -ConsentProvider $yes
    AssertEq (Final $r) 'DryRunDone'; Assert (-not $script:fixCalled)
}
It 'kill switch -> Disabled before diagnose' {
    Reset-Mocks; $script:diagCalled = $false
    $r = Invoke-SallahaPlaybook -Playbook (New-FakePb @{ Diagnose = { param($c) $script:diagCalled = $true; @{ NeedsFix = $true } } }) -Context (New-TestContext @{ KillSwitch = $true }) -ConsentProvider $yes
    AssertEq (Final $r) 'Disabled'; Assert (-not $script:diagCalled)
}
It 'fix not enabled in config -> Disabled' { Reset-Mocks; AssertEq (Final (Invoke-SallahaPlaybook -Playbook (New-FakePb @{}) -Context (New-TestContext @{ EnabledFixes = @('sap.cache') }) -ConsentProvider $yes)) 'Disabled' }
It 'EscalateOnly -> NeedsIT' { Reset-Mocks; AssertEq (Final (Invoke-SallahaPlaybook -Playbook (New-FakePb @{ Diagnose = { param($c) @{ NeedsFix = $false; EscalateOnly = $true; Findings = @('dns') } } }) -Context (New-TestContext) -ConsentProvider $yes)) 'NeedsIT' }
It 'history records every transition' {
    Reset-Mocks; $r = Invoke-SallahaPlaybook -Playbook (New-FakePb @{}) -Context (New-TestContext) -ConsentProvider $yes
    $seq = @($r.History | ForEach-Object { $_.to }) -join '>'
    AssertEq $seq 'Diagnosing>Explained>AwaitingConsent>Fixing>Verifying>Fixed'
}
It 'unknown playbook ids are never loaded' { Assert (-not $playbooks.ContainsKey('evil')); AssertEq @($playbooks.Keys).Count 16 }
It 'transitions are written to the JSONL log' { $f = Get-ChildItem $paths.Logs -Filter '*.jsonl' | Select-Object -First 1; Assert ($null -ne $f); Assert ((Get-Content $f.FullName -TotalCount 1) -like '*transition*') }

# =========================================================== 5. real playbooks with mocked Windows
Write-Host "`n[5] Playbooks (mocked Windows)" -ForegroundColor Cyan
It 'teams.cache: closes Teams, quarantines cache, restarts, verify -> Fixed' {
    Reset-Mocks
    $tr = Join-Path $paths.AppData 'Microsoft\Teams'; foreach ($s in @('Cache','GPUCache')) { New-Item -ItemType Directory (Join-Path $tr $s) -Force | Out-Null }
    [IO.File]::WriteAllText((Join-Path $tr 'Cache\data_0'), 'c'); [IO.File]::WriteAllText((Join-Path $tr 'desktop-config.json'), '{}')
    [void]$script:MockProcs.Add(@{ Name = 'Teams'; Id = 11; Responding = $false })
    $script:StartAddsProc = @{ Name = 'Teams'; Id = 12; Responding = $true }
    $ctx = New-TestContext; $ctx.Config.KillableProcesses = @('Teams','ms-teams')
    $r = Invoke-SallahaPlaybook -Playbook $playbooks['teams.cache'] -Context $ctx -ConsentProvider $yes
    AssertEq (Final $r) 'Fixed'; Assert (-not (Test-Path (Join-Path $tr 'Cache'))); Assert (Test-Path (Join-Path $tr 'desktop-config.json')) 'settings file untouched'
}
It 'teams.cache: Teams refuses to close -> no file moved, RolledBack' {
    Reset-Mocks
    $tr = Join-Path $paths.AppData 'Microsoft\Teams'; New-Item -ItemType Directory (Join-Path $tr 'Cache') -Force | Out-Null
    [void]$script:MockProcs.Add(@{ Name = 'Teams'; Id = 21; Responding = $false })
    $ctx = New-TestContext; $ctx.Platform.StopProcess = { param($i, $g) $false }; $ctx.Config.KillableProcesses = @('Teams','ms-teams')
    $r = Invoke-SallahaPlaybook -Playbook $playbooks['teams.cache'] -Context $ctx -ConsentProvider $yes
    AssertEq (Final $r) 'RolledBack'; Assert (Test-Path (Join-Path $tr 'Cache'))
}
It 'Stop-SallahaApps refuses a process not in KillableProcesses' {
    $ctx = New-TestContext; $ctx.Config.KillableProcesses = @('OUTLOOK')
    $threw = $false; try { Stop-SallahaApps -Context $ctx -Names @('explorer') } catch { $threw = $true }; Assert $threw
}
It 'temp.cleanup: deletes only old non-document files' {
    Reset-Mocks
    $t = Join-Path $paths.LocalAppData 'Temp'; New-Item -ItemType Directory $t -Force | Out-Null
    $old = Join-Path $t 'old.tmp'; $new = Join-Path $t 'new.tmp'; $doc = Join-Path $t 'contract.docx'
    foreach ($f in @($old, $new, $doc)) { [IO.File]::WriteAllText($f, ('x' * 100)) }
    foreach ($f in @($old, $doc)) { (Get-Item $f).LastWriteTime = (Get-Date).AddDays(-30); (Get-Item $f).CreationTime = (Get-Date).AddDays(-30) }
    $ctx = New-TestContext; $ctx.Interactive = $true
    $r = Invoke-SallahaPlaybook -Playbook $playbooks['temp.cleanup'] -Context $ctx -ConsentProvider $yes
    AssertEq (Final $r) 'Fixed'; Assert (-not (Test-Path $old)); Assert (Test-Path $new) 'recent file kept'; Assert (Test-Path $doc) 'document kept'
}
It 'temp.cleanup: proactive mode ignores < 50 MB (no nagging)' {
    Reset-Mocks; $ctx = New-TestContext
    $t = Join-Path $paths.LocalAppData 'Temp'; $o = Join-Path $t 'old2.tmp'; [IO.File]::WriteAllText($o, 'x'); (Get-Item $o).LastWriteTime = (Get-Date).AddDays(-30); (Get-Item $o).CreationTime = (Get-Date).AddDays(-30)
    AssertEq (Final (Invoke-SallahaPlaybook -Playbook $playbooks['temp.cleanup'] -Context $ctx)) 'Healthy'
}
It 'print.queue: cancels my stuck jobs and restores last default' {
    Reset-Mocks
    $script:MockPrinters = @(@{ Name = 'HP-Floor2'; Default = $false; WorkOffline = $false }, @{ Name = 'PDF'; Default = $false; WorkOffline = $false })
    $ctx = New-TestContext; $ctx.State.LastDefaultPrinter = 'HP-Floor2'
    $r = Invoke-SallahaPlaybook -Playbook $playbooks['print.queue'] -Context $ctx -ConsentProvider $yes
    AssertEq (Final $r) 'Fixed'; Assert (@($script:MockPrinters | Where-Object { $_.Default -and $_.Name -eq 'HP-Floor2' }).Count -eq 1)
}
It 'print.queue: stuck job removed' {
    Reset-Mocks
    $script:MockPrinters = @(@{ Name = 'HP'; Default = $true; WorkOffline = $false })
    $script:MockJobs = @(@{ Id = 5; Status = 'Error'; Submitted = (Get-Date).AddMinutes(-30) })
    $r = Invoke-SallahaPlaybook -Playbook $playbooks['print.queue'] -Context (New-TestContext) -ConsentProvider $yes
    AssertEq (Final $r) 'Fixed'; AssertEq @($script:MockJobs).Count 0
}
It 'print.queue: offline printer with no jobs -> NeedsIT' {
    Reset-Mocks; $script:MockPrinters = @(@{ Name = 'HP'; Default = $true; WorkOffline = $true })
    AssertEq (Final (Invoke-SallahaPlaybook -Playbook $playbooks['print.queue'] -Context (New-TestContext) -ConsentProvider $yes)) 'NeedsIT'
}
It 'drives.reconnect: silent reconnect -> Fixed' {
    Reset-Mocks; $script:MockDrives = @(@{ Letter = 'Z:'; Remote = '\\fs01\acc'; Connected = $false })
    AssertEq (Final (Invoke-SallahaPlaybook -Playbook $playbooks['drives.reconnect'] -Context (New-TestContext))) 'Fixed'
}
It 'drives.reconnect: failure -> backoff recorded, next proactive run skips it' {
    Reset-Mocks; $script:MockDrives = @(@{ Letter = 'Y:'; Remote = '\\fs01\hr'; Connected = $false }); $script:DriveReconnectWorks = $false
    $ctx = New-TestContext
    $r = Invoke-SallahaPlaybook -Playbook $playbooks['drives.reconnect'] -Context $ctx
    AssertEq (Final $r) 'RolledBack'; Assert $ctx.State.DriveBackoff.ContainsKey('Y:')
    AssertEq (Final (Invoke-SallahaPlaybook -Playbook $playbooks['drives.reconnect'] -Context $ctx)) 'Healthy'
}
It 'apps.hung: only processes hung in all 3 samples are closed' {
    Reset-Mocks
    [void]$script:MockProcs.Add(@{ Name = 'EXCEL'; Id = 31; Responding = $false }); [void]$script:MockProcs.Add(@{ Name = 'WINWORD'; Id = 32; Responding = $true })
    $ctx = New-TestContext; $ctx.Config.KillableProcesses = @('EXCEL','WINWORD')
    $r = Invoke-SallahaPlaybook -Playbook $playbooks['apps.hung'] -Context $ctx -ConsentProvider $yes
    AssertEq (Final $r) 'Fixed'; Assert (@($script:MockProcs | Where-Object { $_.Id -eq 32 }).Count -eq 1) 'responding app kept'
}
It 'network.report: unreachable host -> NeedsIT with findings' {
    Reset-Mocks; $script:MockTcpOk = $false
    $r = Invoke-SallahaPlaybook -Playbook $playbooks['network.report'] -Context (New-TestContext)
    AssertEq (Final $r) 'NeedsIT'; Assert ((@($r.Diagnosis.Findings) -join ' ') -like '*NOT REACHABLE*')
}
It 'network.report: all good -> Healthy' { Reset-Mocks; AssertEq (Final (Invoke-SallahaPlaybook -Playbook $playbooks['network.report'] -Context (New-TestContext))) 'Healthy' }
It 'sap.cache: keeps Landscape and Security folders' {
    Reset-Mocks
    $sr = Join-Path $paths.LocalAppData 'SAP\SAP GUI\Cache'
    foreach ($s in @('Landscape','Security','SAP_Cache_user')) { New-Item -ItemType Directory (Join-Path $sr $s) -Force | Out-Null }
    $ctx = New-TestContext; $ctx.Config.KillableProcesses = @('saplogon','sapgui')
    $r = Invoke-SallahaPlaybook -Playbook $playbooks['sap.cache'] -Context $ctx -ConsentProvider $yes
    AssertEq (Final $r) 'Fixed'; Assert (Test-Path (Join-Path $sr 'Landscape')); Assert (Test-Path (Join-Path $sr 'Security')); Assert (-not (Test-Path (Join-Path $sr 'SAP_Cache_user')))
}
It 'browser.cache: only Cache folders of real profiles' {
    Reset-Mocks
    $er = Join-Path $paths.LocalAppData 'Microsoft\Edge\User Data'
    foreach ($s in @('Default\Cache','Default\Code Cache','Profile 1\GPUCache','System Profile\Cache')) { New-Item -ItemType Directory (Join-Path $er $s) -Force | Out-Null }
    [IO.File]::WriteAllText((Join-Path $er 'Default\Cookies'), 'c'); [IO.File]::WriteAllText((Join-Path $er 'Default\Login Data'), 'l')
    $ctx = New-TestContext; $ctx.Config.KillableProcesses = @('msedge','chrome')
    $r = Invoke-SallahaPlaybook -Playbook $playbooks['browser.cache'] -Context $ctx -ConsentProvider $yes
    AssertEq (Final $r) 'Fixed'
    Assert (Test-Path (Join-Path $er 'Default\Cookies')) 'cookies kept'; Assert (Test-Path (Join-Path $er 'Default\Login Data')) 'passwords kept'
    Assert (Test-Path (Join-Path $er 'System Profile\Cache')) 'non-profile folder untouched'
}
It 'outlook.restart: second run within 1h uses Safe Mode' {
    Reset-Mocks; [void]$script:MockProcs.Add(@{ Name = 'OUTLOOK'; Id = 41; Responding = $false })
    $script:StartAddsProc = @{ Name = 'OUTLOOK'; Id = 42; Responding = $true }
    $ctx = New-TestContext; $ctx.Config.KillableProcesses = @('OUTLOOK')
    AssertEq (Final (Invoke-SallahaPlaybook -Playbook $playbooks['outlook.restart'] -Context $ctx -ConsentProvider $yes)) 'Fixed'
    $script:MockProcs.Clear(); [void]$script:MockProcs.Add(@{ Name = 'OUTLOOK'; Id = 43; Responding = $false })
    AssertEq (Final (Invoke-SallahaPlaybook -Playbook $playbooks['outlook.restart'] -Context $ctx -ConsentProvider $yes)) 'Fixed'
    Assert (($script:MockStarted -join '|') -like '*outlook.exe /safe*')
}
It 'outlook.restart: New Outlook (olk) is detected and restarted via its app id' {
    Reset-Mocks; [void]$script:MockProcs.Add(@{ Name = 'olk'; Id = 51; Responding = $false })
    $script:StartAddsProc = @{ Name = 'olk'; Id = 52; Responding = $true }
    $ctx = New-TestContext; $ctx.Config.KillableProcesses = @('OUTLOOK','olk')
    AssertEq (Final (Invoke-SallahaPlaybook -Playbook $playbooks['outlook.restart'] -Context $ctx -ConsentProvider $yes)) 'Fixed'
    Assert (($script:MockStarted -join '|') -like '*Microsoft.OutlookForWindows*')
}
It 'onedrive.reset: OneDrive never comes back -> RolledBack (escalate)' {
    Reset-Mocks; $ctx = New-TestContext
    AssertEq (Final (Invoke-SallahaPlaybook -Playbook $playbooks['onedrive.reset'] -Context $ctx -ConsentProvider $yes)) 'RolledBack'
    Assert (($script:MockStarted -join '|') -like '*/reset*')
}

# =========================================================== 6. checks, email, rate limits, state
Write-Host "`n[6] Checks, email, rate limits, state" -ForegroundColor Cyan
It 'checks flag low disk, long uptime, unreachable host' {
    Reset-Mocks; $script:MockDiskGB = 2; $script:MockUptime = 12; $script:MockTcpOk = $false
    $f = Invoke-SallahaChecks -Context (New-TestContext)
    $p = @($f | Where-Object { $_.Problem } | ForEach-Object { $_.Check })
    Assert ($p -contains 'disk'); Assert ($p -contains 'uptime'); Assert ($p -contains 'network')
}
It 'checks: healthy PC -> no problems' { Reset-Mocks; [void]$script:MockProcs.Add(@{ Name = 'OneDrive'; Id = 99; Responding = $true }); $f = Invoke-SallahaChecks -Context (New-TestContext); AssertEq @($f | Where-Object { $_.Problem }).Count 0 }
It 'checks remember last good default printer' {
    Reset-Mocks; $script:MockPrinters = @(@{ Name = 'HP-2'; Default = $true; WorkOffline = $false }); $ctx = New-TestContext
    [void](Invoke-SallahaChecks -Context $ctx); AssertEq $ctx.State.LastDefaultPrinter 'HP-2'
}
It 'email subject cannot be injected with CR/LF' {
    $m = New-SallahaEmail -Kind AutoFixed -Result @{ PlaybookId = "temp.cleanup`r`nBcc: x@evil.com"; State = 'Fixed'; RunId = 'r1'; Diagnosis = @{ Findings = @('a') } } -Config (New-TestContext).Config -Computer 'PC1' -User 'u1'
    Assert ($m.Subject -notmatch "[`r`n]"); Assert ($m.Subject.StartsWith('[AUTO-FIXED]'))
}
It 'ticket email has attachment text with history' {
    $res = Invoke-SallahaPlaybook -Playbook (New-FakePb @{ Verify = { param($c, $d) $false } }) -Context (New-TestContext) -ConsentProvider $yes
    $m = New-SallahaEmail -Kind Ticket -Result $res -Config (New-TestContext).Config -UserText 'test' -Snapshot @{ OS = 'Win11' }
    Assert ($m.Subject.StartsWith('[SALLAHA-TICKET]')); Assert ($m.AttachmentText -like '*State history*'); Assert ($m.AttachmentText -like '*Win11*')
}
It 'auto-fixed email rate limit: daily cap and 4h dedup' {
    $st = Read-SallahaState -Path ''
    $now = Get-Date
    Assert (Test-SallahaEmailAllowed -State $st -PlaybookId 'a' -MaxPerDay 2 -Now $now).Ok
    Register-SallahaEmail -State $st -PlaybookId 'a' -Now $now
    Assert (-not (Test-SallahaEmailAllowed -State $st -PlaybookId 'a' -MaxPerDay 2 -Now $now.AddHours(1)).Ok) 'dedup'
    Register-SallahaEmail -State $st -PlaybookId 'b' -Now $now
    Assert (-not (Test-SallahaEmailAllowed -State $st -PlaybookId 'c' -MaxPerDay 2 -Now $now).Ok) 'cap'
}
It 'stats record appends one JSON line per fix to the share folder' {
    $share = Join-Path $tmp 'stats'; New-Item -ItemType Directory $share -Force | Out-Null
    $cfg = @{ StatsSharePath = $share; SiteName = 'S1' }
    AssertEq (Write-SallahaStatRecord -Config $cfg -Result @{ PlaybookId = 'temp.cleanup'; State = 'Fixed'; RunId = 'r9' } -Mail 'sent') 'written'
    [void](Write-SallahaStatRecord -Config $cfg -Result @{ PlaybookId = 'teams.cache'; State = 'Fixed'; RunId = 'r10' })
    $f = @(Get-ChildItem $share -Filter '*.jsonl'); AssertEq $f.Count 1; AssertEq @(Get-Content $f[0].FullName).Count 2
    AssertEq (Write-SallahaStatRecord -Config @{ StatsSharePath = '' } -Result @{ PlaybookId = 'x' }) 'skipped:not-configured'
}
It 'notification cooldown' {
    $st = Read-SallahaState -Path ''; $now = Get-Date
    Assert (Test-SallahaNotifyAllowed -State $st -Key 'disk' -CooldownMinutes 120 -Now $now)
    Assert (-not (Test-SallahaNotifyAllowed -State $st -Key 'disk' -CooldownMinutes 120 -Now $now.AddMinutes(30)))
    Assert (Test-SallahaNotifyAllowed -State $st -Key 'disk' -CooldownMinutes 120 -Now $now.AddMinutes(200))
}
It 'state file: atomic save/load roundtrip, corrupted file -> defaults' {
    $sp = Join-Path $tmp 'state.json'; $st = Read-SallahaState -Path $sp; $st.LastDefaultPrinter = 'P1'
    Save-SallahaState -Path $sp -State $st; AssertEq (Read-SallahaState -Path $sp).LastDefaultPrinter 'P1'
    [IO.File]::WriteAllText($sp, '{{{ corrupt'); AssertEq (Read-SallahaState -Path $sp).LastDefaultPrinter ''
}
It 'central kill switch: active file -> true; unreachable -> keeps last value (fail-open)' {
    $cfg = (Test-SallahaConfig -Config @{ CentralKillSwitchPath = '\\fs01.local\it'; InternalHosts = @(@{ Name = 'fs'; Host = 'fs01.local'; Port = 445 }) }).Config
    $st = Read-SallahaState -Path ''
    Assert (Test-SallahaCentralKill -Config $cfg -State $st -Probe { param($p) $true })
    $later = (Get-Date).AddMinutes(20)
    Assert (Test-SallahaCentralKill -Config $cfg -State $st -Probe { param($p) throw 'down' } -Now $later) 'keeps last'
    $st2 = Read-SallahaState -Path ''
    Assert (-not (Test-SallahaCentralKill -Config $cfg -State $st2 -Probe { param($p) throw 'down' })) 'first run unreachable -> not killed'
}

# =========================================================== 7. v2: smart tickets, how-to, announcements, new checks
Write-Host "`n[7] v2: smart tickets, how-to, announcements, password, downloads, mailbox" -ForegroundColor Cyan
$tk = Import-SallahaTickets -Path (Join-Path $root 'app\config\tickets.json')
$pbIds = @($playbooks.Keys)
$ht = Import-SallahaHowTo -Path (Join-Path $root 'app\config\howto.json') -Topics $tk.Topics -PlaybookIds $pbIds
$tcfg = (Test-SallahaConfig -Config @{ HelpdeskMailbox = 'it@example.com'; SiteName = 'HQ' }).Config
It 'tickets.json and howto.json load and validate' {
    Assert $tk.Valid ($tk.Errors -join '; '); Assert $ht.Valid ($ht.Errors -join '; ')
    Assert (@($tk.Topics.Keys).Count -ge 12) 'topics'; Assert $tk.Topics.ContainsKey('other') 'other topic'
}
It 'invalid tickets file -> smart tickets off (v1 ticket path is used)' {
    $bad = Join-Path $tmp 'bad-tickets.json'
    [IO.File]::WriteAllText($bad, '{ "topics": { "Bad Id": { "title": { "en": "x" } } } }')
    Assert (-not (Import-SallahaTickets -Path $bad).Valid)
    [IO.File]::WriteAllText($bad, '{ "topics": { "ok-id": { "title": { "en": "x", "ar": "y" }, "sdpCategory": "A [x]", "sdpSubcategory": "B", "fields": [] } } }')
    Assert (-not (Import-SallahaTickets -Path $bad).Valid) 'brackets in sdp fields'
    Assert (-not (Import-SallahaTickets -Path (Join-Path $tmp 'missing.json')).Valid) 'missing file'
}
It 'howto actions must name a known topic or playbook' {
    $f = Join-Path $tmp 'bad-howto.json'
    [IO.File]::WriteAllText($f, '{ "answers": { "x-y": { "title": { "en": "a", "ar": "b" }, "steps": { "en": ["s"], "ar": ["s"] }, "action": "https://evil" } } }')
    Assert (-not (Import-SallahaHowTo -Path $f -Topics $tk.Topics -PlaybookIds $pbIds).Valid)
}
$tacc = @{}
foreach ($set in @('ticket_cases', 'ticket_blind')) {
    $cases = [IO.File]::ReadAllText((Join-Path $root "tests\fixtures\$set.json"), [Text.Encoding]::UTF8) | ConvertFrom-Json
    $ok = 0; $n = 0
    foreach ($c in @($cases | ForEach-Object { $_ })) {
        $n++
        $r = Find-SallahaIntent -Text $c.text -Vocab $vocab -Tickets $tk.Topics -HowTo $ht.Items
        $got = $r.Intent; if ($r.Kind -eq 'playbook') { $got = 'playbook:' + $r.Choices[0].Playbook }
        $fieldOk = $true
        if ($c.PSObject.Properties['field']) { foreach ($pp in $c.field.PSObject.Properties) { if ([string]$r.Prefill[$pp.Name] -ne [string]$pp.Value) { $fieldOk = $false } } }
        if ($got -eq $c.expect -and $fieldOk) { $ok++ } elseif ($VerboseIntent) { Write-Host "    miss [$($c.expect)] got [$got] :: $($c.text)" }
    }
    $tacc[$set] = @{ Ok = $ok; Total = $n }
}
It 'smart ticket routing: main set >= 90%, blind set >= 85%' {
    Assert ($tacc.ticket_cases.Ok -ge [math]::Ceiling(0.9 * $tacc.ticket_cases.Total)) "main $($tacc.ticket_cases.Ok)/$($tacc.ticket_cases.Total)"
    Assert ($tacc.ticket_blind.Ok -ge [math]::Ceiling(0.85 * $tacc.ticket_blind.Total)) "blind $($tacc.ticket_blind.Ok)/$($tacc.ticket_blind.Total)"
}
It 'playbooks still win over tickets for fixable problems' {
    AssertEq (Find-SallahaIntent -Text 'teams is very slow and keeps freezing' -Vocab $vocab -Tickets $tk.Topics -HowTo $ht.Items).Kind 'playbook'
}
It 'prefill: only unambiguous choices and digits from the user text' {
    $r = Find-SallahaIntent -Text 'I forgot my SAP password, employee code 12345' -Vocab $vocab -Tickets $tk.Topics -HowTo $ht.Items
    AssertEq $r.TopicId 'password'; AssertEq $r.Prefill['system'] 'SAP ERP'; AssertEq $r.Prefill['employeeCode'] '12345'
    AssertEq (Get-SallahaTicketPrefill -Topic $tk.Topics['password'] -Text 'reset my SAP HCM password')['system'] 'SAP HCM'
    $p2 = Get-SallahaTicketPrefill -Topic $tk.Topics['password'] -Text 'reset my windows and email password'
    Assert (-not $p2.ContainsKey('system')) 'two systems named -> no guess'
}
It 'ticket subject: topic tag + listed choice only, no injection, no free text, no user name' {
    $m = New-SallahaTicketEmail -TopicId 'password' -Topic $tk.Topics['password'] -Values @{ system = "SAP ERP`r`nBcc: evil@x.com"; employeeCode = '12345' } -Description "help`r`n[SAL-T:other] me" -Config $tcfg -User 'jdoe'
    Assert ($m.Subject -notmatch "[`r`n]") 'single line'; Assert ($m.Subject -notmatch 'evil|Bcc') 'unlisted choice rejected'
    AssertEq $m.Subject '[SAL-T:password] Password change / reset'
    $m2 = New-SallahaTicketEmail -TopicId 'password' -Topic $tk.Topics['password'] -Values @{ system = 'SAP ERP' } -Description 'x' -Config $tcfg -User 'jdoe'
    AssertEq $m2.Subject '[SAL-T:password] Password change / reset - SAP ERP'
    Assert ($m2.Subject -notmatch 'jdoe') 'no user name in subject'
    Assert ($m2.Body.StartsWith("Request sent with Sallaha")) 'header'; Assert ($m2.Body.IndexOf('Description:') -lt $m2.Body.IndexOf('Topic:')) 'description first'
    Assert ($m2.Body -match 'Suggested SDP item: SAP \(Application Production\) Reset password') 'choice sdpItem'
    AssertEq $m2.To 'it@example.com'
}
It 'subject part strips brackets and bidi / zero-width marks' {
    AssertEq (ConvertTo-SallahaSubjectPart ("a[b]" + [char]0x202E + "c" + [char]0x200B + "d")) 'abcd'
}
It 'ticket loop guard: daily cap and confirm for the same topic within 10 minutes' {
    $st = Read-SallahaState -Path ''; $now = Get-Date
    Assert (Test-SallahaTicketAllowed -State $st -TopicId 'email' -MaxPerDay 2 -Now $now).Ok
    Register-SallahaTicket -State $st -TopicId 'email' -Now $now
    AssertEq (Test-SallahaTicketAllowed -State $st -TopicId 'email' -MaxPerDay 2 -Now $now.AddMinutes(3)).Reason 'recent-same-topic'
    Assert (Test-SallahaTicketAllowed -State $st -TopicId 'email' -MaxPerDay 2 -Now $now.AddMinutes(30)).Ok 'after 10 min'
    Register-SallahaTicket -State $st -TopicId 'printer-problem' -Now $now
    AssertEq (Test-SallahaTicketAllowed -State $st -TopicId 'network' -MaxPerDay 2 -Now $now.AddMinutes(30)).Reason 'daily-cap'
}
It 'announcements: valid kept; expired, > 72 h, no offset, links, e-mails and password text dropped; max 3' {
    $now = [datetime]::UtcNow
    $u = $now.AddHours(5).ToString('yyyy-MM-ddTHH:mm:ssZ'); $old = $now.AddHours(-1).ToString('yyyy-MM-ddTHH:mm:ssZ'); $far = $now.AddHours(100).ToString('yyyy-MM-ddTHH:mm:ssZ')
    $list = @(
        @{ id = 'ok1'; severity = 'outage'; title = 'SAP is down'; message = 'We are working on it.'; until = $u; topics = @('sap','software-problem','nonsense') },
        @{ id = 'exp'; severity = 'info'; title = 'old'; message = 'x'; until = $old },
        @{ id = 'far'; severity = 'info'; title = 'far'; message = 'x'; until = $far },
        @{ id = 'nooff'; severity = 'info'; title = 'x'; message = 'x'; until = $now.AddHours(2).ToString('yyyy-MM-ddTHH:mm:ss') },
        @{ id = 'link'; severity = 'warning'; title = 'Update now'; message = 'go to https://evil.example'; until = $u },
        @{ id = 'mail'; severity = 'warning'; title = 'Reply'; message = 'write to help@evil.com'; until = $u },
        @{ id = 'pwd'; severity = 'warning'; title = 'Verify'; message = 'send your password to IT'; until = $u },
        @{ id = 'bad sev'; severity = 'panic'; title = 'x'; message = 'x'; until = $u },
        @{ id = 'site'; severity = 'info'; title = 'Factory only'; message = 'x'; until = $u; sites = @('Factory') },
        @{ id = 'ok2'; severity = 'info'; title = 'Two'; message = 'x'; until = $u },
        @{ id = 'ok3'; severity = 'info'; title = 'Three'; message = 'x'; until = $u },
        @{ id = 'ok4'; severity = 'info'; title = 'Four'; message = 'x'; until = $u })
    $json = (@{ announcements = $list } | ConvertTo-Json -Depth 5)
    $a = @(ConvertTo-SallahaAnnouncements -Json $json -KnownTopics @('sap','software-problem') -SiteName 'HQ')
    AssertEq (@($a | ForEach-Object { $_.Id }) -join ',') 'ok1,ok2,ok3'
    AssertEq (@($a[0].Topics) -join ',') 'sap,software-problem'
    AssertEq (Find-SallahaAnnouncement -Announcements $a -Keys @('x', 'software-problem')).Id 'ok1'
    AssertEq @(ConvertTo-SallahaAnnouncements -Json '{ not json').Count 0
}
It 'path guard: Downloads is forbidden unless a playbook explicitly allows it' {
    $dl = $paths.Downloads; $f = Join-Path $dl 'x.exe'
    $g1 = Get-SallahaGuard -Paths $paths -AllowedRoots @($dl)
    Assert (-not (Test-SallahaSafePath -Path $f -AllowedRoots $g1.AllowedRoots -ForbiddenRoots $g1.ForbiddenRoots).Ok) 'default forbidden'
    $g2 = Get-SallahaGuard -Paths $paths -AllowedRoots @($dl) -AllowForbidden @($dl)
    Assert (Test-SallahaSafePath -Path $f -AllowedRoots $g2.AllowedRoots -ForbiddenRoots $g2.ForbiddenRoots).Ok 'allowed'
    Assert (-not (Test-SallahaSafePath -Path (Join-Path $paths.UserProfile 'Documents\a.exe') -AllowedRoots $g2.AllowedRoots -ForbiddenRoots $g2.ForbiddenRoots).Ok) 'Documents still blocked'
}
It 'downloads.cleanup: only old installers at top level; documents, archives, new files and sub-folders kept' {
    Reset-Mocks
    $dl = $paths.Downloads; New-Item -ItemType Directory -Path (Join-Path $dl 'sub') -Force | Out-Null
    $old = (Get-Date).AddDays(-60)
    foreach ($n in @('setup.exe', 'report.docx', 'photos.zip', 'big.iso', 'sub\tool.msi', 'new.msi')) { [IO.File]::WriteAllText((Join-Path $dl $n), 'x' * 100) }
    foreach ($n in @('setup.exe', 'report.docx', 'photos.zip', 'big.iso', 'sub\tool.msi')) { (Get-Item (Join-Path $dl $n)).LastWriteTime = $old }
    $ctx = New-TestContext; $script:LastConsent = $null
    $cp = { param($pb, $diag) $script:LastConsent = $diag; 'yes' }
    $r = Invoke-SallahaPlaybook -Playbook $playbooks['downloads.cleanup'] -Context $ctx -ConsentProvider $cp -Interactive
    AssertEq $r.State 'Fixed'
    AssertEq @($script:LastConsent.Data.Files).Count 2; AssertEq $script:LastConsent.ConsentKey 'consent.downloads.cleanup'
    Assert (@($script:LastConsent.ConsentList) -join ' ').Contains('setup.exe') 'list shown'
    Assert (-not (Test-Path (Join-Path $dl 'setup.exe'))) 'exe deleted'; Assert (-not (Test-Path (Join-Path $dl 'big.iso'))) 'iso deleted'
    foreach ($n in @('report.docx', 'photos.zip', 'sub\tool.msi', 'new.msi')) { Assert (Test-Path (Join-Path $dl $n)) "$n kept" }
}
It 'downloads.cleanup: Downloads inside OneDrive -> not applicable' {
    Reset-Mocks; $saved = $env:OneDrive
    try { $env:OneDrive = $paths.UserProfile; $r = Invoke-SallahaPlaybook -Playbook $playbooks['downloads.cleanup'] -Context (New-TestContext) -ConsentProvider $yes -Interactive; AssertEq $r.State 'NotApplicable' }
    finally { $env:OneDrive = $saved }
}
It 'password check: warns once per day, caches LDAP for 12 h, unknown -> no finding' {
    Reset-Mocks; $script:MockPwd = @{ Expires = (Get-Date).AddDays(3.5); Days = 3.5; MustChange = $false }
    $ctx = New-TestContext; $ctx.Config.EnabledChecks = @('password')
    $f1 = @(Invoke-SallahaChecks -Context $ctx); AssertEq $f1.Count 1; Assert $f1[0].Problem 'first warns'; AssertEq $f1[0].Detail '3'
    $f2 = @(Invoke-SallahaChecks -Context $ctx); Assert (-not $f2[0].Problem) 'not twice a day'; AssertEq $script:PwdCalls 1 'cached'; AssertEq $f2[0].Data.Source 'cache'
    $script:MockPwd = @{ Expires = (Get-Date).AddDays(20); Days = 20; MustChange = $false }
    $ctx2 = New-TestContext; $ctx2.Config.EnabledChecks = @('password')
    Assert (-not (@(Invoke-SallahaChecks -Context $ctx2))[0].Problem) 'far away -> quiet'
    $script:MockPwd = $null; $ctx3 = New-TestContext; $ctx3.Config.EnabledChecks = @('password')
    AssertEq @(Invoke-SallahaChecks -Context $ctx3).Count 0
}
It 'password check: a cached value near expiry is re-read after 1 h, and always on the first check after start' {
    Reset-Mocks; $script:MockPwd = @{ Expires = (Get-Date).AddDays(45); Days = 45; MustChange = $false }
    $ctx = New-TestContext; $ctx.Config.EnabledChecks = @('password')
    $ctx.State.Password = @{ CheckedAt = (Get-Date).AddHours(-2).ToString('o'); Expires = (Get-Date).AddDays(6).ToString('o'); MustChange = $false }
    $f = @(Invoke-SallahaChecks -Context $ctx); AssertEq $f[0].Data.Source 'ldap'; Assert ($f[0].Data.Days -gt 40) 'fresh value'; Assert (-not $f[0].Problem) 'no stale warning'
    $ctx.State.Password = @{ CheckedAt = (Get-Date).AddHours(-2).ToString('o'); Expires = (Get-Date).AddDays(8.3).ToString('o'); MustChange = $false }
    AssertEq @(Invoke-SallahaChecks -Context $ctx)[0].Data.Source 'ldap' '8 days is near expiry too'
    $ctx.State.Password = @{ CheckedAt = (Get-Date).AddHours(-2).ToString('o'); Expires = (Get-Date).AddDays(30).ToString('o'); MustChange = $false }
    AssertEq @(Invoke-SallahaChecks -Context $ctx)[0].Data.Source 'cache'
    $ctx.State.Password = @{ CheckedAt = (Get-Date).AddMinutes(-5).ToString('o'); Expires = (Get-Date).AddDays(30).ToString('o'); MustChange = $false }
    $ctx.FreshPassword = $true; AssertEq @(Invoke-SallahaChecks -Context $ctx)[0].Data.Source 'ldap' 'first check after start'
}
It 'outlook.mailbox: Outlook not running -> not applicable; otherwise empties Junk + Deleted after consent' {
    Reset-Mocks
    AssertEq (Invoke-SallahaPlaybook -Playbook $playbooks['outlook.mailbox'] -Context (New-TestContext) -ConsentProvider $yes -Interactive).State 'NotApplicable'
    Assert (-not $script:MbxEmptied) 'nothing emptied'
    $script:MockMbx = @{ Running = $true; StoreBytes = 42GB; JunkCount = 3; JunkBytes = 1MB; DeletedCount = 4; DeletedBytes = 2MB; HasArchive = $false }
    $no = { param($pb, $diag) 'no' }
    AssertEq (Invoke-SallahaPlaybook -Playbook $playbooks['outlook.mailbox'] -Context (New-TestContext) -ConsentProvider $no -Interactive).State 'Declined'
    Assert (-not $script:MbxEmptied) 'declined -> nothing emptied'
    $r = Invoke-SallahaPlaybook -Playbook $playbooks['outlook.mailbox'] -Context (New-TestContext) -ConsentProvider $yes -Interactive
    AssertEq $r.State 'Fixed'; Assert $script:MbxEmptied; AssertEq $r.Diagnosis.Data.StoreGB 42
}
It 'config upgrade: each older version gets the later features once, a v4 file is kept as written' {
    $f = Join-Path $tmp 'v1.json'
    [IO.File]::WriteAllText($f, '{ "ConfigVersion": 1, "EnabledFixes": ["temp.cleanup"], "EnabledChecks": ["disk"] }')
    $c = (Import-SallahaConfig -Path $f).Config
    AssertEq (@($c.EnabledFixes) -join ',') 'temp.cleanup,downloads.cleanup,outlook.mailbox,credentials.office,office.resiliency,devices.report,updates.check'; AssertEq (@($c.EnabledChecks) -join ',') 'disk,password,devices,restart'
    [IO.File]::WriteAllText($f, '{ "ConfigVersion": 2, "EnabledFixes": ["temp.cleanup"], "EnabledChecks": ["disk"] }')
    AssertEq (@((Import-SallahaConfig -Path $f).Config.EnabledFixes) -join ',') 'temp.cleanup,credentials.office,office.resiliency,devices.report,updates.check'
    [IO.File]::WriteAllText($f, '{ "ConfigVersion": 3, "EnabledFixes": ["temp.cleanup", "devices.report"], "EnabledChecks": ["disk"] }')
    $c3 = (Import-SallahaConfig -Path $f).Config
    AssertEq (@($c3.EnabledFixes) -join ',') 'temp.cleanup,devices.report,updates.check'; AssertEq (@($c3.EnabledChecks) -join ',') 'disk,devices,restart'; AssertEq ([int]$c3.ConfigVersion) 4
    [IO.File]::WriteAllText($f, '{ "ConfigVersion": 4, "EnabledFixes": ["temp.cleanup"], "EnabledChecks": ["disk"] }')
    AssertEq (@((Import-SallahaConfig -Path $f).Config.EnabledFixes) -join ',') 'temp.cleanup'
}
It 'config: v2 settings are range-checked; announcements path must be an internal UNC host' {
    $bad = Test-SallahaConfig -Config @{ ExpiryWarnDays = 99; TicketSendMode = 'auto'; AnnouncementsPath = '\\evil.com\x' }
    Assert (-not $bad.Valid); AssertEq (Test-SallahaConfig -Config @{}).Config.TicketSendMode 'display'
}

# ---------------------------------------------------------------- v3 UI (WPF): markup, names, navigation, engine switch
Write-Host "`n-- v3 UI --"
$xamlPath = Join-Path $root 'app\ui\Sallaha.Wpf.xaml'; $wpfPath = Join-Path $root 'app\ui\Sallaha.Wpf.psm1'
$xamlText = [IO.File]::ReadAllText($xamlPath, [Text.Encoding]::UTF8); $wpfText = [IO.File]::ReadAllText($wpfPath, [Text.Encoding]::UTF8)
$xdoc = [xml]$xamlText
$xnames = @($xdoc.SelectNodes('//*[@*[local-name()="Name"]][not(ancestor::*[local-name()="ControlTemplate"])]') | ForEach-Object { $_.GetAttribute('Name', 'http://schemas.microsoft.com/winfx/2006/xaml') })
$reqBlock = [regex]::Match($wpfText, '\$script:RequiredNames = @\(([^)]*)\)').Groups[1].Value
$required = @([regex]::Matches($reqBlock, "'([A-Za-z0-9]+)'") | ForEach-Object { $_.Groups[1].Value })
It 'v3 XAML is static ASCII markup: no x:Class, no event attributes, no visible text' {
    Assert (-not [regex]::IsMatch($xamlText, '[^\x00-\x7F]')) 'non-ASCII in XAML'
    Assert ($xamlText -notmatch 'x:Class') 'x:Class'
    $ev = @($xdoc.SelectNodes('//@*') | Where-Object { @('Click','Loaded','MouseDown','MouseUp','KeyDown','TextChanged','SelectionChanged','Checked','Closing') -contains $_.LocalName })
    Assert ($ev.Count -eq 0) ('event attributes: ' + (@($ev | ForEach-Object { $_.LocalName }) -join ','))
    $txt = @($xdoc.SelectNodes('//@*') | Where-Object { @('Text','Content','Title','Header','ToolTip') -contains $_.LocalName -and -not $_.Value.StartsWith('{') })
    Assert ($txt.Count -eq 0) ('text in markup: ' + (@($txt | ForEach-Object { $_.LocalName }) -join ','))
}
It 'v3 module is ASCII and every required element name exists in the XAML (and only once)' {
    Assert (-not [regex]::IsMatch($wpfText, '[^\x00-\x7F]')) 'non-ASCII in Sallaha.Wpf.psm1'
    Assert ($required.Count -ge 100) "required list parsed: $($required.Count)"
    $missing = @($required | Where-Object { $xnames -notcontains $_ }); Assert ($missing.Count -eq 0) ('missing: ' + ($missing -join ','))
    $dups = @($xnames | Group-Object | Where-Object { $_.Count -gt 1 } | ForEach-Object { $_.Name }); Assert ($dups.Count -eq 0) ('duplicate names: ' + ($dups -join ','))
}
It 'v3 navigation map: every nav item has its page, bar, icon, label and title string (EN + AR)' {
    $en = Read-SallahaJson -Path (Join-Path $root 'app\config\strings.en.json'); $ar = Read-SallahaJson -Path (Join-Path $root 'app\config\strings.ar-EG.json')
    $pages = [regex]::Matches($wpfText, "(\w+)\s*=\s*@\{ Panel = '(\w+)';\s*Nav = '(\w+)';\s*Key = '([\w.]+)'")
    Assert ($pages.Count -eq 7) "pages: $($pages.Count)"
    foreach ($m in $pages) {
        foreach ($n in @($m.Groups[2].Value, $m.Groups[3].Value, ($m.Groups[3].Value + 'Bar'), ($m.Groups[3].Value + 'Icon'), ($m.Groups[3].Value + 'Text'))) { Assert ($xnames -contains $n) "missing $n" }
        Assert ($en.ContainsKey($m.Groups[4].Value) -and $ar.ContainsKey($m.Groups[4].Value)) "string $($m.Groups[4].Value)"
    }
}
It 'v3 every string key used by the WPF module exists in EN and AR' {
    $en = Read-SallahaJson -Path (Join-Path $root 'app\config\strings.en.json'); $ar = Read-SallahaJson -Path (Join-Path $root 'app\config\strings.ar-EG.json')
    $keys = @([regex]::Matches($wpfText, "(?<![\w-])T '([a-zA-Z0-9.]*[a-zA-Z0-9])'") | ForEach-Object { $_.Groups[1].Value } | Sort-Object -Unique)
    $keys += @([regex]::Matches($wpfText, "\b(?:Key|Short) = '([a-z0-9.]+)'") | ForEach-Object { $_.Groups[1].Value })
    foreach ($q in @([regex]::Match($wpfText, "QuickTiles = @\(([^)]*)\)").Groups[1].Value -split ',' | ForEach-Object { $_.Trim(" '") } | Where-Object { $_ })) { $keys += ('tile.' + $q) }
    $missing = @($keys | Where-Object { -not $en.ContainsKey($_) -or -not $ar.ContainsKey($_) } | Sort-Object -Unique)
    Assert ($missing.Count -eq 0) ('missing: ' + ($missing -join ','))
}
It 'v3 Fix page rows: every tile key is a vocab intent with a playbook, every pb: row is a real playbook' {
    $vocab = Read-SallahaJson -Path (Join-Path $root 'app\config\vocab.json')
    foreach ($m in [regex]::Matches($wpfText, "Rows = @\(([^)]*)\)")) {
        foreach ($r in @([regex]::Matches($m.Groups[1].Value, "'([^']+)'") | ForEach-Object { $_.Groups[1].Value })) {
            if ($r -like 'pb:*') { Assert ($playbooks.ContainsKey($r.Substring(3))) "playbook $r" } else { Assert ($vocab.intents.ContainsKey($r) -and $vocab.intents[$r].playbook) "intent $r" }
        }
    }
}
It 'v3 consent overlay: safe answer is the only default, set in code while open, input guard present' {
    Assert ($xamlText -notmatch 'IsDefault') 'no default button in markup (a hidden default button would catch Enter)'
    Assert ($wpfText -match 'ConsentNo\.IsDefault = \$true; \$n\.ConsentNo\.IsCancel = \$true; \$n\.ConsentYes\.IsDefault = \$false') 'defaults while open'
    Assert ($wpfText -match 'TotalMilliseconds -lt 400') '400 ms guard'
    Assert ($wpfText -match 'ReferenceEquals\(\$script:Sync\.ConsentRequest, \$req\)') 'answer only for the shown request'
    Assert ($wpfText -match 'ContentRoot\.IsEnabled = \$false') 'page behind disabled'
}
It 'v3 only: one window (WPF), no old v2 window or engine switch left' {
    $root = Split-Path -Parent $PSScriptRoot
    Assert (-not (Test-Path (Join-Path $root 'app\ui\Sallaha.UI.psm1'))) 'v2 WinForms window removed'
    Assert (-not (Get-Command Select-SallahaUiEngine -ErrorAction SilentlyContinue)) 'no engine switch'
    Assert (-not (Get-SallahaDefaultConfig).ContainsKey('UiEngine')) 'no UiEngine setting'
    $main = [IO.File]::ReadAllText((Join-Path $root 'app\Sallaha.ps1'))
    Assert ($main -notmatch 'winforms|Sallaha\.UI\.psm1|ui-fallback') 'start-up has no fall back path'
    Assert ($main -match "ui-error") 'a failed start is logged'
    $c = Test-SallahaConfig -Config @{ UiEngine = 'winforms' }; Assert $c.Valid 'an old config with UiEngine still loads (ignored with a warning)'
}
It 'v3 UI never logs user text: ask-box and ticket handlers log privately' {
    foreach ($w in @("'go'", "'enter'", "'ask-send'", "'ask-preview'", "'input-dir'", "'desc-dir'", "'help-search'")) {
        $m = [regex]::Match($wpfText, "Invoke-SallahaSafe $w \{[^\r\n]*")
        Assert $m.Success "handler $w"
    }
    Assert (@([regex]::Matches($wpfText, "Invoke-SallahaSafe '(go|enter|ask-send|ask-preview|input-dir|desc-dir|help-search)' \{[\s\S]*?\} -Private")).Count -ge 7) 'private handlers'
    Assert ($wpfText -notmatch 'Event .ui-[a-z]+. -Data @\{[^}]*(AskBox|AskDesc)\.Text') 'no box text in logs'
}
It 'v3 Activity reads finished runs and tickets from the local log (any key order, last state per run)' {
    $ld = Join-Path $tmp 'v3logs'; New-Item -ItemType Directory $ld -Force | Out-Null
    $now = (Get-Date).ToString('o'); $old = (Get-Date).AddDays(-40).ToString('o')
    $lines = @(
        ('{"ts":"' + $now + '","level":"info","event":"transition","data":{"to":"Diagnosing","runId":"r1","playbook":"teams.cache"}}'),
        ('{"ts":"' + $now + '","level":"info","event":"transition","data":{"playbook":"teams.cache","to":"Fixed","from":"Verifying","runId":"r1"}}'),
        ('{"ts":"' + $now + '","level":"info","event":"transition","data":{"runId":"r2","detail":"x \"to\":\"Fixed\"","to":"Declined","playbook":"downloads.cleanup"}}'),
        ('{"ts":"' + $old + '","level":"info","event":"transition","data":{"runId":"r0","playbook":"sap.cache","to":"Fixed"}}'),
        ('{"ts":"' + $now + '","level":"info","event":"ticket2","data":{"topic":"email"}}'),
        '{"ts":"' + $now + '","level":"info","event":"ui-ticket","data":{"topic":"email"}}')
    [IO.File]::WriteAllLines((Join-Path $ld 'sallaha-20990101.jsonl'), [string[]]$lines)
    $wm = Import-Module $wpfPath -Force -DisableNameChecking -PassThru
    $a = & $wm { param($d) $script:Paths = @{ Logs = $d }; Get-SallahaActivity } $ld
    AssertEq $a.Fixes 1; AssertEq $a.Tickets 1; AssertEq @($a.Runs).Count 2
    AssertEq (@($a.Runs | Where-Object { $_.Playbook -eq 'downloads.cleanup' })[0].State) 'Declined'
    Remove-Module $wm.Name -Force
}
It 'builder credit: initials come from the credit line; the mark is drawn without fonts' {
    $wm = Import-Module $wpfPath -Force -DisableNameChecking -PassThru
    AssertEq (& $wm { Get-SallahaInitials 'By Mohamed Kotb' }) 'MK'; AssertEq (& $wm { Get-SallahaInitials '' }) ''; AssertEq (& $wm { Get-SallahaInitials 'By Sam' }) 'S'
    Remove-Module $wm.Name -Force
    $xt = [IO.File]::ReadAllText((Join-Path $root 'app\ui\Sallaha.Wpf.xaml'))
    foreach ($n in @('HomeSign', 'HomeSignName', 'AboutCreditInit', 'WelcomeLogo')) { Assert ($xt -match ('x:Name="' + $n + '"')) ("missing " + $n) }
    Assert ($xt -match '<Polygon Points="24,2 43,13') 'logo hexagon missing'
}
if ($PSVersionTable.PSEdition -eq 'Desktop' -and [Threading.Thread]::CurrentThread.GetApartmentState() -eq 'STA') {
    It 'v3 WPF window parses on this PC and every named element is found (Windows PowerShell 5.1, STA)' {
        Import-Module $wpfPath -Force -DisableNameChecking
        Assert (Test-SallahaWpf -AppRoot (Join-Path $root 'app'))
    }
} else { $script:Skip++; Write-Host "  skip v3 WPF parse (needs Windows PowerShell 5.1 in STA)" -ForegroundColor Yellow }

# ---------------------------------------------------------------- central stats: tickets and failed fixes
Write-Host "`n-- central stats --"
It 'stats share records opened tickets (topic only) and failed fixes, and Summarize-Stats reads them' {
    $share = Join-Path $tmp 'stats-share'; New-Item -ItemType Directory -Path $share -Force | Out-Null
    $cfgS = @{ StatsSharePath = $share; SiteName = 'T' }
    AssertEq (Write-SallahaStatRecord -Config $cfgS -Kind 'ticket' -Topic 'email') 'written'
    AssertEq (Write-SallahaStatRecord -Config $cfgS -Kind 'fix-failed' -Result @{ PlaybookId = 'teams.cache'; State = 'RolledBack'; RunId = 'r1' }) 'written'
    $f = @(Get-ChildItem -LiteralPath $share -Filter '*.jsonl')[0]
    $lines = @([IO.File]::ReadAllLines($f.FullName))
    AssertEq $lines.Count 2
    Assert ($lines[0] -match '"kind":"ticket"' -and $lines[0] -match '"state":"PortalOpened"' -and $lines[0] -match '"playbook":"email"') 'ticket record'
    Assert ($lines[1] -match '"kind":"fix-failed"' -and $lines[1] -match '"state":"RolledBack"') 'failed-fix record'
    AssertEq (Write-SallahaStatRecord -Config @{ StatsSharePath = ''; SiteName = 'T' } -Kind 'ticket' -Topic 'x') 'skipped:not-configured'
    $sum = (& (Join-Path $root 'tools\Summarize-Stats.ps1') -Path $share -Days 1) -join "`n"
    Assert ($sum -match 'RolledBack' -and $sum -match 'email') 'summary shows both'
}

# ---------------------------------------------------------------- send to a team
Write-Host "`n-- ticket teams --"
It 'a chosen team routes the request e-mail to its members with the Service Desk in Cc; bad teams are rejected' {
    $tk = Import-SallahaTickets -Path (Join-Path $root 'app\config\tickets.json')
    $cfgT = Get-SallahaDefaultConfig; $cfgT.HelpdeskMailbox = 'servicedesk@example.com'
    $cfgT.TicketTeams = @(@{ Id = 'tech-support'; Name = @{ en = 'Technical Support'; ar = 'Tech AR' }; Members = @('a@example.com', 'b@example.com') },
                          @{ Id = 'solo'; Name = 'Solo'; Mailbox = 'solo@example.com' },
                          @{ Id = 'bad team'; Name = 'x'; Members = @('nope') })
    AssertEq @(Get-SallahaTicketTeams -Config $cfgT).Count 2
    $tid = @($tk.Topics.Keys)[0]
    $m0 = New-SallahaTicketEmail -TopicId $tid -Topic $tk.Topics[$tid] -Values @{} -Description 'x' -Config $cfgT
    AssertEq $m0.To 'servicedesk@example.com'; AssertEq $m0.Cc ''
    $m1 = New-SallahaTicketEmail -TopicId $tid -Topic $tk.Topics[$tid] -Values @{} -Description 'x' -Config $cfgT -TeamId 'tech-support'
    AssertEq $m1.To 'a@example.com; b@example.com'; AssertEq $m1.Cc 'servicedesk@example.com'
    Assert ($m1.Subject -match '\[TEAM:tech-support\]' -and $m1.Body -match 'Routed to team: Technical Support') 'team tag and body line'
    $m2 = New-SallahaTicketEmail -TopicId $tid -Topic $tk.Topics[$tid] -Values @{} -Description 'x' -Config $cfgT -TeamId 'solo'
    AssertEq $m2.To 'solo@example.com'
    $threw = $false; try { [void](New-SallahaTicketEmail -TopicId $tid -Topic $tk.Topics[$tid] -Values @{} -Description 'x' -Config $cfgT -TeamId 'ghost') } catch { $threw = $true }
    Assert $threw 'unknown team must throw'
    Assert (@((Test-SallahaConfig -Config $cfgT).Errors | Where-Object { $_ -match 'TicketTeams' }).Count -ge 1) 'config validation flags the bad team'
}

# ---------------------------------------------------------------- taskbar identity (own icon, not PowerShell's)
Write-Host "`n-- taskbar identity --"
$shellPath = Join-Path $root 'app\src\Sallaha.Shell.psm1'
It 'Shell module is ASCII, the installer sets the shortcut icon + id, and startup sets the process id' {
    $t = [IO.File]::ReadAllText($shellPath, [Text.Encoding]::UTF8)
    Assert (-not [regex]::IsMatch($t, '[^\x00-\x7F]')) 'non-ASCII in Sallaha.Shell.psm1'
    $inst = [IO.File]::ReadAllText((Join-Path $root 'install.ps1'), [Text.Encoding]::UTF8)
    Assert ($inst -match 'IconLocation') 'installer does not set IconLocation'
    Assert ($inst -match 'Set-SallahaShortcutAppId') 'installer does not set the shortcut AppUserModelID'
    $app = [IO.File]::ReadAllText((Join-Path $root 'app\Sallaha.ps1'), [Text.Encoding]::UTF8)
    Assert ($app -match 'Set-SallahaProcessAppId') 'startup does not set the process AppUserModelID'
}
if ($env:OS -eq 'Windows_NT') {
    It 'icon file is a valid multi-size .ico and a shortcut keeps its AppUserModelID (Windows)' {
        Import-Module $shellPath -Force -DisableNameChecking
        $ico = Join-Path $tmp 'sallaha-test.ico'
        Assert (Save-SallahaIconFile -Path $ico) 'icon not written'
        $b = [IO.File]::ReadAllBytes($ico)
        AssertEq ([BitConverter]::ToUInt16($b, 2)) 1; AssertEq ([BitConverter]::ToUInt16($b, 4)) 4
        $lnk = Join-Path $tmp 'sallaha-test.lnk'
        $sh = New-Object -ComObject WScript.Shell; $sc = $sh.CreateShortcut($lnk); $sc.TargetPath = (Join-Path $env:SystemRoot 'System32\notepad.exe'); $sc.IconLocation = "$ico,0"; $sc.Save()
        Assert (Set-SallahaShortcutAppId -LinkPath $lnk) 'shortcut id not set'
        AssertEq (Get-SallahaShortcutAppId -LinkPath $lnk) 'Sallaha.App'
    }
} else { $script:Skip++; Write-Host "  skip icon/shortcut test (needs Windows)" -ForegroundColor Yellow }

# ---------------------------------------------------------------- v4 (roadmap): operations, central files, UI additions
Write-Host "`n-- v4 --"
Import-Module (Join-Path $root 'app\src\Sallaha.Ops.psm1') -Force -DisableNameChecking
$v4 = Join-Path $tmp 'v4'; New-Item -ItemType Directory -Path $v4 -Force | Out-Null
$enS = Read-SallahaJson -Path (Join-Path $root 'app\config\strings.en.json'); $arS = Read-SallahaJson -Path (Join-Path $root 'app\config\strings.ar-EG.json')

It 'v4 version is 4.1.0 and the start log reads it from version.json' {
    AssertEq ([string](Read-SallahaJson -Path (Join-Path $root 'app\version.json')).version) '4.1.0'
    Assert (([IO.File]::ReadAllText((Join-Path $root 'app\Sallaha.ps1'))) -notmatch "version = '3\.") 'hard-coded version left in Sallaha.ps1'
}
It 'sha256 helper matches the standard test vector' { AssertEq (Get-SallahaSha256Hex 'abc') 'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad' }
It 'audit log: a hash chain that detects a changed, removed or reordered line' {
    $a = Join-Path $v4 'audit.log'
    foreach ($i in 1..4) { Assert (Add-SallahaAuditRecord -Path $a -EventName 'fix' -Data @{ n = $i }) }
    $ok = Test-SallahaAuditChain -Path $a; Assert $ok.Ok $ok.Reason; AssertEq $ok.Count 4
    $lines = [IO.File]::ReadAllLines($a)
    $b = Join-Path $v4 'audit-edit.log'; $l2 = $lines[1] -replace '"n":2', '"n":9'; [IO.File]::WriteAllLines($b, @($lines[0], $l2, $lines[2], $lines[3]))
    $r = Test-SallahaAuditChain -Path $b; Assert (-not $r.Ok); AssertEq $r.BrokenAt 2
    $c = Join-Path $v4 'audit-del.log'; [IO.File]::WriteAllLines($c, @($lines[0], $lines[2], $lines[3]))
    $r = Test-SallahaAuditChain -Path $c; Assert (-not $r.Ok); AssertEq $r.BrokenAt 2
    $d = Join-Path $v4 'audit-swap.log'; [IO.File]::WriteAllLines($d, @($lines[0], $lines[2], $lines[1], $lines[3]))
    Assert (-not (Test-SallahaAuditChain -Path $d).Ok)
}
It 'health score: 100 when clean; fixed, visible deductions; never below 0' {
    AssertEq (Get-SallahaHealthScore -Findings @()).Score 100
    $h = Get-SallahaHealthScore -Findings @(@{ Check = 'disk'; Problem = $true }, @{ Check = 'uptime'; Problem = $true }, @{ Check = 'disk'; Problem = $true }, @{ Check = 'printer'; Problem = $false }) -PasswordDays 2
    AssertEq $h.Score 50; AssertEq $h.Grade 'poor'; AssertEq @($h.Items).Count 3
    $all = @('disk','network','uptime','onedrive','apps','printer') | ForEach-Object { @{ Check = $_; Problem = $true } }
    AssertEq (Get-SallahaHealthScore -Findings $all -PasswordDays 0 -FailedFixes 9).Score 0
}
It 'rollout rings: named PCs first, then a stable bucket; kill switch per fix and for all' {
    $j = '{ "killAll": false, "killFixes": ["sap.cache"], "rings": [ {"name":"pilot","hosts":["PC-001"]}, {"name":"early","percent":10}, {"name":"broad","percent":100} ], "targets": {"pilot":"4.0.1","broad":"4.0.0"} }'
    $ro = ConvertTo-SallahaRollout -Json $j; Assert $ro.Valid ($ro.Errors -join ';')
    $d = Get-SallahaRolloutDecision -Rollout $ro -HostName 'pc-001'; AssertEq $d.Ring 'pilot'; AssertEq $d.TargetVersion '4.0.1'; AssertEq (@($d.KillFixes) -join ',') 'sap.cache'
    $b1 = Get-SallahaHostBucket 'LAPTOP-77'; AssertEq (Get-SallahaHostBucket 'laptop-77') $b1; Assert ($b1 -ge 0 -and $b1 -lt 100)
    $d2 = Get-SallahaRolloutDecision -Rollout $ro -HostName 'LAPTOP-77'; Assert (@('early','broad') -contains $d2.Ring)
    Assert (-not (ConvertTo-SallahaRollout -Json '{ "rings": [ {"name":"BAD NAME","percent":5} ] }').Valid)
    Assert (ConvertTo-SallahaRollout -Json '{ "killAll": true, "rings": [] }').KillAll
}
It 'update package: every file must match the manifest; the local config is never shipped' {
    $pkg = Join-Path $v4 'share\4.0.1'; New-Item -ItemType Directory -Path (Join-Path $pkg 'src') -Force | Out-Null
    [IO.File]::WriteAllText((Join-Path $pkg 'version.json'), '{ "version": "4.0.1" }'); [IO.File]::WriteAllText((Join-Path $pkg 'src\x.psm1'), '# x')
    AssertEq (New-SallahaUpdateManifest -Dir $pkg -Version '4.0.1') 2
    Assert (Test-SallahaUpdatePackage -Dir $pkg -ExpectVersion '4.0.1').Ok
    Assert (-not (Test-SallahaUpdatePackage -Dir $pkg -ExpectVersion '4.0.2').Ok) 'version mismatch accepted'
    [IO.File]::WriteAllText((Join-Path $pkg 'src\x.psm1'), '# changed'); AssertEq (Test-SallahaUpdatePackage -Dir $pkg).Reason 'hash mismatch src\x.psm1'
    [IO.File]::WriteAllText((Join-Path $pkg 'src\x.psm1'), '# x'); [IO.File]::WriteAllText((Join-Path $pkg 'evil.ps1'), 'x')
    Assert ((Test-SallahaUpdatePackage -Dir $pkg).Reason -like 'file not in manifest*'); Remove-Item (Join-Path $pkg 'evil.ps1')
    AssertEq (Get-SallahaUpdatePlan -Current '4.0.0' -Target '4.0.1' -UpdateRoot (Join-Path $v4 'share') -AllowLocal).Action 'update'
    AssertEq (Get-SallahaUpdatePlan -Current '4.0.1' -Target '4.0.0' -UpdateRoot (Join-Path $v4 'share') -AllowLocal).Action 'rollback'
    AssertEq (Get-SallahaUpdatePlan -Current '4.0.1' -Target '4.0.1' -UpdateRoot (Join-Path $v4 'share') -AllowLocal).Action 'none'
    AssertEq (Get-SallahaUpdatePlan -Current '4.0.0' -Target '4.0.1' -UpdateRoot (Join-Path $v4 'share')).Action 'none'   # local path only with AllowLocal
    AssertEq (Compare-SallahaVersion '4.10.0' '4.9.9') 1
}
if ($env:OS -eq 'Windows_NT') {
    It 'updater: installs the new files, and rolls back to the exact old files when the new version never reports ready (Windows)' {
        $prog = Join-Path $v4 'Programs\Sallaha'; New-Item -ItemType Directory -Path (Join-Path $prog 'src') -Force | Out-Null
        foreach ($f in @('Sallaha.Core.psm1','Sallaha.Ops.psm1')) { Copy-Item (Join-Path $root "app\src\$f") (Join-Path $prog "src\$f") }
        New-Item -ItemType Directory -Path (Join-Path $prog 'config') -Force | Out-Null
        [IO.File]::WriteAllText((Join-Path $prog 'version.json'), '{ "version": "4.0.0" }'); [IO.File]::WriteAllText((Join-Path $prog 'config\sallaha.config.json'), '{ "keep": "me" }')
        $pkg = Join-Path $v4 'share\4.0.1'
        $upd = Join-Path $root 'app\Sallaha.Update.ps1'; $core = Join-Path $root 'app\src\Sallaha.Core.psm1'; $data = Join-Path $v4 'udata'
        $null = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $upd -Source $pkg -Program $prog -Version '4.0.1' -CoreModule $core -NoStart -SimulateReady 0 -DataDir $data
        AssertEq $LASTEXITCODE 4 'expected rollback exit code'
        Assert (Test-SallahaUpdateBlocked -Path (Join-Path $data 'update-blocked.json') -Version '4.0.1') 'rolled-back version not remembered'
        Assert (-not (Test-SallahaUpdateBlocked -Path (Join-Path $data 'update-blocked.json') -Version '4.0.2')) 'a newer version must not be blocked'
        AssertEq ([string](Read-SallahaJson -Path (Join-Path $prog 'version.json')).version) '4.0.0'
        Assert (-not (Test-Path (Join-Path $prog 'src\x.psm1'))) 'file added by the failed version was not removed'
        $null = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $upd -Source $pkg -Program $prog -Version '4.0.1' -CoreModule $core -NoStart -SimulateReady 1 -DataDir $data
        AssertEq $LASTEXITCODE 0
        AssertEq ([string](Read-SallahaJson -Path (Join-Path $prog 'version.json')).version) '4.0.1'
        Assert (-not (Test-Path (Join-Path $data 'update-blocked.json'))) 'block not cleared after a good update'
        AssertEq ([IO.File]::ReadAllText((Join-Path $prog 'config\sallaha.config.json'))) '{ "keep": "me" }'
        Assert (Test-Path ($prog + '.prev\version.json')) 'previous version not kept'
        Assert (Test-SallahaAuditChain -Path (Join-Path $data 'audit.log')).Ok 'updater audit chain broken'
    }
} else { $script:Skip++; Write-Host "  skip updater end-to-end test (needs Windows)" -ForegroundColor Yellow }
if ($env:OS -eq 'Windows_NT') {
    It 'undo: a file held open makes Undo fail without moving anything; after it is released, Try again puts everything back (Windows)' {
        $ut = Join-Path $v4 'undo-lock'; $src = Join-Path $ut 'app\Cache'; $q = Join-Path $ut 'q'; $dest = Join-Path $q '001_Cache'
        New-Item -ItemType Directory -Path (Join-Path $src 'sub'), $q -Force | Out-Null
        foreach ($f in @('f1.txt', 'f2.txt', 'sub\f3.txt')) { [IO.File]::WriteAllText((Join-Path $src $f), 'x') }
        [IO.Directory]::Move($src, $dest)
        $h = [IO.File]::Open((Join-Path $dest 'f2.txt'), 'Open', 'Read', 'None')
        try {
            $r1 = Restore-SallahaQuarantine -Undo @(@{ Source = $src; Dest = $dest })
            $r2 = Restore-SallahaQuarantine -Undo @(@{ Source = $src; Dest = $dest })
            Assert (-not $r1 -and -not $r2) 'undo must fail while a file is held open'
            Assert (-not (Test-Path $src)) 'a failed undo must not leave a half-moved folder behind'
        } finally { $h.Dispose() }
        Assert (Restore-SallahaQuarantine -Undo @(@{ Source = $src; Dest = $dest })) 'undo after release'
        AssertEq @(Get-ChildItem $src -Recurse -File).Count 3
        Assert (-not (Test-Path $dest)) 'quarantine copy left behind'
    }
    It 'undo: a folder the app recreated is parked under a fresh name on every attempt (Windows)' {
        $ut = Join-Path $v4 'undo-park'; $src = Join-Path $ut 'Cache'; $dest = Join-Path $ut 'q\001_Cache'
        New-Item -ItemType Directory -Path $dest, ($dest + '.recreated'), $src -Force | Out-Null
        [IO.File]::WriteAllText((Join-Path $dest 'orig.txt'), 'o'); [IO.File]::WriteAllText((Join-Path $src 'new.txt'), 'n')
        Assert (Restore-SallahaQuarantine -Undo @(@{ Source = $src; Dest = $dest })) 'restore with an older parked folder present'
        Assert (Test-Path (Join-Path $src 'orig.txt')) 'original not back'
        Assert (Test-Path (Join-Path ($dest + '.recreated2') 'new.txt')) 'recreated folder not parked under a fresh name'
    }
} else { $script:Skip++; Write-Host "  skip undo lock tests (need Windows)" -ForegroundColor Yellow }
It 'central roster: valid teams load, bad e-mails are dropped, duplicates are refused; cache is used when the share is offline' {
    $j = '{ "version": 2, "teams": [ {"Id":"sap-sales","Name":{"en":"SAP Sales","ar":"x"},"Members":["a@example.com","b@example.com"]}, {"Id":"help","Name":"Help","Members":["not-an-email"]} ], "itStaff": ["Mohamed.Kotb", "bad user"] }'
    $r = ConvertTo-SallahaRoster -Json $j; Assert $r.Valid; AssertEq @($r.Teams).Count 1; AssertEq (@($r.ItStaff) -join ',') 'mohamed.kotb'; AssertEq @($r.Errors).Count 1
    Assert (-not (ConvertTo-SallahaRoster -Json '{ "teams": [ {"Id":"a","Name":"A","Members":["a@example.com"]}, {"Id":"a","Name":"B","Members":["b@example.com"]} ] }').Valid) 'duplicate accepted'
    $cache = Join-Path $v4 'roster-cache.json'
    AssertEq (Resolve-SallahaTeams -Config @{} -RosterText $j -CachePath $cache).Source 'central'
    $c2 = Resolve-SallahaTeams -Config @{} -RosterText '' -CachePath $cache; AssertEq $c2.Source 'cache'; AssertEq @($c2.Teams)[0].Id 'sap-sales'
    AssertEq (Resolve-SallahaTeams -Config @{ TicketTeams = @() } -RosterText '' -CachePath '').Source 'local'
}
It 'offline queue: saved requests stay on the PC until sent or deleted' {
    $q = Join-Path $v4 'queue.json'
    $id = Add-SallahaQueuedRequest -Path $q -Request @{ TopicId = 'network'; Values = @{}; Description = 'x' }
    AssertEq @(Read-SallahaQueue -Path $q).Count 1; AssertEq (Remove-SallahaQueuedRequest -Path $q -Id $id) 0
}
It 'stats records wait in a local queue when the share is offline and are sent later' {
    $share = Join-Path $v4 'stats-offline'; $sq = Join-Path $v4 'stats-queue.jsonl'
    AssertEq (Write-SallahaStatRecord -Config @{ StatsSharePath = $share; SiteName = 'HQ' } -Kind 'feedback' -Topic 'teams.cache' -State 'yes' -QueuePath $sq) 'queued'
    AssertEq (Send-SallahaStatQueue -Config @{ StatsSharePath = $share } -QueuePath $sq) 0   # still offline: kept
    Assert (Test-Path $sq)
    New-Item -ItemType Directory -Path $share -Force | Out-Null
    AssertEq (Send-SallahaStatQueue -Config @{ StatsSharePath = $share } -QueuePath $sq) 1
    Assert (-not (Test-Path $sq)); $rec = @(Import-SallahaStatRecords -Files @(Get-ChildItem $share -Filter *.jsonl | ForEach-Object FullName))
    AssertEq $rec[0].Kind 'feedback'; AssertEq $rec[0].State 'yes'; AssertEq $rec[0].Name 'teams.cache'; Assert ($rec[0].User -eq [string]$env:USERNAME)
}
It 'follow-up after 24 h: asked once, then gone; scheduled fixes run once when due' {
    $st = @{}; $t0 = Get-Date '2026-12-12T10:00:00'
    Add-SallahaFollowUp -State $st -PlaybookId 'teams.cache' -RunId 'r1' -Hours 24 -Now $t0
    AssertEq @(Get-SallahaDueFollowUps -State $st -Now $t0.AddHours(23)).Count 0
    AssertEq @(Get-SallahaDueFollowUps -State $st -Now $t0.AddHours(25)).Count 1
    AssertEq @(Get-SallahaDueFollowUps -State $st -Now $t0.AddHours(26)).Count 0
    $slots = @(Get-SallahaScheduleSlots -Now $t0); AssertEq $slots.Count 4; AssertEq $slots[3].At (Get-Date '2026-12-13T09:00:00')
    AssertEq @(Get-SallahaScheduleSlots -Now (Get-Date '2026-12-12T16:45:00')).Count 2
    $sf = Join-Path $v4 'schedule.json'
    Add-SallahaScheduledFix -Path $sf -PlaybookId 'temp.cleanup' -At $t0.AddHours(1)
    AssertEq @(Pop-SallahaDueScheduledFix -Path $sf -Now $t0).Count 0
    AssertEq @(Pop-SallahaDueScheduledFix -Path $sf -Now $t0.AddHours(2)).Count 1
    AssertEq @(Pop-SallahaDueScheduledFix -Path $sf -Now $t0.AddHours(3)).Count 0
}
It 'manager numbers: hours returned, repeat devices, mass outage and playbook ideas are counted from records only' {
    $t = Get-Date '2026-12-10T09:00:00'; $recs = @()
    foreach ($i in 1..6) { $recs += @{ Time = $t.AddMinutes($i * 5); Kind = 'fix'; Host = ('PC-' + $i); Site = 'HQ'; Name = 'outlook.restart'; State = 'Fixed'; User = 'u' } }
    foreach ($i in 1..3) { $recs += @{ Time = $t.AddDays(-$i); Kind = 'fix'; Host = 'PC-9'; Site = 'Plant'; Name = 'print.queue'; State = 'Fixed'; User = 'u' } }
    foreach ($i in 1..5) { $recs += @{ Time = $t.AddDays(-$i); Kind = 'ticket'; Host = ('PC-' + $i); Site = 'HQ'; Name = 'printer-setup'; State = 'PortalOpened'; User = 'u' } }
    $recs += @{ Time = $t; Kind = 'feedback'; Host = 'PC-1'; Site = 'HQ'; Name = 'outlook.restart'; State = 'yes'; User = 'u' }
    $recs += @{ Time = $t; Kind = 'health'; Host = 'PC-9'; Site = 'Plant'; Name = 'score'; State = '55'; User = 'u' }
    $s = Get-SallahaStatsSummary -Records $recs -MinutesPerFix @{ default = 20; 'print.queue' = 30 } -PlaybookTopics @('outlook.restart')
    AssertEq $s.Fixed 9; AssertEq $s.Minutes 210; AssertEq $s.HoursReturned 3.5; AssertEq $s.FeedbackYes 1
    AssertEq @($s.Repeat).Count 1; AssertEq $s.Repeat[0].Host 'PC-9'
    AssertEq @($s.Outages).Count 1; AssertEq $s.Outages[0].Problem 'outlook.restart'; AssertEq $s.Outages[0].Hosts 6
    AssertEq @($s.Ideas).Count 1; AssertEq $s.Ideas[0].Topic 'printer-setup'; AssertEq $s.Health['PC-9'].Score 55
    AssertEq $s.BySite['HQ'].Fixed 6; AssertEq $s.BySite['Plant'].Hosts 1
    $html = ConvertTo-SallahaReportHtml -Summary $s -Title 'Sallaha weekly report' -From $t.AddDays(-7) -To $t -Version '4.0.0'
    Assert ($html -match '3\.5 h') 'hours missing'; Assert ($html -match 'By Mohamed Kotb') 'credit missing'; Assert ($html -notmatch ('(?i)' + $script:CompanyLatin)) 'company name in report'
    Assert ($html -notmatch '<script') 'script in report'
    $none = Import-SallahaStatRecords -Files @() ; $e0 = Get-SallahaStatsSummary -Records $none; AssertEq $e0.Records 0   # an empty month must not fail
    $e = Get-SallahaStatsSummary -Records @(); AssertEq $e.HoursReturned 0; Assert ((ConvertTo-SallahaReportHtml -Summary $e -Title 'x' -From $t -To $t.AddDays(1)) -match 'No records')
}
It 'no-code playbooks: templates are valid; unsafe steps, apps and paths are refused' {
    $kp = @((Get-SallahaDefaultConfig).KillableProcesses) + @('ms-teams','msedge')
    foreach ($f in @(Get-ChildItem (Join-Path $root 'app\config\nocode') -Filter 'nc.*.json')) { $t = Test-SallahaNoCodeDefinition -Def (Read-SallahaJson -Path $f.FullName) -KillableProcesses $kp; Assert $t.Ok ($f.Name + ': ' + ($t.Errors -join ';')) }
    $bad = @{ id = 'nc.x1'; title = @{ en = 'x' }; steps = @(@{ do = 'runScript'; cmd = 'del' }) }; Assert (-not (Test-SallahaNoCodeDefinition -Def $bad -KillableProcesses $kp).Ok)
    $bad2 = @{ id = 'nc.x2'; title = @{ en = 'x' }; steps = @(@{ do = 'closeApp'; app = 'explorer' }) }; Assert (-not (Test-SallahaNoCodeDefinition -Def $bad2 -KillableProcesses $kp).Ok)
    foreach ($p in @('%USERPROFILE%\Documents\x\y', '%LOCALAPPDATA%\..\..\Windows\x', '%APPDATA%\Microsoft', 'C:\Windows\Temp\a\b\c')) {
        Assert (-not (Test-SallahaNoCodeDefinition -Def @{ id = 'nc.x3'; title = @{ en = 'x' }; steps = @(@{ do = 'moveToQuarantine'; path = $p }) } -KillableProcesses $kp).Ok) "path accepted: $p"
    }
}
It 'no-code playbook runs through the normal state machine: dry run lists the plan, a real run moves to quarantine and undo puts it back' {
    $def = @{ id = 'nc.test-cache'; title = @{ en = 'Test cache' }; steps = @(@{ do = 'moveToQuarantine'; path = '%LOCALAPPDATA%\Vendor\App\Cache' }) }
    $pb = ConvertTo-SallahaNoCodePlaybook -Def $def
    $cache = Join-Path $paths.LocalAppData 'Vendor\App\Cache'; New-Item -ItemType Directory -Path $cache -Force | Out-Null; [IO.File]::WriteAllText((Join-Path $cache 'blob.bin'), 'x')
    $ctx = New-TestContext @{ EnabledFixes = @('nc.test-cache') }; $ctx.NoCodeSteps = @($pb.Steps)
    $ctxD = New-TestContext @{ EnabledFixes = @('nc.test-cache'); DryRun = $true }; $ctxD.NoCodeSteps = @($pb.Steps)
    $r = Invoke-SallahaPlaybook -Playbook $pb -Context $ctxD -ConsentProvider { 'yes' } -Interactive
    AssertEq $r.State 'DryRunDone'; Assert (Test-Path $cache) 'dry run moved files'
    $r = Invoke-SallahaPlaybook -Playbook $pb -Context $ctx -ConsentProvider { 'yes' } -Interactive
    AssertEq $r.State 'Fixed'; Assert (-not (Test-Path $cache)) 'not moved'; Assert (@($r.Undo).Count -eq 1)
    Assert (Restore-SallahaQuarantine -Undo $r.Undo); Assert (Test-Path (Join-Path $cache 'blob.bin')) 'undo did not restore'
}
It 'new playbook credentials.office: removes only Office/Teams saved sign-ins, asks first, verifies' {
    $script:MockCreds = New-Object System.Collections.ArrayList (,@('LegacyGeneric:target=MicrosoftOffice16_Data:SSPI:a@example.com', 'LegacyGeneric:target=msteams_adalsso/adal_context_0', 'Domain:target=fileserver'))
    $ctx = New-TestContext
    $ctx.Platform.ListCredentials = { @($script:MockCreds) }
    $ctx.Platform.DeleteCredential = { param($t) $script:MockCreds.Remove($t); $true }
    $d = & $playbooks['credentials.office'].Diagnose $ctx; Assert $d.NeedsFix; AssertEq @($d.Data.Targets).Count 2
    $r = Invoke-SallahaPlaybook -Playbook $playbooks['credentials.office'] -Context $ctx -ConsentProvider { 'no' } -Interactive; AssertEq $r.State 'Declined'; AssertEq $script:MockCreds.Count 3
    $r = Invoke-SallahaPlaybook -Playbook $playbooks['credentials.office'] -Context $ctx -ConsentProvider { 'yes' } -Interactive; AssertEq $r.State 'Fixed'
    AssertEq (@($script:MockCreds) -join ',') 'Domain:target=fileserver'
    Assert (-not $playbooks['credentials.office'].SilentSafe)
}
It 'new playbook office.resiliency: backs up, clears, verifies; rollback imports the backup' {
    $script:MockReg = @{ 'HKCU:\Software\Microsoft\Office\16.0\Excel\Resiliency' = 3 }; $script:MockImported = @()
    $ctx = New-TestContext @{ KillableProcesses = @('OUTLOOK','EXCEL','WINWORD','POWERPNT') }
    $ctx.Platform.RegKeyExists = { param($p) $script:MockReg.ContainsKey($p) }
    $ctx.Platform.CountRegValues = { param($p) if ($p -like '*Excel\Resiliency\DisabledItems') { 2 } else { 0 } }
    $ctx.Platform.ExportRegKey = { param($p, $f) [IO.File]::WriteAllText($f, 'Windows Registry Editor Version 5.00'); $true }
    $ctx.Platform.RemoveRegKey = { param($p) $script:MockReg.Remove($p); $true }
    $ctx.Platform.ImportRegFile = { param($f) $script:MockImported += $f; $true }
    $d = & $playbooks['office.resiliency'].Diagnose $ctx; Assert $d.NeedsFix; AssertEq @($d.Data.Items)[0].App 'Excel'
    $r = Invoke-SallahaPlaybook -Playbook $playbooks['office.resiliency'] -Context $ctx -ConsentProvider { 'yes' } -Interactive
    AssertEq $r.State 'Fixed'; AssertEq @($r.Undo).Count 1; Assert (Test-Path $r.Undo[0].RegFile)
    Assert (& $playbooks['office.resiliency'].Rollback $ctx $r.Undo); AssertEq @($script:MockImported).Count 1
}
It 'config v4: theme, minutes and central paths are checked; local share paths only with AllowLocalSharePaths' {
    Assert (-not (Test-SallahaConfig -Config @{ Theme = 'pink' }).Valid)
    Assert (-not (Test-SallahaConfig -Config @{ MinutesPerFix = 0 }).Valid)
    Assert (-not (Test-SallahaConfig -Config @{ RosterPath = 'C:\share' }).Valid) 'local path accepted without AllowLocalSharePaths'
    $okc = Test-SallahaConfig -Config @{ RosterPath = 'C:\share'; StatsSharePath = 'C:\stats'; AllowLocalSharePaths = $true }; Assert $okc.Valid ($okc.Errors -join ';'); Assert (@($okc.Warnings).Count -ge 2)
    Assert (-not (Test-SallahaConfig -Config @{ RolloutPath = '\\evil.example.com\x' }).Valid) 'unlisted server accepted'
    Assert (Import-SallahaConfig -Path (Join-Path $root 'app\config\sallaha.config.json')).Valid 'shipped config invalid'
}
It 'company name is gone from every user-facing file; the builder credit is in place' {
    foreach ($f in @('app\config\strings.en.json','app\config\strings.ar-EG.json','app\config\howto.json','app\config\tickets.json','app\ui\Sallaha.Wpf.xaml','app\ui\Sallaha.Wpf.psm1')) {
        $t = [IO.File]::ReadAllText((Join-Path $root $f), [Text.Encoding]::UTF8)
        Assert ($t -notmatch ('(?i)' + $script:CompanyLatin)) "company name in $f"; Assert ($t -notmatch [string][char]0x062C + [char]0x0647 + [char]0x064A + [char]0x0646 + [char]0x0629) "company name (Arabic) in $f"
    }
    AssertEq ([string](Read-SallahaJson -Path (Join-Path $root 'app\config\sallaha.config.json')).SiteName) ''
    AssertEq $enS['credit.by'] 'By Mohamed Kotb'; AssertEq $enS['credit.role'] 'Senior Service Desk Team Lead'; AssertEq $arS['credit.by'] 'By Mohamed Kotb'
    Assert ($xamlText -match 'x:Name="HomeSign"') 'name card missing on Home'
    Assert ($xamlText -notmatch 'x:Name="CreditBox"') 'name must not be repeated in the navigation rail'
    Assert ($xamlText -match 'x:Name="AboutCreditName"') 'credit missing on the About page'
}
It 'privacy text says plainly that PC name and username are recorded, and never says anonymous' {
    foreach ($s in @($enS, $arS)) {
        $all = (@('privacy.p1','privacy.p3.on','privacy.p3.off') | ForEach-Object { [string]$s[$_] }) -join ' '
        foreach ($k in @($s.Keys)) { Assert ([string]$s[$k] -notmatch '(?i)anonym') "anonymous wording in $k" }
        Assert ($all.Length -gt 50)
    }
    Assert ($enS['privacy.p1'] -match 'PC name' -and $enS['privacy.p1'] -match 'Windows username')
    Assert ($arS['privacy.p1'] -match ([string][char]0x0627 + [char]0x0633 + [char]0x0645 + ' ' + [char]0x062C + [char]0x0647 + [char]0x0627 + [char]0x0632 + [char]0x0643))   # the words for "your PC name"
}
It 'every string key the v4 UI uses exists in English and Arabic' {
    $used = @([regex]::Matches($wpfText, "\(T '([a-z0-9][A-Za-z0-9.]+)'") | ForEach-Object { $_.Groups[1].Value } | Sort-Object -Unique)
    $used += @([regex]::Matches($wpfText, "K = '([a-z][A-Za-z0-9.]+)'") | ForEach-Object { $_.Groups[1].Value })
    $missing = @($used | Where-Object { -not $enS.ContainsKey($_) -or -not $arS.ContainsKey($_) } | Sort-Object -Unique)
    AssertEq ($missing -join ',') ''
    foreach ($s in (Get-SallahaScheduleSlots)) { Assert ($enS.ContainsKey($s.Key) -and $arS.ContainsKey($s.Key)) $s.Key }
}
It 'dark mode: graphite surfaces stay dark, light cards turn dark, dark text turns light, amber buttons keep dark text' {
    $dk = ConvertTo-SallahaDarkXaml $xamlText
    Assert ($dk -notmatch 'Background="#FFFFFF"') 'white surface left'; Assert ($dk -notmatch 'Background="#F6F2EA"') 'page background left'
    Assert ($dk -match 'Background="#181715"') 'graphite surface changed'; Assert ($dk -notmatch 'Foreground="#24221F"') 'graphite text left'
    Assert ($dk -match 'Foreground="#2B1B00"') 'amber-button text changed'
    [void]([xml]$dk)
    AssertEq (Get-SallahaThemeColor '#FFFFFF' -Theme 'light' -Surface) '#FFFFFF'; AssertEq (Get-SallahaThemeColor '#FFFFFF' -Theme 'dark' -Surface) '#2A2825'; AssertEq (Get-SallahaThemeColor '#FFFFFF' -Theme 'dark') '#FFFFFF'
    AssertEq (Resolve-SallahaTheme 'light') 'light'
}
It 'brand palette: no old navy, blue or gold left; status colours kept; mapping is idempotent; both themes parse' {
    $lt = Convert-SallahaBrandText $xamlText
    foreach ($old in @('#002D62', '#002D63', '#FDB913', '#ECA600', '#0F4680', '#005EAA', '#B9CCE2', '#9FB3CB', '#4E6078', '#F5F7FB', '#D6DFEA', '#0F6CBD', '#1C7FA6', '#5B5FC7')) { Assert ($lt -notmatch [regex]::Escape($old)) ("old colour left: " + $old) }
    Assert ($lt -match '#24221F') 'graphite missing'; Assert ($lt -match '#F2A81D') 'amber missing'
    AssertEq (Convert-SallahaBrandText $lt) $lt
    [void]([xml]$lt)
    $dk = ConvertTo-SallahaDarkXaml $xamlText; AssertEq (ConvertTo-SallahaDarkXaml $dk) $dk; [void]([xml]$dk)
    AssertEq (Convert-SallahaBrandText '#7A0B1F3A') '#7A1E1D1B'
    foreach ($keep in @('#C0282E', '#188048', '#3FA672', '#6FD39A', '#FFFFFF')) { AssertEq (Convert-SallahaBrandHex $keep) $keep }
    Assert ((Convert-SallahaBrandHex '#AA6400') -ne '#F2A81D') 'warning must not be the brand amber'
}
It 'brand palette: text and status colours keep readable contrast in light and dark' {
    $lum = { param($h) $c = @(1, 3, 5 | ForEach-Object { [Convert]::ToInt32($h.Substring($_, 2), 16) / 255.0 } | ForEach-Object { if ($_ -le 0.03928) { $_ / 12.92 } else { [math]::Pow(($_ + 0.055) / 1.055, 2.4) } }); 0.2126 * $c[0] + 0.7152 * $c[1] + 0.0722 * $c[2] }
    $ratio = { param($a, $b) $x = & $lum $a; $y = & $lum $b; if ($x -lt $y) { $t = $x; $x = $y; $y = $t }; ($x + 0.05) / ($y + 0.05) }
    $pairs = @(
        @('#1E1D1B', '#F6F2EA', 4.5, 'text on page'), @('#4A453D', '#FFFFFF', 4.5, 'secondary on card'), @('#6B655B', '#FFFFFF', 4.5, 'muted on card'), @('#6B655B', '#F6F2EA', 4.5, 'muted on page'),
        @('#2B1B00', '#F2A81D', 4.5, 'amber button'), @('#2B1B00', '#DC9A14', 4.5, 'amber button hover'), @('#FFFFFF', '#24221F', 4.5, 'hero text'), @('#CFC7B8', '#24221F', 4.5, 'rail text'),
        @('#F2A81D', '#24221F', 3.0, 'amber on graphite'), @('#B5500F', '#FFFFFF', 4.5, 'warning'), @('#C0282E', '#FFFFFF', 4.5, 'error'), @('#188048', '#FFFFFF', 4.5, 'success'),
        @('#F4F1EA', '#2A2825', 4.5, 'dark text on card'), @('#D2CBBD', '#2A2825', 4.5, 'dark secondary'), @('#BDB6A8', '#2A2825', 4.5, 'dark muted'), @('#FF9A66', '#2A2825', 4.5, 'dark warning'),
        @('#FF8A8F', '#2A2825', 4.5, 'dark error'), @('#6FD39F', '#2A2825', 4.5, 'dark success'), @('#FFFFFF', '#4A4338', 4.5, 'dark Diagnose button'), @('#CFC7B8', '#181715', 4.5, 'dark rail text'))
    foreach ($p in $pairs) { $r = & $ratio $p[0] $p[1]; Assert ($r -ge [double]$p[2]) ("{0}: {1:N2} < {2}" -f $p[3], $r, $p[2]) }
    # the colours the window really draws (through the maps) are the ones checked above
    AssertEq (Get-SallahaThemeColor '#4E6078' -Theme 'light') '#6B655B'; AssertEq (Get-SallahaThemeColor '#4E6078' -Theme 'dark') '#BDB6A8'
    AssertEq (Get-SallahaThemeColor '#002D62' -Theme 'dark') '#F4F1EA'; AssertEq (Get-SallahaThemeColor '#002D62' -Theme 'dark' -Surface) '#181715'
    AssertEq (Get-SallahaThemeColor '#AA6400' -Theme 'dark') '#FF9A66'
}
if ($env:OS -eq 'Windows_NT') {
    It 'v4 window parses in light and dark, every named element is there (Windows)' {
        Import-Module $wpfPath -Force -DisableNameChecking
        Assert (Test-SallahaWpf -AppRoot (Join-Path $root 'app'))
        Add-Type -AssemblyName PresentationFramework
        $w = [System.Windows.Markup.XamlReader]::Parse((ConvertTo-SallahaDarkXaml $xamlText))
        foreach ($nm in @('HomeSign','NavAbout','NavIt','PageAbout','PageIt','WelcomeOverlay','ConsentLater')) { Assert ($null -ne $w.FindName($nm)) $nm }
    }
} else { $script:Skip++; Write-Host "  skip WPF dark parse (needs Windows)" -ForegroundColor Yellow }
It 'diagnostics text carries PC facts and never the user''s typed words' {
    $t = New-SallahaDiagnosticsText -Version '4.0.0' -Config @{ DryRun = $false; Language = 'en' } -Health @{ Score = 85 } -Findings @(@{ Check = 'disk'; Problem = $true; Detail = 'free 3 GB' }) -Snapshot @{ ip = '10.0.0.5' } -Recent @(@{ When = 'now'; Playbook = 'teams.cache'; State = 'Fixed' })
    Assert ($t -match 'Health score: 85'); Assert ($t -match 'ip: 10.0.0.5'); Assert ($t -match 'teams.cache'); Assert ($t -match 'Version: 4.0.0')
}
It 'copy details for IT: device block has serial, asset tag, model, OS, IP, MAC; control characters are stripped' {
    $t = New-SallahaDiagnosticsText -Version '4.0.0' -Config @{ DryRun = $false } -Snapshot @{ Serial = 'ABC123XYZ'; AssetTag = 'AT-77'; Model = 'Dell Latitude 5440'; OS = 'Windows 11 Pro 10.0.26100'; IPv4 = '10.1.2.3'; MAC = 'AA:BB:CC:DD:EE:FF'; Domain = 'CORP'; LastBoot = '2026-12-14'; Evil = "x" }
    foreach ($x in @('Device:', 'Serial number:\s+ABC123XYZ', 'Asset tag:\s+AT-77', 'Model:\s+Dell Latitude 5440', 'Operating system:\s+Windows 11', 'IP address:\s+10.1.2.3', 'MAC address:\s+AA:BB:CC:DD:EE:FF')) { Assert ($t -match $x) "missing $x" }
    Assert ($t -notmatch 'Evil')
    $t2 = New-SallahaDiagnosticsText -Version '4.0.0' -Snapshot @{ Serial = ("ABC" + [char]0x202E + "123" + [char]7) }
    Assert ($t2 -match 'Serial number:\s+ABC 123 ' -or $t2 -match 'Serial number:\s+ABC.123') 'control chars must not survive'
    Assert ($t2 -notmatch [string][char]0x202E)
    $t3 = New-SallahaDiagnosticsText -Version '4.0.0' -Snapshot @{}
    Assert ($t3 -notmatch 'Device:') 'no device block when nothing is known'
}
It 'new smart-ticket topics and answers exist and are valid' {
    foreach ($id in @('phishing','sap-access','vpn','mfa','shared-mailbox','new-joiner','meeting-room','phone-scanner','sharepoint-access','website-unblock','slow-pc')) { Assert ($tk.Topics.ContainsKey($id)) "topic $id" }
    foreach ($id in @('wifi-connect','screenshot','mobile-email','authenticator-setup','spot-phishing')) { Assert ($ht.Items.ContainsKey($id)) "answer $id" }
}

# ----------------------------------------------------------- my requests (reference, status file, SDP converter, IT tools)
It 'request reference: 8 safe characters, unique, and it is in subject and body only when valid' {
    $refs = @(1..200 | ForEach-Object { New-SallahaRequestRef })
    foreach ($r in $refs) { Assert ($r -match '^[A-HJ-NP-RT-Y2-46-9]{8}$') "bad ref $r" }
    Assert (@($refs | Select-Object -Unique).Count -eq 200) 'refs must not repeat'
    $m = New-SallahaTicketEmail -TopicId 'password' -Topic $tk.Topics['password'] -Values @{ system = 'SAP ERP' } -Description 'x' -Config $tcfg -User 'jdoe' -Ref 'ABCD2346'
    AssertEq $m.Subject '[SAL-T:password][SAL-R:ABCD2346] Password change / reset - SAP ERP'
    Assert ($m.Body -match 'Reference: SAL-R:ABCD2346') 'body line'
    $bad = New-SallahaTicketEmail -TopicId 'password' -Topic $tk.Topics['password'] -Values @{ system = 'SAP ERP' } -Description 'x' -Config $tcfg -User 'jdoe' -Ref "ABCD`r`nBcc: x"
    Assert ($bad.Subject -notmatch 'SAL-R' -and $bad.Subject -notmatch "[`r`n]") 'a malformed reference is ignored'
    $none = New-SallahaTicketEmail -TopicId 'password' -Topic $tk.Topics['password'] -Values @{ system = 'SAP ERP' } -Description 'x' -Config $tcfg -User 'jdoe'
    AssertEq $none.Subject '[SAL-T:password] Password change / reset - SAP ERP'
}
It 'my requests: register keeps 30, rejects bad refs; status file parsing drops everything unexpected' {
    $st = @{ Requests = @() }
    1..35 | ForEach-Object { Register-SallahaRequest -State $st -Ref (New-SallahaRequestRef) -TopicId 'vpn' -Via 'outlook' }
    AssertEq @($st.Requests).Count 30
    Register-SallahaRequest -State $st -Ref 'bad ref' -TopicId 'vpn'; AssertEq @($st.Requests).Count 30
    $json = '{"requests":[{"ref":"ABCD2346","id":"1234","status":"inprogress","updated":"2026-12-14T10:00:00Z"},{"ref":"abcd2346","id":"1","status":"closed","updated":"2026-12-14T10:00:00Z"},{"ref":"EFGH2346","id":"12x","status":"closed","updated":"2026-12-14T10:00:00Z"},{"ref":"JKMN2346","id":"9","status":"<b>hack</b>","updated":"2026-12-14T10:00:00Z"},{"ref":"PQRT2346","id":"77","status":"resolved","updated":"nonsense","note":"ignored text"}]}'
    $l = @(ConvertTo-SallahaRequestStatus -Json $json)
    AssertEq $l.Count 2; AssertEq $l[0].Ref 'ABCD2346'; AssertEq $l[0].Status 'inprogress'; AssertEq $l[1].Status 'resolved'; AssertEq $l[1].Updated ''
    AssertEq @(ConvertTo-SallahaRequestStatus -Json 'not json').Count 0
    AssertEq @(ConvertTo-SallahaRequestStatus -Json ('{"requests":[]}' + (' ' * 600000))).Count 0
    $s2 = @{ Requests = @() }; $now = Get-Date
    Register-SallahaRequest -State $s2 -Ref 'ABCD2346' -TopicId 'vpn' -Now $now.AddMinutes(-40)
    Register-SallahaRequest -State $s2 -Ref 'ZZZZ2346' -TopicId 'mfa' -Now $now.AddMinutes(-5)
    $v0 = @(Get-SallahaRequestView -State $s2 -StatusFileRead $false -Now $now); Assert (@($v0 | Where-Object { $_.Status -eq 'notseen' }).Count -eq 0) 'without the status file nothing is called not-seen'
    $v1 = @(Get-SallahaRequestView -State $s2 -StatusFileRead $true -Now $now)
    AssertEq (@($v1 | Where-Object { $_.Ref -eq 'ABCD2346' })[0].Status) 'notseen'; AssertEq (@($v1 | Where-Object { $_.Ref -eq 'ZZZZ2346' })[0].Status) 'prepared'
    AssertEq (Update-SallahaRequestStatus -State $s2 -Statuses $l) 1
    $v2 = @(Get-SallahaRequestView -State $s2 -StatusFileRead $true -Now $now)
    $a = @($v2 | Where-Object { $_.Ref -eq 'ABCD2346' })[0]; AssertEq $a.Status 'inprogress'; AssertEq $a.SdpId '1234'
    AssertEq (Update-SallahaRequestStatus -State $s2 -Statuses $l) 0 'second merge changes nothing'
}
It 'SDP answer -> status file: tagged requests only, six fixed statuses, no subject or personal text in the output' {
    $sdp = @{ requests = @(
        @{ id = '207384000027777001'; display_id = '5001'; subject = '[SAL-T:vpn][SAL-R:ABCD2346] VPN - Cannot connect'; status = @{ name = 'Open' }; technician = $null;       last_updated_time = @{ value = '1797242400000' } },
        @{ id = '207384000027777002'; display_id = '5002'; subject = '[SAL-T:mfa][SAL-R:EFGH2346] MFA';                  status = @{ name = 'Open' }; technician = @{ name = 'Some Tech' }; last_updated_time = @{ value = '1797242400000' } },
        @{ id = '5003'; subject = '[SAL-R:JKMN2346] x';                                status = @{ name = 'On Hold' };     last_updated_time = @{ value = '1797242400000' } },
        @{ id = '5004'; subject = '[SAL-R:PQRT2346] y';                                status = @{ name = 'Resolved' };    last_updated_time = @{ value = '1797242400000' } },
        @{ id = '5005'; subject = '[SAL-R:UVWX2346] z';                                status = @{ name = 'Closed' };      last_updated_time = @{ value = '1797242400000' } },
        @{ id = '5006'; subject = '[SAL-R:YACD2346] w';                                status = @{ name = 'Canceled' };    last_updated_time = @{ value = '1797242400000' } },
        @{ id = '5007'; subject = 'normal ticket without a tag';                       status = @{ name = 'Open' };        last_updated_time = @{ value = '1797242400000' } },
        @{ id = '5008'; subject = '[SAL-R:ABCD2346] duplicate of the first';           status = @{ name = 'Closed' };      last_updated_time = @{ value = '1797242400000' } },
        @{ id = 'x1';   subject = '[SAL-R:AAAA2346] bad id';                           status = @{ name = 'Open' };        last_updated_time = @{ value = '1797242400000' } },
        @{ id = '5009'; subject = '[SAL-R:CCCC2346] very old';                         status = @{ name = 'Open' };        last_updated_time = @{ value = '1500000000000' } }
    ) } | ConvertTo-Json -Depth 6
    $now = [DateTimeOffset]::FromUnixTimeMilliseconds(1797250000000).UtcDateTime
    $out = ConvertFrom-SallahaSdpRequests -Json $sdp -Now $now
    $l = @(ConvertTo-SallahaRequestStatus -Json $out)
    AssertEq $l.Count 6
    $map = @{}; foreach ($x in $l) { $map[$x.Ref] = $x }
    AssertEq $map['ABCD2346'].Status 'received'; AssertEq $map['ABCD2346'].Id '5001'; AssertEq $map['EFGH2346'].Status 'inprogress'; AssertEq $map['JKMN2346'].Status 'onhold'
    AssertEq $map['PQRT2346'].Status 'resolved'; AssertEq $map['UVWX2346'].Status 'closed'; AssertEq $map['YACD2346'].Status 'cancelled'
    Assert ($out -notmatch 'VPN|Cannot connect|SAL-T|subject') 'the file carries no subject or topic text'
    AssertEq @(ConvertTo-SallahaRequestStatus -Json (ConvertFrom-SallahaSdpRequests -Json '' -Now $now)).Count 0
    AssertEq @(ConvertTo-SallahaRequestStatus -Json (ConvertFrom-SallahaSdpRequests -Json 'garbage' -Now $now)).Count 0
}
It 'IT tools: announcement tool follows the PCs'' rules; export tool works from a saved SDP answer' {
    if ($env:OS -ne 'Windows_NT') { $script:Skip++; Write-Host '  skip IT tools (needs Windows PowerShell)' -ForegroundColor Yellow; return }
    $ErrorActionPreference = 'Continue'   # the tools are expected to print errors for refused input
    $d = Join-Path $tmp 'ittools'; New-Item -ItemType Directory $d -Force | Out-Null
    $ann = Join-Path $root 'tools\New-Announcement.ps1'; $exp = Join-Path $root 'tools\Export-RequestStatus.ps1'
    $ps = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $null = & $ps -NoProfile -ExecutionPolicy Bypass -File $ann -Folder $d -Id mail-test -Severity outage -Title 'E-mail is down' -Message 'IT is working on it.' -Topics vpn -Hours 3 2>&1
    $f = Join-Path $d 'announcements.json'; Assert (Test-Path $f) 'announcements.json written'
    $shown = @(ConvertTo-SallahaAnnouncements -Json ([IO.File]::ReadAllText($f)))
    AssertEq $shown.Count 1; AssertEq $shown[0].Id 'mail-test'; Assert ((([datetime]$shown[0].Until) - (Get-Date)).TotalHours -le 3.1) 'until about 3 h'
    $r1 = & $ps -NoProfile -ExecutionPolicy Bypass -File $ann -Folder $d -Id bad1 -Title 'Open http://evil.example now' -Message 'x' 2>&1 | Out-String
    Assert ($r1 -match 'Refused') 'link in text refused'; AssertEq @(ConvertTo-SallahaAnnouncements -Json ([IO.File]::ReadAllText($f))).Count 1
    $r2 = & $ps -NoProfile -ExecutionPolicy Bypass -File $ann -Folder $d -Id bad2 -Title 'T' -Message 'x' -Topics 'no-such-topic' 2>&1 | Out-String
    Assert ($r2 -match 'Unknown topic') 'unknown topic refused'
    $null = & $ps -NoProfile -ExecutionPolicy Bypass -File $ann -Folder $d -Remove mail-test 2>&1
    AssertEq @(ConvertTo-SallahaAnnouncements -Json ([IO.File]::ReadAllText($f))).Count 0
    $sample = Join-Path $d 'sdp.json'
    $nowMs = [int64]([DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds())
    [IO.File]::WriteAllText($sample, (@{ requests = @(@{ id = '77'; subject = '[SAL-T:mfa][SAL-R:ABCD2346] MFA'; status = @{ name = 'In Progress' }; last_updated_time = @{ value = [string]$nowMs } }) } | ConvertTo-Json -Depth 6))
    $null = & $ps -NoProfile -ExecutionPolicy Bypass -File $exp -Folder $d -FromFile $sample 2>&1
    $l = @(ConvertTo-SallahaRequestStatus -Json ([IO.File]::ReadAllText((Join-Path $d 'request-status.json'))))
    AssertEq $l.Count 1; AssertEq $l[0].Status 'inprogress'
    $r3 = & $ps -NoProfile -ExecutionPolicy Bypass -File $exp -Folder $d -SdpUrl 'http://insecure.example' 2>&1 | Out-String
    Assert ($r3 -match 'https only') 'plain http refused'
}

# ---------------------------------------------------------------- v4.1: devices, updates, Done cards, references
Write-Host "`n[v4.1] Devices, updates, Done cards" -ForegroundColor Cyan
$cam28 = @{ Name = 'Integrated Webcam'; Class = 'Camera'; Code = 28; HardwareId = 'USB\VID_0C45&PID_6A10&REV_0010'; CompatibleIds = @('USB\Class_0E&SubClass_01') }
It 'v4.1 devices: known classes only, ignored codes dropped, reasons mapped, de-duplicated, capped' {
    $raw = @($cam28, $cam28,
             @{ Name = 'Disabled mic'; Class = 'AudioEndpoint'; Code = 22 }, @{ Name = 'Gone'; Class = 'Mouse'; Code = 45 },
             @{ Name = 'SM Bus Controller'; Class = ''; Code = 28; CompatibleIds = @('PCI\CC_0C05') },
             @{ Name = 'WAN Miniport'; Class = 'Net'; Code = 10 }, @{ Name = 'Mouse'; Class = 'Mouse'; Code = 43 }, @{ Name = 'Healthy'; Class = 'Mouse'; Code = 0 })
    $d = @(Select-SallahaProblemDevices -Devices $raw)
    AssertEq $d.Count 2; AssertEq $d[0].Reason 'nodriver'; AssertEq $d[0].Kind 'camera'; AssertEq $d[1].Reason 'stopped'; AssertEq $d[1].Kind 'mouse'
    $many = @(1..15 | ForEach-Object { @{ Name = "Cam $_"; Class = 'Camera'; Code = 28; HardwareId = "USB\VID_$_" } })
    AssertEq @(Select-SallahaProblemDevices -Devices $many).Count 10
    $bad = @(Select-SallahaProblemDevices -Devices @(@{ Name = "Cam`r`nBcc: x@evil.com"; Class = 'Camera'; Code = 28 }))
    Assert (-not ($bad[0].Name -match "[`r`n]")) 'control characters removed'
    AssertEq @(Select-SallahaProblemDevices -Devices @('text', $null, 5)).Count 0
}
It 'v4.1 devices: a device with no class yet counts only when it is a USB/Bluetooth device a user plugs in' {
    AssertEq (Get-SallahaClassFromCompatibleIds @('USB\Class_0E&SubClass_01')) 'Camera'
    AssertEq (Get-SallahaClassFromCompatibleIds @('USB\Class_03&SubClass_01')) 'HIDClass'
    AssertEq (Get-SallahaClassFromCompatibleIds @('BTHENUM\{0000111e}')) 'Bluetooth'
    AssertEq (Get-SallahaClassFromCompatibleIds @('PCI\CC_0C05')) ''
    AssertEq (Get-SallahaClassFromCompatibleIds @('USB\Class_08&SubClass_06')) 'USB'
    $u = @(Select-SallahaProblemDevices -Devices @(@{ Name = 'Unknown USB Device (Device Descriptor Request Failed)'; Class = 'USB'; Code = 43; HardwareId = 'USB\DEVICE_DESCRIPTOR_FAILURE' }))
    AssertEq $u.Count 1; AssertEq $u[0].Kind 'usb'
    $d = @(Select-SallahaProblemDevices -Devices @(@{ Name = 'USB Video Device'; Class = ''; Code = 28; CompatibleIds = @('USB\Class_0E&SubClass_01') }))
    AssertEq $d.Count 1; AssertEq $d[0].Kind 'camera'
}
It 'v4.1 devices check: Home keeps the row while it lasts; the balloon comes only when the set of devices changes' {
    Reset-Mocks; $script:MockDevices = @($cam28); $ctx = New-TestContext
    $f = @(Invoke-SallahaChecks -Context $ctx | Where-Object { $_.Check -eq 'devices' })[0]
    Assert $f.Problem; Assert $f.Notify; AssertEq $f.Detail 'Integrated Webcam'; AssertEq $f.Data['Kind'] 'camera'; AssertEq $f.Playbook 'devices.report'
    $ctx.State['DevicesNotifiedSig'] = $f.Data['Sig']   # what the worker does once the balloon is queued
    $f2 = @(Invoke-SallahaChecks -Context $ctx | Where-Object { $_.Check -eq 'devices' })[0]
    Assert $f2.Problem 'still listed on Home'; Assert (-not $f2.Notify) 'no second balloon for the same device'
    $script:MockDevices = @($cam28, @{ Name = 'USB Mouse'; Class = 'Mouse'; Code = 43; HardwareId = 'HID\VID_1' })
    Assert (@(Invoke-SallahaChecks -Context $ctx | Where-Object { $_.Check -eq 'devices' })[0].Notify) 'new device -> balloon again'
    $ctx.State['DevicesNotifiedSig'] = (Get-SallahaDeviceSignature -Devices @(Select-SallahaProblemDevices -Devices @($script:MockDevices)))
    $script:MockDevices = @($cam28)
    Assert (-not (@(Invoke-SallahaChecks -Context $ctx | Where-Object { $_.Check -eq 'devices' })[0].Notify)) 'one device fixed, the other already known -> no balloon'
    $script:MockDevices = @(); $f3 = @(Invoke-SallahaChecks -Context $ctx | Where-Object { $_.Check -eq 'devices' })[0]
    Assert (-not $f3.Problem); AssertEq ([string]$ctx.State['DevicesNotifiedSig']) ''
}
It 'v4.1 devices check: a platform error never breaks the checks cycle' {
    Reset-Mocks; $ctx = New-TestContext; $ctx.Platform.GetProblemDevices = { throw 'WMI timeout' }
    $f = @(Invoke-SallahaChecks -Context $ctx | Where-Object { $_.Check -eq 'devices' })[0]
    Assert (-not $f.Problem); Assert ($f.Detail -like 'check error*'); AssertEq $f.Data['Count'] 0 'the worker log line can read it'
}
It 'v4.1 restart check: pending updates -> one reminder a day, and it replaces the uptime reminder' {
    Reset-Mocks; $script:MockUptime = 30; $script:MockRestart = @{ Pending = $true; Reasons = @('windows-update'); Unknown = $false }
    $ctx = New-TestContext
    $f = @(Invoke-SallahaChecks -Context $ctx)
    $r = @($f | Where-Object { $_.Check -eq 'restart' })[0]
    Assert $r.Problem; Assert $r.Notify; AssertEq $r.Playbook 'updates.check'; AssertEq $r.Detail 'windows-update'
    Assert (-not (@($f | Where-Object { $_.Check -eq 'uptime' })[0].Problem)) 'uptime reminder suppressed'
    $ctx.State['RestartNotifiedOn'] = (Get-Date).ToString('yyyy-MM-dd', [Globalization.CultureInfo]::InvariantCulture)
    $r2 = @(Invoke-SallahaChecks -Context $ctx | Where-Object { $_.Check -eq 'restart' })[0]
    Assert $r2.Problem; Assert (-not $r2.Notify)
    $script:MockRestart = @{ Pending = $false; Reasons = @(); Unknown = $false }
    Assert (@(Invoke-SallahaChecks -Context $ctx | Where-Object { $_.Check -eq 'uptime' })[0].Problem) 'no pending restart -> uptime reminder back'
}
It 'v4.1 devices.report: read-only, asks nothing, NeedsIT with the device details; no device -> Healthy' {
    Assert (-not $playbooks['devices.report'].SilentSafe) 'shown to the user, never run silently'
    Reset-Mocks; $script:MockDevices = @($cam28, @{ Name = 'USB Mouse'; Class = 'Mouse'; Code = 10; HardwareId = 'HID\VID_1' })
    $r = Invoke-SallahaPlaybook -Playbook $playbooks['devices.report'] -Context (New-TestContext) -ConsentProvider { throw 'must not ask' } -Interactive
    AssertEq $r.State 'NeedsIT'; Assert $r.Escalate; AssertEq $r.Diagnosis.Data['Count'] 2; Assert $r.Diagnosis.Data.Replug
    Assert (-not ((@($r.History | ForEach-Object { [string]$_.detail }) -join ' ') -match 'Webcam')) 'device names stay out of the log/history detail'
    Assert ((@($r.Diagnosis.Findings) -join ' ') -match 'Integrated Webcam \(Camera\): nodriver \[code 28, USB\\VID_0C45')
    Reset-Mocks
    AssertEq (Invoke-SallahaPlaybook -Playbook $playbooks['devices.report'] -Context (New-TestContext) -ConsentProvider $null -Interactive).State 'Healthy'
}
It 'v4.1 updates.check: read-only report of restart and Office, never fixes anything' {
    Assert (-not $playbooks['updates.check'].SilentSafe)
    Reset-Mocks; $script:MockRestart = @{ Pending = $true; Reasons = @('servicing'); Unknown = $false }; $script:MockUptime = 3
    $script:MockOffice = @{ Present = $true; Client = 'C:\x\OfficeC2RClient.exe'; Version = '16.0.1'; Managed = $true }
    $r = Invoke-SallahaPlaybook -Playbook $playbooks['updates.check'] -Context (New-TestContext) -ConsentProvider { throw 'must not ask' } -Interactive
    AssertEq $r.State 'Healthy'; Assert $r.Diagnosis.Data.RestartPending; Assert $r.Diagnosis.Data.OfficeC2R; Assert $r.Diagnosis.Data.OfficeManaged
    $t = (@($r.Diagnosis.Findings) -join ' | ')
    Assert ($t -match 'Restart needed'); Assert ($t -match '3 days'); Assert ($t -match 'managed by IT')
    AssertEq $script:MockStarted.Count 0 'nothing was started'
}
It 'v4.1 health: a pending restart costs the same as an overdue one' {
    $h = Get-SallahaHealthScore -Findings @(@{ Check = 'restart'; Problem = $true })
    AssertEq $h.Score 85; AssertEq $h.Items[0].Key 'health.item.restart'
}
It 'v4.1 launch targets: only Windows Update settings and the Office updater, exact names' {
    Assert (Test-SallahaLaunchTarget 'windowsupdate'); Assert (Test-SallahaLaunchTarget 'officeupdate')
    foreach ($b in @('', $null, 'WindowsUpdate', 'cmd.exe', 'ms-settings:windowsupdate', 'officeupdate; calc')) { Assert (-not (Test-SallahaLaunchTarget $b)) "rejected: $b" }
}
It 'v4.1 fix tickets carry a SAL-R reference (subject + body); a bad or missing reference changes nothing' {
    $res = @{ PlaybookId = 'outlook.restart'; RunId = 'r9'; State = 'NeedsIT'; History = @(); Diagnosis = @{ Findings = @('x') } }
    $cfg = (New-TestContext).Config
    $m = New-SallahaEmail -Kind Ticket -Result $res -Config $cfg -Computer 'PC1' -User 'u1' -Ref 'K7XM4PTQ'
    Assert ($m.Subject -match '\[SAL-R:K7XM4PTQ\]$'); Assert ($m.Body -match 'Reference: SAL-R:K7XM4PTQ'); Assert ($m.AttachmentText -match 'SAL-R:K7XM4PTQ')
    Assert ((ConvertFrom-SallahaSdpRequests -Json (@{ requests = @(@{ subject = $m.Subject; display_id = '123'; status = @{ name = 'Open' } }) } | ConvertTo-Json -Depth 5)) -match 'K7XM4PTQ') 'the IT-side exporter finds it'
    $plain = New-SallahaEmail -Kind Ticket -Result $res -Config $cfg -Computer 'PC1' -User 'u1'
    Assert (-not ($plain.Subject -match 'SAL-R')); Assert (-not ($plain.Body -match 'Reference'))
    Assert (-not ((New-SallahaEmail -Kind Ticket -Result $res -Config $cfg -Ref 'bad ref]').Subject -match 'SAL-R'))
    Assert (-not ((New-SallahaEmail -Kind AutoFixed -Result $res -Config $cfg -Ref 'K7XM4PTQ').Subject -match 'SAL-R')) 'auto-fixed mails are not requests'
}
It 'v4.1 typed problems reach the new checks without stealing other intents' {
    $v41 = Read-SallahaJson -Path (Join-Path $PSScriptRoot 'fixtures\intent_v41.json')
    foreach ($c in $v41) {
        $m = Find-SallahaIntent -Text ([string]$c.text) -Vocab $vocab
        AssertEq $m.Intent ([string]$c.expect) ([string]$c.text)
    }
}
It 'v4.1 new strings exist in English and Arabic, and the new fixes are on by default' {
    $en = Read-SallahaJson -Path (Join-Path $root 'app\config\strings.en.json'); $ar = Read-SallahaJson -Path (Join-Path $root 'app\config\strings.ar-EG.json')
    foreach ($k in @('pb.devices.report','pb.devices.report.sub','pb.updates.check','pb.updates.check.sub','fix.group.devices','notify.devices','notify.restartpending',
                     'devices.row','devices.found','devices.replug','devices.none','updates.restart','updates.none','card.title.devices','card.title.devices.ok',
                     'card.title.updates.restart','card.title.updates.ok','result.Fixed.named','card.title.done.sent','card.title.almost.portal','card.title.ready.send',
                     'request.ref.detail','btn.windowsupdate','btn.officeupdate','card.title.launch.windowsupdate','card.title.launch.officeupdate',
                     'launch.windowsupdate.done','launch.officeupdate.done','card.title.launch.fail','launch.fail','launch.blocked','act.devices','act.updates',
                     'need.devices','need.restart','diag.devices','diag.updates')) { Assert ($en.ContainsKey($k) -and $ar.ContainsKey($k)) $k }
    foreach ($k in @('camera','mouse','keyboard','audio','bluetooth','network','printer','display','device')) { Assert ($en.ContainsKey("device.kind.$k") -and $ar.ContainsKey("device.kind.$k")) $k }
    AssertEq ($en['notify.devices'] -f 'camera', 'Integrated Webcam') 'Your camera (Integrated Webcam) has a driver problem. Click to see what to do.'
    $d = Get-SallahaDefaultConfig
    foreach ($x in @('devices.report','updates.check')) { Assert (@($d.EnabledFixes) -contains $x) $x }
    foreach ($x in @('devices','restart')) { Assert (@($d.EnabledChecks) -contains $x) $x }
    $shipped = Import-SallahaConfig -Path (Join-Path $root 'app\config\sallaha.config.json')
    Assert $shipped.Valid; AssertEq ([int]$shipped.Config.ConfigVersion) 4; Assert (@($shipped.Config.EnabledChecks) -contains 'devices')
}

It 'v4.1 counted words agree with the number (Arabic: 1 one, 2 dual, 3-10 plural, 11+ singular); decimals and English untouched' {
    $spec = 'day|days|two days|one day;file|files|two files|one file'
    AssertEq (Convert-SallahaCounts -Text 'since 4 day' -Spec $spec) 'since 4 days'
    AssertEq (Convert-SallahaCounts -Text 'since 2 day' -Spec $spec) 'since two days'
    AssertEq (Convert-SallahaCounts -Text 'since 1 day' -Spec $spec) 'since one day'
    AssertEq (Convert-SallahaCounts -Text 'last 30 days, 12 file' -Spec $spec) 'last 30 day, 12 file'
    AssertEq (Convert-SallahaCounts -Text 'up 4.6 day, 10 file' -Spec $spec) 'up 4.6 day, 10 files'
    AssertEq (Convert-SallahaCounts -Text 'no count here' -Spec $spec) 'no count here'
    AssertEq (Convert-SallahaCounts -Text 'since 4 day' -Spec '') 'since 4 day'
    $en = Read-SallahaJson -Path (Join-Path $root 'app\config\strings.en.json'); $ar = Read-SallahaJson -Path (Join-Path $root 'app\config\strings.ar-EG.json')
    Assert ($ar.ContainsKey('_count.forms') -and $en.ContainsKey('_count.forms'))
    $day = @(([string]$ar['_count.forms'] -split ';')[0] -split '\|')
    AssertEq $day.Count 4
    $four = Get-SallahaString -Strings $ar -Fallback $en -Key 'ago.days' -FormatArgs @(4)
    Assert ($four -match ('4 ' + [regex]::Escape($day[1]) + '$')) "4 days: $four"
    $two = Get-SallahaString -Strings $ar -Fallback $en -Key 'ago.days' -FormatArgs @(2)
    Assert ($two -match ([regex]::Escape($day[2]) + '$') -and $two -notmatch '2') "2 days: $two"
    $thirty = Get-SallahaString -Strings $ar -Fallback $en -Key 'ago.days' -FormatArgs @(30)
    Assert ($thirty -match ('30 ' + [regex]::Escape($day[0]) + '$')) "30 days: $thirty"
    AssertEq (Get-SallahaString -Strings $en -Fallback $en -Key 'ago.days' -FormatArgs @(4)) ($en['ago.days'] -f 4)
    foreach ($k in @('stat.health.tip','stat.health.full')) { Assert ($en.ContainsKey($k) -and $ar.ContainsKey($k)) $k }
}

# ----------------------------------------------------------- summary
Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
if ($env:OS -eq 'Windows_NT' -and -not @(Get-ChildItem -LiteralPath $base -Force -ErrorAction SilentlyContinue).Count) { Remove-Item -LiteralPath $base -Force -ErrorAction SilentlyContinue }   # never prompts


Write-Host ("`nRESULT: {0} passed, {1} failed, {2} skipped" -f $script:Pass, $script:Fail, $script:Skip) -ForegroundColor $(if ($script:Fail) { 'Red' } else { 'Green' })
Write-Host ("Intent accuracy: main {0}/{1}, blind {2}/{3}" -f $acc.intent_cases.Ok, $acc.intent_cases.Total, $acc.intent_blind.Ok, $acc.intent_blind.Total)
Write-Host ("Smart ticket routing: main {0}/{1}, blind {2}/{3}" -f $tacc.ticket_cases.Ok, $tacc.ticket_cases.Total, $tacc.ticket_blind.Ok, $tacc.ticket_blind.Total)
if ($script:Fail) { $script:Failures | ForEach-Object { Write-Host " - $_" }; exit 1 }
exit 0
