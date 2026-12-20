<# IT tool (run once by the person who owns the Zoho Self Client): stores the OAuth values for Export-RequestStatus.ps1 -Cloud in an encrypted
   file that only THIS Windows account on THIS computer can read (DPAPI). Nothing goes to the repo or to environment variables.
   Everything is typed into hidden prompts (not echoed, not logged).
   You need three things from Zoho API Console > Self Client: Client ID and Client Secret (tab "Client Secret"), and a grant code
   (tab "Generate Code", scope SDPOnDemand.requests.READ, valid 3 minutes: generate it right before you run this script).
   The script exchanges the code for a refresh token itself and saves only the refresh token. Re-run to replace.
   -Accounts is the Zoho accounts domain of your data centre (default https://accounts.zoho.com). #>
[CmdletBinding()]
param([string]$CredFile = (Join-Path $env:LOCALAPPDATA 'Sallaha-IT\sdp-oauth.xml'), [string]$Accounts = 'https://accounts.zoho.com')
$ErrorActionPreference = 'Stop'
if ($Accounts -notmatch '^https://accounts\.zoho\.[a-z.]{2,10}$') { throw '-Accounts must look like https://accounts.zoho.com' }
$plain = { param($ss) $b = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($ss); try { [Runtime.InteropServices.Marshal]::PtrToStringBSTR($b) } finally { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($b) } }
$cid = Read-Host 'Client ID' -AsSecureString
$csec = Read-Host 'Client Secret' -AsSecureString
$code = Read-Host 'Grant code (generated in the last 3 minutes)' -AsSecureString
foreach ($p in @($cid, $csec, $code)) { if ($p.Length -lt 10) { throw 'A value looks empty or too short; nothing was saved.' } }
$r = Invoke-RestMethod -Method Post -Uri ($Accounts + '/oauth/v2/token') -TimeoutSec 60 -Body @{
    grant_type = 'authorization_code'; client_id = (& $plain $cid); client_secret = (& $plain $csec); code = (& $plain $code) }
if (-not $r.refresh_token) { throw ('Zoho did not return a refresh token' + $(if ($r.error) { ': ' + $r.error } else { '' }) + '. Generate a new code and try again.') }
$rt = ConvertTo-SecureString ([string]$r.refresh_token) -AsPlainText -Force
$dir = Split-Path -Parent $CredFile
if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
[pscustomobject]@{ ClientId = $cid; ClientSecret = $csec; RefreshToken = $rt } | Export-Clixml -LiteralPath $CredFile
$r = $null
Write-Host "Done. Saved (encrypted for this account only): $CredFile"
