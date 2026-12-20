@echo off
rem Team e-mail draft test in classic Outlook. Nothing is sent. Results in _results\teammail.txt
powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -File "%~dp0Live-TeamMail.ps1" > "%~dp0..\_results\teammail-console.txt" 2>&1
