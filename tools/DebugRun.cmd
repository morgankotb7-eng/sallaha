@echo off
rem Starts the installed Sallaha with UI tracing; output and errors go to _results\app-run.txt
powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -File "%~dp0Debug-Run.ps1"
