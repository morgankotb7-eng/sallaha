@echo off
rem Real no-code fix on a test folder in %TEMP%; a quarantined file is held open so the first Undo fails, then Try again
cd /d "%~dp0.."
powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -File "%~dp0Live-UIv4.ps1" -UndoRetry
