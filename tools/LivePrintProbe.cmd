@echo off
rem Finds which print-job cancel method works without admin. Results in _results\printprobe.txt
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0Live-PrintCancelProbe.ps1" > "%~dp0..\_results\printprobe-console.txt" 2>&1
