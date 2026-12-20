<#
  Sallaha per-user installer. NO admin rights needed. Touches only:
   - %LOCALAPPDATA%\Programs\Sallaha        (program files)
   - %LOCALAPPDATA%\Sallaha                 (logs, quarantine, reports, state)
   - HKCU\...\CurrentVersion\Run\Sallaha    (start at login)
   - HKCU\...\CurrentVersion\Uninstall\Sallaha (shows in Settings > Apps)
   - Start Menu shortcut (current user)
  Usage: Install.cmd   or   powershell -NoProfile -ExecutionPolicy Bypass -File install.ps1 [-NoStart] [-NoAutostart] [-Config <path-to-sallaha.config.json>]
  -NoAutostart: do not register start-at-login. Use it where the EDR/antivirus blocks that step until the signed
               scripts are allow-listed by Security (see docs/SECURITY.md); users start Sallaha from the Start Menu.
#>
[CmdletBinding()]
param([switch]$NoStart, [switch]$NoAutostart, [string]$Config = '')
$ErrorActionPreference = 'Stop'
# install transcript for IT (console output is not always visible when launched from Explorer)
$logDir = Join-Path $env:LOCALAPPDATA 'Sallaha\logs'
New-Item -ItemType Directory -Path $logDir -Force | Out-Null
try { Start-Transcript -Path (Join-Path $logDir ('install-' + (Get-Date).ToString('yyyyMMdd-HHmmss', [Globalization.CultureInfo]::InvariantCulture) + '.txt')) -Force | Out-Null } catch { }
$src = Join-Path $PSScriptRoot 'app'
$dest = Join-Path $env:LOCALAPPDATA 'Programs\Sallaha'
$data = Join-Path $env:LOCALAPPDATA 'Sallaha'

if (-not (Test-Path (Join-Path $src 'Sallaha.ps1'))) { throw "Cannot find app\Sallaha.ps1 next to install.ps1" }
if ([string]$ExecutionContext.SessionState.LanguageMode -ne 'FullLanguage') { throw "PowerShell is in $($ExecutionContext.SessionState.LanguageMode) mode on this PC (AppLocker/WDAC). Sign the scripts or ask security to allow them." }

Write-Host '[1/6] Checking config...'
# validate the config BEFORE installing anything
Import-Module (Join-Path $src 'src\Sallaha.Core.psm1') -Force -DisableNameChecking
$cfgPath = Join-Path $src 'config\sallaha.config.json'; if ($Config) { $cfgPath = $Config }
$v = Import-SallahaConfig -Path $cfgPath
foreach ($w in $v.Warnings) { Write-Warning $w }
if (-not $v.Valid) { $v.Errors | ForEach-Object { Write-Host "CONFIG ERROR: $_" -ForegroundColor Red }; throw 'Config is invalid. Nothing was installed.' }

Write-Host '[2/6] Stopping a running Sallaha (if any)...'
# stop a running copy (only our own powershell instance running Sallaha.ps1 in this session)
# 1) ask a running copy to exit cleanly, 2) then stop any leftover copy started from the install folder
$psExe = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
if (Test-Path (Join-Path $dest 'Sallaha.ps1')) {
    try {
        $sp = Start-Process -FilePath $psExe -ArgumentList @('-NoProfile','-ExecutionPolicy','Bypass','-File', ('"' + (Join-Path $dest 'Sallaha.ps1') + '"'), '-Stop') -WindowStyle Hidden -PassThru
        if (-not $sp.WaitForExit(15000)) { try { $sp.Kill() } catch { } }
    } catch { }
}
$sid = [System.Diagnostics.Process]::GetCurrentProcess().SessionId
# WMI can be very slow on some PCs: bounded, and never fatal
$procs = @(); try { $procs = @(Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" -OperationTimeoutSec 10 -ErrorAction Stop) } catch { }
$procs |
    Where-Object { $_.CommandLine -like '*Programs\Sallaha\Sallaha.ps1*' -and $_.SessionId -eq $sid -and $_.ProcessId -ne $PID } |
    ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
Start-Sleep -Seconds 1

Write-Host '[3/6] Copying files...'
# copy files (keep an existing, IT-customized config unless -Config was given)
$keepCfg = $null
$destCfg = Join-Path $dest 'config\sallaha.config.json'
if ((Test-Path $destCfg) -and -not $Config) { $keepCfg = [IO.File]::ReadAllText($destCfg) }
if (Test-Path $dest) { Remove-Item $dest -Recurse -Force }
New-Item -ItemType Directory -Path $dest -Force | Out-Null
Copy-Item -Path (Join-Path $src '*') -Destination $dest -Recurse -Force
if ($Config) { Copy-Item -LiteralPath $Config -Destination $destCfg -Force }
elseif ($keepCfg) { [IO.File]::WriteAllText($destCfg, $keepCfg, (New-Object Text.UTF8Encoding($false))) }
Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'uninstall.ps1') -Destination $dest -Force
Get-ChildItem $dest -Recurse -File | Unblock-File -ErrorAction SilentlyContinue   # remove Mark-of-the-Web from a downloaded copy
foreach ($d in @('logs','quarantine','reports')) { New-Item -ItemType Directory -Path (Join-Path $data $d) -Force | Out-Null }

Write-Host '[4/6] Settings > Apps entry + Start Menu shortcut...'
$ps = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
# Settings > Apps entry (per-user)
$u = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\Sallaha'
$ver = '0.0.0'; try { $ver = [string](Get-Content -LiteralPath (Join-Path $src 'version.json') -Raw | ConvertFrom-Json).version } catch { }
New-Item -Path $u -Force | Out-Null
$un = "`"$ps`" -NoProfile -ExecutionPolicy Bypass -File `"$dest\uninstall.ps1`""
@{ DisplayName = 'Sallaha (IT self-help)'; DisplayVersion = $ver; Publisher = 'IT Department'; InstallLocation = $dest
   UninstallString = $un; NoModify = 1; NoRepair = 1 }.GetEnumerator() | ForEach-Object {
    $type = 'String'; if ($_.Value -is [int]) { $type = 'DWord' }
    New-ItemProperty -Path $u -Name $_.Key -Value $_.Value -PropertyType $type -Force | Out-Null }

# Start Menu shortcut
$lnk = Join-Path $env:APPDATA 'Microsoft\Windows\Start Menu\Programs\Sallaha.lnk'
$sh = New-Object -ComObject WScript.Shell
$s = $sh.CreateShortcut($lnk); $s.TargetPath = $ps
$s.Arguments = "-NoProfile -STA -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$dest\Sallaha.ps1`" -Show"
$s.WorkingDirectory = $dest; $s.Description = 'Sallaha IT self-help'
# own icon + own taskbar identity (otherwise Windows shows the PowerShell icon on the taskbar)
$iconOk = $false
try {
    Import-Module (Join-Path $src 'src\Sallaha.Shell.psm1') -Force -DisableNameChecking
    $ico = Join-Path $dest 'sallaha.ico'
    if (Save-SallahaIconFile -Path $ico) { $s.IconLocation = "$ico,0"; $iconOk = $true }
} catch { }
$s.Save()
[void][Runtime.InteropServices.Marshal]::ReleaseComObject($sh)
$idOk = $false
try { $idOk = [bool](Set-SallahaShortcutAppId -LinkPath $lnk) } catch { }
if (-not ($iconOk -and $idOk)) { Write-Warning ("Taskbar icon setup incomplete (icon file: $iconOk, taskbar id: $idOk, code: $(try { Get-SallahaShellLastError } catch { '?' })). The shortcut still works; the taskbar may show the PowerShell icon.") }

Write-Host "[5/6] Starting Sallaha..."
if (-not $NoStart) {
    $before = Get-Date
    Start-Process -FilePath $ps -ArgumentList @('-NoProfile','-STA','-ExecutionPolicy','Bypass','-WindowStyle','Hidden','-File', "`"$dest\Sallaha.ps1`"") -WindowStyle Hidden
    # verify it really started: the app writes a 'start' line to today's log
    $todayLog = Join-Path $logDir ('sallaha-' + (Get-Date).ToString('yyyyMMdd', [Globalization.CultureInfo]::InvariantCulture) + '.jsonl')
    $started = $false
    for ($i = 0; $i -lt 30 -and -not $started; $i++) {
        Start-Sleep -Milliseconds 500
        if ((Test-Path $todayLog) -and (Get-Item $todayLog).LastWriteTime -ge $before) {
            $started = [bool](Select-String -Path $todayLog -Pattern '"event":"start"' -SimpleMatch -Quiet -ErrorAction SilentlyContinue)
        }
    }
    if ($started) { Write-Host 'Sallaha is running (tray icon).' -ForegroundColor Green }
    else { Write-Warning 'Sallaha did not report a start within 15 s. Run tools\DebugRunVisible.cmd to see the error.' }
}
# Start-at-login is the LAST step on purpose: some EDR products stop the installer here. If that happens the app is
# already installed and running; Security can allow-list the signed scripts, or use -NoAutostart.
if ($NoAutostart) { Write-Host '[6/6] Start at login skipped (-NoAutostart). Start Sallaha from the Start Menu.' }
else {
    Write-Host '[6/6] Start at login (HKCU Run key)... if the installer stops here, your security software blocked it: see docs\SECURITY.md'
    $cmd = "`"$ps`" -NoProfile -STA -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$dest\Sallaha.ps1`""
    New-ItemProperty -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run' -Name 'Sallaha' -Value $cmd -PropertyType String -Force | Out-Null
}
Write-Host "Sallaha installed to $dest" -ForegroundColor Green
try { Stop-Transcript | Out-Null } catch { }
