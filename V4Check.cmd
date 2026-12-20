@echo off
rem Full v4 check on this laptop (~20 min): tests, live UI (EN/AR, light/dark), one reversible real fix + Undo, Undo + Try again, update/rollback/rings/kill switch/no-code, uninstall/restore, install, install check.
rem Nothing is e-mailed or submitted. Results: _results\*.txt   Screenshots: docs\screenshots\v4-*.jpg
call "%~dp0tools\StopTestUI.cmd"
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0tools\Run-V4Check.ps1"
