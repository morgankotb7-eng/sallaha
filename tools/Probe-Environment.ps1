# Read-only environment probe for Sallaha v2 design (no changes, no mail content: sizes and names of stores only).
# Results: <kit>\_results\probe.txt
$ErrorActionPreference = 'Continue'
$root = Split-Path -Parent $PSScriptRoot
$out = Join-Path $root '_results\probe.txt'
"probe $(Get-Date -Format s) user=$env:USERNAME domain=$env:USERDOMAIN dns=$env:USERDNSDOMAIN" | Out-File $out -Encoding utf8
function Note([string]$m) { $m | Out-File $out -Append -Encoding utf8 }

Note "`n[os] $((Get-CimInstance Win32_OperatingSystem -OperationTimeoutSec 10).Caption) build $([Environment]::OSVersion.Version)"
try { $c2r = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Office\ClickToRun\Configuration' -ErrorAction Stop; Note "[office] $($c2r.VersionToReport) channel=$($c2r.CDNBaseUrl -replace '.*/','') platform=$($c2r.Platform)" } catch { Note '[office] no C2R info' }

# password expiry (domain query, works without admin when the DC is reachable)
$sw = [Diagnostics.Stopwatch]::StartNew()
try {
    $ds = New-Object System.DirectoryServices.DirectorySearcher
    $ds.Filter = "(&(objectCategory=person)(sAMAccountName=$env:USERNAME))"
    [void]$ds.PropertiesToLoad.Add('msDS-UserPasswordExpiryTimeComputed'); [void]$ds.PropertiesToLoad.Add('pwdLastSet')
    $ds.ClientTimeout = [TimeSpan]::FromSeconds(8)
    $r = $ds.FindOne()
    if ($r) {
        $v = [int64]$r.Properties['msds-userpasswordexpirytimecomputed'][0]
        if ($v -gt 0 -and $v -lt [DateTime]::MaxValue.ToFileTimeUtc()) { Note "[password] expires $([DateTime]::FromFileTime($v).ToString('yyyy-MM-dd HH:mm')) (in $([math]::Round(([DateTime]::FromFileTime($v) - (Get-Date)).TotalDays,1)) days) via LDAP in $($sw.ElapsedMilliseconds) ms" }
        else { Note "[password] never expires or not computed (value $v)" }
    } else { Note '[password] user not found' }
} catch { Note "[password] LDAP failed in $($sw.ElapsedMilliseconds) ms: $($_.Exception.Message)" }

# saved credentials (names only, counted by kind)
try {
    $lines = @(cmdkey /list 2>$null | Where-Object { $_ -match 'Target:' } | ForEach-Object { ($_ -replace '.*Target:\s*', '').Trim() })
    $office = @($lines | Where-Object { $_ -match 'MicrosoftOffice|msteams|OneDrive Cached|ADAL|AAD|virtualapp/didlogical' })
    Note "[credentials] total=$($lines.Count) office/teams-related=$($office.Count)"
    $office | Select-Object -First 15 | ForEach-Object { Note ("   " + ($_ -replace '(?<=[=:])[^=:]{24,}', '<id>')) }
} catch { Note "[credentials] $($_.Exception.Message)" }

# printers
try {
    $p = @(Get-Printer -ErrorAction Stop)
    $p | ForEach-Object { Note ("[printer] {0} | type={1} | port={2} | shared-from={3} | driver={4}" -f $_.Name, $_.Type, $_.PortName, $_.ComputerName, $_.DriverName) }
    $servers = @($p | Where-Object { $_.Type -eq 'Connection' -and $_.ComputerName } | ForEach-Object { $_.ComputerName } | Sort-Object -Unique)
    if ($servers.Count -eq 0) { Note '[print-server] none connected' }
    foreach ($s in $servers) {
        $sw.Restart()
        try { $sh = @(Get-Printer -ComputerName $s -ErrorAction Stop | Where-Object { $_.Shared }); Note "[print-server] $s shares $($sh.Count) printers ($($sw.ElapsedMilliseconds) ms): $((@($sh | Select-Object -First 12 | ForEach-Object { $_.ShareName })) -join ', ')" }
        catch { Note "[print-server] $s not readable ($($sw.ElapsedMilliseconds) ms): $($_.Exception.Message)" }
    }
} catch { Note "[printer] $($_.Exception.Message)" }

# Outlook stores (classic only; sizes and store names, no content)
try {
    if (Get-Process OUTLOOK -ErrorAction SilentlyContinue) {
        $ol = [Runtime.InteropServices.Marshal]::GetActiveObject('Outlook.Application')
        foreach ($st in @($ol.Session.Stores)) {
            $pa = $st.PropertyAccessor
            $size = $null; $quota = $null
            try { $size = [int64]$pa.GetProperty('http://schemas.microsoft.com/mapi/proptag/0x0E080014') } catch { }
            try { $quota = [int64]$pa.GetProperty('http://schemas.microsoft.com/mapi/proptag/0x666C0003') } catch { }   # PR_PROHIBIT_SEND_QUOTA (KB)
            Note ("[outlook-store] {0} | type={1} | size={2} MB | send-quota={3} MB | cached={4}" -f ($st.DisplayName -replace '@.*', '@...'), $st.ExchangeStoreType, $(if ($size) { [math]::Round($size / 1MB) } else { '?' }), $(if ($quota) { [math]::Round($quota / 1024) } else { '?' }), $st.IsCachedExchange)
        }
        try { $pst = (Get-ItemProperty 'HKCU:\Software\Policies\Microsoft\Office\16.0\Outlook' -ErrorAction Stop); Note "[outlook-policy] DisablePST=$($pst.DisablePST) PSTDisableGrow=$($pst.PSTDisableGrow)" } catch { Note '[outlook-policy] no PST policy in HKCU' }
    } else { Note '[outlook] classic Outlook not running: stores not read' }
} catch { Note "[outlook] $($_.Exception.Message)" }

# disk usage hot spots (sizes only)
foreach ($d in @(@('Downloads', (Join-Path $env:USERPROFILE 'Downloads')), @('Temp', $env:TEMP), @('Teams cache', (Join-Path $env:LOCALAPPDATA 'Packages\MSTeams_8wekyb3d8bbwe\LocalCache')))) {
    try { $s = (Get-ChildItem -LiteralPath $d[1] -Recurse -File -Force -ErrorAction SilentlyContinue | Measure-Object Length -Sum).Sum; Note ("[disk] {0}: {1} MB" -f $d[0], [math]::Round($s / 1MB)) } catch { }
}
$od = Get-ChildItem Env: | Where-Object { $_.Name -like 'OneDrive*' } | Select-Object -First 1
Note "[onedrive] $(if ($od) { 'folder set' } else { 'not set' })"
Note "DONE"
