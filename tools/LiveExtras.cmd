@echo off
rem Live tests: stuck print job, disconnected mapped drive, stats channel. Results in _results\extras.txt
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0Live-Extras.ps1" > "%~dp0..\_results\extras-console.txt" 2>&1
echo exit=%ERRORLEVEL% >> "%~dp0..\_results\extras-console.txt"
