@echo off
rem Replaces the installed Sallaha with this copy: stops it, removes the old program folder, copies this version,
rem resets the settings to this copy's config\sallaha.config.json (so test values left in the installed config go away), keeps the history, starts it (no start-at-login), then checks it. Results: _results\update.txt, _results\install-v4.txt
if not exist "%~dp0_results" mkdir "%~dp0_results"
if exist "%LOCALAPPDATA%\Sallaha\ready.json" del /q "%LOCALAPPDATA%\Sallaha\ready.json"
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0install.ps1" -NoAutostart -Config "%~dp0app\config\sallaha.config.json" > "%~dp0_results\update.txt" 2>&1
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0tools\Check-InstallV4.ps1"
