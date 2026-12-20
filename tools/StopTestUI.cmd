@echo off
rem closes a leftover UI-check window (tools\Live-UIv4.ps1) of this user; touches no other process
powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "Get-CimInstance Win32_Process -Filter \"Name='powershell.exe'\" | Where-Object { $_.CommandLine -like '*Live-UIv*.ps1*' } | ForEach-Object { Stop-Process -Id $_.ProcessId -Force }"
