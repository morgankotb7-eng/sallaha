@echo off
rem Starts the installed Sallaha exactly like the Run key does, but visible, so startup errors can be read
powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -File "%LOCALAPPDATA%\Programs\Sallaha\Sallaha.ps1" -Show
echo exit code %ERRORLEVEL%
pause
