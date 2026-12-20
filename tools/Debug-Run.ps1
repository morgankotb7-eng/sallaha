# Starts the installed Sallaha in this (STA) process and records any error to _results\app-run.txt
$out = Join-Path (Split-Path -Parent $PSScriptRoot) '_results\app-run.txt'
"start $(Get-Date -Format s) apt=$([Threading.Thread]::CurrentThread.GetApartmentState())" | Out-File $out -Encoding utf8
$env:SALLAHA_UI_TRACE = '1'
try {
    & (Join-Path $env:LOCALAPPDATA 'Programs\Sallaha\Sallaha.ps1') -Show *>&1 | ForEach-Object { "$_" | Out-File $out -Append -Encoding utf8 }
} catch {
    ("EXCEPTION: " + $_.Exception.Message + "`r`n" + $_.ScriptStackTrace + "`r`n" + $_.InvocationInfo.PositionMessage) | Out-File $out -Append -Encoding utf8
}
"end $(Get-Date -Format s)" | Out-File $out -Append -Encoding utf8
