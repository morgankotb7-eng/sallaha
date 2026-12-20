@echo off
rem Classic Outlook COM test, self-addressed only. Results in _results\outlook.txt
powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -File "%~dp0Live-Outlook.ps1" > "%~dp0..\_results\outlook-console.txt" 2>&1
