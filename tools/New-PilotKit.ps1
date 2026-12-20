<#
  Builds the pilot kit zip (for 3-5 PCs) from this folder: the app, the installers, the pilot steps, the feedback form
  and the collection script. The config in the kit is this folder's app\config\sallaha.config.json, checked first.
  Usage: powershell -NoProfile -ExecutionPolicy Bypass -File tools\New-PilotKit.ps1 [-Config <pilot config>] [-Out <folder>]
  Refuses a config that is invalid or still contains test-only settings (DryRun, AllowLocalSharePaths).
#>
param([string]$Config = '', [string]$Out = '')
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
Import-Module (Join-Path $root 'app\src\Sallaha.Core.psm1') -Force -DisableNameChecking
if (-not $Config) { $Config = Join-Path $root 'app\config\sallaha.config.json' }
$res = Import-SallahaConfig -Path $Config
if (-not $res.Valid) { throw ('Config is not valid: ' + ($res.Errors -join '; ')) }
if ($res.Config.DryRun) { throw 'DryRun is on in the pilot config: set it to false for a real pilot' }
if ($res.Config.AllowLocalSharePaths) { throw 'AllowLocalSharePaths is on: pilot PCs must use the real UNC shares' }
$ver = [string](Read-SallahaJson -Path (Join-Path $root 'app\version.json')).version
if (-not $Out) { $Out = Join-Path $root '_results' }
$stage = Join-Path $env:TEMP ('Sallaha-pilot-kit-' + [guid]::NewGuid().ToString('N').Substring(0, 6))
$kit = Join-Path $stage ("Sallaha-$ver-pilot")
New-Item -ItemType Directory -Path $kit -Force | Out-Null
Copy-Item -Path (Join-Path $root 'app') -Destination $kit -Recurse
Copy-Item -LiteralPath $Config -Destination (Join-Path $kit 'app\config\sallaha.config.json') -Force
foreach ($f in @('install.ps1', 'uninstall.ps1', 'Install.cmd', 'InstallNoAutostart.cmd', 'Uninstall.cmd', 'SelfTest.cmd')) { Copy-Item (Join-Path $root $f) $kit }
New-Item -ItemType Directory -Path (Join-Path $kit 'tools') -Force | Out-Null
foreach ($f in @('Collect-PilotResults.ps1', 'Test-SallahaSignature.ps1', 'StopSallaha.cmd', 'DebugRunVisible.cmd')) { if (Test-Path (Join-Path $root "tools\$f")) { Copy-Item (Join-Path $root "tools\$f") (Join-Path $kit 'tools') } }
Set-Content -LiteralPath (Join-Path $kit 'CollectPilot.cmd') -Encoding ASCII -Value "@echo off`r`npowershell.exe -NoProfile -ExecutionPolicy Bypass -File ""%~dp0tools\Collect-PilotResults.ps1""`r`npause"
foreach ($f in @('PILOT-v4.md', 'pilot-feedback-form.html', 'CODE-SIGNING.md')) { if (Test-Path (Join-Path $root "docs\$f")) { Copy-Item (Join-Path $root "docs\$f") $kit } }
if (-not (Test-Path -LiteralPath $Out)) { New-Item -ItemType Directory -Path $Out -Force | Out-Null }
$zip = Join-Path $Out ("Sallaha-$ver-pilot.zip")
Compress-Archive -Path (Join-Path $stage '*') -DestinationPath $zip -Force
Remove-Item -LiteralPath $stage -Recurse -Force
"Pilot kit: $zip"
"Config checked: valid, DryRun off, statistics share: " + $(if ($res.Config.StatsSharePath) { $res.Config.StatsSharePath } else { 'NOT SET (the IT console and reports will stay empty)' })
foreach ($w in $res.Warnings) { "  config warning: $w" }
