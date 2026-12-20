<#
  Signs all Sallaha scripts with a code-signing certificate from the current user's store. No admin needed.
  Usage: powershell -NoProfile -ExecutionPolicy Bypass -File tools\Sign-Sallaha.ps1 [-Thumbprint <thumb>] [-TimestampServer <url>]
  Note: a timestamp server needs internet access; leave it empty on isolated networks (signature then expires with the cert).
#>
param([string]$Thumbprint = '', [string]$TimestampServer = '')
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$certs = @(Get-ChildItem Cert:\CurrentUser\My -CodeSigningCert | Where-Object { $_.NotAfter -gt (Get-Date) })
if ($Thumbprint) { $certs = @($certs | Where-Object { $_.Thumbprint -eq $Thumbprint }) }
if ($certs.Count -eq 0) { throw 'No valid code-signing certificate found in Cert:\CurrentUser\My' }
if ($certs.Count -gt 1) { $certs | Format-Table Thumbprint, Subject, NotAfter; throw 'More than one certificate: pass -Thumbprint' }
$cert = $certs[0]
$files = Get-ChildItem $root -Recurse -Include *.ps1, *.psm1 | Where-Object { $_.FullName -notlike '*\tests\*' -or $_.Name -eq 'Run-Tests.ps1' }
foreach ($f in $files) {
    if ($TimestampServer) { $r = Set-AuthenticodeSignature -FilePath $f.FullName -Certificate $cert -TimestampServer $TimestampServer -HashAlgorithm SHA256 }
    else { $r = Set-AuthenticodeSignature -FilePath $f.FullName -Certificate $cert -HashAlgorithm SHA256 }
    '{0,-10} {1}' -f $r.Status, $f.FullName.Substring($root.Length + 1)
}
