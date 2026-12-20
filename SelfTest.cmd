@echo off
rem Read-only health report. Changes nothing.
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0app\Sallaha.ps1" -SelfTest
pause
