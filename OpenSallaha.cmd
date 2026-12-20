@echo off
rem Opens the installed Sallaha window (install it first with Install.cmd or UpdateInstalled.cmd)
start "" powershell.exe -NoProfile -STA -WindowStyle Hidden -ExecutionPolicy Bypass -File "%LOCALAPPDATA%\Programs\Sallaha\Sallaha.ps1" -Show
