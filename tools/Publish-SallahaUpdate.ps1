<#
  IT: publishes this kit as an update package on the update share, for the rollout rings (run from the kit folder).
  Usage: powershell -NoProfile -ExecutionPolicy Bypass -File tools\Publish-SallahaUpdate.ps1 -ShareRoot \\server\share\sallaha\updates
  Copies app\ (without config\sallaha.config.json) to <ShareRoot>\<version>\ and writes manifest.json (SHA-256 of every file).
  Sign the scripts first (tools\Sign-Sallaha.ps1) if your PCs require signed scripts. Then point a ring at the version in rollout.json.
#>
param([Parameter(Mandatory)][string]$ShareRoot)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
Import-Module (Join-Path $root 'app\src\Sallaha.Core.psm1') -Force -DisableNameChecking
Import-Module (Join-Path $root 'app\src\Sallaha.Ops.psm1') -Force -DisableNameChecking
$ver = [string](Read-SallahaJson -Path (Join-Path $root 'app\version.json')).version
$dst = Join-Path $ShareRoot $ver
if (Test-Path -LiteralPath $dst) { throw "Version $ver already exists on the share: bump app\version.json first (published packages are never overwritten)" }
[void](New-Item -ItemType Directory -Path $dst -Force)
Copy-Item -Path (Join-Path $root 'app\*') -Destination $dst -Recurse -Force
Remove-Item -LiteralPath (Join-Path $dst 'config\sallaha.config.json') -Force -ErrorAction SilentlyContinue
$n = New-SallahaUpdateManifest -Dir $dst -Version $ver
$chk = Test-SallahaUpdatePackage -Dir $dst -ExpectVersion $ver
if (-not $chk.Ok) { throw "Package check failed: $($chk.Reason)" }
"Published Sallaha $ver to $dst ($n files, manifest checked)."
"Next: in rollout.json set ""targets"": { ""pilot"": ""$ver"" } for the first ring. To roll back a ring, set its target to the older version."
