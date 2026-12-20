<# Live UI check for v4 on the real laptop (Windows PowerShell 5.1, STA). Safe by design:
   - DryRun: nothing on the PC is changed (unless -RealFix: one reversible Teams cache fix when Teams is closed, then Undo)
   - its own data folder in %TEMP% (first-run welcome and privacy are shown; the real Sallaha data is not touched)
   - no request is submitted, no e-mail is prepared or sent; consent is answered "Not now" (or "Fix it" in -RealFix)
   - statistics go to a temp folder; the IT console reads only records this run wrote (no invented numbers)
   Usage: powershell -STA -File tools\Live-UIv4.ps1 [-Lang en|ar-EG] [-Theme light|dark] [-RealFix [-UndoRetry]] [-Demo]
   -UndoRetry: a real (not dry-run) no-code fix moves a test folder in this run's temp data folder to quarantine; this script then
     holds one of its files open so the first Undo fails, lets go and presses Try again (nothing outside %TEMP% is touched)
   Output: _results\ui-v4-<tag>.txt and docs\screenshots\v4-<step>-<tag>.jpg #>
param([string]$Lang = 'en', [string]$Theme = 'light', [switch]$RealFix, [switch]$Demo, [switch]$UndoRetry)
$ErrorActionPreference = 'Continue'
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase, System.Xaml
$root = Split-Path -Parent $PSScriptRoot
if ($UndoRetry) { $RealFix = $false }
# long path: %TEMP% can be an 8.3 short name (C:\Users\MOHAME~1.KOT\...), and Sallaha's guard refuses moves under such paths
$tempRoot = Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) 'Temp'
$work = Join-Path $tempRoot ('SallahaV4Live-' + $Lang + '-' + $Theme + $(if ($RealFix) { '-real' } elseif ($UndoRetry) { '-undo' } else { '' }))
if (Test-Path $work) { Remove-Item $work -Recurse -Force }
New-Item -ItemType Directory $work -Force | Out-Null
Copy-Item -Path (Join-Path $root 'app') -Destination $work -Recurse -Force
$app = Join-Path $work 'app'
$stats = Join-Path $work 'stats'; $central = Join-Path $work 'central'
New-Item -ItemType Directory $stats, $central -Force | Out-Null
# invented demo teams only (no real staff e-mail anywhere); this user is listed as IT staff so the IT console shows
$roster = @{ version = 1; itStaff = @([string]$env:USERNAME); teams = @(
    @{ Id = 'tech-support'; Name = @{ en = 'Technical Support'; ar = 'Technical Support' }; Members = @('tech.one@company.example', 'tech.two@company.example') },
    @{ Id = 'sap-sales'; Name = @{ en = 'SAP Sales'; ar = 'SAP Sales' }; Members = @('sap.sales.one@company.example') }) }
[IO.File]::WriteAllText((Join-Path $central 'roster.json'), ($roster | ConvertTo-Json -Depth 6))
$cp = Join-Path $app 'config\sallaha.config.json'
$cj = [IO.File]::ReadAllText($cp, [Text.Encoding]::UTF8) | ConvertFrom-Json
$cj.HelpdeskMailbox = 'servicedesk@company.example'; $cj.SendAutoFixedEmails = $false; $cj.SiteName = 'Head Office'
$cj | Add-Member -NotePropertyName TicketTeams -NotePropertyValue @() -Force
if ($UndoRetry) {
    # an IT-approved no-code playbook that only moves a test folder inside this run's own data folder
    $nca = Join-Path $central 'nocode\approved'; New-Item -ItemType Directory $nca -Force | Out-Null
    [IO.File]::WriteAllText((Join-Path $nca 'nc.undo-test.json'), '{ "id": "nc.undo-test", "title": { "en": "Undo test folder", "ar": "Undo test folder" }, "topics": ["software-problem"], "steps": [ { "do": "moveToQuarantine", "path": "%LOCALAPPDATA%\\SallahaUndoTest\\Cache\\Data" } ] }')
    $cj | Add-Member -NotePropertyName NoCodePlaybooksPath -NotePropertyValue (Join-Path $central 'nocode') -Force
}
$cj.StatsSharePath = $stats; $cj.RosterPath = $central; $cj.AllowLocalSharePaths = $true; $cj.Theme = $Theme; $cj.Language = $Lang
[IO.File]::WriteAllText($cp, ($cj | ConvertTo-Json -Depth 8), (New-Object Text.UTF8Encoding($true)))
New-Item -ItemType Directory (Join-Path $root '_results'), (Join-Path $root 'docs\screenshots') -Force | Out-Null

Import-Module (Join-Path $app 'src\Sallaha.Core.psm1') -Global -Force -DisableNameChecking
Import-Module (Join-Path $app 'src\Sallaha.Ops.psm1') -Global -Force -DisableNameChecking
Import-Module (Join-Path $app 'src\Sallaha.Platform.psm1') -Global -Force -DisableNameChecking
Import-Module (Join-Path $app 'src\Sallaha.Checks.psm1') -Global -Force -DisableNameChecking
$global:UiMod = Import-Module (Join-Path $app 'ui\Sallaha.Wpf.psm1') -Global -Force -PassThru -DisableNameChecking
$cfgRes = Import-SallahaConfig -Path $cp
$tag = $(if ($Lang -eq 'ar-EG') { 'ar' } else { 'en' }); if ($Theme -eq 'dark') { $tag += '-dark' }; if ($RealFix) { $tag = 'realfix' }; if ($UndoRetry) { $tag = 'undoretry' }; if ($env:SALLAHA_LIVE_TAG) { $tag = ($env:SALLAHA_LIVE_TAG -replace '[^A-Za-z0-9_-]', '') }; if ($Demo) { $tag += '-demo' }
$global:UiOut = Join-Path $root "_results\ui-v4-$tag.txt"; $global:ShotDir = Join-Path $root 'docs\screenshots'; $global:Tag = $tag
"Sallaha v4 UI check $(Get-Date -Format s) PS=$($PSVersionTable.PSVersion) lang=$Lang theme=$Theme realFix=$RealFix configValid=$($cfgRes.Valid) $(@($cfgRes.Errors) -join ';')" | Out-File $global:UiOut -Encoding utf8
function global:UiNote([string]$s) { ('{0:HH:mm:ss}  {1}' -f (Get-Date), $s) | Out-File $global:UiOut -Append -Encoding utf8 }
function global:Check([bool]$ok, [string]$what) { if ($ok) { UiNote "     OK   $what" } else { UiNote "     FAIL $what" } }
$strings = Read-SallahaJson -Path (Join-Path $app "config\strings.$Lang.json"); $stringsEn = Read-SallahaJson -Path (Join-Path $app 'config\strings.en.json')
$global:Str = $strings
# the window AND its background worker use a throw-away data folder (the worker runspace inherits this variable)
if (-not $RealFix) { $env:LOCALAPPDATA = Join-Path $work 'Local' }   # -UndoRetry too: its test folder lives there
$paths = Get-SallahaPaths
$global:PrefsExisted = Test-Path -LiteralPath $paths.Prefs   # real-fix run: the welcome this run accepts is undone at the end
foreach ($d in @($paths.Logs, $paths.Quarantine, $paths.Reports)) { New-Item -ItemType Directory $d -Force | Out-Null }
if ($UndoRetry) {
    $global:UndoDir = Join-Path $env:LOCALAPPDATA 'SallahaUndoTest\Cache\Data'; New-Item -ItemType Directory $global:UndoDir -Force | Out-Null
    1..5 | ForEach-Object { [IO.File]::WriteAllText((Join-Path $global:UndoDir "f$_.bin"), ('x' * 1000)) }
}
$global:StatsDir = $stats; $global:AuditPath = $paths.Audit; $global:ThemeV4 = $Theme; $global:DataDirV4 = $paths.Data

$S = @()
$S += @{ Name = 'welcome'; Wait = { param($s) $s.Visible -and $s.Welcome -and $s.WelcomeStep -eq 1 }; Shot = 'welcome'
         Note = { param($s) Check ($s.Theme -eq $global:ThemeV4) "theme=$($s.Theme)"; Check ($s.Credit -eq 'By Mohamed Kotb | Senior Service Desk Team Lead') "credit='$($s.Credit)'"; Check ($s.Caption -notmatch ('(?i)' + (-join ([char[]](106, 117, 104, 97, 121, 110, 97))))) "caption='$($s.Caption)'"; "flow=$($s.Flow) size=$($s.Size)" } }
$S += @{ Name = 'privacy'; Do = @('welcome-next', ''); Wait = { param($s) $s.Welcome -and $s.WelcomeStep -eq 2 }; Shot = 'privacy'
         Note = { param($s) Check ($s.WelcomeTitle -eq $global:Str['privacy.title']) "title='$($s.WelcomeTitle)'"; '' } }
$S += @{ Name = 'accepted-home'; Do = @('welcome-next', ''); Wait = { param($s) -not $s.Welcome -and $s.CheckedAt -and -not $s.Checking }; Timeout = 150; Shot = 'home'
         Note = { param($s) $hs = & $global:UiMod { @{ Vis = [bool]$script:N.HomeSign.IsVisible; Init = [string]$script:N.HomeSignInit.Text; Name = [string]$script:N.HomeSignName.Text } }; Check ($hs.Vis -and $hs.Init -eq 'MK' -and $hs.Name -eq 'By Mohamed Kotb') "name shown on Home (once, not in the rail) (initials $($hs.Init))"; Check ($s.Health -ge 0 -and $s.Health -le 100) "health=$($s.Health)"; Check ($s.IsIt) 'IT console visible for IT staff (central roster)'; Check ([bool](Test-Path (Join-Path $global:DataDirV4 'prefs.json'))) 'privacy answer saved'; $ht = & $global:UiMod { if ($script:Health -and $script:N.StatsPanel.Children.Count -ge 4) { @($script:N.StatsPanel.Children[3].Children[2].Text, (T 'stat.health.value' @($script:Health.Score))) } }; if ($ht) { Check ($ht[0] -eq $ht[1]) "health number settled on '$($ht[1])' after the count-up (shows '$($ht[0])')" }; "hero='$($s.HeroTitle)' needs=[$(@($s.Needs) -join ',')] clipped=[$(@($s.Clipped) -join ',')]" } }
$S += @{ Name = 'motion'; Do = @('page', 'fix'); Wait = { param($s) $s.Page -eq 'fix' }; Settle = 1.0
         Note = { param($s) $m = & $global:UiMod { @{ On = (Test-SallahaMotion); Op = [double]$script:N.PageFix.Opacity; Vis = [string]$script:N.PageFix.Visibility } }; Check ($m.Op -eq 1.0 -and $m.Vis -eq 'Visible') "page fade finished: opacity=$($m.Op) visibility=$($m.Vis)"; "motion on=$($m.On)" } }
$S += @{ Name = 'about'; Do = @('page', 'about'); Wait = { param($s) $s.Page -eq 'about' }; Shot = 'about'; Note = { param($s) "version=$($s.Version)" } }
$S += @{ Name = 'diagnostics'; Do = @('diagnostics', ''); Wait = { param($s) $s.AboutDiag.Length -gt 20 }; Timeout = 60
         Note = { param($s) Check ($s.AboutDiag -match 'Sallaha diagnostics' -and $s.AboutDiag -match [regex]::Escape([string]$env:COMPUTERNAME)) 'diagnostics text has PC name'; Check ($s.AboutDiag -match 'Device:' -and $s.AboutDiag -match 'Serial number:\s+\S+' -and $s.AboutDiag -match 'MAC address:') 'diagnostics has the Device block (serial, MAC)'; Check ($s.AboutNote.Length -gt 0) "note='$($s.AboutNote)'"; '' } }
$S += @{ Name = 'verify-log'; Do = @('verify-log', ''); Wait = { param($s) $s.AboutNote -and $s.AboutNote.StartsWith((([string]$global:Str['about.log.ok']) -split '\{0\}')[0]) }; Shot = 'about-log'
         Note = { param($s) $r = Test-SallahaAuditChain -Path $global:AuditPath; Check ($r.Ok -and $r.Count -ge 1) "audit chain ok, $($r.Count) entries"; "note='$($s.AboutNote)'" } }
$S += @{ Name = 'fix-page'; Do = @('page', 'fix'); Wait = { param($s) $s.Page -eq 'fix' }; Shot = 'fix' }
if (-not $RealFix -and -not $UndoRetry) {
    # v4.1 read-only checks on the real PC: device drivers, pending restart, Office Click-to-Run (nothing is launched or changed)
    $S += @{ Name = 'devices'; Do = @('playbook', 'devices.report'); Wait = { param($s) -not $s.Busy -and $s.Results.fix.Visible -and $s.Last -like 'devices.report:*' }; Timeout = 120; Settle = 1.5; Shot = 'devices'
             Note = { param($s) Check (@($global:Str['card.title.devices'], $global:Str['card.title.devices.ok']) -contains $s.Results.fix.Title) "device card: '$($s.Results.fix.Title)' ($($s.Last))"; "text='$($s.Results.fix.Text)' actions=[$(@($s.ResultActions) -join ',')]" } }
    $S += @{ Name = 'updates'; Do = @('playbook', 'updates.check'); Wait = { param($s) -not $s.Busy -and $s.Results.fix.Visible -and $s.Last -like 'updates.check:*' }; Timeout = 120; Settle = 1.5; Shot = 'updates'
             Note = { param($s) Check (@($global:Str['card.title.updates.restart'], $global:Str['card.title.updates.ok']) -contains $s.Results.fix.Title) "updates card: '$($s.Results.fix.Title)' ($($s.Last))"; Check (@($s.ResultActions) -contains ('fix:' + $global:Str['btn.windowsupdate'])) 'Open Windows Update offered'; "detail='$($s.Results.fix.Detail)' actions=[$(@($s.ResultActions) -join ',')]" } }
}
if ($UndoRetry) {
    $S += @{ Name = 'undo-fix'; Do = @('playbook', 'nc.undo-test'); Wait = { param($s) $s.Overlay -or ($s.Results.fix.Visible -and -not $s.Busy -and $s.Last) }; Timeout = 120; Settle = 1; Note = { param($s) "overlay=$($s.Overlay) last=$($s.Last)" } }
    $S += @{ Name = 'undo-fix-answer'; Wait = { param($s) -not $s.Overlay -and -not $s.Busy -and $s.Last }; Timeout = 120; Settle = 2; Shot = 'fixed'
             Note = { param($s) Check ($s.Last -eq 'nc.undo-test:Fixed' -and -not (Test-Path $global:UndoDir)) "real no-code fix moved the test folder to quarantine ($($s.Last))"; Check (@($s.ResultActions) -contains ('fix:' + $global:Str['undo.button'])) 'Undo offered'; "actions=[$(@($s.ResultActions) -join ',')]" } }
}
if (-not $RealFix -and -not $UndoRetry) {
    $S += @{ Name = 'consent-later'; Do = @('playbook', 'outlook.restart'); Wait = { param($s) $s.Overlay -or ($s.Results.fix.Visible -and -not $s.Busy -and $s.Last) }; Timeout = 120; Settle = 1
             Note = { param($s) if ($s.Overlay) { Check $s.ConsentLater '"Fix it later" offered on the consent card' } else { "no consent needed: $($s.Last)" } } }
    $S += @{ Name = 'schedule-slots'; Do = @('consent-later', ''); Wait = { param($s) -not $s.Overlay -or $s.Slots -ge 2 }; Shot = 'schedule'
             Note = { param($s) if ($s.Overlay) { Check ($s.Slots -ge 2) "slots=$($s.Slots)" } else { 'skipped (no overlay)' } } }
    $S += @{ Name = 'consent-no'; Do = @('consent-no', ''); Wait = { param($s) -not $s.Overlay -and -not $s.Busy }; Timeout = 60 }
    $S += @{ Name = 'followup'; Do = @('followup', 'teams.cache'); Wait = { param($s) $s.Results.home.Visible -and $s.Page -eq 'home' }; Shot = 'followup'
             Note = { param($s) "actions=[$(@($s.ResultActions) -join ',')]" } }
    $S += @{ Name = 'followup-answer'; Do = @('result', ('home|' + $strings['followup.yes'])); Wait = { param($s) -not $s.Busy -and $s.Results.home.Title -eq $global:Str['feedback.thanks.title'] }; Timeout = 60; Settle = 3
             Note = { param($s) $recs = Import-SallahaStatRecords -Files @(Get-ChildItem $global:StatsDir -Filter *.jsonl | ForEach-Object { $_.FullName }); $fu = @($recs | Where-Object { $_.Kind -eq 'followup' }); Check ($fu.Count -ge 1 -and $fu[0].State -eq 'ok' -and $fu[0].User -eq $env:USERNAME) "follow-up answer recorded with PC+user ($($fu.Count))"; '' } }
}
if ($RealFix -or $UndoRetry) {
    if ($RealFix) { $S += @{ Name = 'real-sap'; Do = @('playbook', 'teams.cache'); Wait = { param($s) $s.Overlay -or ($s.Results.fix.Visible -and -not $s.Busy -and $s.Last) }; Timeout = 120; Settle = 1; Note = { param($s) "overlay=$($s.Overlay) last=$($s.Last)" } }
    $S += @{ Name = 'real-sap-answer'; Wait = { param($s) -not $s.Overlay -and -not $s.Busy -and $s.Last }; Timeout = 180; Settle = 2; Shot = 'fixed'
             Note = { param($s) if ($s.Last -like '*:Fixed') { Check (@($s.ResultActions) -contains ('fix:' + $global:Str['feedback.yes']) -and @($s.ResultActions) -contains ('fix:' + $global:Str['undo.button'])) '"Did it work?" and Undo offered after the fix' }; "result=$($s.Last) actions=[$(@($s.ResultActions) -join ',')]" } }
    }
    $S += @{ Name = 'real-undo'; Wait = { param($s) -not $s.Busy -and ($global:RealSkip -or $s.Results.fix.Title -eq $global:Str['undo.done.title'] -or $s.Results.fix.Title -eq $global:Str['undo.fail.title']) }; Timeout = 150; Settle = 2; Shot = 'undo'
             Note = { param($s) if ($global:RealSkip) { 'skipped' } elseif ($global:UndoRetryMode) { Check ($s.Results.fix.Title -eq $global:Str['undo.fail.title'] -and @($s.ResultActions) -contains ('fix:' + $global:Str['undo.retry'])) "first Undo failed while the file was held open, Try again offered: '$($s.Results.fix.Title)' [$(@($s.ResultActions) -join ',')]"; '' } else { Check ($s.Results.fix.Title -eq $global:Str['undo.done.title']) "undo: '$($s.Results.fix.Title)'"; '' } } }
    if ($UndoRetry) {
        $S += @{ Name = 'real-undo-retry'; Wait = { param($s) -not $s.Busy -and ($global:RealSkip -or $s.Results.fix.Title -eq $global:Str['undo.done.title'] -or ($s.Results.fix.Title -eq $global:Str['undo.fail.title'] -and ((Get-Date) - $global:T0).TotalSeconds -gt 8)) }; Timeout = 150; Settle = 2; Shot = 'undo-retry'
                 Note = { param($s) if ($global:RealSkip) { 'skipped' } else { Check ($s.Results.fix.Title -eq $global:Str['undo.done.title']) "Try again put everything back: '$($s.Results.fix.Title)'"; Check ((Test-Path $global:UndoDir) -and @(Get-ChildItem $global:UndoDir -File).Count -eq 5) 'test folder back with all 5 files'; '' } } }
    }
}
$S += @{ Name = 'it-console'; Do = @('page', 'it'); Wait = { param($s) $s.Page -eq 'it' -and $s.ItStatus -and $s.ItStatus -ne $global:Str['it.loading'] }; Timeout = 60; Settle = 1.5; Shot = 'it'
         Note = { param($s) Check ($s.ItStatus -notlike ((([string]$global:Str['it.error']) -split '\{')[0] + '*')) "it status='$($s.ItStatus)'"; '' } }
$global:RepDir = Join-Path $work 'reports'
$S += @{ Name = 'weekly-report'; Do = @('it-report', ('weekly|' + $global:RepDir)); Wait = { param($s) $s.ItStatus -and $s.ItStatus -ne $global:Str['it.building'] }; Timeout = 60; Settle = 0.5
         Note = { param($s) $f = @(Get-ChildItem $global:RepDir -Filter '*weekly*.html' -ErrorAction SilentlyContinue); Check ($f.Count -eq 1 -and ([IO.File]::ReadAllText($f[0].FullName)) -match 'By Mohamed Kotb') "weekly HTML report written ($($f.Count))"; if ($f.Count) { Copy-Item $f[0].FullName (Join-Path $root "_results\report-weekly-$global:Tag.html") -Force }; "status='$($s.ItStatus)'" } }
$S += @{ Name = 'monthly-report'; Do = @('it-report', ('monthly|' + $global:RepDir)); Wait = { param($s) $s.ItStatus -and $s.ItStatus -ne $global:Str['it.building'] }; Timeout = 120; Settle = 0.5
         Note = { param($s) $f = @(Get-ChildItem $global:RepDir -Filter '*monthly*.pdf' -ErrorAction SilentlyContinue); Check ($f.Count -eq 1 -and $f[0].Length -gt 1000) "monthly PDF report written ($($f.Count))"; if ($f.Count) { Copy-Item $f[0].FullName (Join-Path $root "_results\report-monthly-$global:Tag.pdf") -Force }; "status='$($s.ItStatus)'" } }
$S += @{ Name = 'activity'; Do = @('page', 'activity'); Wait = { param($s) $s.Page -eq 'activity' }; Shot = 'activity' }
$S += @{ Name = 'ask-page'; Do = @('page', 'ask'); Wait = { param($s) $s.Page -eq 'ask' }; Shot = 'ask'; Settle = 1.0
         Note = { param($s) $a = & $global:UiMod { @{ Topics = [int]$script:N.AskTopicList.Children.Count; Copy = [bool]$script:N.HomeCopy.Content; ReqBox = ($null -ne $script:N.AskMyReqBox); ReqTitle = [string]$script:N.AskMyReqTitle.Text } }; Check ($a.Topics -ge 24) "Ask IT lists $($a.Topics) topics"; Check ($a.ReqBox -and $a.ReqTitle.Length -gt 0) "My requests block exists ('$($a.ReqTitle)')"; Check $a.Copy 'Home copy-details button exists'; '' } }
$S += @{ Name = 'small-window'; Do = @('size', 'min'); Wait = { param($s) $true }; Settle = 1.5; Shot = 'min'; Note = { param($s) Check (@($s.Clipped).Count -eq 0) "nothing clipped at the smallest size ($($s.Size)) [$(@($s.Clipped) -join ',')]"; '' } }
$global:Steps = $S; $global:Si = -1; $global:Phase = 'next'; $global:T0 = Get-Date; $global:RealSkip = $false; $global:UndoRetryMode = [bool]$UndoRetry; $global:HeldFile = $null

$global:Driver = New-Object System.Windows.Threading.DispatcherTimer; $global:Driver.Interval = [TimeSpan]::FromMilliseconds(500)
$global:Driver.Add_Tick({
    try {
        $st = $null; try { $st = Get-SallahaUiState } catch { return }
        if ($global:Phase -eq 'next') {
            $global:Si++
            if ($global:Si -ge $global:Steps.Count) { UiNote 'DONE'; $global:Driver.Stop(); Invoke-SallahaUiAction 'exit'; return }
            $s = $global:Steps[$global:Si]; UiNote "step $($global:Si + 1): $($s.Name)"
            if ($s.Name -eq 'real-sap-answer') {
                if ($st.Overlay) {
                    if (@(Get-Process -Name ms-teams, Teams -ErrorAction SilentlyContinue).Count -gt 0) { $global:RealSkip = $true; UiNote '     Teams is open: answered Not now (nothing closed)'; Invoke-SallahaUiAction 'consent-no' }
                    else { UiNote '     Teams is not running: answering Fix it (Teams cache to quarantine, reversible)'; Invoke-SallahaUiAction 'consent-yes' }
                } else { $global:RealSkip = $true; UiNote "     no consent asked ($($st.Last)): nothing to fix" }
            } elseif ($s.Name -eq 'undo-fix-answer') {
                if ($st.Overlay) { UiNote '     answering Fix it (moves only the test folder in this run''s temp data)'; Invoke-SallahaUiAction 'consent-yes' } else { $global:RealSkip = $true; UiNote "     no consent asked ($($st.Last))" }
            } elseif ($s.Name -eq 'real-undo') {
                if (-not $global:RealSkip -and $st.Last -like '*:Fixed') {
                    if ($global:UndoRetryMode) {
                        # hold one quarantined file open (no sharing) so the undo cannot move it back yet
                        $fr = & $global:UiMod { $script:FeedbackFor }
                        $dest = [string](@($fr.Undo) | Select-Object -First 1).Dest
                        $lf = $null; if ($dest -and (Test-Path -LiteralPath $dest -PathType Leaf)) { $lf = $dest } elseif ($dest) { $lf = @(Get-ChildItem -LiteralPath $dest -Recurse -File -Force -ErrorAction SilentlyContinue | Select-Object -First 1 | ForEach-Object { $_.FullName }) | Select-Object -First 1 }
                        if ($lf) { $global:HeldFile = [IO.File]::Open($lf, 'Open', 'Read', 'None'); UiNote "     holding open: $lf" } else { UiNote "     nothing to hold open in '$dest'"; $global:UndoRetryMode = $false }
                    }
                    UiNote '     pressing Undo'; Invoke-SallahaUiAction 'result' ('fix|' + $global:Str['undo.button'])
                } else { $global:RealSkip = $true }
            } elseif ($s.Name -eq 'real-undo-retry') {
                if (-not $global:RealSkip) {
                    if ($global:HeldFile) { $global:HeldFile.Dispose(); $global:HeldFile = $null; UiNote '     file released' }
                    UiNote '     pressing Try again'; Invoke-SallahaUiAction 'result' ('fix|' + $global:Str['undo.retry'])
                }
            } elseif ($s.ContainsKey('Do') -and $s.Do) { Invoke-SallahaUiAction $s.Do[0] $s.Do[1] }
            $global:Phase = 'wait'; $global:T0 = Get-Date; return
        }
        $s = $global:Steps[$global:Si]
        if ($global:Phase -eq 'wait') {
            $to = 30; if ($s.ContainsKey('Timeout')) { $to = $s.Timeout }
            if ((Get-Date) - $global:T0 -lt [TimeSpan]::FromSeconds(1)) { return }
            if (-not (& $s.Wait $st)) { if (((Get-Date) - $global:T0).TotalSeconds -gt $to) { UiNote "MISS $($s.Name): timed out after $to s (page=$($st.Page) busy=$($st.Busy) overlay=$($st.Overlay) welcome=$($st.Welcome))"; $global:Phase = 'next' }; return }
            $global:Phase = 'settle'; $global:T0 = Get-Date; return
        }
        if ($global:Phase -eq 'settle') {
            $wait = 0.8; if ($s.ContainsKey('Settle')) { $wait = $s.Settle }
            if (((Get-Date) - $global:T0).TotalSeconds -lt $wait) { return }
            if ($s.ContainsKey('Note')) { $r = (& $s.Note $st); if ($r) { UiNote ('     ' + $r) } }
            if ($s.ContainsKey('Shot')) { $f = Join-Path $global:ShotDir ("v4-{0}-{1}.jpg" -f $s.Shot, $global:Tag); try { Save-SallahaWindowImage -Path $f; UiNote "     shot $f" } catch { UiNote "     shot failed: $($_.Exception.Message)" } }
            $global:Phase = 'next'
        }
    } catch { UiNote "driver error: $($_.Exception.Message) $($_.ScriptStackTrace)"; $global:Driver.Stop(); try { Invoke-SallahaUiAction 'exit' } catch { } }
})
$global:Driver.Start()
$stopEvent = New-Object System.Threading.EventWaitHandle($false, [System.Threading.EventResetMode]::ManualReset, ('Local\Sallaha.V4Test.' + $env:USERNAME))
$t0 = Get-Date
$uiArgs = @{ AppRoot = $app; Paths = $paths; CfgRes = $cfgRes; Strings = $strings; StringsEn = $stringsEn; StopEvent = $stopEvent; Show = $true; DryRun = (-not ($RealFix -or $UndoRetry)) }
try { Start-SallahaUI @uiArgs } catch { UiNote "START FAILED: $($_.Exception.GetType().FullName): $($_.Exception.Message) $($_.ScriptStackTrace)" }
if ($global:HeldFile) { try { $global:HeldFile.Dispose() } catch { } }
UiNote ("end ({0:N0} s)" -f ((Get-Date) - $t0).TotalSeconds)
# keep this run's logs next to the results (event names and ids only; never typed text)
try { $ld = Join-Path $root ("_results\ui-v4-$tag-logs"); if (Test-Path $ld) { Remove-Item $ld -Recurse -Force }; if (-not $RealFix) { Copy-Item -Path $paths.Logs -Destination $ld -Recurse -Force } } catch { }
# the real-fix run reads this run's demo roster (company.example teams only); its cached copy in the real data folder is removed
if ($RealFix) { try { $rc = $paths.RosterCache; if ((Test-Path -LiteralPath $rc) -and ([IO.File]::ReadAllText($rc) -match 'company\.example') -and ([IO.File]::ReadAllText($rc) -notmatch '@(?!company\.example)[A-Za-z0-9.-]+\.[A-Za-z]{2,}')) { Remove-Item -LiteralPath $rc -Force; UiNote 'removed the demo roster cache from the real data folder' } } catch { } }
if ($RealFix -and -not $global:PrefsExisted) { Remove-Item -LiteralPath $paths.Prefs -Force -ErrorAction SilentlyContinue }   # the owner still sees the first-run welcome himself
Remove-Item $work -Recurse -Force -ErrorAction SilentlyContinue
