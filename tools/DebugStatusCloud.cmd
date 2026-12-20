@echo off
cd /d "%~dp0.."
if not exist "_results" mkdir "_results"
del "_results\debug-done.txt" 2>nul
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0Debug-StatusCloud.ps1" > "_results\debug-status.txt" 2>&1
echo done> "_results\debug-done.txt"
