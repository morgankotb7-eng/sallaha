@echo off
rem Live check of update/rollback, rollout rings, kill switch and no-code playbooks (separate test copy in %TEMP%, dry run)
cd /d "%~dp0.."
powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -File "%~dp0Live-Update.ps1"
