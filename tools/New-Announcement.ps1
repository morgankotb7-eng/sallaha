<# IT tool: publish, list or remove an outage / maintenance notice that every Sallaha PC shows on Home (and before a request).
   Writes announcements.json in the folder set as AnnouncementsPath, with the SAME rules the PCs enforce, so a notice that
   passes here is always shown and a bad one is refused before it reaches anyone: text only, no links, no e-mail addresses,
   no password wording, title up to 80 characters, message up to 300, visible for at most 72 hours.
   Examples:
     .\New-Announcement.ps1 -Folder \\fileserver\Sallaha\central -Id mail-0305 -Severity outage -Title "E-mail is down" `
         -Message "IT is working on it. No need to open a request." -Topics outlook-issue -Hours 3
     .\New-Announcement.ps1 -Folder \\fileserver\Sallaha\central -List
     .\New-Announcement.ps1 -Folder \\fileserver\Sallaha\central -Remove mail-0305
   -WhatIf shows the file that would be written without writing it. #>
[CmdletBinding(SupportsShouldProcess = $true)]
param(
    [Parameter(Mandatory)][string]$Folder,
    [string]$Id, [ValidateSet('outage', 'warning', 'info')][string]$Severity = 'warning',
    [string]$Title, [string]$Message, [string[]]$Topics = @(), [string[]]$Sites = @(),
    [ValidateRange(1, 72)][double]$Hours = 4,
    [switch]$List, [string]$Remove
)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$app = Join-Path $root 'app'; if (-not (Test-Path (Join-Path $app 'src'))) { $app = $root }
Import-Module (Join-Path $app 'src\Sallaha.Core.psm1') -Force -DisableNameChecking
$file = Join-Path $Folder 'announcements.json'

function Read-Existing {
    if (-not (Test-Path -LiteralPath $file)) { return @() }
    $txt = [System.IO.File]::ReadAllText($file, [Text.Encoding]::UTF8)
    $raw = $txt | ConvertFrom-Json
    if ($raw.PSObject.Properties.Name -contains 'announcements') { return @($raw.announcements) }
    return @($raw)
}
function Save-List([object[]]$items) {
    $json = ([ordered]@{ announcements = @($items) } | ConvertTo-Json -Depth 6)
    if ($json.Length -gt 60000) { throw 'announcements.json would be larger than the 64 KB limit the PCs accept' }
    if ($PSCmdlet.ShouldProcess($file, 'write announcements.json')) {
        if (-not (Test-Path -LiteralPath $Folder)) { throw "Folder not found: $Folder" }
        $tmp = $file + '.tmp'
        [System.IO.File]::WriteAllText($tmp, $json, (New-Object Text.UTF8Encoding($false)))
        Move-Item -LiteralPath $tmp -Destination $file -Force
        Write-Host "Written: $file ($($items.Count) notice(s))"
    } else { Write-Host $json }
}
function Active-Only([object[]]$items) {
    # drop expired notices so the file does not grow forever
    @($items | Where-Object { try { ([DateTimeOffset]::Parse([string]$_.until, [Globalization.CultureInfo]::InvariantCulture)).UtcDateTime -gt (Get-Date).ToUniversalTime() } catch { $false } })
}

$existing = @(Read-Existing)
if ($List) {
    $shown = @(ConvertTo-SallahaAnnouncements -Json (@{ announcements = $existing } | ConvertTo-Json -Depth 6))
    if ($shown.Count -eq 0) { Write-Host 'No active notice.' }
    foreach ($a in $shown) { Write-Host ('{0,-20} {1,-8} until {2}  {3}' -f $a.Id, $a.Severity, $a.Until, $a.Title) }
    return
}
if ($Remove) {
    $keep = @(Active-Only @($existing | Where-Object { [string]$_.id -ne $Remove }))
    Save-List $keep; return
}
if (-not $Id -or -not $Title) { throw 'Give -Id and -Title (and normally -Message), or use -List / -Remove.' }
$known = @(); try { $tk = Import-SallahaTickets -Path (Join-Path $app 'config\tickets.json'); if ($tk.Valid) { $known = @($tk.Topics.Keys) } } catch { }
foreach ($t in $Topics) { if ($known.Count -gt 0 -and $known -notcontains $t) { throw "Unknown topic '$t'. Known topics: $($known -join ', ')" } }
$until = (Get-Date).ToUniversalTime().AddHours($Hours).ToString("yyyy-MM-dd'T'HH:mm:ss'Z'", [Globalization.CultureInfo]::InvariantCulture)
$new = [ordered]@{ id = $Id; severity = $Severity; title = $Title; message = $Message; until = $until }
if ($Topics.Count -gt 0) { $new.topics = @($Topics) }
if ($Sites.Count -gt 0) { $new.sites = @($Sites) }
# the PCs' own validator decides: a notice that it would drop is refused here
$probe = @(ConvertTo-SallahaAnnouncements -Json (@{ announcements = @($new) } | ConvertTo-Json -Depth 6) -KnownTopics $known)
if ($probe.Count -ne 1) { throw 'Refused: the notice breaks the rules (title up to 80 characters, message up to 300, no links, e-mail addresses or password wording, valid id such as mail-0305).' }
$all = @(Active-Only @($existing | Where-Object { [string]$_.id -ne $Id })) + @($new)
if ($all.Count -gt 3) { Write-Warning 'PCs show at most 3 notices at a time; the oldest ones may not appear.' }
Save-List $all
