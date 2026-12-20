<# Sets up a per-user scheduled task that refreshes request-status.json every 10 minutes (Cloud edition, read-only).
   Pilot version: runs as the current Windows user (no admin needed) and writes to a LOCAL folder until a share is chosen.
   Needs tools\Setup-SdpOAuth.ps1 to have been run once by this same Windows user.
   Usage: .\Schedule-StatusExport.ps1 [-Folder <central folder>] [-SdpUrl <https://.../app/portal>] [-Remove] #>
[CmdletBinding()]
param(
    [string]$Folder = (Join-Path $env:LOCALAPPDATA 'Sallaha-IT\central'),
    [string]$SdpUrl = '',   # empty = TicketPortalUrl from app\config\sallaha.config.json
    [int]$Minutes = 10,
    [switch]$Remove
)
$ErrorActionPreference = 'Stop'
$taskName = 'Sallaha status export'
if ($Remove) { Unregister-ScheduledTask -TaskName $taskName -Confirm:$false -ErrorAction SilentlyContinue; 'Removed.'; return }
if (-not $SdpUrl) { try { $SdpUrl = ([string](Get-Content -Raw -LiteralPath (Join-Path (Split-Path -Parent $PSScriptRoot) 'app\config\sallaha.config.json') | ConvertFrom-Json).TicketPortalUrl).TrimEnd('/') } catch { } }
if ($SdpUrl -notmatch '^https://') { throw 'Give -SdpUrl or set TicketPortalUrl in app\config\sallaha.config.json.' }
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
$root = Split-Path -Parent $here
$app = Join-Path $root 'app'; if (-not (Test-Path (Join-Path $app 'src'))) { $app = $root }
$dest = Join-Path $env:LOCALAPPDATA 'Sallaha-IT\export'
if (Test-Path $dest) { Remove-Item -LiteralPath $dest -Recurse -Force }
New-Item -ItemType Directory -Force -Path (Join-Path $dest 'tools') | Out-Null
Copy-Item -LiteralPath (Join-Path $app 'src') -Destination (Join-Path $dest 'src') -Recurse
Copy-Item -LiteralPath (Join-Path $here 'Export-RequestStatus.ps1') -Destination (Join-Path $dest 'tools')
New-Item -ItemType Directory -Force -Path $Folder | Out-Null
$script = Join-Path $dest 'tools\Export-RequestStatus.ps1'
$arg = '-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "{0}" -Folder "{1}" -SdpUrl "{2}" -Cloud' -f $script, $Folder, $SdpUrl
# powershell.exe -WindowStyle Hidden still flashes a console for a moment; wscript with window style 0 shows nothing at all.
$vbs = Join-Path $dest 'run-hidden.vbs'
$cmdLine = 'powershell.exe ' + $arg
$vbsText = 'CreateObject("WScript.Shell").Run "' + ($cmdLine -replace '"', '""') + '", 0, False'
[System.IO.File]::WriteAllText($vbs, $vbsText, (New-Object System.Text.ASCIIEncoding))
$action = New-ScheduledTaskAction -Execute 'wscript.exe' -Argument ('//B //Nologo "{0}"' -f $vbs)
$trigger = New-ScheduledTaskTrigger -Once -At (Get-Date).AddMinutes(1) -RepetitionInterval (New-TimeSpan -Minutes $Minutes)
$settings = New-ScheduledTaskSettingsSet -StartWhenAvailable -MultipleInstances IgnoreNew -ExecutionTimeLimit (New-TimeSpan -Minutes 5)
Register-ScheduledTask -TaskName $taskName -Action $action -Trigger $trigger -Settings $settings -Description 'Sallaha: refresh request-status.json (read-only)' -Force | Out-Null
"Scheduled '$taskName' every $Minutes min. Output folder: $Folder"
