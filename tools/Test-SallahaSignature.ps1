<#
  Checks the Authenticode signature of every Sallaha script (read-only). Run after tools\Sign-Sallaha.ps1 and on a pilot PC.
  Usage: powershell -NoProfile -ExecutionPolicy Bypass -File tools\Test-SallahaSignature.ps1 [-Path <folder>] [-Thumbprint <expected>]
  Exit code 0 = every file is signed, valid, and (with -Thumbprint) signed by that certificate; 1 = at least one problem.
  -Path defaults to this kit; use -Path "$env:LOCALAPPDATA\Programs\Sallaha" to check the installed copy.
#>
param([string]$Path = '', [string]$Thumbprint = '')
$root = $Path; if (-not $root) { $root = Split-Path -Parent $PSScriptRoot }
$files = @(Get-ChildItem -LiteralPath $root -Recurse -Include *.ps1, *.psm1 -File | Where-Object { $_.FullName -notlike '*\_results\*' })
if ($files.Count -eq 0) { Write-Host "No scripts under $root"; exit 1 }
$bad = 0
foreach ($f in $files) {
    $s = Get-AuthenticodeSignature -FilePath $f.FullName
    $who = ''; if ($s.SignerCertificate) { $who = $s.SignerCertificate.Subject + '  ' + $s.SignerCertificate.Thumbprint }
    $ok = ($s.Status -eq 'Valid')
    if ($ok -and $Thumbprint -and $s.SignerCertificate.Thumbprint -ne $Thumbprint.Replace(' ', '').ToUpperInvariant()) { $ok = $false; $who += '  (not the expected certificate)' }
    $ts = ''; if ($s.TimeStamperCertificate) { $ts = ' timestamped' }
    if (-not $ok) { $bad++ }
    '{0,-12} {1}{2}  {3}' -f $s.Status, $f.FullName.Substring($root.Length).TrimStart('\'), $ts, $who
}
"`n{0} files, {1} with a problem" -f $files.Count, $bad
if ($bad) { exit 1 } else { exit 0 }
