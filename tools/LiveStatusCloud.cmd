@echo off
rem Live check of the Cloud status export: one read-only list call to ServiceDesk Plus Cloud. No request is created or changed.
rem Needs tools\Setup-SdpOAuth.ps1 to have been run once by this Windows user. Output: _results\status-cloud.txt
cd /d "%~dp0.."
if not exist "_results" mkdir "_results"
if not exist "_results\status-test" mkdir "_results\status-test"
del "_results\status-cloud-done.txt" 2>nul
powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "try { & '%~dp0Export-RequestStatus.ps1' -Folder '%~dp0..\_results\status-test' -SdpUrl ([string](Get-Content -Raw -LiteralPath '%~dp0..\app\config\sallaha.config.json' | ConvertFrom-Json).TicketPortalUrl).TrimEnd('/') -Cloud; 'EXIT=0' } catch { 'FAILED: ' + $_.Exception.Message; if ($_.Exception.Response) { 'HTTP ' + [int]$_.Exception.Response.StatusCode } }" > "_results\status-cloud.txt" 2>&1
type "_results\status-test\request-status.json" >> "_results\status-cloud.txt" 2>nul
echo done> "_results\status-cloud-done.txt"
