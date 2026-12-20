@echo off
rem One live run with a real, reversible fix (Teams cache, only when Teams is closed) and Undo; logs in _results
call "%~dp0StopTestUI.cmd"
powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -File "%~dp0Live-UIv4.ps1" -Lang en -RealFix
