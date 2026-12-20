@echo off
rem Per-user install WITHOUT start-at-login (for PCs where security software blocks the autostart step)
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0install.ps1" -NoAutostart %*
pause
