# Sallaha.Worker.ps1 - runs in a background STA runspace (never touches UI controls).
# Talks to the UI only through the synchronized hashtable $global:SallahaSync.
param($Job, $Sync, $AppRoot)
$global:SallahaSync = $Sync
$global:SallahaJob = $Job
$ErrorActionPreference = 'Stop'

function Send-SallahaAutoFixedMail {
    param($Ctx, $Result)
    $cfg = $Ctx.Config
    if (-not $cfg.SendAutoFixedEmails -or -not $cfg.HelpdeskMailbox -or $Ctx.DryRun) { return 'skipped:config' }
    $allowed = Test-SallahaEmailAllowed -State $Ctx.State -PlaybookId $Result.PlaybookId -MaxPerDay ([int]$cfg.MaxAutoFixEmailsPerDay)
    if (-not $allowed.Ok) { return ('skipped:' + $allowed.Reason) }
    # never launch Outlook just to send a statistic mail
    if (@(& $Ctx.Platform.GetProcesses @('OUTLOOK')).Count -eq 0) { return 'skipped:outlook-not-running' }
    $m = New-SallahaEmail -Kind AutoFixed -Result $Result -Config $cfg
    $r = & $Ctx.Platform.OutlookMail $m.To $m.Subject $m.Body ''
    if ($r -eq 'sent') { Register-SallahaEmail -State $Ctx.State -PlaybookId $Result.PlaybookId }
    return $r
}

$out = @{ Kind = $Job.Kind; Ok = $true; Notifications = @(); Error = $null }
try {
    $paths = Get-SallahaPaths
    $cfgRes = Import-SallahaConfig -Path (Join-Path $AppRoot 'config\sallaha.config.json')
    $cfg = $cfgRes.Config
    if (-not $cfgRes.Valid) {
        $cfg.DryRun = $true    # invalid config never runs real fixes
        Write-SallahaLog -LogDir $paths.Logs -Event 'config-invalid' -Level 'error' -Data @{ errors = $cfgRes.Errors }
    }
    $plat = New-SallahaPlatform
    try { $dl = & $plat.GetDownloadsPath; if ($dl) { $paths.Downloads = $dl } } catch { }
    $ctx = New-SallahaContext -Config $cfg -Paths $paths -Platform $plat -Interactive:([bool]$Job.Interactive)
    if ($Job.ContainsKey('DryRun') -and $Job.DryRun) { $ctx.DryRun = $true }
    $ctx.KillSwitchActive = Test-SallahaCentralKill -Config $cfg -State $ctx.State
    $ver = ''; try { $ver = [string](Read-SallahaJson -Path (Join-Path $AppRoot 'version.json')).version } catch { }
    $sq = $paths.StatQueue
    # ---- v4 staged rollout: rings + central kill switch per fix (rollout.json on the IT share; GPO path wins)
    $rp = Get-SallahaPolicyValue -Name 'RolloutPath'; if (-not $rp) { $rp = [string]$cfg.RolloutPath }
    $out.Ring = ''
    if ($rp) {
        try {
            $rf = Join-Path $rp 'rollout.json'
            if (Test-Path -LiteralPath $rf) {
                $ro = ConvertTo-SallahaRollout -Json ([System.IO.File]::ReadAllText($rf, [System.Text.Encoding]::UTF8))
                if ($ro.Valid) {
                    $dec = Get-SallahaRolloutDecision -Rollout $ro -HostName ([string]$env:COMPUTERNAME)
                    $out.Ring = $dec.Ring
                    if ($dec.KillAll) { $ctx.KillSwitchActive = $true }
                    if (@($dec.KillFixes).Count) { $cfg.EnabledFixes = @(@($cfg.EnabledFixes) | Where-Object { @($dec.KillFixes) -notcontains $_ }) }
                    $up = Get-SallahaPolicyValue -Name 'UpdateSharePath'; if (-not $up) { $up = [string]$cfg.UpdateSharePath }
                    $plan = Get-SallahaUpdatePlan -Current $ver -Target $dec.TargetVersion -UpdateRoot $up -AllowLocal:([bool]$cfg.AllowLocalSharePaths)
                    if ($plan.Action -eq 'update' -and (Test-SallahaUpdateBlocked -Path (Join-Path $paths.Data 'update-blocked.json') -Version ([string]$plan.Version))) {
                        Write-SallahaLog -LogDir $paths.Logs -Event 'update-skipped' -Data @{ version = $plan.Version; reason = 'rolled back on this PC before' }
                    } elseif ($plan.Action -ne 'none') {
                        $pk = Test-SallahaUpdatePackage -Dir $plan.Source -ExpectVersion $plan.Version
                        if ($pk.Ok) { $out.UpdatePlan = $plan } else { Write-SallahaLog -LogDir $paths.Logs -Event 'update-package-bad' -Level 'error' -Data @{ version = $plan.Version; reason = $pk.Reason } }
                    }
                } else { Write-SallahaLog -LogDir $paths.Logs -Event 'rollout-invalid' -Level 'error' -Data @{ errors = @($ro.Errors) } }
            }
        } catch { Write-SallahaLog -LogDir $paths.Logs -Event 'rollout-error' -Data @{ error = $_.Exception.Message } }
    }
    $out.KillSwitch = ([bool]$cfg.KillSwitch -or [bool]$ctx.KillSwitchActive)
    # ---- v4 central team roster (falls back to the cached copy, then to the local config)
    $rosterText = ''
    $rsp = Get-SallahaPolicyValue -Name 'RosterPath'; if (-not $rsp) { $rsp = [string]$cfg.RosterPath }
    if ($rsp) { try { $rfile = Join-Path $rsp 'roster.json'; if (Test-Path -LiteralPath $rfile) { $rosterText = [System.IO.File]::ReadAllText($rfile, [System.Text.Encoding]::UTF8) } } catch { } }
    $roster = Resolve-SallahaTeams -Config $cfg -RosterText $rosterText -CachePath $(if ($rsp) { $paths.RosterCache } else { '' })
    if ($roster.Source -ne 'local') { $cfg.TicketTeams = @($roster.Teams) }
    $out.Roster = @{ Source = $roster.Source; Teams = @($roster.Teams); ItStaff = @($roster.ItStaff) }
    $playbooks = Import-SallahaPlaybooks -Dir (Join-Path $AppRoot 'src\playbooks')
    # ---- v4 no-code playbooks: shipped templates are only offered; IT-approved ones (share) are enabled
    $ncp = Get-SallahaPolicyValue -Name 'NoCodePlaybooksPath'; if (-not $ncp) { $ncp = [string]$cfg.NoCodePlaybooksPath }
    $nc = Import-SallahaNoCodePlaybooks -Dirs @($(if ($ncp) { Join-Path $ncp 'approved' } else { '' })) -KillableProcesses @($cfg.KillableProcesses)
    foreach ($k in $nc.Playbooks.Keys) { $playbooks[$k] = $nc.Playbooks[$k]; if (@($cfg.EnabledFixes) -notcontains $k) { $cfg.EnabledFixes = @($cfg.EnabledFixes) + $k } }
    $out.NoCode = @($nc.Playbooks.Keys | ForEach-Object { @{ Id = $_; Title = $nc.Playbooks[$_].Title } })
    if ($nc.Errors.Count) { Write-SallahaLog -LogDir $paths.Logs -Event 'nocode-invalid' -Data @{ errors = @($nc.Errors | Select-Object -First 5) } }

    $consent = {
        param($pb, $diag)
        if ($global:SallahaJob.ContainsKey('PreConsent') -and $global:SallahaJob.PreConsent) { return 'yes' }   # the user chose this time for this fix
        $s = $global:SallahaSync
        $args2 = @()
        if ($pb.Id -eq 'temp.cleanup') { $args2 = @($diag.Data.MB) }
        if ($pb.Id -eq 'apps.hung') { $args2 = @((@($diag.Data.Hung | ForEach-Object { $_.Name }) -join ', ')) }
        $key = 'consent.' + $pb.Id
        if ($pb.ContainsKey('NoCode') -and $pb.NoCode) { $key = 'consent.nocode'; $args2 = @([string]$pb.Title['en']); if ($global:SallahaJob.ContainsKey('Lang') -and $global:SallahaJob.Lang -eq 'ar-EG' -and $pb.Title['ar']) { $args2 = @([string]$pb.Title['ar']) } }
        if ($pb.Id -eq 'outlook.restart' -and $diag.Data.SafeMode) { $key = 'consent.outlook.restart.safe' }
        if ($diag.ContainsKey('ConsentKey') -and $diag.ConsentKey) { $key = [string]$diag.ConsentKey; $args2 = @($diag.ConsentArgs) }
        $list = @(); if ($diag.ContainsKey('ConsentList')) { $list = @($diag.ConsentList | Select-Object -First 11 | ForEach-Object { ConvertTo-SallahaSafeText ([string]$_) -MaxLength 120 -SingleLine }) }
        $foot = 'consent.footer'
        if (@('downloads.cleanup', 'temp.cleanup') -contains $pb.Id) { $foot = 'consent.footer.permanent' } elseif ($pb.Id -eq 'outlook.mailbox') { $foot = 'consent.footer.mailbox' }
        $s.ConsentAnswer = $null
        if ($pb.ContainsKey('NoCode') -and $pb.NoCode) { $list = @(Get-SallahaNoCodePlan -Steps @($pb.Steps) -Paths (Get-SallahaPaths)) }
        $canLater = ($global:SallahaJob.Kind -eq 'playbook' -and [bool]$global:SallahaJob.Interactive)
        $s.ConsentRequest = @{ PlaybookId = $pb.Id; TitleKey = $pb.TitleKey; MessageKey = $key; Args = $args2; Findings = @($diag.Findings); List = $list; FooterKey = $foot; CanSchedule = $canLater }
        $deadline = (Get-Date).AddSeconds([int]$s.ConsentTimeoutSeconds)
        while (-not $s.ConsentAnswer -and (Get-Date) -lt $deadline) { Start-Sleep -Milliseconds 300 }
        $s.ConsentRequest = $null; $a = $s.ConsentAnswer; $s.ConsentAnswer = $null
        if (-not $a) { return 'timeout' }
        return [string]$a
    }
    $Sync.ConsentTimeoutSeconds = $cfg.ConsentTimeoutSeconds

    switch ($Job.Kind) {
        'playbook' {
            $pb = $playbooks[$Job.PlaybookId]
            if (-not $pb) { throw "Unknown or not allowed playbook: $($Job.PlaybookId)" }
            if ($pb.ContainsKey('NoCode') -and $pb.NoCode) { $ctx.NoCodeSteps = @($pb.Steps) }
            $res = Invoke-SallahaPlaybook -Playbook $pb -Context $ctx -ConsentProvider $consent -Interactive:([bool]$Job.Interactive)
            $res.Reversible = (@($res.Undo).Count -gt 0 -and $pb.ContainsKey('Reversible') -and [bool]$pb.Reversible) -or (@($res.Undo).Count -gt 0 -and $pb.ContainsKey('NoCode'))
            [void](Add-SallahaAuditRecord -Path $paths.Audit -EventName 'fix' -Data @{ playbook = $res.PlaybookId; runId = $res.RunId; state = $res.State; scheduled = [bool]$Job.PreConsent; dryRun = [bool]$ctx.DryRun })
            if ($res.State -eq 'Fixed') {
                Add-SallahaFollowUp -State $ctx.State -PlaybookId $res.PlaybookId -RunId $res.RunId -Hours ([double]$cfg.FollowUpHours)
                $res.Mail = Send-SallahaAutoFixedMail -Ctx $ctx -Result $res
                $stat = Write-SallahaStatRecord -Config $cfg -Result $res -Mail ([string]$res.Mail) -QueuePath $sq
                Write-SallahaLog -LogDir $paths.Logs -Event 'autofixed-mail' -Data @{ runId = $res.RunId; playbook = $res.PlaybookId; result = [string]$res.Mail; stats = $stat }
            } elseif (@('NeedsIT', 'RolledBack', 'RollbackFailed') -contains $res.State -and @('devices.report', 'updates.check') -notcontains $res.PlaybookId) {
                # IT wants to know which fixes fail on real PCs (central stats share only; no user text)
                [void](Write-SallahaStatRecord -Config $cfg -Result $res -Kind 'fix-failed' -QueuePath $sq)
            }
            $out.Result = $res
        }
        'undo' {
            # the user pressed Undo after a fix: put the moved items (or the backed-up settings) back
            $pb = $playbooks[[string]$Job.PlaybookId]
            if (-not $pb) { throw "Unknown playbook: $($Job.PlaybookId)" }
            $ok = $false
            if ($ctx.DryRun) { $ok = $true }
            else {
                # apps can hold their cache for a while after they close (Teams' WebView2 helpers): try for about a minute
                for ($try = 1; $try -le 12 -and -not $ok; $try++) {
                    if ($try -gt 1) { Start-Sleep -Seconds 5 }
                    try {
                        if ($pb.ContainsKey('Rollback') -and $pb.Rollback -is [scriptblock]) { $ok = [bool](& $pb.Rollback $ctx @($Job.Undo)) }
                        else { $ok = [bool](Restore-SallahaQuarantine -Undo @($Job.Undo)) }
                    } catch { $ok = $false }
                }
            }
            $out.Undone = $ok; $out.PlaybookId = [string]$Job.PlaybookId; $out.Tries = $try - 1
            Write-SallahaLog -LogDir $paths.Logs -Event 'undo' -Data @{ playbook = [string]$Job.PlaybookId; runId = [string]$Job.RunId; ok = $ok; tries = ($try - 1) }
            [void](Add-SallahaAuditRecord -Path $paths.Audit -EventName 'undo' -Data @{ playbook = [string]$Job.PlaybookId; runId = [string]$Job.RunId; ok = $ok })
            [void](Write-SallahaStatRecord -Config $cfg -Kind 'undo' -Topic ([string]$Job.PlaybookId) -State $(if ($ok) { 'ok' } else { 'failed' }) -QueuePath $sq)
            if ($ok -and $ctx.State.ContainsKey('FollowUps')) { $ctx.State.FollowUps = @(@($ctx.State.FollowUps) | Where-Object { $_ -and [string]$_.runId -ne [string]$Job.RunId }) }
        }
        'feedback' {
            # "Did it work?" right after a fix, or the 24-hour follow-up. Only the answer is recorded.
            $kind = 'feedback'; if ($Job.FollowUp) { $kind = 'followup' }
            [void](Write-SallahaStatRecord -Config $cfg -Kind $kind -Topic ([string]$Job.PlaybookId) -State ([string]$Job.Answer) -QueuePath $sq)
            Write-SallahaLog -LogDir $paths.Logs -Event $kind -Data @{ playbook = [string]$Job.PlaybookId; runId = [string]$Job.RunId; answer = [string]$Job.Answer }
            [void](Add-SallahaAuditRecord -Path $paths.Audit -EventName $kind -Data @{ playbook = [string]$Job.PlaybookId; answer = [string]$Job.Answer })
        }
        'itstats' {
            # IT console: last N days from the statistics share (counts only)
            $sp = [string]$cfg.StatsSharePath; if (-not $sp) { throw 'StatsSharePath is not set' }
            $files = @(Get-ChildItem -LiteralPath $sp -Filter '*.jsonl' -File -ErrorAction Stop | ForEach-Object { $_.FullName })
            $days = 7; if ($Job.Days) { $days = [int]$Job.Days }
            $recs = Import-SallahaStatRecords -Files $files -From ((Get-Date).Date.AddDays(-$days + 1)) -To ((Get-Date).Date.AddDays(1))
            $topics = @($playbooks.Keys)
            $out.Summary = Get-SallahaStatsSummary -Records $recs -MinutesPerFix @{ default = [int]$cfg.MinutesPerFix } -OutageHosts ([int]$cfg.OutageHosts) -PlaybookTopics $topics
        }
        'report' {
            # weekly (HTML) or monthly (HTML + PDF through Edge's own print-to-PDF) report for the IT manager
            $sp = [string]$cfg.StatsSharePath; if (-not $sp) { throw 'StatsSharePath is not set' }
            $files = @(Get-ChildItem -LiteralPath $sp -Filter '*.jsonl' -File -ErrorAction Stop | ForEach-Object { $_.FullName })
            $today = (Get-Date).Date
            if ($Job.Period -eq 'monthly') { $to = $today.AddDays(1 - $today.Day); $from = $to.AddMonths(-1); if ($today.Day -ge 25) { $from = $today.AddDays(1 - $today.Day); $to = $today.AddDays(1) }; $title = 'Sallaha monthly report - ' + $from.ToString('MMMM yyyy', [Globalization.CultureInfo]::InvariantCulture) }
            else { $to = $today.AddDays(1); $from = $to.AddDays(-7); $title = 'Sallaha weekly report' }
            $recs = Import-SallahaStatRecords -Files $files -From $from -To $to
            $sum = Get-SallahaStatsSummary -Records $recs -MinutesPerFix @{ default = [int]$cfg.MinutesPerFix } -OutageHosts ([int]$cfg.OutageHosts) -PlaybookTopics @($playbooks.Keys)
            $html = ConvertTo-SallahaReportHtml -Summary $sum -Title $title -From $from -To $to -Version $ver
            $dir = Join-Path ([Environment]::GetFolderPath('MyDocuments')) 'Sallaha Reports'
            if ($Job.OutDir) { $dir = [string]$Job.OutDir }
            if (-not (Test-Path -LiteralPath $dir)) { [void](New-Item -ItemType Directory -Path $dir -Force) }
            $base = Join-Path $dir ('Sallaha-' + [string]$Job.Period + '-' + $from.ToString('yyyy-MM-dd') + '_' + $to.AddDays(-1).ToString('yyyy-MM-dd'))
            Write-SallahaTextFile -Path ($base + '.html') -Text $html
            $out.File = $base + '.html'; $out.Pdf = $false
            if ($Job.Period -eq 'monthly') {
                $edge = @(@("${env:ProgramFiles(x86)}\Microsoft\Edge\Application\msedge.exe", "$env:ProgramFiles\Microsoft\Edge\Application\msedge.exe") | Where-Object { $_ -and (Test-Path -LiteralPath $_) }) | Select-Object -First 1
                if ($edge) {
                    $pdf = $base + '.pdf'
                    $uri = ([System.Uri]($base + '.html')).AbsoluteUri
                    $pr = Start-Process -FilePath $edge -ArgumentList @('--headless', '--disable-gpu', '--no-pdf-header-footer', ('--print-to-pdf="' + $pdf + '"'), $uri) -PassThru -WindowStyle Hidden
                    if (-not $pr.WaitForExit(60000)) { try { $pr.Kill() } catch { } }
                    if (Test-Path -LiteralPath $pdf) { $out.File = $pdf; $out.Pdf = $true }
                }
            }
            Write-SallahaLog -LogDir $paths.Logs -Event 'report' -Data @{ period = [string]$Job.Period; records = $sum.Records; pdf = [bool]$out.Pdf }
        }
        'approve' {
            # IT approves a suggested no-code playbook: the shipped template is checked and copied to <NoCodePlaybooksPath>\approved
            $ncp = Get-SallahaPolicyValue -Name 'NoCodePlaybooksPath'; if (-not $ncp) { $ncp = [string]$cfg.NoCodePlaybooksPath }
            if (-not $ncp) { throw 'NoCodePlaybooksPath is not set' }
            $name = [string]$Job.Template
            if ($name -notmatch '^nc\.[a-z0-9-]{2,30}\.json$') { throw 'bad template name' }
            $src = Join-Path $AppRoot ('config\nocode\' + $name)
            $def = Read-SallahaJson -Path $src
            $t = Test-SallahaNoCodeDefinition -Def $def -KillableProcesses @($cfg.KillableProcesses)
            if (-not $t.Ok) { throw ('template is not valid: ' + ($t.Errors -join '; ')) }
            $dst = Join-Path $ncp 'approved'; if (-not (Test-Path -LiteralPath $dst)) { [void](New-Item -ItemType Directory -Path $dst -Force) }
            Copy-Item -LiteralPath $src -Destination (Join-Path $dst $name) -Force
            $out.Approved = [string]$def['id']
            Write-SallahaLog -LogDir $paths.Logs -Event 'nocode-approved' -Data @{ id = [string]$def['id'] }
            [void](Add-SallahaAuditRecord -Path $paths.Audit -EventName 'nocode-approved' -Data @{ id = [string]$def['id']; by = [string]$env:USERNAME })
        }
        'diagnostics' {
            $snap = @{}; try { $snap = & $plat.Snapshot } catch { }
            try { $ni = & $plat.GetNetInfo; if ($ni) { $snap.ip = [string]$ni.IP; $snap.gateway = [string]$ni.Gateway; $snap.dns = [string]$ni.Dns } } catch { }
            try { $dk = & $plat.GetDisk; $snap.disk = ('{0} GB free of {1} GB' -f $dk.FreeGB, $dk.SizeGB) } catch { }
            try { $snap.uptime = ('{0} days since restart' -f [math]::Round([double](& $plat.GetUptimeDays), 1)) } catch { }
            $out.Snapshot = $snap
        }
        'checks' {
            if ($Job.Housekeeping) {
                [void](Remove-SallahaOldFiles -Dir $paths.Logs -Days $cfg.LogRetentionDays -Filter '*.jsonl')
                [void](Remove-SallahaOldFiles -Dir $paths.Quarantine -Days $cfg.QuarantineRetentionDays)
                [void](Remove-SallahaOldFiles -Dir $paths.Reports -Days 30)
            }
            # IT announcements (read even when fixes are paused: a notice is still useful)
            $out.Announcements = @()
            $ap = Get-SallahaPolicyValue -Name 'AnnouncementsPath'; if (-not $ap) { $ap = [string]$cfg.AnnouncementsPath }
            if ($ap) {
                $ar = & $plat.ReadAnnouncements $ap
                $known = @($Job.KnownTopics)
                if ($ar.Text) { $out.Announcements = @(ConvertTo-SallahaAnnouncements -Json $ar.Text -KnownTopics $known -SiteName ([string]$cfg.SiteName)) }
                if ($ar.Error -and $ctx.State.Notified['ann-error'] -ne $ar.Error) { $ctx.State.Notified['ann-error'] = $ar.Error; Write-SallahaLog -LogDir $paths.Logs -Event 'announcements' -Data @{ error = $ar.Error } }
                foreach ($a in @($out.Announcements)) {
                    if (-not $ctx.State.AnnouncementsSeen.ContainsKey($a.Id)) { $ctx.State.AnnouncementsSeen[$a.Id] = (Get-Date).ToString('o'); $out.Notifications += @{ MessageKey = 'notify.announcement'; Args = @($a.Title); PlaybookId = $null } }
                }
                foreach ($k in @($ctx.State.AnnouncementsSeen.Keys)) { try { if (((Get-Date) - (ConvertTo-SallahaDate $ctx.State.AnnouncementsSeen[$k])).TotalDays -gt 7) { $ctx.State.AnnouncementsSeen.Remove($k) } } catch { $ctx.State.AnnouncementsSeen.Remove($k) } }
            }
            # request status written by IT (tools\Export-RequestStatus.ps1); only refs this PC created are ever shown
            $out.StatusRead = $false
            if ($ap -and @($ctx.State.Requests).Count -gt 0) {
                try {
                    $sr = & $plat.ReadAnnouncements $ap 'request-status.json'
                    if ($sr.Text) { $out.StatusRead = $true; [void](Update-SallahaRequestStatus -State $ctx.State -Statuses @(ConvertTo-SallahaRequestStatus -Json $sr.Text)) }
                } catch { }
            }
            $out.Requests = @(Get-SallahaRequestView -State $ctx.State -StatusFileRead ([bool]$out.StatusRead))
            $sent = Send-SallahaStatQueue -Config $cfg -QueuePath $sq
            if ($sent -gt 0) { Write-SallahaLog -LogDir $paths.Logs -Event 'stats-queue-sent' -Data @{ lines = $sent } }
            $qn = @(Read-SallahaQueue -Path $paths.Queue)
            if ($qn.Count -gt 0) {
                $qh = [string]$qn[0]['Host']; $ok = $true
                if ($qh) { try { $ok = [bool](& $plat.TcpTest $qh 443 3000) } catch { $ok = $false } }
                if ($ok -and (Test-SallahaNotifyAllowed -State $ctx.State -Key 'queue' -CooldownMinutes 60)) { $out.Notifications += @{ MessageKey = 'notify.queue'; Args = @($qn.Count) } }
            }
            foreach ($f in @(Get-SallahaDueFollowUps -State $ctx.State)) { $out.Notifications += @{ MessageKey = 'notify.followup'; Args = @(('pb.' + [string]$f.playbook)); FollowUp = @{ PlaybookId = [string]$f.playbook; RunId = [string]$f.runId } } }
            if ($out.KillSwitch) { break }
            if ($Job.Housekeeping) { $ctx.FreshPassword = $true }   # first check after start: the user may have changed the password since
            $findings = Invoke-SallahaChecks -Context $ctx
            $pw = @($findings | Where-Object { $_.Check -eq 'password' }) | Select-Object -First 1
            if ($pw -and $pw.ContainsKey('Data')) { $out.Password = $pw.Data }
            # v3 Home page lists these (no user text in them: check ids, message keys and short technical details)
            $out.Findings = @($findings | ForEach-Object { @{ Check = [string]$_.Check; Problem = [bool]$_.Problem; Playbook = [string]$_.Playbook; MessageKey = [string]$_.MessageKey; Detail = [string]$_.Detail } })
            # ---- v4 health score (0-100) and one 'health' statistic a day
            $pwDays = $null; if ($pw -and $pw.ContainsKey('Data') -and $pw.Data -and $pw.Data.ContainsKey('Days')) { $pwDays = $pw.Data.Days }
            $failed7 = 0
            try { foreach ($lf in @(Get-ChildItem -LiteralPath $paths.Logs -Filter 'sallaha-*.jsonl' -ErrorAction SilentlyContinue | Where-Object { $_.LastWriteTime -gt (Get-Date).AddDays(-7) })) {
                    foreach ($ln in [System.IO.File]::ReadAllLines($lf.FullName)) { if ($ln -match '"event":"transition"' -and $ln -match '"to":"(RolledBack|RollbackFailed)"') { $failed7++ } } } } catch { }
            $out.Health = Get-SallahaHealthScore -Findings @($out.Findings) -PasswordDays $pwDays -FailedFixes $failed7
            $today = (Get-Date).ToString('yyyy-MM-dd')
            if ([string]$ctx.State['HealthSentOn'] -ne $today) {
                $hs = Write-SallahaStatRecord -Config $cfg -Kind 'health' -Topic 'score' -State ([string]$out.Health.Score) -QueuePath $sq
                if ($hs -eq 'written' -or $hs -eq 'queued' -or $hs -like 'skipped*') { $ctx.State['HealthSentOn'] = $today }
            }
            # device names can be personal (a Bluetooth headset name): the log keeps only how many
            Write-SallahaLog -LogDir $paths.Logs -Event 'checks' -Data @{ findings = @($findings | ForEach-Object { if ($_.Check -eq 'devices') { $dc = 0; if ($_.ContainsKey('Data') -and $_.Data) { $dc = $_.Data['Count'] }; "devices=$($_.Problem):count $dc" } else { "$($_.Check)=$($_.Problem):$($_.Detail)" } }) }
            foreach ($f in @($findings | Where-Object { $_.Problem })) {
                if ($f.ContainsKey('Notify') -and -not $f.Notify) { continue }   # v4.1 devices/restart: one balloon a day, Home still lists it
                $pb = $null; if ($f.Playbook) { $pb = $playbooks[$f.Playbook] }
                $enabled = ($pb -and @($cfg.EnabledFixes) -contains $pb.Id)
                if ($enabled -and $pb.SilentSafe -and $cfg.AllowSilentFixes) {
                    $res = Invoke-SallahaPlaybook -Playbook $pb -Context $ctx -ConsentProvider $null
                    if ($res.State -eq 'Fixed') {
                        $mr = Send-SallahaAutoFixedMail -Ctx $ctx -Result $res
                        $stat = Write-SallahaStatRecord -Config $cfg -Result $res -Mail ([string]$mr) -QueuePath $sq
                        Write-SallahaLog -LogDir $paths.Logs -Event 'autofixed-mail' -Data @{ runId = $res.RunId; playbook = $res.PlaybookId; result = [string]$mr; stats = $stat }
                        [void](Add-SallahaAuditRecord -Path $paths.Audit -EventName 'fix' -Data @{ playbook = $res.PlaybookId; runId = $res.RunId; state = $res.State; silent = $true })
                        $out.Notifications += @{ MessageKey = 'notify.fixed.silent'; Args = @($pb.TitleKey); PlaybookId = $null }
                        continue
                    }
                    if ($res.State -eq 'NeedsIT' -and (Test-SallahaNotifyAllowed -State $ctx.State -Key $f.Check -CooldownMinutes $cfg.NotifyCooldownMinutes)) {
                        $out.Notifications += @{ MessageKey = $f.MessageKey; Args = @($f.Detail -replace '^unreachable: ', ''); PlaybookId = $pb.Id; Result = $res }
                    }
                    continue
                }
                # the UI shows one balloon per cycle: when another one is already queued, try these again next cycle
                if (@('devices', 'restart') -contains $f.Check -and @($out.Notifications).Count -gt 0) { continue }
                if (-not (Test-SallahaNotifyAllowed -State $ctx.State -Key $f.Check -CooldownMinutes $cfg.NotifyCooldownMinutes)) { continue }
                $nargs = @(); if ($f.Check -eq 'uptime' -or $f.Check -eq 'password') { $nargs = @(($f.Detail -replace '[^0-9.]', '')) }
                if ($f.Check -eq 'devices') { $nargs = @(('device.kind.' + [string]$f.Data['Kind']), [string]$f.Detail) }
                $pid2 = $null; if ($enabled) { $pid2 = $pb.Id }
                $out.Notifications += @{ MessageKey = $f.MessageKey; Args = $nargs; PlaybookId = $pid2 }
                # v4.1: remember what was announced only once a balloon is really queued
                if ($f.Check -eq 'devices') { $ctx.State['DevicesNotifiedSig'] = [string]$f.Data['Sig'] }
                if ($f.Check -eq 'restart') { $ctx.State['RestartNotifiedOn'] = (Get-Date).ToString('yyyy-MM-dd', [Globalization.CultureInfo]::InvariantCulture) }
            }
        }
        'ticket' {
            $res = $Job.Result
            if (-not $cfg.HelpdeskMailbox -and -not (Test-SallahaPortalUrl ([string]$cfg.TicketPortalUrl))) { $out.Ticket = 'none'; break }
            $snap = @{}; try { $snap = & $plat.Snapshot } catch { }
            $ref = New-SallahaRequestRef   # v4.1: the same SAL-R reference as Ask IT requests, so My requests can follow it
            $m = New-SallahaEmail -Kind Ticket -Result $res -Config $cfg -UserText ([string]$Job.UserText) -Snapshot $snap -Ref $ref
            if (-not (Test-Path -LiteralPath $paths.Reports)) { [void](New-Item -ItemType Directory -Path $paths.Reports -Force) }
            $file = Join-Path $paths.Reports ("Sallaha-report-$($res.RunId).txt")
            Write-SallahaTextFile -Path $file -Text $m.AttachmentText
            $pt = Open-SallahaPortalTicket -Plat $plat -Cfg $cfg -Mail $m -ReportsDir $paths.Reports
            if ($pt) { $out.Ticket = 'portal'; $out.Copied = [bool]$pt.Copied; $r = 'portal' }
            else {
            # Use classic Outlook COM only when classic Outlook is already running: otherwise COM would start a hidden
            # classic Outlook (bad for New Outlook users). mailto: opens whatever mail app the user actually uses.
            $r = 'no-outlook'
            if (@(& $plat.GetProcesses @('OUTLOOK')).Count -gt 0) { $r = & $plat.OutlookMail $m.To $m.Subject $m.Body $file -DisplayOnly }
            if ($r -ne 'displayed') {
                [void](& $plat.OpenMailto $m.To $m.Subject $m.Body)
                [void](& $plat.OpenFolder $paths.Reports)
                $out.Ticket = 'mailto'
            } else { $out.Ticket = 'outlook' }
            }
            Register-SallahaRequest -State $ctx.State -Ref $ref -TopicId ('fix:' + [string]$res.PlaybookId) -Via ([string]$out.Ticket)
            $out.RequestRef = $ref
            $out.Requests = @(Get-SallahaRequestView -State $ctx.State)
            [void](Add-SallahaAuditRecord -Path $paths.Audit -EventName 'request' -Data @{ topic = ('fix:' + [string]$res.PlaybookId); via = [string]$out.Ticket })
            Write-SallahaLog -LogDir $paths.Logs -Event 'ticket' -Data @{ runId = $res.RunId; via = $out.Ticket; outlook = $r }
            if ($out.Ticket -eq 'portal') { [void](Write-SallahaStatRecord -Config $cfg -Kind 'ticket' -Topic 'from-fix' -QueuePath $sq) }
        }
        'launch' {
            # v4.1: fixed launches only (Windows Update settings, Office's own updater). Sallaha installs nothing itself.
            $tg = [string]$Job.Target
            if (-not (Test-SallahaLaunchTarget $tg)) { throw "Launch target not allowed: $tg" }
            # off when IT turned Sallaha off, in a dry run, or when the check that offers this button is not enabled
            $need = @('updates.check'); if ($tg -eq 'windowsupdate') { $need = @('updates.check', 'devices.report') }
            $allowed = (@($cfg.EnabledFixes) | Where-Object { $need -contains $_ }).Count -gt 0
            if ($out.KillSwitch -or $ctx.DryRun -or -not $allowed) {
                $out.Target = $tg; $out.Launched = $false; $out.Blocked = $true; $out.BlockReason = $(if ($ctx.DryRun -and -not $out.KillSwitch) { 'dryrun' } else { 'off' })
                Write-SallahaLog -LogDir $paths.Logs -Event 'launch' -Data @{ target = $tg; ok = $false; why = 'blocked' }
                break
            }
            $ok = $false; $why = ''
            if ($tg -eq 'windowsupdate') { $ok = [bool](& $plat.Start 'ms-settings:windowsupdate') }
            elseif ($tg -eq 'officeupdate') {
                $o = & $plat.GetOfficeC2R
                if ($o -and $o.Present -and $o.Client -and -not $o.Managed) { $ok = [bool](& $plat.Start ([string]$o.Client) '/update user') }
                elseif ($o -and $o.Managed) { $why = 'office-updates-managed-by-it' } else { $why = 'office-c2r-not-found' }
            }
            $out.Target = $tg; $out.Launched = $ok
            [void](Add-SallahaAuditRecord -Path $paths.Audit -EventName 'launch' -Data @{ target = $tg; ok = $ok; why = $why })
            Write-SallahaLog -LogDir $paths.Logs -Event 'launch' -Data @{ target = $tg; ok = $ok; why = $why }
        }
        'ticket2' {
            # smart ticket: the user already reviewed the preview in Sallaha. A chosen team always goes by e-mail to that team's mailbox.
            $teamId = [string]$Job.TeamId
            if (-not $teamId -and -not $cfg.HelpdeskMailbox -and -not (Test-SallahaPortalUrl ([string]$cfg.TicketPortalUrl))) { $out.Ticket = 'none'; break }
            $tk = Import-SallahaTickets -Path (Join-Path $AppRoot 'config\tickets.json')
            if (-not $tk.Valid -or -not $tk.Topics.ContainsKey([string]$Job.TopicId)) { throw "Unknown ticket topic: $($Job.TopicId)" }
            $snap = @{}; try { $snap = & $plat.Snapshot } catch { }
            $ref = New-SallahaRequestRef
            $m = New-SallahaTicketEmail -TopicId ([string]$Job.TopicId) -Topic $tk.Topics[[string]$Job.TopicId] -Values $Job.Values -Description ([string]$Job.Description) `
                    -Config $cfg -Result $Job.Result -Snapshot $snap -AnnouncementId ([string]$Job.AnnouncementId) -Version $ver -TeamId $teamId -Ref $ref
            if (-not (Test-Path -LiteralPath $paths.Reports)) { [void](New-Item -ItemType Directory -Path $paths.Reports -Force) }
            $file = Join-Path $paths.Reports ('Sallaha-request-' + (New-SallahaRunId) + '.txt')
            Write-SallahaTextFile -Path $file -Text $m.AttachmentText
            $pt = $null
            if (-not $teamId -and (Test-SallahaPortalUrl ([string]$cfg.TicketPortalUrl))) {
                # v4 offline queue: the portal cannot be reached -> keep the request on this PC and offer it again later
                $ph = ([System.Uri][string]$cfg.TicketPortalUrl).Host
                $reach = $true; try { $reach = [bool](& $plat.TcpTest $ph 443 3000) } catch { }
                if (-not $reach) {
                    [void](Add-SallahaQueuedRequest -Path $paths.Queue -Request @{ TopicId = [string]$Job.TopicId; Values = $Job.Values; Description = [string]$Job.Description; Host = $ph })
                    $out.Ticket = 'queued'
                    Write-SallahaLog -LogDir $paths.Logs -Event 'ticket2' -Data @{ topic = [string]$Job.TopicId; via = 'queued' }
                    [void](Add-SallahaAuditRecord -Path $paths.Audit -EventName 'request-queued' -Data @{ topic = [string]$Job.TopicId })
                    break
                }
            }
            if (-not $teamId) { $pt = Open-SallahaPortalTicket -Plat $plat -Cfg $cfg -Mail $m -ReportsDir $paths.Reports }
            if ($pt) { $out.Ticket = 'portal'; $out.Copied = [bool]$pt.Copied; $r = 'portal' }
            else {
                $r = 'no-outlook'
                if (@(& $plat.GetProcesses @('OUTLOOK')).Count -gt 0) {
                    if ([string]$cfg.TicketSendMode -eq 'send') { $r = & $plat.OutlookMail $m.To $m.Subject $m.Body $file -KeepSentCopy -Cc ([string]$m.Cc) }
                    if ($r -ne 'sent') { $r = & $plat.OutlookMail $m.To $m.Subject $m.Body $file -DisplayOnly -Cc ([string]$m.Cc) }
                }
                if ($r -eq 'sent') { $out.Ticket = 'sent' }
                elseif ($r -eq 'displayed') { $out.Ticket = 'outlook' }
                else { [void](& $plat.OpenMailto $m.To $m.Subject $m.Body ([string]$m.Cc)); [void](& $plat.OpenFolder $paths.Reports); $out.Ticket = 'mailto' }
            }
            Register-SallahaTicket -State $ctx.State -TopicId ([string]$Job.TopicId)
            Register-SallahaRequest -State $ctx.State -Ref $ref -TopicId ([string]$Job.TopicId) -Via ([string]$out.Ticket)
            $out.RequestRef = $ref
            $out.Requests = @(Get-SallahaRequestView -State $ctx.State)
            [void](Add-SallahaAuditRecord -Path $paths.Audit -EventName 'request' -Data @{ topic = [string]$Job.TopicId; team = $teamId; via = [string]$out.Ticket })
            Write-SallahaLog -LogDir $paths.Logs -Event 'ticket2' -Data @{ team = $teamId; topic = [string]$Job.TopicId; via = $out.Ticket; outlook = [string]$r; announcement = [string]$Job.AnnouncementId }
            if ($out.Ticket -eq 'portal') { [void](Write-SallahaStatRecord -Config $cfg -Kind 'ticket' -Topic ([string]$Job.TopicId) -QueuePath $sq) }
            elseif ($teamId) {
                $tst = 'MailPrepared'; if ($out.Ticket -eq 'sent') { $tst = 'SentToTeam' }
                [void](Write-SallahaStatRecord -Config $cfg -Kind 'ticket' -Topic ([string]$Job.TopicId + '>' + $teamId) -State $tst -QueuePath $sq)
            }
        }
    }
    Save-SallahaState -Path $paths.State -State $ctx.State
} catch {
    $out.Ok = $false; $out.Error = $_.Exception.Message
    try { Write-SallahaLog -LogDir (Get-SallahaPaths).Logs -Event 'worker-error' -Level 'error' -Data @{ kind = $Job.Kind; error = $_.Exception.Message } } catch { }
}
$Sync.Result = $out
