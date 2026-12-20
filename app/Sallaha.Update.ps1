<#
  Sallaha updater (per-user, no admin). Started by Sallaha when IT publishes a new version for this PC's ring.
  It runs from a copy in %TEMP% so it can replace the program folder:
    1. checks the package again (manifest + SHA-256 of every file), 2. asks the running Sallaha to exit,
    3. keeps the current program as <Program>.prev, 4. copies the new files in (the local config is never replaced),
    5. starts the new version and waits for it to report "ready"; if it does not, puts the previous version back
       and starts it (automatic rollback). Everything is logged to %LOCALAPPDATA%\Sallaha\logs and the audit chain.
  Test switches: -NoStart -SimulateReady $true|$false (used by tests\Run-Tests.ps1; nothing is started).
#>
param([Parameter(Mandatory)][string]$Source, [Parameter(Mandatory)][string]$Program, [Parameter(Mandatory)][string]$Version,
      [string]$CoreModule = '', [int]$ReadyTimeoutSec = 90, [switch]$NoStart, $SimulateReady = $null, [string]$DataDir = '')
$ErrorActionPreference = 'Stop'
if (-not $CoreModule) { $CoreModule = Join-Path $Program 'src\Sallaha.Core.psm1' }
$opsModule = Join-Path (Split-Path -Parent $CoreModule) 'Sallaha.Ops.psm1'
Import-Module $CoreModule -Force -DisableNameChecking
Import-Module $opsModule -Force -DisableNameChecking
$paths = Get-SallahaPaths
if ($DataDir) { $paths.Data = $DataDir; $paths.Logs = Join-Path $DataDir 'logs'; $paths.Audit = Join-Path $DataDir 'audit.log' }
$ready = Join-Path $paths.Data 'ready.json'
$blocked = Join-Path $paths.Data 'update-blocked.json'
$prev = $Program.TrimEnd('\', '/') + '.prev'
function Log([string]$e, [hashtable]$d = @{}) { Write-SallahaLog -LogDir $paths.Logs -Event $e -Data $d; [void](Add-SallahaAuditRecord -Path $paths.Audit -EventName $e -Data $d) }
function Copy-Tree([string]$From, [string]$To, [string[]]$Skip = @()) {
    foreach ($f in @(Get-ChildItem -LiteralPath $From -Recurse -File -Force)) {
        $rel = $f.FullName.Substring($From.TrimEnd('\', '/').Length + 1)
        if (@($Skip | Where-Object { $rel -ieq $_ }).Count) { continue }
        $dest = Join-Path $To $rel
        $dd = Split-Path -Parent $dest; if (-not (Test-Path -LiteralPath $dd)) { [void](New-Item -ItemType Directory -Path $dd -Force) }
        Copy-Item -LiteralPath $f.FullName -Destination $dest -Force
    }
}
function Start-App { if ($NoStart) { return }; Start-Process -FilePath 'powershell.exe' -ArgumentList @('-NoProfile','-STA','-ExecutionPolicy','Bypass','-WindowStyle','Hidden','-File', ('"' + (Join-Path $Program 'Sallaha.ps1') + '"')) -WindowStyle Hidden }
function Wait-Ready {
    if ($null -ne $SimulateReady) { return (@('1', 'true', '$true') -contains ([string]$SimulateReady).ToLowerInvariant()) }
    $deadline = (Get-Date).AddSeconds($ReadyTimeoutSec)
    while ((Get-Date) -lt $deadline) {
        if (Test-Path -LiteralPath $ready) { try { if ([string](Read-SallahaJson -Path $ready).version -eq $Version) { return $true } } catch { } }
        Start-Sleep -Seconds 2
    }
    return $false
}

$chk = Test-SallahaUpdatePackage -Dir $Source -ExpectVersion $Version
if (-not $chk.Ok) { Log 'update-refused' @{ version = $Version; reason = $chk.Reason }; exit 2 }
$old = ''; try { $old = [string](Read-SallahaJson -Path (Join-Path $Program 'version.json')).version } catch { }
Log 'update-start' @{ from = $old; to = $Version }

# 1. ask the running copy to exit (same events the installer uses)
if (-not $NoStart) {
    $ev = $null
    if ([System.Threading.EventWaitHandle]::TryOpenExisting(('Local\Sallaha.Stop.' + $env:USERNAME), [ref]$ev)) { [void]$ev.Set(); $ev.Dispose() }
    for ($i = 0; $i -lt 20; $i++) { $m = $null; if (-not [System.Threading.Mutex]::TryOpenExisting(('Local\Sallaha.' + $env:USERNAME), [ref]$m)) { break }; $m.Dispose(); Start-Sleep -Seconds 1 }
}
# 2. keep the current version
if (Test-Path -LiteralPath $prev) { Remove-Item -LiteralPath $prev -Recurse -Force }   # our own previous backup only
Copy-Tree -From $Program -To $prev
# 3. new files in (never the local config)
try { Copy-Tree -From $Source -To $Program -Skip @('manifest.json', 'config\sallaha.config.json') }
catch { Log 'update-copy-failed' @{ error = $_.Exception.Message }; Copy-Tree -From $prev -To $Program; Start-App; exit 3 }
if (Test-Path -LiteralPath $ready) { Remove-Item -LiteralPath $ready -Force }
Start-App
# 4. healthy within the time limit, or roll back
if (Wait-Ready) { Log 'update-done' @{ from = $old; to = $Version }; if (Test-Path -LiteralPath $blocked) { Remove-Item -LiteralPath $blocked -Force }; exit 0 }
Log 'update-rollback' @{ from = $old; to = $Version; reason = 'new version did not report ready' }
if (-not $NoStart) { $ev = $null; if ([System.Threading.EventWaitHandle]::TryOpenExisting(('Local\Sallaha.Stop.' + $env:USERNAME), [ref]$ev)) { [void]$ev.Set(); $ev.Dispose() }; Start-Sleep -Seconds 3 }
# files the new version added are removed, then the previous files go back
$prevFiles = @{}; foreach ($f in @(Get-ChildItem -LiteralPath $prev -Recurse -File -Force)) { $prevFiles[$f.FullName.Substring($prev.Length + 1).ToLowerInvariant()] = $true }
foreach ($f in @(Get-ChildItem -LiteralPath $Program -Recurse -File -Force)) { $rel = $f.FullName.Substring($Program.TrimEnd('\', '/').Length + 1).ToLowerInvariant(); if (-not $prevFiles.ContainsKey($rel)) { Remove-Item -LiteralPath $f.FullName -Force } }
Copy-Tree -From $prev -To $Program
Start-App
# remember the failed version so the previous version does not reinstall it at its next check
try { Write-SallahaTextFile -Path $blocked -Text ((@{ version = $Version; at = (Get-Date).ToString('o'); from = $old }) | ConvertTo-Json) } catch { }
Log 'update-rolled-back' @{ version = $old; blocked = $Version }
exit 4
