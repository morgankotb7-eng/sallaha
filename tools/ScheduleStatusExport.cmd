@echo off
rem Pilot: schedule the read-only status export for this Windows user. Result: _results\schedule.txt
cd /d "%~dp0.."
if not exist "_results" mkdir "_results"
del "_results\schedule-done.txt" 2>nul
powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "try { & '%~dp0Schedule-StatusExport.ps1'; Start-ScheduledTask -TaskName 'Sallaha status export'; Start-Sleep -Seconds 25; $i = Get-ScheduledTaskInfo -TaskName 'Sallaha status export'; 'State: ' + (Get-ScheduledTask -TaskName 'Sallaha status export').State; 'LastTaskResult: ' + $i.LastTaskResult; 'LastRunTime: ' + $i.LastRunTime; 'NextRunTime: ' + $i.NextRunTime; $f = Join-Path $env:LOCALAPPDATA 'Sallaha-IT\central\request-status.json'; if (Test-Path $f) { 'request-status.json:'; Get-Content -Raw $f } else { 'request-status.json NOT FOUND' } } catch { 'FAILED: ' + $_.Exception.Message }" > "_results\schedule.txt" 2>&1
echo done> "_results\schedule-done.txt"
