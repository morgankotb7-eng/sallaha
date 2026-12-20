@echo off
rem Read-only environment probe. Results in _results\probe.txt
powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -File "%~dp0Probe-Environment.ps1" > "%~dp0..\_results\probe-console.txt" 2>&1
