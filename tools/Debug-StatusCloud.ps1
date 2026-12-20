# Debug helper: shows what ServiceDesk Plus Cloud answers to the status search (counts and ids only, no secrets)
$ErrorActionPreference = 'Stop'
$cf = Join-Path $env:LOCALAPPDATA 'Sallaha-IT\sdp-oauth.xml'
$c = Import-Clixml -LiteralPath $cf
$plain = { param($ss) $b = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($ss); try { [Runtime.InteropServices.Marshal]::PtrToStringBSTR($b) } finally { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($b) } }
$tok = Invoke-RestMethod -Method Post -Uri 'https://accounts.zoho.com/oauth/v2/token' -TimeoutSec 60 -Body @{
  grant_type = 'refresh_token'; client_id = (& $plain $c.ClientId); client_secret = (& $plain $c.ClientSecret); refresh_token = (& $plain $c.RefreshToken) }
# the ServiceDesk Plus address comes from TicketPortalUrl in the local config
$base = ([string](Get-Content -Raw -LiteralPath (Join-Path (Split-Path -Parent $PSScriptRoot) 'app\config\sallaha.config.json') | ConvertFrom-Json).TicketPortalUrl).TrimEnd('/')
if ($base -notmatch '^https://') { throw 'Set TicketPortalUrl in app\config\sallaha.config.json first.' }
$hdr = @{ Authorization = ('Zoho-oauthtoken ' + $tok.access_token); Accept = 'application/vnd.manageengine.sdp.v3+json' }
function Ask($label, $crit) {
  $body = @{ list_info = @{ row_count = 5; sort_field = 'id'; sort_order = 'desc'; search_criteria = $crit
     fields_required = @('id','display_id','subject','status','technician','last_updated_time') } } | ConvertTo-Json -Depth 6 -Compress
  try {
    $r = Invoke-WebRequest -Uri (($base + '/api/v3/requests?input_data=') + [Uri]::EscapeDataString($body)) -Headers $hdr -Method Get -UseBasicParsing -TimeoutSec 60
    $j = $r.Content | ConvertFrom-Json
    "{0}: HTTP {1}, rows={2}" -f $label, [int]$r.StatusCode, @($j.requests).Count
    if (@($j.requests).Count -eq 0) { "   raw: " + $r.Content.Substring(0, [Math]::Min(900, $r.Content.Length)) }
    foreach ($q in @($j.requests)) { "   id={0} display={1} status={2} subject={3}" -f $q.id, $q.display_id, $q.status.name, $q.subject }
  } catch { "{0}: FAILED {1}" -f $label, $_.Exception.Message
    if ($_.Exception.Response) { try { (New-Object IO.StreamReader($_.Exception.Response.GetResponseStream())).ReadToEnd() } catch {} } }
}
Ask 'contains SAL-R:' @{ field='subject'; condition='contains'; value='SAL-R:' }
Ask 'contains KQTT2346' @{ field='subject'; condition='contains'; value='KQTT2346' }
Ask 'contains TEST - Sallaha' @{ field='subject'; condition='contains'; value='Sallaha status check' }

# direct read of the test request (id from its page URL) and two other search forms
try {
  $r = Invoke-WebRequest -Uri ($base + '/api/v3/requests/207384000027792078') -Headers $hdr -Method Get -UseBasicParsing -TimeoutSec 60
  $j = $r.Content | ConvertFrom-Json
  "direct get: HTTP {0}, display={1} status={2} subject={3} created={4}" -f [int]$r.StatusCode, $j.request.display_id, $j.request.status.name, $j.request.subject, $j.request.created_time.display_value
} catch { "direct get: FAILED " + $_.Exception.Message }
Ask 'display_id is 57869' @{ field='display_id'; condition='is'; value='57869' }
Ask 'id greater than' @{ field='id'; condition='gt'; value='207384000027792000' }
