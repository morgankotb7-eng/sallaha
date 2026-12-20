@echo off
rem Runs all Sallaha tests + read-only self-test, results in _results\
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0tools\Run-Everything.ps1"
