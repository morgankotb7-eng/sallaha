<#  Sallaha per-user uninstaller (v4). No admin. Removes everything install.ps1 (and the updater) created, with a way back:
    before anything is removed, the program folder, the data folder, the start-at-login value and the Start Menu shortcut
    are copied to %TEMP%\Sallaha-uninstall-<time>. If a step fails, what was already removed is put back (rollback).
      -KeepLogs   keeps %LOCALAPPDATA%\Sallaha\logs for IT review
      -Restore <folder>   undoes an uninstall from its backup folder (shown at the end of the uninstall)
      -NoBackup   no backup (IT scripted removal)
    Backups older than 7 days from earlier uninstalls are removed. #>
[CmdletBinding()]
param([switch]$KeepLogs, [string]$Restore = '', [switch]$NoBackup)
$ErrorActionPreference = 'Stop'
$dest = Join-Path $env:LOCALAPPDATA 'Programs\Sallaha'
$prev = $dest + '.prev'
$data = Join-Path $env:LOCALAPPDATA 'Sallaha'
$lnk = Join-Path $env:APPDATA 'Microsoft\Windows\Start Menu\Programs\Sallaha.lnk'
$runKey = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'
$arpKey = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\Sallaha'
$psExe = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'

function Copy-Tree([string]$From, [string]$To) {
    if (-not (Test-Path -LiteralPath $From)) { return }
    [void](New-Item -ItemType Directory -Path $To -Force)
    Copy-Item -Path (Join-Path $From '*') -Destination $To -Recurse -Force
}

# ---------------------------------------------------------------- restore (undo an uninstall)
if ($Restore) {
    if (-not (Test-Path -LiteralPath (Join-Path $Restore 'backup.json'))) { Write-Host "Not a Sallaha backup folder: $Restore" -ForegroundColor Red; exit 2 }
    $b = Get-Content -LiteralPath (Join-Path $Restore 'backup.json') -Raw | ConvertFrom-Json
    Copy-Tree (Join-Path $Restore 'program') $dest
    Copy-Tree (Join-Path $Restore 'data') $data
    if (Test-Path -LiteralPath (Join-Path $Restore 'Sallaha.lnk')) { Copy-Item -LiteralPath (Join-Path $Restore 'Sallaha.lnk') -Destination $lnk -Force }
    if ($b.RunValue) { New-ItemProperty -Path $runKey -Name 'Sallaha' -Value ([string]$b.RunValue) -PropertyType String -Force | Out-Null }
    if (Test-Path -LiteralPath (Join-Path $Restore 'arp.reg')) { $null = & cmd.exe /c ('reg.exe import "' + (Join-Path $Restore 'arp.reg') + '" >nul 2>&1') }
    Write-Host 'Sallaha restored. Start it from the Start Menu.' -ForegroundColor Green
    exit 0
}

# ---------------------------------------------------------------- 1) stop it
if (Test-Path (Join-Path $dest 'Sallaha.ps1')) {
    try {
        $sp = Start-Process -FilePath $psExe -ArgumentList @('-NoProfile','-ExecutionPolicy','Bypass','-File', ('"' + (Join-Path $dest 'Sallaha.ps1') + '"'), '-Stop') -WindowStyle Hidden -PassThru
        if (-not $sp.WaitForExit(15000)) { try { $sp.Kill() } catch { } }
    } catch { }
}
$sid = [System.Diagnostics.Process]::GetCurrentProcess().SessionId
$procs = @(); try { $procs = @(Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" -OperationTimeoutSec 10 -ErrorAction Stop) } catch { }
$procs | Where-Object { $_.CommandLine -like '*Programs\Sallaha\Sallaha.ps1*' -and $_.SessionId -eq $sid -and $_.ProcessId -ne $PID } |
    ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
Start-Sleep -Seconds 1

# ---------------------------------------------------------------- 2) backup (the way back)
$bk = ''
$runValue = ''; try { $runValue = [string](Get-ItemProperty -Path $runKey -Name 'Sallaha' -ErrorAction Stop).Sallaha } catch { }
if (-not $NoBackup) {
    foreach ($old in @(Get-ChildItem -LiteralPath $env:TEMP -Directory -Filter 'Sallaha-uninstall-*' -ErrorAction SilentlyContinue | Where-Object { $_.LastWriteTime -lt (Get-Date).AddDays(-7) })) {
        Remove-Item -LiteralPath $old.FullName -Recurse -Force -ErrorAction SilentlyContinue   # only our own old backups
    }
    $bk = Join-Path $env:TEMP ('Sallaha-uninstall-' + (Get-Date).ToString('yyyyMMdd-HHmmss'))
    try {
        Copy-Tree $dest (Join-Path $bk 'program')
        Copy-Tree $data (Join-Path $bk 'data')
        if (Test-Path -LiteralPath $lnk) { Copy-Item -LiteralPath $lnk -Destination (Join-Path $bk 'Sallaha.lnk') -Force }
        if (Test-Path $arpKey) { $null = & cmd.exe /c ('reg.exe export "HKCU\Software\Microsoft\Windows\CurrentVersion\Uninstall\Sallaha" "' + (Join-Path $bk 'arp.reg') + '" /y >nul 2>&1') }
        (@{ created = (Get-Date).ToString('o'); RunValue = $runValue; program = $dest; data = $data } | ConvertTo-Json) | Set-Content -LiteralPath (Join-Path $bk 'backup.json') -Encoding UTF8
        Copy-Item -LiteralPath $PSCommandPath -Destination (Join-Path $bk 'uninstall.ps1') -Force
    } catch { Write-Host "Backup failed, nothing was removed: $($_.Exception.Message)" -ForegroundColor Red; exit 3 }
}

# ---------------------------------------------------------------- 3) remove, with rollback if a step fails
$done = New-Object System.Collections.ArrayList
try {
    if ($runValue) { Remove-ItemProperty -Path $runKey -Name 'Sallaha' -ErrorAction Stop; [void]$done.Add('run') }
    if (Test-Path $arpKey) { Remove-Item -Path $arpKey -Recurse -ErrorAction Stop; [void]$done.Add('arp') }
    if (Test-Path -LiteralPath $lnk) { Remove-Item -LiteralPath $lnk -ErrorAction Stop; [void]$done.Add('lnk') }
    if (Test-Path -LiteralPath $prev) { Remove-Item -LiteralPath $prev -Recurse -Force -ErrorAction Stop }   # updater's previous version
    if (Test-Path $data) {
        if ($KeepLogs) { Get-ChildItem $data -Force | Where-Object { $_.Name -ne 'logs' } | Remove-Item -Recurse -Force -ErrorAction Stop }
        else { Remove-Item $data -Recurse -Force -ErrorAction Stop }
        [void]$done.Add('data')
    }
} catch {
    Write-Host "Uninstall step failed: $($_.Exception.Message). Putting back what was removed..." -ForegroundColor Yellow
    if ($bk) {
        if ($done -contains 'run' -and $runValue) { New-ItemProperty -Path $runKey -Name 'Sallaha' -Value $runValue -PropertyType String -Force | Out-Null }
        if ($done -contains 'lnk' -and (Test-Path (Join-Path $bk 'Sallaha.lnk'))) { Copy-Item (Join-Path $bk 'Sallaha.lnk') $lnk -Force }
        if ($done -contains 'arp' -and (Test-Path (Join-Path $bk 'arp.reg'))) { $null = & cmd.exe /c ('reg.exe import "' + (Join-Path $bk 'arp.reg') + '" >nul 2>&1') }
        Copy-Tree (Join-Path $bk 'data') $data
        Write-Host "Rolled back. Sallaha is still installed. Backup kept in $bk" -ForegroundColor Yellow
    }
    exit 4
}
# the program folder may contain this very script: delete it after we exit
if (Test-Path $dest) {
    $cmdExe = Join-Path $env:SystemRoot 'System32\cmd.exe'
    Start-Process -FilePath $cmdExe -ArgumentList "/c timeout /t 2 /nobreak >nul & rmdir /s /q `"$dest`"" -WindowStyle Hidden
}
Write-Host 'Sallaha removed.' -ForegroundColor Green
if ($bk) { Write-Host "Changed your mind? Run:  powershell -ExecutionPolicy Bypass -File `"$bk\uninstall.ps1`" -Restore `"$bk`"  (kept for 7 days)" }
