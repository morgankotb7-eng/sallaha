# Live test of the classic-Outlook (COM) mail path, SELF-ADDRESSED ONLY.
#   1. [AUTO-FIXED] statistics mail: sent with Send() exactly as the worker does, then looked up in the Inbox
#   2. Ticket: draft with the diagnosis attachment shown with Display(), then closed WITHOUT sending
# Refuses to run unless the mailbox in the installed config is the one given in -OnlyTo.
# Results: <kit>\_results\outlook.txt
param([Parameter(Mandatory = $true)][string]$OnlyTo, [switch]$SkipSend)
$ErrorActionPreference = 'Continue'
$root = Split-Path -Parent $PSScriptRoot
$out = Join-Path $root '_results\outlook.txt'
"Sallaha classic Outlook test $(Get-Date -Format s)" | Out-File $out -Encoding utf8
function Note([string]$m) { $m | Out-File $out -Append -Encoding utf8 }
$app = Join-Path $env:LOCALAPPDATA 'Programs\Sallaha'
Import-Module (Join-Path $app 'src\Sallaha.Core.psm1') -Force
Import-Module (Join-Path $app 'src\Sallaha.Platform.psm1') -Force
$cfg = (Import-SallahaConfig -Path (Join-Path $app 'config\sallaha.config.json')).Config
$plat = New-SallahaPlatform
if ([string]$cfg.HelpdeskMailbox -ne $OnlyTo) { Note "ABORT: HelpdeskMailbox is '$($cfg.HelpdeskMailbox)', not '$OnlyTo'. Nothing sent."; return }
Note "recipient (config HelpdeskMailbox): $($cfg.HelpdeskMailbox)"

# classic Outlook must already run (the app never starts it); start it here for the test
if (@(& $plat.GetProcesses @('OUTLOOK')).Count -eq 0) {
    $exe = Join-Path ${env:ProgramFiles} 'Microsoft Office\root\Office16\OUTLOOK.EXE'
    Note "classic Outlook not running: starting $exe"
    Start-Process $exe
    Start-Sleep 25
}
Note ("OUTLOOK.EXE running: " + (@(& $plat.GetProcesses @('OUTLOOK')).Count -gt 0))

# 1. AUTO-FIXED (the worker's exact call)
$runId = 'livetest-' + (Get-Date -Format 'HHmmss')
$res = @{ PlaybookId = 'temp.cleanup'; RunId = $runId; State = 'Fixed'; History = @(@{ from = 'Verifying'; to = 'Fixed'; at = (Get-Date).ToString('o'); detail = 'live COM test' }); Diagnosis = @{ Findings = @('LIVE TEST - please ignore') } }
$m = New-SallahaEmail -Kind AutoFixed -Result $res -Config $cfg
if ($m.To -ne $OnlyTo) { Note "ABORT: composed To is '$($m.To)'"; return }
Note "subject: $($m.Subject)"
$sw = [Diagnostics.Stopwatch]::StartNew()
if ($SkipSend) { $r = 'skipped'; Note 'send skipped (-SkipSend)' } else { $r = & $plat.OutlookMail $m.To $m.Subject $m.Body '' }
Note "AUTO-FIXED send -> '$r' in $([int]$sw.Elapsed.TotalSeconds) s"

# look for it in the Inbox (up to 90 s)
$found = $false
if (-not $SkipSend) { try {
    $ol = New-Object -ComObject Outlook.Application
    $ns = $ol.GetNamespace('MAPI')
    try { $ns.SendAndReceive($false) } catch { }
    $inbox = $ns.GetDefaultFolder(6)
    for ($i = 0; $i -lt 18 -and -not $found; $i++) {
        Start-Sleep 5
        # Restrict() asks the store; enumerating Items would walk the whole Inbox (73,000 items on the test PC)
        $hits = $inbox.Items.Restrict("[Subject] = '" + ($m.Subject -replace "'", "''") + "'")
        if ($hits.Count -gt 0) { $found = $true; Note "  arrived in Inbox: '$($m.Subject)' ($($hits.Count) match)" }
    }
} catch { Note "  inbox check error: $($_.Exception.Message)" } }
try { if (-not $ol) { $ol = New-Object -ComObject Outlook.Application } } catch { }
Note ("AUTO-FIXED TEST: " + $(if ($r -eq 'sent' -and $found) { 'PASS (sent and received)' } elseif ($r -eq 'sent') { 'SENT (not seen in Inbox within 90 s)' } else { 'FAIL' }))

# 2. Ticket draft with attachment: displayed, then discarded (never sent)
$res2 = @{ PlaybookId = 'network.report'; RunId = $runId + 't'; State = 'Healthy'; History = @(); Diagnosis = @{ Findings = @('LIVE TEST - draft only, discarded automatically') } }
$snap = @{}; try { $snap = & $plat.Snapshot } catch { }
$t = New-SallahaEmail -Kind Ticket -Result $res2 -Config $cfg -UserText 'live test' -Snapshot $snap
$file = Join-Path $env:TEMP ("Sallaha-report-$($res2.RunId).txt")
[IO.File]::WriteAllText($file, $t.AttachmentText, (New-Object Text.UTF8Encoding($true)))
$r2 = & $plat.OutlookMail $t.To $t.Subject $t.Body $file -DisplayOnly
Note "ticket draft -> '$r2'"
Start-Sleep 6
$closed = $false
try {
    foreach ($insp in @($ol.Inspectors)) {
        $item = $insp.CurrentItem
        if ([string]$item.Subject -eq $t.Subject) {
            $att = $item.Attachments.Count
            Note "  draft open: To='$($item.To)' attachments=$att body chars=$($item.Body.Length)"
            $item.Close(1)   # olDiscard: close without saving or sending
            $closed = $true
        }
    }
} catch { Note "  draft check error: $($_.Exception.Message)" }
Remove-Item $file -ErrorAction SilentlyContinue
Note ("TICKET DRAFT TEST: " + $(if ($r2 -eq 'displayed' -and $closed) { 'PASS (shown with attachment, discarded, not sent)' } else { 'CHECK' }))
Note "DONE $(Get-Date -Format s)"
