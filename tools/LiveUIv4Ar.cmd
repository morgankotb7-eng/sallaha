@echo off
rem One live UI run (Arabic, light, dry run): result in _results\ui-v4-ar.txt
call "%~dp0StopTestUI.cmd"
powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -File "%~dp0Live-UIv4.ps1" -Lang ar-EG
