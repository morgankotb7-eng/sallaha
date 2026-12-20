# Sallaha.Ops.psm1 - v4 operations logic (pure, no direct Windows UI calls). PowerShell 5.1 and 7 compatible.
# ASCII only. Every number this module reports is counted from records; the only assumption (minutes of IT time per
# avoided ticket) is an explicit, editable input and is always shown next to the result.
Set-StrictMode -Version 2.0

$script:Inv = [Globalization.CultureInfo]::InvariantCulture
$script:Genesis = ('0' * 64)

# ================================================================ helpers
function Get-SallahaSha256Hex {
    param([AllowEmptyString()][string]$Text)
    $sha = [System.Security.Cryptography.SHA256]::Create()
    try { $b = $sha.ComputeHash([System.Text.Encoding]::UTF8.GetBytes($Text)) } finally { $sha.Dispose() }
    return (-join ($b | ForEach-Object { $_.ToString('x2') }))
}

function Get-SallahaFileSha256 {
    param([Parameter(Mandatory)][string]$Path)
    $sha = [System.Security.Cryptography.SHA256]::Create(); $fs = [System.IO.File]::OpenRead($Path)
    try { $b = $sha.ComputeHash($fs) } finally { $fs.Dispose(); $sha.Dispose() }
    return (-join ($b | ForEach-Object { $_.ToString('x2') }))
}

function Compare-SallahaVersion {
    # -1 / 0 / 1 ; anything that is not a.b.c compares as 0.0.0
    param([string]$A, [string]$B)
    $pa = @(0, 0, 0); $pb = @(0, 0, 0)
    if ($A -match '^(\d+)\.(\d+)\.(\d+)$') { $pa = @([int]$Matches[1], [int]$Matches[2], [int]$Matches[3]) }
    if ($B -match '^(\d+)\.(\d+)\.(\d+)$') { $pb = @([int]$Matches[1], [int]$Matches[2], [int]$Matches[3]) }
    for ($i = 0; $i -lt 3; $i++) { if ($pa[$i] -lt $pb[$i]) { return -1 }; if ($pa[$i] -gt $pb[$i]) { return 1 } }
    return 0
}

function Test-SallahaSharePath {
    # central paths: UNC (\\server\share\...) in production; an absolute local folder is accepted only with -AllowLocal (tests, pilot)
    param([string]$Path, [switch]$AllowLocal)
    if (-not $Path) { return $false }
    if ($Path -match '^\\\\[A-Za-z0-9.-]+\\[^\\/:*?"<>|]+(\\[^\\/:*?"<>|]+)*\\?$') { return $true }
    if ($AllowLocal -and $Path -match '^[A-Za-z]:\\' -and $Path -notmatch '\.\.') { return $true }
    if ($AllowLocal -and $Path.StartsWith('/') -and $Path -notmatch '\.\.') { return $true }   # Linux test runs
    return $false
}

# ================================================================ tamper-evident log (hash chain)
# Each line: <sha256 of body> TAB <body json>. The body carries the previous line's hash, so editing, deleting or
# reordering any line breaks every hash after it. Test-SallahaAuditChain says where.
function Get-SallahaAuditTail {
    param([string]$Path)
    if (-not (Test-Path -LiteralPath $Path)) { return @{ Seq = 0; Hash = $script:Genesis } }
    $last = $null
    foreach ($l in [System.IO.File]::ReadAllLines($Path)) { if ($l.Trim()) { $last = $l } }
    if (-not $last) { return @{ Seq = 0; Hash = $script:Genesis } }
    $tab = $last.IndexOf("`t"); if ($tab -lt 64) { return @{ Seq = 0; Hash = $script:Genesis; Broken = $true } }
    $seq = 0; try { $seq = [int](ConvertFrom-Json $last.Substring($tab + 1)).seq } catch { }
    return @{ Seq = $seq; Hash = $last.Substring(0, $tab) }
}

function Add-SallahaAuditRecord {
    param([Parameter(Mandatory)][string]$Path, [Parameter(Mandatory)][string]$EventName, [hashtable]$Data = @{}, [datetime]$Now = (Get-Date))
    try {
        $dir = Split-Path -Parent $Path
        if ($dir -and -not (Test-Path -LiteralPath $dir)) { [void](New-Item -ItemType Directory -Path $dir -Force) }
        $tail = Get-SallahaAuditTail -Path $Path
        $body = [ordered]@{ seq = ([int]$tail.Seq + 1); ts = $Now.ToString('o'); event = $EventName; host = [string]$env:COMPUTERNAME; user = [string]$env:USERNAME; data = $Data; prev = [string]$tail.Hash }
        $json = ($body | ConvertTo-Json -Compress -Depth 6)
        $line = (Get-SallahaSha256Hex $json) + "`t" + $json + "`n"
        [System.IO.File]::AppendAllText($Path, $line, (New-Object System.Text.UTF8Encoding($false)))
        return $true
    } catch { return $false }
}

function Test-SallahaAuditChain {
    param([Parameter(Mandatory)][string]$Path)
    if (-not (Test-Path -LiteralPath $Path)) { return @{ Ok = $true; Count = 0; BrokenAt = 0; Reason = 'no log yet' } }
    $prev = $script:Genesis; $n = 0; $lineNo = 0
    foreach ($l in [System.IO.File]::ReadAllLines($Path)) {
        $lineNo++
        if (-not $l.Trim()) { continue }
        $tab = $l.IndexOf("`t")
        if ($tab -ne 64) { return @{ Ok = $false; Count = $n; BrokenAt = $lineNo; Reason = 'line has no hash' } }
        $h = $l.Substring(0, 64); $json = $l.Substring(65)
        if ((Get-SallahaSha256Hex $json) -ne $h) { return @{ Ok = $false; Count = $n; BrokenAt = $lineNo; Reason = 'line was changed' } }
        $b = $null; try { $b = ConvertFrom-Json $json } catch { return @{ Ok = $false; Count = $n; BrokenAt = $lineNo; Reason = 'line is not JSON' } }
        if ([string]$b.prev -ne $prev) { return @{ Ok = $false; Count = $n; BrokenAt = $lineNo; Reason = 'a line before this one was removed, added or moved' } }
        if ([int]$b.seq -ne ($n + 1)) { return @{ Ok = $false; Count = $n; BrokenAt = $lineNo; Reason = 'sequence gap' } }
        $prev = $h; $n++
    }
    return @{ Ok = $true; Count = $n; BrokenAt = 0; Reason = '' }
}

# ================================================================ health score (0-100, every point explained)
function Get-SallahaHealthScore {
    <# Findings: proactive check results @{ Check; Problem; Detail }. PasswordDays: days until the Windows password
       expires (or $null). FailedFixes: fixes that did not work in the last 7 days. Deductions are fixed and shown. #>
    param([object[]]$Findings = @(), $PasswordDays = $null, [int]$FailedFixes = 0, [int]$UptimeDays = -1)
    $weights = [ordered]@{ disk = 25; network = 20; uptime = 15; restart = 15; onedrive = 10; apps = 10; printer = 5 }
    $items = New-Object System.Collections.ArrayList
    $seen = @{}
    foreach ($f in @($Findings)) {
        if (-not $f -or -not $f.Problem) { continue }
        $c = [string]$f.Check
        if ($seen.ContainsKey($c) -or -not $weights.Contains($c)) { continue }
        $seen[$c] = $true
        [void]$items.Add(@{ Key = ('health.item.' + $c); Points = [int]$weights[$c] })
    }
    if ($null -ne $PasswordDays -and [string]$PasswordDays -ne '') {
        $d = [double]$PasswordDays; $p = 0
        if ($d -le 0) { $p = 15 } elseif ($d -le 3) { $p = 10 } elseif ($d -le 7) { $p = 5 }
        if ($p) { [void]$items.Add(@{ Key = 'health.item.password'; Points = $p }) }
    }
    if ($FailedFixes -gt 0) { [void]$items.Add(@{ Key = 'health.item.failed'; Points = [math]::Min(15, 5 * $FailedFixes) }) }
    $score = 100; foreach ($i in $items) { $score -= [int]$i.Points }
    if ($score -lt 0) { $score = 0 }
    $grade = 'good'; if ($score -lt 80) { $grade = 'fair' }; if ($score -lt 60) { $grade = 'poor' }
    return @{ Score = $score; Grade = $grade; Items = @($items.ToArray()) }
}

# ================================================================ staged rollout (rings) + kill switch
# rollout.json (on the IT share): { "killAll": false, "killFixes": ["sap.cache"],
#   "rings": [ {"name":"pilot","hosts":["PC-001"]}, {"name":"early","percent":10}, {"name":"broad","percent":100} ],
#   "targets": { "pilot": "4.0.0", "early": "3.3.0", "broad": "3.3.0" } }
# percent is cumulative: a PC whose stable bucket (0-99, from its name) is below the ring's percent belongs to it.
function Get-SallahaHostBucket {
    param([Parameter(Mandatory)][string]$HostName)
    $h = Get-SallahaSha256Hex ($HostName.ToUpperInvariant())
    return ([Convert]::ToInt32($h.Substring(0, 6), 16) % 100)
}

function ConvertTo-SallahaRollout {
    param([AllowNull()][string]$Json)
    $r = @{ Valid = $false; KillAll = $false; KillFixes = @(); Rings = @(); Targets = @{}; Errors = @() }
    if ([string]::IsNullOrWhiteSpace($Json) -or $Json.Length -gt 65536) { $r.Errors = @('empty or too large'); return $r }
    try { $raw = ConvertTo-SallahaHashtable (ConvertFrom-Json $Json) } catch { $r.Errors = @('not JSON'); return $r }
    if (-not ($raw -is [hashtable])) { $r.Errors = @('not an object'); return $r }
    $r.KillAll = [bool]$raw['killAll']
    $r.KillFixes = @(@($raw['killFixes']) | Where-Object { $_ -is [string] -and $_ -match '^[a-z0-9.-]{1,40}$' })
    $rings = New-Object System.Collections.ArrayList; $errs = @()
    foreach ($g in @($raw['rings'])) {
        if (-not ($g -is [hashtable])) { continue }
        $n = [string]$g['name']; if ($n -notmatch '^[a-z0-9-]{1,20}$') { $errs += "bad ring name '$n'"; continue }
        $hosts = @(@($g['hosts']) | Where-Object { $_ -is [string] -and $_ -match '^[A-Za-z0-9._-]{1,63}$' } | ForEach-Object { $_.ToUpperInvariant() })
        $pct = -1; if ($g.ContainsKey('percent')) { $pct = [int]$g['percent']; if ($pct -lt 0 -or $pct -gt 100) { $errs += "ring $n percent out of range"; continue } }
        [void]$rings.Add(@{ Name = $n; Hosts = $hosts; Percent = $pct })
    }
    $r.Rings = @($rings.ToArray())
    $t = $raw['targets']; if ($t -is [hashtable]) { foreach ($k in $t.Keys) { if ([string]$t[$k] -match '^\d+\.\d+\.\d+$') { $r.Targets[[string]$k] = [string]$t[$k] } } }
    $r.Errors = $errs; $r.Valid = ($errs.Count -eq 0)
    return $r
}

function Get-SallahaRolloutDecision {
    param([Parameter(Mandatory)][hashtable]$Rollout, [Parameter(Mandatory)][string]$HostName)
    $hn = $HostName.ToUpperInvariant(); $ring = ''
    foreach ($g in @($Rollout.Rings)) { if (@($g.Hosts) -contains $hn) { $ring = $g.Name; break } }
    if (-not $ring) {
        $b = Get-SallahaHostBucket $hn
        foreach ($g in @($Rollout.Rings)) { if ($g.Percent -ge 0 -and $b -lt $g.Percent) { $ring = $g.Name; break } }
    }
    $target = ''; if ($ring -and $Rollout.Targets.ContainsKey($ring)) { $target = [string]$Rollout.Targets[$ring] }
    return @{ Ring = $ring; TargetVersion = $target; KillAll = [bool]$Rollout.KillAll; KillFixes = @($Rollout.KillFixes) }
}

# ================================================================ update from a share, with rollback
# <UpdateRoot>\<version>\  holds a full app folder plus manifest.json { "version": "4.0.1", "files": [ {"path":"src\\x.psm1","sha256":"..."} ] }
function Test-SallahaUpdatePackage {
    param([Parameter(Mandatory)][string]$Dir, [string]$ExpectVersion = '')
    $mf = Join-Path $Dir 'manifest.json'
    if (-not (Test-Path -LiteralPath $mf)) { return @{ Ok = $false; Reason = 'no manifest.json' } }
    try { $m = Read-SallahaJson -Path $mf } catch { return @{ Ok = $false; Reason = 'manifest is not JSON' } }
    $ver = [string]$m['version']
    if ($ver -notmatch '^\d+\.\d+\.\d+$') { return @{ Ok = $false; Reason = 'manifest has no version' } }
    if ($ExpectVersion -and $ver -ne $ExpectVersion) { return @{ Ok = $false; Reason = "manifest is $ver, folder says $ExpectVersion" } }
    $listed = @{}
    foreach ($f in @($m['files'])) {
        if (-not ($f -is [hashtable])) { return @{ Ok = $false; Reason = 'bad file entry' } }
        $p = [string]$f['path']
        if (-not $p -or $p -match '\.\.' -or $p -match '^[\\/]' -or $p -match ':') { return @{ Ok = $false; Reason = "unsafe path '$p'" } }
        if ($p -match '^config[\\/]sallaha\.config\.json$') { return @{ Ok = $false; Reason = 'package must not carry the local config' } }
        $full = Join-Path $Dir $p
        if (-not (Test-Path -LiteralPath $full)) { return @{ Ok = $false; Reason = "missing $p" } }
        if ((Get-SallahaFileSha256 $full) -ne ([string]$f['sha256']).ToLowerInvariant()) { return @{ Ok = $false; Reason = "hash mismatch $p" } }
        $listed[($p -replace '/', '\').ToLowerInvariant()] = $true
    }
    if ($listed.Count -eq 0) { return @{ Ok = $false; Reason = 'manifest lists no files' } }
    foreach ($x in @(Get-ChildItem -LiteralPath $Dir -Recurse -File -Force)) {
        $rel = $x.FullName.Substring($Dir.TrimEnd('\', '/').Length + 1) -replace '/', '\'
        if ($rel -ieq 'manifest.json') { continue }
        if (-not $listed.ContainsKey($rel.ToLowerInvariant())) { return @{ Ok = $false; Reason = "file not in manifest: $rel" } }
    }
    return @{ Ok = $true; Reason = ''; Version = $ver; Count = $listed.Count }
}

function New-SallahaUpdateManifest {
    # IT runs this on the package folder before publishing it (tools\Publish-SallahaUpdate.ps1)
    param([Parameter(Mandatory)][string]$Dir, [Parameter(Mandatory)][string]$Version)
    $files = New-Object System.Collections.ArrayList
    foreach ($x in @(Get-ChildItem -LiteralPath $Dir -Recurse -File -Force | Sort-Object FullName)) {
        $rel = $x.FullName.Substring($Dir.TrimEnd('\', '/').Length + 1) -replace '/', '\'
        if ($rel -ieq 'manifest.json' -or $rel -ieq 'config\sallaha.config.json') { continue }
        [void]$files.Add([ordered]@{ path = $rel; sha256 = (Get-SallahaFileSha256 $x.FullName) })
    }
    $m = [ordered]@{ version = $Version; created = (Get-Date).ToString('o'); files = @($files.ToArray()) }
    Write-SallahaTextFile -Path (Join-Path $Dir 'manifest.json') -Text ($m | ConvertTo-Json -Depth 5)
    return $files.Count
}

function Get-SallahaUpdatePlan {
    # what to do: none | update | rollback (the ring's target is older than what runs: IT rolled the ring back)
    param([Parameter(Mandatory)][string]$Current, [string]$Target = '', [string]$UpdateRoot = '', [switch]$AllowLocal)
    if (-not $Target -or -not $UpdateRoot) { return @{ Action = 'none'; Reason = 'no target' } }
    if (-not (Test-SallahaSharePath $UpdateRoot -AllowLocal:$AllowLocal)) { return @{ Action = 'none'; Reason = 'update path not allowed' } }
    $c = Compare-SallahaVersion $Current $Target
    if ($c -eq 0) { return @{ Action = 'none'; Reason = 'up to date' } }
    $src = Join-Path $UpdateRoot $Target
    $act = 'update'; if ($c -gt 0) { $act = 'rollback' }
    return @{ Action = $act; Version = $Target; Source = $src; Reason = '' }
}

function Test-SallahaUpdateBlocked {
    # a version the updater had to roll back (it never reported ready) is not tried again on this PC until IT
    # publishes another version for the ring; without this the previous version would reinstall it at every check
    param([Parameter(Mandatory)][string]$Path, [Parameter(Mandatory)][string]$Version)
    if (-not (Test-Path -LiteralPath $Path)) { return $false }
    try { return ([string](Read-SallahaJson -Path $Path).version -eq $Version) } catch { return $false }
}

# ================================================================ central team roster
# roster.json on the IT share: { "version": 1, "teams": [ {"Id":"sap-sales","Name":{"en":"SAP Sales","ar":"..."},"Members":["a@x.com"]} ],
#   "itStaff": ["windows-username"] }   (itStaff see the IT console page)
function ConvertTo-SallahaRoster {
    param([AllowNull()][string]$Json)
    $r = @{ Valid = $false; Version = 0; Teams = @(); ItStaff = @(); Errors = @() }
    if ([string]::IsNullOrWhiteSpace($Json) -or $Json.Length -gt 262144) { $r.Errors = @('empty or too large'); return $r }
    try { $raw = ConvertTo-SallahaHashtable (ConvertFrom-Json $Json) } catch { $r.Errors = @('not JSON'); return $r }
    if (-not ($raw -is [hashtable])) { $r.Errors = @('not an object'); return $r }
    $r.Version = [int]$raw['version']
    $teams = @(Get-SallahaTicketTeams -Config @{ TicketTeams = @($raw['teams']) })
    $given = @(@($raw['teams']) | Where-Object { $_ -is [hashtable] }).Count
    if ($teams.Count -lt $given) { $r.Errors += ('{0} team(s) skipped: bad id or e-mail' -f ($given - $teams.Count)) }
    $ids = @{}; foreach ($t in $teams) { if ($ids.ContainsKey($t.Id)) { $r.Errors += "duplicate team $($t.Id)" }; $ids[$t.Id] = $true }
    $r.Teams = $teams
    $r.ItStaff = @(@($raw['itStaff']) | Where-Object { $_ -is [string] -and $_ -match '^[A-Za-z0-9._-]{1,64}$' } | ForEach-Object { $_.ToLowerInvariant() })
    $r.Valid = ($teams.Count -gt 0 -and @($r.Errors | Where-Object { $_ -like 'duplicate*' }).Count -eq 0)
    return $r
}

function Resolve-SallahaTeams {
    # central roster wins; a cached copy is used when the share is offline; the local config is the last fallback
    param([Parameter(Mandatory)][hashtable]$Config, [string]$RosterText = '', [string]$CachePath = '')
    if ($RosterText) {
        $ro = ConvertTo-SallahaRoster -Json $RosterText
        if ($ro.Valid) { if ($CachePath) { try { Write-SallahaTextFile -Path $CachePath -Text $RosterText } catch { } }; return @{ Source = 'central'; Teams = $ro.Teams; ItStaff = $ro.ItStaff } }
    }
    if ($CachePath -and (Test-Path -LiteralPath $CachePath)) {
        $ro = ConvertTo-SallahaRoster -Json ([System.IO.File]::ReadAllText($CachePath, [System.Text.Encoding]::UTF8))
        if ($ro.Valid) { return @{ Source = 'cache'; Teams = $ro.Teams; ItStaff = $ro.ItStaff } }
    }
    return @{ Source = 'local'; Teams = @(Get-SallahaTicketTeams -Config $Config); ItStaff = @() }
}

# ================================================================ offline queue (requests saved while the network is down)
function Read-SallahaQueue {
    param([string]$Path)
    if (-not $Path -or -not (Test-Path -LiteralPath $Path)) { return @() }
    try { $q = Read-SallahaJson -Path $Path; return @(@($q['items']) | Where-Object { $_ -is [hashtable] }) } catch { return @() }
}

function Save-SallahaQueue {
    param([string]$Path, [object[]]$Items = @())
    Write-SallahaTextFile -Path $Path -Text ((@{ items = @($Items | Select-Object -Last 50) }) | ConvertTo-Json -Depth 6)
}

function Add-SallahaQueuedRequest {
    # stores what the user typed (on this PC only, in their own profile) so nothing is lost; it is offered again later
    param([Parameter(Mandatory)][string]$Path, [Parameter(Mandatory)][hashtable]$Request, [datetime]$Now = (Get-Date))
    $items = @(Read-SallahaQueue -Path $Path)
    $id = 'q' + $Now.ToString('yyyyMMddHHmmss', $script:Inv) + ([guid]::NewGuid().ToString('N').Substring(0, 4))
    $Request.Id = $id; $Request.SavedAt = $Now.ToString('o')
    Save-SallahaQueue -Path $Path -Items (@($items) + @($Request))
    return $id
}

function Remove-SallahaQueuedRequest {
    param([Parameter(Mandatory)][string]$Path, [Parameter(Mandatory)][string]$Id)
    $items = @(Read-SallahaQueue -Path $Path | Where-Object { [string]$_['Id'] -ne $Id })
    Save-SallahaQueue -Path $Path -Items $items
    return $items.Count
}

# ================================================================ follow-up 24 h after a fix, scheduled fixes
function Add-SallahaFollowUp {
    param([Parameter(Mandatory)][hashtable]$State, [Parameter(Mandatory)][string]$PlaybookId, [string]$RunId = '', [double]$Hours = 24, [datetime]$Now = (Get-Date))
    if (-not $State.ContainsKey('FollowUps') -or $null -eq $State.FollowUps) { $State.FollowUps = @() }
    $keep = @(@($State.FollowUps) | Where-Object { $_ -and [string]$_.playbook -ne $PlaybookId })   # one open follow-up per fix type
    $State.FollowUps = @($keep) + @(@{ playbook = $PlaybookId; runId = $RunId; due = $Now.AddHours($Hours).ToString('o') })
}

function Get-SallahaDueFollowUps {
    # returns due follow-ups and removes them from the state (asked once); older than 3 days are dropped silently
    param([Parameter(Mandatory)][hashtable]$State, [datetime]$Now = (Get-Date))
    if (-not $State.ContainsKey('FollowUps') -or $null -eq $State.FollowUps) { $State.FollowUps = @(); return @() }
    $due = @(); $keep = @()
    foreach ($f in @($State.FollowUps)) {
        if (-not $f) { continue }
        $t = $null; try { $t = ConvertTo-SallahaDate $f.due } catch { continue }
        if ($t -le $Now) { if (($Now - $t).TotalDays -le 3) { $due += $f } } else { $keep += $f }
    }
    $State.FollowUps = @($keep)
    return @($due)
}

function Get-SallahaScheduleSlots {
    # the choices offered in "Fix it later": in 1 hour, 1 PM, 5 PM (today, when still ahead), tomorrow 9 AM
    param([datetime]$Now = (Get-Date))
    $slots = New-Object System.Collections.ArrayList
    [void]$slots.Add(@{ Key = 'schedule.in1h'; At = $Now.AddHours(1) })
    foreach ($h in @(13, 17)) { $t = $Now.Date.AddHours($h); if ($t -gt $Now.AddMinutes(30)) { [void]$slots.Add(@{ Key = ('schedule.today' + $h); At = $t }) } }
    [void]$slots.Add(@{ Key = 'schedule.tomorrow9'; At = $Now.Date.AddDays(1).AddHours(9) })
    return @($slots.ToArray())
}

function Read-SallahaSchedule {
    param([string]$Path)
    if (-not $Path -or -not (Test-Path -LiteralPath $Path)) { return @() }
    try { return @(@((Read-SallahaJson -Path $Path)['items']) | Where-Object { $_ -is [hashtable] -and $_['playbook'] -and $_['at'] }) } catch { return @() }
}

function Add-SallahaScheduledFix {
    param([Parameter(Mandatory)][string]$Path, [Parameter(Mandatory)][string]$PlaybookId, [Parameter(Mandatory)][datetime]$At)
    $items = @(Read-SallahaSchedule -Path $Path | Where-Object { [string]$_['playbook'] -ne $PlaybookId })
    $items += @{ playbook = $PlaybookId; at = $At.ToString('o') }
    Write-SallahaTextFile -Path $Path -Text ((@{ items = @($items | Select-Object -Last 10) }) | ConvertTo-Json -Depth 4)
}

function Pop-SallahaDueScheduledFix {
    param([Parameter(Mandatory)][string]$Path, [datetime]$Now = (Get-Date))
    $items = @(Read-SallahaSchedule -Path $Path)
    $due = @(); $keep = @()
    foreach ($i in $items) { $t = $null; try { $t = ConvertTo-SallahaDate $i['at'] } catch { continue }; if ($t -le $Now) { if (($Now - $t).TotalHours -le 12) { $due += $i } } else { $keep += $i } }
    if ($due.Count -gt 0 -or $keep.Count -ne $items.Count) { Write-SallahaTextFile -Path $Path -Text ((@{ items = @($keep) }) | ConvertTo-Json -Depth 4) }
    return @($due)
}

# ================================================================ statistics -> manager numbers
function Import-SallahaStatRecords {
    param([Parameter(Mandatory)][AllowEmptyCollection()][string[]]$Files, [datetime]$From = [datetime]::MinValue, [datetime]$To = [datetime]::MaxValue)
    $rows = New-Object System.Collections.ArrayList
    foreach ($f in $Files) {
        if (-not (Test-Path -LiteralPath $f)) { continue }
        foreach ($line in [System.IO.File]::ReadAllLines($f)) {
            if (-not $line.Trim()) { continue }
            $r = $null; try { $r = ConvertFrom-Json $line } catch { continue }
            $t = $null; try { $t = ConvertTo-SallahaDate $r.ts } catch { continue }
            if ($t.Kind -eq [DateTimeKind]::Utc) { $t = $t.ToLocalTime() }
            if ($t -lt $From -or $t -ge $To) { continue }
            $k = ''; try { $k = [string]$r.kind } catch { }; if (-not $k) { $k = 'fix' }
            $get = { param($n) try { return [string]$r.$n } catch { return '' } }
            [void]$rows.Add(@{ Time = $t; Kind = $k; Host = (& $get 'host'); Site = (& $get 'site'); User = (& $get 'user'); Name = (& $get 'playbook'); State = (& $get 'state') })
        }
    }
    return @($rows.ToArray())
}

function Get-SallahaStatsSummary {
    <# MinutesPerFix: IT's own estimate of the minutes one avoided ticket costs (per playbook id, 'default' key).
       Hours returned = (fixes that worked) x minutes / 60. Counts are measured; the minutes are the stated assumption. #>
    param([object[]]$Records = @(), [hashtable]$MinutesPerFix = @{ default = 20 }, [int]$OutageHosts = 5, [int]$OutageWindowMinutes = 60,
          [int]$RepeatCount = 3, [string[]]$PlaybookTopics = @())
    $Records = @($Records | Where-Object { $null -ne $_ })   # an empty period arrives as $null
    $fix = @($Records | Where-Object { $_.Kind -eq 'fix' -and $_.State -eq 'Fixed' })
    $failed = @($Records | Where-Object { $_.Kind -eq 'fix-failed' })
    $tickets = @($Records | Where-Object { $_.Kind -eq 'ticket' })
    $fb = @($Records | Where-Object { $_.Kind -eq 'feedback' })
    $fu = @($Records | Where-Object { $_.Kind -eq 'followup' })
    $def = 20; if ($MinutesPerFix.ContainsKey('default')) { $def = [double]$MinutesPerFix['default'] }
    $minutes = 0.0
    $byPb = [ordered]@{}
    foreach ($g in @($fix | Group-Object { $_.Name } | Sort-Object Count -Descending)) {
        $m = $def; if ($MinutesPerFix.ContainsKey($g.Name)) { $m = [double]$MinutesPerFix[$g.Name] }
        $minutes += $g.Count * $m
        $byPb[$g.Name] = @{ Count = $g.Count; Minutes = $m }
    }
    $hosts = @($Records | ForEach-Object { $_.Host } | Where-Object { $_ } | Sort-Object -Unique)
    # repeat-problem devices: same PC, same problem, RepeatCount times or more in the period
    $repeat = New-Object System.Collections.ArrayList
    foreach ($g in @(@($Records | Where-Object { @('fix', 'fix-failed') -contains $_.Kind -and $_.Host -and $_.Name }) | Group-Object { $_.Host + '|' + $_.Name })) {
        if ($g.Count -ge $RepeatCount) { $p = $g.Name.Split('|'); [void]$repeat.Add(@{ Host = $p[0]; Problem = $p[1]; Count = $g.Count; Last = (@($g.Group | Sort-Object { $_.Time })[-1]).Time }) }
    }
    # mass outage: one problem from OutageHosts or more different PCs inside a sliding window
    $outages = New-Object System.Collections.ArrayList
    $evts = @($Records | Where-Object { (@('fix', 'fix-failed', 'ticket') -contains $_.Kind) -and $_.Name -and $_.Host })
    foreach ($g in @($evts | Group-Object { ($_.Name -split '>')[0] })) {
        $list = @($g.Group | Sort-Object { $_.Time })
        $best = $null
        for ($i = 0; $i -lt $list.Count; $i++) {
            $end = $list[$i].Time.AddMinutes($OutageWindowMinutes)
            $win = @($list | Where-Object { $_.Time -ge $list[$i].Time -and $_.Time -lt $end })
            $hs = @($win | ForEach-Object { $_.Host } | Sort-Object -Unique)
            if ($hs.Count -ge $OutageHosts -and (-not $best -or $hs.Count -gt $best.Hosts)) {
                $sites = @($win | ForEach-Object { $_.Site } | Where-Object { $_ } | Sort-Object -Unique)
                $best = @{ Problem = $g.Name; Hosts = $hs.Count; Start = $list[$i].Time; Sites = $sites }
            }
        }
        if ($best) { [void]$outages.Add($best) }
    }
    $bySite = [ordered]@{}
    foreach ($g in @($Records | Group-Object { if ($_.Site) { $_.Site } else { '(no site)' } } | Sort-Object Name)) {
        $bySite[$g.Name] = @{ Records = $g.Count; Fixed = @($g.Group | Where-Object { $_.Kind -eq 'fix' -and $_.State -eq 'Fixed' }).Count
                              Failed = @($g.Group | Where-Object { $_.Kind -eq 'fix-failed' }).Count; Tickets = @($g.Group | Where-Object { $_.Kind -eq 'ticket' }).Count
                              Hosts = @($g.Group | ForEach-Object { $_.Host } | Sort-Object -Unique).Count }
    }
    $health = [ordered]@{}
    foreach ($g in @($Records | Where-Object { $_.Kind -eq 'health' -and $_.State -match '^\d{1,3}$' } | Group-Object { $_.Host })) {
        $last = @($g.Group | Sort-Object { $_.Time })[-1]; $health[$g.Name] = @{ Score = [int]$last.State; Time = $last.Time; Site = $last.Site }
    }
    $byTopic = [ordered]@{}
    foreach ($g in @($tickets | Group-Object { ($_.Name -split '>')[0] } | Sort-Object Count -Descending)) { $byTopic[$g.Name] = $g.Count }
    # playbook ideas: ticket topics that keep coming back and that no fix covers yet
    $ideas = New-Object System.Collections.ArrayList
    foreach ($k in $byTopic.Keys) { if ($byTopic[$k] -ge 5 -and $PlaybookTopics -notcontains $k -and @('other', 'from-fix', 'how-to') -notcontains $k) { [void]$ideas.Add(@{ Topic = $k; Tickets = $byTopic[$k] }) } }
    return @{
        Records = @($Records).Count; Hosts = $hosts.Count; Fixed = $fix.Count; Failed = $failed.Count; Tickets = $tickets.Count
        FeedbackYes = @($fb | Where-Object { $_.State -eq 'yes' }).Count; FeedbackNo = @($fb | Where-Object { $_.State -eq 'no' }).Count
        FollowUpOk = @($fu | Where-Object { $_.State -eq 'ok' }).Count; FollowUpNotOk = @($fu | Where-Object { $_.State -eq 'notok' }).Count
        Minutes = $minutes; HoursReturned = [math]::Round($minutes / 60, 1); DefaultMinutes = $def; ByPlaybook = $byPb
        Repeat = @($repeat.ToArray() | Sort-Object { -$_.Count }); Outages = @($outages.ToArray()); BySite = $bySite; Health = $health; ByTopic = $byTopic; Ideas = @($ideas.ToArray())
    }
}

function ConvertTo-SallahaHtmlText { param([AllowNull()][string]$T) return [System.Net.WebUtility]::HtmlEncode([string]$T) }

function ConvertTo-SallahaReportHtml {
    # self-contained HTML (no scripts, no external files); prints to PDF cleanly from Edge
    param([Parameter(Mandatory)][hashtable]$Summary, [Parameter(Mandatory)][string]$Title, [Parameter(Mandatory)][datetime]$From, [Parameter(Mandatory)][datetime]$To,
          [string]$Version = '', [string]$Credit = 'By Mohamed Kotb - Senior Service Desk Team Lead')
    $s = $Summary; $e = { param($x) ConvertTo-SallahaHtmlText ([string]$x) }
    $fmt = 'd MMM yyyy'
    $sb = New-Object System.Text.StringBuilder
    $css = 'body{font-family:"Segoe UI",Arial,sans-serif;margin:0;background:#F4F7FB;color:#14233A}' +
           '.top{background:#0B1F3A;color:#fff;padding:26px 40px}.top h1{margin:0;font-size:26px}.top p{margin:4px 0 0;color:#B9CCE2}' +
           '.wrap{padding:24px 40px;max-width:1100px}.kpis{display:flex;gap:14px;flex-wrap:wrap}.kpi{background:#fff;border:1px solid #D6DFEA;border-radius:10px;padding:14px 18px;min-width:150px;flex:1}' +
           '.kpi b{display:block;font-size:30px;color:#0B1F3A}.kpi span{color:#4E6078;font-size:13px}.hero{border-left:6px solid #E0A200}' +
           'h2{font-size:17px;margin:28px 0 10px;color:#0B1F3A}table{border-collapse:collapse;width:100%;background:#fff;border:1px solid #D6DFEA;border-radius:8px}' +
           'th,td{text-align:left;padding:8px 12px;border-bottom:1px solid #EEF2F7;font-size:13.5px}th{background:#EBF1F9;color:#2B3B52}' +
           '.note{color:#4E6078;font-size:12.5px;margin-top:6px}.alert{background:#FDECEC;border:1px solid #F3B5B5;border-radius:8px;padding:10px 14px;margin:6px 0}' +
           '.bar{height:10px;background:#E0A200;border-radius:5px}.foot{margin:34px 0 10px;color:#4E6078;font-size:12px;border-top:1px solid #D6DFEA;padding-top:10px}' +
           '.foot b{color:#0B1F3A}@media print{body{background:#fff}.kpi,table{break-inside:avoid}}'
    $css = Convert-SallahaBrandText $css
    [void]$sb.Append('<!DOCTYPE html><html lang="en"><head><meta charset="utf-8"><title>' + (& $e $Title) + '</title><style>' + $css + '</style></head><body>')
    [void]$sb.Append('<div class="top"><h1>' + (& $e $Title) + '</h1><p>' + (& $e ($From.ToString($fmt, $script:Inv) + ' - ' + $To.AddSeconds(-1).ToString($fmt, $script:Inv))) + ' &middot; ' + $s.Hosts + ' PCs sent records &middot; ' + $s.Records + ' records</p></div><div class="wrap">')
    if ($s.Records -eq 0) { [void]$sb.Append('<p>No records in this period. Check that StatsSharePath is set on the PCs and that they can write to the share.</p>') }
    [void]$sb.Append('<div class="kpis">')
    [void]$sb.Append('<div class="kpi hero"><b>' + $s.HoursReturned.ToString('0.0', $script:Inv) + ' h</b><span>IT hours returned</span></div>')
    foreach ($k in @(@('Fixed', 'Fixes that worked'), @('Failed', 'Fixes that did not work'), @('Tickets', 'Requests opened via Sallaha'))) {
        [void]$sb.Append('<div class="kpi"><b>' + $s[$k[0]] + '</b><span>' + $k[1] + '</span></div>')
    }
    $fbt = $s.FeedbackYes + $s.FeedbackNo
    $fbTxt = 'no answers yet'; if ($fbt -gt 0) { $fbTxt = ('{0} of {1} said yes' -f $s.FeedbackYes, $fbt) }
    [void]$sb.Append('<div class="kpi"><b>' + $(if ($fbt) { [math]::Round(100 * $s.FeedbackYes / $fbt) } else { '-' }) + $(if ($fbt) { '%' } else { '' }) + '</b><span>"Did it work?" ' + $fbTxt + '</span></div></div>')
    [void]$sb.Append('<p class="note">IT hours returned = ' + $s.Fixed + ' fixes that worked &times; minutes of IT time per avoided ticket (IT''s own estimate: ' + $s.DefaultMinutes + ' min by default, per-fix values in the table) &divide; 60. The fix counts are measured; the minutes are the stated assumption.</p>')
    if (@($s.Outages).Count -gt 0) {
        [void]$sb.Append('<h2>Possible mass outages</h2>')
        foreach ($o in $s.Outages) { [void]$sb.Append('<div class="alert"><b>' + (& $e $o.Problem) + '</b> from ' + $o.Hosts + ' different PCs within an hour, starting ' + (& $e $o.Start.ToString('d MMM HH:mm', $script:Inv)) + $(if (@($o.Sites).Count) { ' &middot; sites: ' + (& $e (@($o.Sites) -join ', ')) } else { '' }) + '</div>') }
    }
    [void]$sb.Append('<h2>Fixes that worked, by problem</h2><table><tr><th>Problem</th><th>Fixes</th><th>Minutes per ticket (estimate)</th><th>IT hours</th><th></th></tr>')
    $max = 1; foreach ($k in $s.ByPlaybook.Keys) { if ($s.ByPlaybook[$k].Count -gt $max) { $max = $s.ByPlaybook[$k].Count } }
    foreach ($k in $s.ByPlaybook.Keys) { $v = $s.ByPlaybook[$k]; [void]$sb.Append('<tr><td>' + (& $e $k) + '</td><td>' + $v.Count + '</td><td>' + $v.Minutes + '</td><td>' + ([math]::Round($v.Count * $v.Minutes / 60, 1)).ToString('0.0', $script:Inv) + '</td><td style="width:30%"><div class="bar" style="width:' + [math]::Round(100 * $v.Count / $max) + '%"></div></td></tr>') }
    if ($s.ByPlaybook.Count -eq 0) { [void]$sb.Append('<tr><td colspan="5">None in this period.</td></tr>') }
    [void]$sb.Append('</table>')
    [void]$sb.Append('<h2>By site</h2><table><tr><th>Site</th><th>PCs</th><th>Fixed</th><th>Did not work</th><th>Requests</th></tr>')
    foreach ($k in $s.BySite.Keys) { $v = $s.BySite[$k]; [void]$sb.Append('<tr><td>' + (& $e $k) + '</td><td>' + $v.Hosts + '</td><td>' + $v.Fixed + '</td><td>' + $v.Failed + '</td><td>' + $v.Tickets + '</td></tr>') }
    [void]$sb.Append('</table>')
    [void]$sb.Append('<h2>PCs with repeat problems</h2><table><tr><th>PC</th><th>Problem</th><th>Times</th><th>Last</th></tr>')
    foreach ($r in @($s.Repeat | Select-Object -First 15)) { [void]$sb.Append('<tr><td>' + (& $e $r.Host) + '</td><td>' + (& $e $r.Problem) + '</td><td>' + $r.Count + '</td><td>' + (& $e $r.Last.ToString('d MMM HH:mm', $script:Inv)) + '</td></tr>') }
    if (@($s.Repeat).Count -eq 0) { [void]$sb.Append('<tr><td colspan="4">None in this period.</td></tr>') }
    [void]$sb.Append('</table>')
    if ($s.Health.Count -gt 0) {
        [void]$sb.Append('<h2>Lowest health scores (latest per PC)</h2><table><tr><th>PC</th><th>Site</th><th>Score</th></tr>')
        foreach ($k in @($s.Health.Keys | Sort-Object { $s.Health[$_].Score } | Select-Object -First 10)) { [void]$sb.Append('<tr><td>' + (& $e $k) + '</td><td>' + (& $e $s.Health[$k].Site) + '</td><td>' + $s.Health[$k].Score + '</td></tr>') }
        [void]$sb.Append('</table>')
    }
    [void]$sb.Append('<h2>Requests opened through Sallaha, by topic</h2><table><tr><th>Topic</th><th>Requests</th></tr>')
    foreach ($k in $s.ByTopic.Keys) { [void]$sb.Append('<tr><td>' + (& $e $k) + '</td><td>' + $s.ByTopic[$k] + '</td></tr>') }
    if ($s.ByTopic.Count -eq 0) { [void]$sb.Append('<tr><td colspan="2">None in this period.</td></tr>') }
    [void]$sb.Append('</table>')
    if (@($s.Ideas).Count -gt 0) {
        [void]$sb.Append('<h2>Playbook ideas (recurring requests with no automatic fix yet)</h2><table><tr><th>Topic</th><th>Requests</th></tr>')
        foreach ($i in $s.Ideas) { [void]$sb.Append('<tr><td>' + (& $e $i.Topic) + '</td><td>' + $i.Tickets + '</td></tr>') }
        [void]$sb.Append('</table>')
    }
    $fuT = $s.FollowUpOk + $s.FollowUpNotOk
    if ($fuT -gt 0) { [void]$sb.Append('<p class="note">24-hour follow-up: ' + $s.FollowUpOk + ' of ' + $fuT + ' users said the fix still holds.</p>') }
    [void]$sb.Append('<div class="foot">Generated ' + (& $e (Get-Date).ToString('d MMM yyyy HH:mm', $script:Inv)) + ' from the Sallaha statistics share' + $(if ($Version) { ' &middot; Sallaha ' + (& $e $Version) } else { '' }) + '. Only counted records; no user text is stored.<br><b>' + (& $e $Credit) + '</b></div></div></body></html>')
    return $sb.ToString()
}

# ================================================================ no-code playbooks (JSON, allowlisted steps, dry run)
# { "id": "nc.edge-restart", "title": {"en":"Restart Edge","ar":"..."}, "words": {"en":["edge stuck"],"ar":["..."]},
#   "steps": [ {"do":"closeApp","app":"msedge"}, {"do":"moveToQuarantine","path":"%LOCALAPPDATA%\\Microsoft\\Edge\\User Data\\Default\\Cache"},
#              {"do":"startApp","app":"msedge"} ] }
# Allowed: closeApp / startApp (only apps in KillableProcesses), moveToQuarantine (folder under the user's own
# %LOCALAPPDATA% / %APPDATA%, through the same path guard as the built-in fixes, so it can be undone).
$script:NoCodeSteps = @('closeApp', 'startApp', 'moveToQuarantine')

function Test-SallahaNoCodeDefinition {
    param([Parameter(Mandatory)]$Def, [string[]]$KillableProcesses = @())
    $errs = New-Object System.Collections.ArrayList
    if (-not ($Def -is [hashtable])) { return @{ Ok = $false; Errors = @('not an object') } }
    $id = [string]$Def['id']
    if ($id -notmatch '^nc\.[a-z0-9-]{2,30}$') { [void]$errs.Add("id must look like nc.name (got '$id')") }
    $t = $Def['title']; if (-not ($t -is [hashtable]) -or -not [string]$t['en']) { [void]$errs.Add('title.en missing') }
    $steps = @($Def['steps'])
    if ($steps.Count -lt 1 -or $steps.Count -gt 8) { [void]$errs.Add('1 to 8 steps') }
    foreach ($s in $steps) {
        if (-not ($s -is [hashtable])) { [void]$errs.Add('step is not an object'); continue }
        $do = [string]$s['do']
        if ($script:NoCodeSteps -notcontains $do) { [void]$errs.Add("step '$do' is not allowed"); continue }
        if ($do -eq 'closeApp' -or $do -eq 'startApp') {
            $a = [string]$s['app']
            if (@($KillableProcesses | Where-Object { $_ -ieq $a }).Count -eq 0) { [void]$errs.Add("app '$a' is not in KillableProcesses") }
        }
        if ($do -eq 'moveToQuarantine') {
            $p = [string]$s['path']
            if ($p -notmatch '^%(LOCALAPPDATA|APPDATA)%\\[^%:*?"<>|]+$' -or $p -match '\.\.') { [void]$errs.Add("path '$p' must start with %LOCALAPPDATA%\ or %APPDATA%\ and have no ..") }
            elseif (($p -split '\\').Count -lt 4) { [void]$errs.Add("path '$p' is too broad (needs at least 3 folders)") }
        }
    }
    return @{ Ok = ($errs.Count -eq 0); Errors = @($errs.ToArray()) }
}

function Expand-SallahaNoCodePath {
    param([string]$Path, [hashtable]$Paths)
    if ($Path -like '%LOCALAPPDATA%\*') { return (Join-Path $Paths.LocalAppData $Path.Substring(15)) }
    if ($Path -like '%APPDATA%\*') { return (Join-Path $Paths.AppData $Path.Substring(10)) }
    return ''
}

function ConvertTo-SallahaNoCodePlaybook {
    # turns a checked definition into a playbook the normal state machine runs (consent, dry run, verify, rollback)
    param([Parameter(Mandatory)][hashtable]$Def)
    $steps = @($Def['steps'])
    $pb = @{ Id = [string]$Def['id']; NoCode = $true; SilentSafe = $false; Title = $Def['title']; TitleKey = ('pb.' + [string]$Def['id']); Steps = $steps }
    # scriptblocks read the steps from the playbook passed in Context.NoCodeSteps (closures do not survive runspaces)
    $pb.Diagnose = [scriptblock]::Create('param($ctx) $s = @($ctx.NoCodeSteps); $apps = @($s | Where-Object { $_.do -eq ''closeApp'' } | ForEach-Object { [string]$_.app }); $running = @(); if ($apps.Count) { $running = @(& $ctx.Platform.GetProcesses $apps) }; return @{ NeedsFix = $true; Findings = @(''no-code playbook: '' + $s.Count + '' steps''); Data = @{ Running = $running.Count } }')
    $pb.Plan = [scriptblock]::Create('param($ctx, $diag) return @(Get-SallahaNoCodePlan -Steps @($ctx.NoCodeSteps) -Paths $ctx.Paths)')
    $pb.Fix = [scriptblock]::Create('param($ctx, $diag) return (Invoke-SallahaNoCodeSteps -Steps @($ctx.NoCodeSteps) -Context $ctx)')
    $pb.Verify = [scriptblock]::Create('param($ctx, $diag) return $true')
    return $pb
}

function Get-SallahaNoCodePlan {
    param([object[]]$Steps = @(), [Parameter(Mandatory)][hashtable]$Paths)
    $out = @()
    foreach ($s in $Steps) {
        switch ([string]$s['do']) {
            'closeApp' { $out += ('close ' + [string]$s['app']) }
            'startApp' { $out += ('start ' + [string]$s['app']) }
            'moveToQuarantine' { $out += ('move to quarantine (undo possible): ' + (Expand-SallahaNoCodePath ([string]$s['path']) $Paths)) }
        }
    }
    return $out
}

function Invoke-SallahaNoCodeSteps {
    param([object[]]$Steps = @(), [Parameter(Mandatory)][hashtable]$Context)
    $undo = @(); $ok = $true; $detail = @()
    $qdir = Join-Path $Context.Paths.Quarantine ([string]$Context.RunId)
    foreach ($s in $Steps) {
        $do = [string]$s['do']
        if ($do -eq 'closeApp') {
            if (-not (Stop-SallahaApps -Context $Context -Names @([string]$s['app']) -GraceSeconds 8)) { $ok = $false; $detail += ([string]$s['app'] + ' did not close'); break }
            $detail += ('closed ' + [string]$s['app'])
        }
        elseif ($do -eq 'startApp') { try { [void](& $Context.Platform.Start ([string]$s['app']) '') } catch { }; $detail += ('started ' + [string]$s['app']) }
        elseif ($do -eq 'moveToQuarantine') {
            $p = Expand-SallahaNoCodePath ([string]$s['path']) $Context.Paths
            if (-not $p) { $ok = $false; break }
            if (-not (& $Context.Platform.PathExists $p)) { $detail += 'nothing to move'; continue }
            $g = Get-SallahaGuard -Paths $Context.Paths -AllowedRoots @($Context.Paths.LocalAppData, $Context.Paths.AppData)
            $m = Move-SallahaToQuarantine -Items @($p) -QuarantineDir $qdir -Guard $g
            $undo += @($m.Moved); if (-not $m.Ok) { $ok = $false; $detail += 'move failed'; break }
            $detail += ('moved ' + @($m.Moved).Count)
        }
    }
    return @{ Ok = $ok; Undo = $undo; Detail = ($detail -join '; ') }
}

function Import-SallahaNoCodePlaybooks {
    param([string[]]$Dirs = @(), [string[]]$KillableProcesses = @())
    $reg = @{}; $errors = New-Object System.Collections.ArrayList
    foreach ($d in $Dirs) {
        if (-not $d -or -not (Test-Path -LiteralPath $d)) { continue }
        foreach ($f in @(Get-ChildItem -LiteralPath $d -Filter 'nc.*.json' -File -ErrorAction SilentlyContinue | Sort-Object Name)) {
            try { $def = Read-SallahaJson -Path $f.FullName } catch { [void]$errors.Add("$($f.Name): not JSON"); continue }
            $t = Test-SallahaNoCodeDefinition -Def $def -KillableProcesses $KillableProcesses
            if (-not $t.Ok) { [void]$errors.Add("$($f.Name): " + ($t.Errors -join '; ')); continue }
            $reg[[string]$def['id']] = (ConvertTo-SallahaNoCodePlaybook -Def $def)
        }
    }
    return @{ Playbooks = $reg; Errors = @($errors.ToArray()) }
}

# ================================================================ diagnostics text (Copy diagnostics button)
function New-SallahaDiagnosticsText {
    # what IT needs to help, and nothing the user typed. Shown before it is copied.
    param([string]$Version = '', [hashtable]$Config = @{}, [hashtable]$Health = $null, [object[]]$Findings = @(), [hashtable]$Snapshot = @{}, [object[]]$Recent = @(), [string]$Ring = '')
    $l = New-Object System.Collections.ArrayList
    [void]$l.Add('Sallaha diagnostics')
    [void]$l.Add('Version: ' + $Version + $(if ($Ring) { '  ring: ' + $Ring } else { '' }))
    [void]$l.Add('PC: ' + [string]$env:COMPUTERNAME + '   user: ' + [string]$env:USERNAME + '   time: ' + (Get-Date).ToString('yyyy-MM-dd HH:mm', $script:Inv))
    try { [void]$l.Add('Windows: ' + [Environment]::OSVersion.VersionString + '   PowerShell ' + $PSVersionTable.PSVersion) } catch { }
    # device identity: what IT asks for first (read-only; nothing here leaves the PC unless the user pastes it)
    $dev = New-Object System.Collections.ArrayList
    foreach ($kv in @(@('Serial number', 'Serial'), @('Asset tag', 'AssetTag'), @('Model', 'Model'), @('Operating system', 'OS'), @('IP address', 'IPv4'), @('MAC address', 'MAC'), @('Domain', 'Domain'), @('Last restart', 'LastBoot'))) {
        if ($Snapshot -and $Snapshot.ContainsKey($kv[1])) { $v = (([string]$Snapshot[$kv[1]]) -replace '[\x00-\x1F\x7F\u202A-\u202E\u2066-\u2069]', ' ').Trim(); if ($v.Length -gt 80) { $v = $v.Substring(0, 80) }; if ($v) { [void]$dev.Add(('  {0,-17} {1}' -f ($kv[0] + ':'), $v)) } }
    }
    if ($dev.Count -gt 0) { [void]$l.Add('Device:'); foreach ($x in $dev) { [void]$l.Add($x) } }
    if ($Health) { [void]$l.Add('Health score: ' + $Health.Score + ' / 100') }
    foreach ($k in @('ip', 'gateway', 'dns', 'wifi', 'vpn', 'disk', 'uptime')) { if ($Snapshot -and $Snapshot.ContainsKey($k) -and [string]$Snapshot[$k]) { [void]$l.Add(('{0}: {1}' -f $k, [string]$Snapshot[$k])) } }
    [void]$l.Add('Checks:')
    foreach ($f in @($Findings)) { if ($f) { [void]$l.Add(('  {0,-9} {1}  {2}' -f [string]$f.Check, $(if ($f.Problem) { 'WARN' } else { 'ok' }), [string]$f.Detail)) } }
    [void]$l.Add('Recent Sallaha runs:')
    foreach ($r in @($Recent | Select-Object -First 8)) { if ($r) { [void]$l.Add(('  {0}  {1}  {2}' -f [string]$r.When, [string]$r.Playbook, [string]$r.State)) } }
    [void]$l.Add('DryRun: ' + [bool]$Config['DryRun'] + '   Language: ' + [string]$Config['Language'])
    return (@($l.ToArray()) -join "`r`n")
}

# ================================================================ brand palette (graphite and amber) + dark mode (follows Windows)
# BrandLight maps every colour the window and the reports were drawn with to the graphite-and-amber identity. It runs first, in
# both themes. DarkSurface (Background, BorderBrush, Fill, Stroke, brush Color) and DarkText (Foreground) are keyed by the NEW
# hex values and only apply in dark mode. #2B1B00 is "dark text on amber" and is never changed (amber buttons keep contrast).
# Status colours (green ok, red error, burnt orange warning) are kept apart from the amber identity on purpose.
$script:BrandLight = @{
    '#002D62' = '#24221F'; '#0B1F3A' = '#1E1D1B'; '#14233A' = '#1E1D1B'; '#2B3B52' = '#3A352E'; '#002D61' = '#2F2C27'; '#002D63' = '#2B1B00'
    '#FDB913' = '#F2A81D'; '#ECA600' = '#DC9A14'; '#E0A200' = '#D98F0E'
    '#B9CCE2' = '#CFC7B8'; '#9DB6D3' = '#B5AEA0'; '#9FB3CB' = '#B9B1A2'; '#4E6078' = '#6B655B'; '#3D4F66' = '#4A453D'; '#58687C' = '#6B655B'
    '#4E5D75' = '#6B655B'; '#7A8BA3' = '#8F887B'; '#8A9AB0' = '#9A9387'; '#1E4A7E' = '#4A453D'; '#0F4680' = '#3A3733'; '#08386F' = '#34312C'
    '#F5F7FB' = '#F6F2EA'; '#F4F7FB' = '#F6F2EA'; '#F7FAFD' = '#FBF8F2'; '#F3F6FA' = '#F1ECE2'; '#EBF1F9' = '#EFE9DD'; '#EAF0F7' = '#F0EADF'
    '#E1E9F3' = '#E8E1D3'; '#E1E8F1' = '#E8E1D3'; '#E3EAF3' = '#E6DFD1'; '#EEF1F5' = '#ECE6DA'; '#EEF2F7' = '#EFEADF'; '#DAE4F0' = '#E4DAC6'; '#D6DFEA' = '#DDD5C5'
    '#E3F0FB' = '#FCEBD2'; '#0F6CBD' = '#A8630F'; '#E8F6FC' = '#F8E5E9'; '#1C7FA6' = '#A43F5B'; '#ECEBFA' = '#EEE6F4'; '#5B5FC7' = '#6B4A92'
    '#E6EEF8' = '#ECE8DF'; '#2C6CAF' = '#5F594D'; '#EAF6EF' = '#FBE6DE'; '#24774E' = '#B04A2C'; '#005EAA' = '#5F594D'
    '#AA6400' = '#B5500F'; '#3D4A2E' = '#3A3631'; '#8FD8F5' = '#E6DFD1'; '#33B5E5' = '#CFC7B8'
}
$script:DarkSurface = @{
    '#FFFFFF' = '#2A2825'; '#F6F2EA' = '#1E1D1B'; '#FBF8F2' = '#2A2825'; '#F1ECE2' = '#22201E'; '#EFE9DD' = '#34312D'; '#F0EADF' = '#2E2B27'
    '#E8E1D3' = '#3A3631'; '#E6DFD1' = '#3A3631'; '#ECE6DA' = '#34312D'; '#EFEADF' = '#2E2B27'; '#E4DAC6' = '#403B35'; '#DDD5C5' = '#46413A'; '#B9B1A2' = '#5A554C'
    '#ECE8DF' = '#34312D'; '#FCEBD2' = '#43331B'; '#F8E5E9' = '#40242C'; '#EEE6F4' = '#35294A'; '#FBE6DE' = '#442A20'
    '#FFF3D6' = '#3D3218'; '#FFF6E0' = '#3D3218'; '#24221F' = '#181715'; '#FDECEC' = '#3D1E22'
    '#2F2C27' = '#4A4338'   # graphite action buttons (Diagnose): a lighter warm grey on the dark page
}
$script:DarkText = @{
    '#24221F' = '#F4F1EA'; '#1E1D1B' = '#F4F1EA'; '#3A352E' = '#E1DACB'; '#4A453D' = '#D2CBBD'; '#6B655B' = '#BDB6A8'
    '#8F887B' = '#9F988B'; '#9A9387' = '#9F988B'; '#7A4A00' = '#F2C46B'
    '#A8630F' = '#F0B56A'; '#A43F5B' = '#F08FA6'; '#6B4A92' = '#C3A6E6'; '#5F594D' = '#CFC7B8'; '#B04A2C' = '#F2947A'
    '#188048' = '#6FD39F'; '#9A6700' = '#F0C35A'; '#B5500F' = '#FF9A66'; '#C0282E' = '#FF8A8F'
}

function Get-SallahaWindowsTheme {
    # 'dark' when Windows "app mode" is dark (HKCU, readable by any user); anything else is 'light'
    try { $v = (Get-ItemProperty -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize' -Name 'AppsUseLightTheme' -ErrorAction Stop).AppsUseLightTheme; if ([int]$v -eq 0) { return 'dark' } } catch { }
    return 'light'
}

function Resolve-SallahaTheme {
    param([string]$Setting = 'system')
    if ($Setting -eq 'dark' -or $Setting -eq 'light') { return $Setting }
    return (Get-SallahaWindowsTheme)
}

function Convert-SallahaBrandHex {
    # one #RRGGBB through the brand map (unknown colours, such as status green and red, pass through unchanged)
    param([Parameter(Mandatory)][string]$Hex)
    $u = $Hex.ToUpperInvariant()
    if ($script:BrandLight.ContainsKey($u)) { return [string]$script:BrandLight[$u] }
    return $Hex
}

function Convert-SallahaBrandText {
    # every #RRGGBB / #AARRGGBB in a piece of markup or CSS text (window XAML, report CSS). The alpha byte is kept.
    param([Parameter(Mandatory)][string]$Text)
    return [regex]::Replace($Text, '#(?<h>[0-9A-Fa-f]{6,8})(?![0-9A-Fa-f])', {
        param($m)
        $h = $m.Groups['h'].Value
        if ($h.Length -eq 8) { return ('#' + $h.Substring(0, 2) + (Convert-SallahaBrandHex ('#' + $h.Substring(2))).Substring(1)) }
        return (Convert-SallahaBrandHex ('#' + $h))
    })
}

function Get-SallahaThemeColor {
    # brand map first (both themes), then the dark map (keyed by the new colours) when the theme is dark
    param([Parameter(Mandatory)][string]$Hex, [string]$Theme = 'light', [switch]$Surface)
    $b = Convert-SallahaBrandHex $Hex
    if ($Theme -ne 'dark') { return $b }
    $u = $b.ToUpperInvariant()
    if ($Surface) { if ($script:DarkSurface.ContainsKey($u)) { return [string]$script:DarkSurface[$u] } }
    elseif ($script:DarkText.ContainsKey($u)) { return [string]$script:DarkText[$u] }
    return $b
}

function ConvertTo-SallahaDarkXaml {
    # works on the markup text before XamlReader.Parse: attributes and style setters, by property kind
    param([Parameter(Mandatory)][string]$Xaml)
    $Xaml = Convert-SallahaBrandText $Xaml   # idempotent: new colours are never old keys
    $x = [regex]::Replace($Xaml, '<Setter(?<pre>[^>]*?)Property="(?<prop>\w+)"(?<mid>[^>]*?)Value="(?<hex>#[0-9A-Fa-f]{6})"', {
        param($m)
        $hex = Get-SallahaThemeColor $m.Groups['hex'].Value -Theme 'dark' -Surface:($m.Groups['prop'].Value -ne 'Foreground')
        return ('<Setter' + $m.Groups['pre'].Value + 'Property="' + $m.Groups['prop'].Value + '"' + $m.Groups['mid'].Value + 'Value="' + $hex + '"')
    })
    $x = [regex]::Replace($x, '(?<attr>Background|BorderBrush|Fill|Stroke|Foreground)="(?<hex>#[0-9A-Fa-f]{6})"', {
        param($m)
        $a = $m.Groups['attr'].Value
        return ($a + '="' + (Get-SallahaThemeColor $m.Groups['hex'].Value -Theme 'dark' -Surface:($a -ne 'Foreground')) + '"')
    })
    $x = [regex]::Replace($x, 'x:Key="(?<key>\w+)" Color="(?<hex>#[0-9A-Fa-f]{6})"', {
        param($m)
        $k = $m.Groups['key'].Value
        return ('x:Key="' + $k + '" Color="' + (Get-SallahaThemeColor $m.Groups['hex'].Value -Theme 'dark' -Surface:(@('Text', 'Muted', 'Info') -notcontains $k)) + '"')
    })
    return $x
}

Export-ModuleMember -Function *-Sallaha*
