<# IT tool: copies the status of requests that Sallaha sent into request-status.json, so each employee's "My requests" list
   shows Received / In progress / Resolved without calling the Service Desk. Run it on an IT server as a scheduled task (every 5-10 minutes).
   What it does: asks ServiceDesk Plus (REST v3, read-only list call) for requests whose subject contains [SAL-R:xxxxxxxx], maps each
   SDP status to one of six fixed words, and writes <Folder>\request-status.json (id, status, time only: no names, no subjects, no text).
   Secrets are NEVER stored in Sallaha or its repo.
   ServiceDesk Plus on-premises: give the technician API key with the environment variable SDP_API_KEY, or -KeyFile (a text file readable only by
   the account that runs the task). Use a technician with view-only rights to requests.
   ServiceDesk Plus Cloud (the page title says "ServiceDesk Plus Cloud"): API keys do not exist there, it uses OAuth. Use -Cloud with the environment
   variables SDP_CLIENT_ID, SDP_CLIENT_SECRET and SDP_REFRESH_TOKEN (a Zoho "Self Client" with the scope SDPOnDemand.requests.READ, created once by the
   SDP admin; -OAuthAccounts is the Zoho accounts domain of your data centre, e.g. https://accounts.zoho.eu).
   Cloud: -SdpUrl must include the portal, e.g. https://servicedesk.example.com/app/itdesk (without it the list comes back empty).
   Test without SDP:  .\Export-RequestStatus.ps1 -Folder C:\temp -FromFile sample-sdp-answer.json
   Examples:
     $env:SDP_API_KEY = '...'; .\Export-RequestStatus.ps1 -Folder \\fileserver\Sallaha\central -SdpUrl https://sdp.example.local:8080 #>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$Folder,
    [string]$SdpUrl, [string]$KeyFile, [string]$FromFile,
    [int]$KeepDays = 14, [int]$MaxRows = 500,
    [switch]$Cloud, [string]$OAuthAccounts = 'https://accounts.zoho.com',
    [string]$CredFile = (Join-Path $env:LOCALAPPDATA 'Sallaha-IT\sdp-oauth.xml')
)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$app = Join-Path $root 'app'; if (-not (Test-Path (Join-Path $app 'src'))) { $app = $root }
Import-Module (Join-Path $app 'src\Sallaha.Core.psm1') -Force -DisableNameChecking

$answer = ''
if ($FromFile) { $answer = [System.IO.File]::ReadAllText($FromFile, [Text.Encoding]::UTF8) }
else {
    if (-not $SdpUrl -or $SdpUrl -notmatch '^https://[A-Za-z0-9.-]+(:\d{1,5})?(/[A-Za-z0-9._/-]*)?$') { throw 'Give -SdpUrl like https://sdp.example.local:8080 (https only).' }
    $hdr = @{}
    if ($Cloud) {
        if ($OAuthAccounts -notmatch '^https://accounts\.zoho\.[a-z.]{2,10}$') { throw '-OAuthAccounts must look like https://accounts.zoho.com' }
        $cid = $env:SDP_CLIENT_ID; $csec = $env:SDP_CLIENT_SECRET; $rtok = $env:SDP_REFRESH_TOKEN
        if ((-not $cid -or -not $csec -or -not $rtok) -and (Test-Path -LiteralPath $CredFile)) {
            $c = Import-Clixml -LiteralPath $CredFile
            $plain = { param($ss) $b = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($ss); try { [Runtime.InteropServices.Marshal]::PtrToStringBSTR($b) } finally { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($b) } }
            $cid = & $plain $c.ClientId; $csec = & $plain $c.ClientSecret; $rtok = & $plain $c.RefreshToken
        }
        if (-not $cid -or -not $csec -or -not $rtok) { throw 'Cloud mode needs the credentials: run tools\Setup-SdpOAuth.ps1 once (or set SDP_CLIENT_ID, SDP_CLIENT_SECRET, SDP_REFRESH_TOKEN).' }
        $tok = Invoke-RestMethod -Method Post -Uri ($OAuthAccounts + '/oauth/v2/token') -TimeoutSec 60 -Body @{
            grant_type = 'refresh_token'; client_id = $cid; client_secret = $csec; refresh_token = $rtok }
        $cid = $null; $csec = $null; $rtok = $null
        if (-not $tok.access_token) { throw 'OAuth refresh did not return an access token' }
        $hdr = @{ Authorization = ('Zoho-oauthtoken ' + $tok.access_token); Accept = 'application/vnd.manageengine.sdp.v3+json' }
    } else {
        $key = $env:SDP_API_KEY
        if (-not $key -and $KeyFile) { $key = ([System.IO.File]::ReadAllText($KeyFile)).Trim() }
        if (-not $key) { throw 'No API key: set the SDP_API_KEY environment variable or pass -KeyFile (or use -Cloud).' }
        $hdr = @{ authtoken = $key; Accept = 'application/vnd.manageengine.sdp.v3+json' }
    }
    $body = @{ list_info = @{ row_count = $MaxRows; sort_field = 'last_updated_time'; sort_order = 'desc'
                              search_criteria = @{ field = 'subject'; condition = 'contains'; value = 'SAL-R:' }
                              fields_required = @('id', 'display_id', 'subject', 'status', 'technician', 'last_updated_time') } } | ConvertTo-Json -Depth 6 -Compress
    $uri = ($SdpUrl.TrimEnd('/')) + '/api/v3/requests?input_data=' + [Uri]::EscapeDataString($body)
    $r = Invoke-WebRequest -Uri $uri -Headers $hdr -Method Get -UseBasicParsing -TimeoutSec 60
    $answer = [string]$r.Content
    $hdr = $null; $key = $null
}
$out = ConvertFrom-SallahaSdpRequests -Json $answer -KeepDays $KeepDays
if (-not (Test-Path -LiteralPath $Folder)) { throw "Folder not found: $Folder" }
$file = Join-Path $Folder 'request-status.json'; $tmp = $file + '.tmp'
[System.IO.File]::WriteAllText($tmp, $out, (New-Object Text.UTF8Encoding($false)))
Move-Item -LiteralPath $tmp -Destination $file -Force
$n = @((ConvertTo-SallahaRequestStatus -Json $out)).Count
Write-Host ("Written {0} ({1} request(s))" -f $file, $n)
