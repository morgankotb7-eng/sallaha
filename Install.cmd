@echo off
rem Sallaha per-user install (no admin)
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0install.ps1" %*
pause
