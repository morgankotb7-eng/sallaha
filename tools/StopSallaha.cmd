@echo off
rem Asks the running Sallaha to exit cleanly
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%LOCALAPPDATA%\Programs\Sallaha\Sallaha.ps1" -Stop
