@echo off
rem v4.1 check (~10 min): tests, read-only probe of devices / restart / Office, live UI EN+AR with screenshots, then installs this version.
rem Nothing is e-mailed, submitted, launched or changed on the PC. Results: _results\v41-*.txt
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0tools\Run-V41Check.ps1"
