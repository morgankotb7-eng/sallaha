@echo off
rem One live UI run (English, light, dry run) with its logs kept in _results\ui-v4-en-logs
call "%~dp0StopTestUI.cmd"
powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -File "%~dp0Live-UIv4.ps1" -Lang en
