@echo off
rem Restarts the installed Sallaha and opens its window (use after an update)
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%LOCALAPPDATA%\Programs\Sallaha\Sallaha.ps1" -Stop
start "" powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -WindowStyle Hidden -File "%LOCALAPPDATA%\Programs\Sallaha\Sallaha.ps1" -Show
