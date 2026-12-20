# Live test of the team e-mail draft in classic Outlook (COM). NOTHING IS SENT:
# the draft is shown with Display(), To/Cc are read back, then it is discarded (olDiscard).
# To = a dummy address, Cc = the owner only. Results: <kit>\_results\teammail.txt
param([Parameter(Mandatory = $true)][string]$Owner)
$ErrorActionPreference = 'Continue'
$root = Split-Path -Parent $PSScriptRoot
$out = Join-Path $root '_results\teammail.txt'
"Sallaha team draft test $(Get-Date -Format s)" | Out-File $out -Encoding utf8
function Note([string]$m) { $m | Out-File $out -Append -Encoding utf8 }
$app = Join-Path $env:LOCALAPPDATA 'Programs\Sallaha'
Import-Module (Join-Path $app 'src\Sallaha.Core.psm1') -Force -DisableNameChecking
Import-Module (Join-Path $app 'src\Sallaha.Platform.psm1') -Force -DisableNameChecking
$cfg = (Import-SallahaConfig -Path (Join-Path $app 'config\sallaha.config.json')).Config
$plat = New-SallahaPlatform
$cfg.HelpdeskMailbox = $Owner
$cfg.TicketTeams = @(@{ Id = 'livetest'; Name = 'Live test'; Members = @('sallaha.livetest.a@example.com', 'sallaha.livetest.b@example.com') })
$tk = Import-SallahaTickets -Path (Join-Path $app 'config\tickets.json')
$tid = @($tk.Topics.Keys)[0]
$m = New-SallahaTicketEmail -TopicId $tid -Topic $tk.Topics[$tid] -Values @{} -Description 'LIVE TEST - draft only, discarded automatically' -Config $cfg -TeamId 'livetest'
Note "composed To='$($m.To)' Cc='$($m.Cc)'"
if (@(& $plat.GetProcesses @('OUTLOOK')).Count -eq 0) { Note 'classic Outlook is not running: start it and run again (nothing was created)'; return }
$r = & $plat.OutlookMail $m.To $m.Subject $m.Body '' -DisplayOnly -Cc $m.Cc
Note "OutlookMail -> '$r'"
Start-Sleep 5
$ok = $false
try {
    $ol = New-Object -ComObject Outlook.Application
    foreach ($insp in @($ol.Inspectors)) {
        $item = $insp.CurrentItem
        if ([string]$item.Subject -eq $m.Subject) {
            Note "  draft open: To='$($item.To)' Cc='$($item.CC)'"
            $ok = ([string]$item.To -match 'livetest\.a@example\.com' -and [string]$item.To -match 'livetest\.b@example\.com' -and [string]$item.CC -match [regex]::Escape($Owner))
            $item.Close(1)   # olDiscard: closed without saving or sending
        }
    }
} catch { Note "  check error: $($_.Exception.Message)" }
Note ('TEAM DRAFT TEST: ' + $(if ($r -eq 'displayed' -and $ok) { 'PASS (To = members, Cc = Service Desk, discarded, not sent)' } else { 'CHECK' }))
Note "DONE $(Get-Date -Format s)"
