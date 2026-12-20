@echo off
rem Runs the live UI check while CPU cores are saturated (simulates a slow PC). Results: _results\slow-load-*.txt
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0Live-Slow.ps1" -PerCore 1 -Tag slow1
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0Live-Slow.ps1" -PerCore 2 -NoMotion -Tag slow2-nomotion
