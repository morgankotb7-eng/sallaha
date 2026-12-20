# Sallaha.Core.psm1 - pure logic (no direct Windows calls). PowerShell 5.1 and 7 compatible.
# Keep this file ASCII-only: Arabic lives in JSON files (PS 5.1 mis-reads UTF-8 .ps1 without BOM).
Set-StrictMode -Version 2.0

$script:KnownFixIds = @('teams.cache','outlook.restart','onedrive.reset','temp.cleanup','browser.cache',
                        'print.queue','drives.reconnect','apps.hung','sap.cache','network.report',
                        'downloads.cleanup','outlook.mailbox','credentials.office','office.resiliency',
                        'devices.report','updates.check')
$script:KnownCheckIds = @('disk','onedrive','apps','uptime','network','printer','password','devices','restart')
# v4.1 device check: only classes a user plugs in or uses every day; codes that mean "disabled on purpose" or "not present" are ignored.
$script:DeviceClasses = @('Camera','Image','Mouse','Keyboard','HIDClass','AudioEndpoint','MEDIA','Bluetooth','Printer','USB',
                          'Display','Biometric','SmartCardReader','Monitor')
$script:DeviceIgnoreCodes = @(22, 24, 45)
# v2 Downloads cleanup: only re-downloadable files (installers, partial downloads). Never archives or documents.
$script:DownloadsCleanupExtensions = @('.exe','.msi','.msix','.iso','.crdownload','.part','.tmp')
$script:NeverKill = @('explorer','lsass','csrss','winlogon','svchost','services','smss','wininit','dwm','system',
                      'idle','registry','fontdrvhost','sihost','taskhostw','ctfmon','searchhost','startmenuexperiencehost',
                      'msmpeng','securityhealthservice','powershell','pwsh')
$script:ProtectedExtensions = @('.ost','.pst','.nst','.doc','.docx','.docm','.xls','.xlsx','.xlsm','.xlsb','.ppt','.pptx',
                                '.pdf','.msg','.eml','.txt','.csv','.one','.vsdx','.accdb','.mdb','.zip','.rar','.7z',
                                '.jpg','.jpeg','.png','.dwg','.sql','.bak','.kdbx','.pfx','.key')
# Document-like types that must never be inside a cache folder we move (strict list above is for %TEMP% deletes).
$script:DocExtensions = @('.ost','.pst','.nst','.doc','.docx','.docm','.xls','.xlsx','.xlsm','.xlsb','.ppt','.pptx',
                          '.pdf','.msg','.eml','.one','.vsdx','.accdb','.mdb','.dwg','.kdbx','.pfx','.key')

# ----------------------------------------------------------------- files / json
function ConvertTo-SallahaHashtable {
    param($InputObject)
    if ($null -eq $InputObject) { return $null }
    if ($InputObject -is [System.Collections.IDictionary]) {
        $h = @{}
        foreach ($k in $InputObject.Keys) { $h[$k] = ConvertTo-SallahaHashtable $InputObject[$k] }
        return $h
    }
    if ($InputObject -is [string]) { return $InputObject }
    if ($InputObject -is [System.Management.Automation.PSCustomObject]) {
        $h = @{}
        foreach ($p in $InputObject.PSObject.Properties) { $h[$p.Name] = ConvertTo-SallahaHashtable $p.Value }
        return $h
    }
    if ($InputObject -is [System.Collections.IEnumerable]) {
        $list = New-Object System.Collections.ArrayList
        foreach ($i in $InputObject) { [void]$list.Add((ConvertTo-SallahaHashtable $i)) }
        return ,($list.ToArray())
    }
    return $InputObject
}

function Read-SallahaJson {
    param([Parameter(Mandatory)][string]$Path)
    $text = [System.IO.File]::ReadAllText($Path, [System.Text.Encoding]::UTF8)   # handles BOM / no-BOM
    $obj = ConvertFrom-Json -InputObject $text
    return ConvertTo-SallahaHashtable $obj
}

function Write-SallahaTextFile {
    # Atomic UTF-8 (no BOM) write: temp file + replace.
    param([Parameter(Mandatory)][string]$Path, [Parameter(Mandatory)][AllowEmptyString()][string]$Text)
    $dir = Split-Path -Parent $Path
    if ($dir -and -not (Test-Path -LiteralPath $dir)) { [void](New-Item -ItemType Directory -Path $dir -Force) }
    $tmp = $Path + '.tmp'
    [System.IO.File]::WriteAllText($tmp, $Text, (New-Object System.Text.UTF8Encoding($false)))
    if (Test-Path -LiteralPath $Path) { Remove-Item -LiteralPath $Path -Force }
    Move-Item -LiteralPath $tmp -Destination $Path -Force
}

function ConvertTo-SallahaDate {
    # PS 7 ConvertFrom-Json turns ISO strings into [datetime]; PS 5.1 keeps strings. Accept both, culture-independent.
    param($Value)
    if ($Value -is [datetime]) { return $Value }
    return [datetime]::Parse([string]$Value, [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::RoundtripKind)
}

# ----------------------------------------------------------------- paths
function Get-SallahaPaths {
    param([string]$LocalAppData = $env:LOCALAPPDATA, [string]$AppData = $env:APPDATA, [string]$UserProfile = $env:USERPROFILE,
          [string]$Downloads = '')
    $data = Join-Path $LocalAppData 'Sallaha'
    if (-not $Downloads -and $UserProfile) { $Downloads = Join-Path $UserProfile 'Downloads' }
    return @{
        LocalAppData = $LocalAppData
        AppData      = $AppData
        UserProfile  = $UserProfile
        Program      = (Join-Path (Join-Path $LocalAppData 'Programs') 'Sallaha')
        Data         = $data
        Logs         = (Join-Path $data 'logs')
        Quarantine   = (Join-Path $data 'quarantine')
        Reports      = (Join-Path $data 'reports')
        State        = (Join-Path $data 'state.json')
        Audit        = (Join-Path $data 'audit.log')
        Queue        = (Join-Path $data 'queue.json')
        StatQueue    = (Join-Path $data 'stats-queue.jsonl')
        Schedule     = (Join-Path $data 'schedule.json')
        RosterCache  = (Join-Path $data 'roster-cache.json')
        Prefs        = (Join-Path $data 'prefs.json')
        Downloads    = $Downloads
    }
}

# ----------------------------------------------------------------- config
function Get-SallahaDefaultConfig {
    return @{
        ConfigVersion = 4; Language = 'en'; KillSwitch = $false; CentralKillSwitchPath = ''; StatsSharePath = ''; DryRun = $false
        AllowSilentFixes = $true; CheckIntervalMinutes = 30; NotifyCooldownMinutes = 120; ConsentTimeoutSeconds = 120
        HelpdeskMailbox = ''; SendAutoFixedEmails = $true; MaxAutoFixEmailsPerDay = 5; SiteName = ''
        DiskFreePercentWarn = 10; DiskFreeGBWarn = 5; RebootReminderDays = 7; TempMinAgeDays = 7
        QuarantineRetentionDays = 3; LogRetentionDays = 30
        InternalHosts = @(); KillableProcesses = @('OUTLOOK','olk','ms-teams','Teams','msedge','chrome','saplogon','sapgui')
        EnabledFixes = @('teams.cache','outlook.restart','temp.cleanup','browser.cache','print.queue',
                         'drives.reconnect','apps.hung','sap.cache','network.report','downloads.cleanup','outlook.mailbox',
                         'credentials.office','office.resiliency','devices.report','updates.check')
        EnabledChecks = @('disk','onedrive','apps','uptime','network','printer','password','devices','restart')
        AnnouncementsPath = ''; ExpiryWarnDays = 7; TicketMaxPerDay = 10; TicketSendMode = 'display'; TicketPortalUrl = ''; TicketTeams = @(); DownloadsMinAgeDays = 30
        RosterPath = ''; RolloutPath = ''; UpdateSharePath = ''; NoCodePlaybooksPath = ''; AllowLocalSharePaths = $false
        MinutesPerFix = 20; Theme = 'system'; FollowUpHours = 24; OutageHosts = 5
    }
}

# https address of the IT portal (ServiceDesk Plus). Only https, no user:password, no spaces or quotes.
function Test-SallahaPortalUrl {
    param([string]$Url)
    if ([string]::IsNullOrWhiteSpace($Url)) { return $false }
    if ($Url.Length -gt 300 -or $Url -match '[\s"<>^`\\]') { return $false }
    $u = $null
    if (-not [Uri]::TryCreate($Url, [UriKind]::Absolute, [ref]$u)) { return $false }
    if ($u.Scheme -ne 'https' -or $u.UserInfo -ne '') { return $false }
    return (Test-SallahaHostName $u.Host)
}

# IT portal path: when TicketPortalUrl is set, open the portal in the browser and copy the request text for the user to paste.
# Returns $null when the portal path is off or could not open (the caller then uses the e-mail path).
function Open-SallahaPortalTicket {
    param($Plat, $Cfg, $Mail, [string]$ReportsDir)
    $url = [string]$Cfg.TicketPortalUrl
    if (-not (Test-SallahaPortalUrl $url)) { return $null }
    $text = [string]$Mail.AttachmentText
    if ($text.Length -gt 6000) { $text = $text.Substring(0, 6000) }
    $copied = $false; try { $copied = [bool](& $Plat.SetClipboard $text) } catch { }
    $opened = $false; try { $opened = [bool](& $Plat.OpenUrl $url) } catch { }
    if (-not $opened) { return $null }
    if (-not $copied -and $ReportsDir) { [void](& $Plat.OpenFolder $ReportsDir) }   # the request file is saved there: copy the text from it
    return @{ Copied = $copied }
}

# Teams a user can send a request to (Settings: TicketTeams = [ { "Id": "help-desk", "Name": { "en": "...", "ar": "..." }, "Members": ["a@corp.com", "b@corp.com"] } ]).
# The request goes To every member and Cc the HelpdeskMailbox (the Service Desk turns mail with its address in To/Cc into a ticket).
# "Mailbox": "x@corp.com" is accepted as a one-member team. Invalid entries are skipped here and reported by Test-SallahaConfig.
function Get-SallahaTicketTeams {
    param([Parameter(Mandatory)]$Config)
    $out = New-Object System.Collections.ArrayList
    $raw = $null; try { $raw = $Config['TicketTeams'] } catch { }
    foreach ($t in @($raw)) {
        if ($null -eq $t) { continue }
        try {
            $id = [string]$t['Id']
            if ($id -notmatch '^[a-z0-9][a-z0-9-]{0,29}$') { continue }
            $mails = @(); if ($t.ContainsKey('Members')) { $mails = @($t['Members']) }
            if ($t.ContainsKey('Mailbox') -and [string]$t['Mailbox']) { $mails += [string]$t['Mailbox'] }
            $mails = @($mails | ForEach-Object { ([string]$_).Trim() } | Where-Object { $_ })
            if ($mails.Count -eq 0 -or $mails.Count -gt 20) { continue }
            $okMails = $true; foreach ($e in $mails) { if ($e -notmatch '^[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}$') { $okMails = $false } }
            if (-not $okMails) { continue }
            $nm = $t['Name']; $en = ''; $ar = ''
            if ($nm -is [hashtable]) { $en = [string]$nm['en']; $ar = [string]$nm['ar'] } else { $en = [string]$nm }
            if (-not $en) { $en = $id }; if (-not $ar) { $ar = $en }
            [void]$out.Add(@{ Id = $id; Members = @($mails | Select-Object -Unique); Name = @{ en = (ConvertTo-SallahaSafeText $en -MaxLength 60 -SingleLine); ar = (ConvertTo-SallahaSafeText $ar -MaxLength 60 -SingleLine) } })
        } catch { }
    }
    return @($out.ToArray())   # callers wrap the result in @() (one team unrolls to a single item)
}

function Test-SallahaHostName {
    param([string]$Name)
    if ([string]::IsNullOrWhiteSpace($Name)) { return $false }
    $ip = $null
    if ([System.Net.IPAddress]::TryParse($Name, [ref]$ip)) { return $true }
    return ($Name.Length -le 253 -and $Name -match '^[A-Za-z0-9]([A-Za-z0-9-]{0,62})(\.[A-Za-z0-9]([A-Za-z0-9-]{0,62}))*$')
}

function Test-SallahaConfig {
    param([Parameter(Mandatory)][hashtable]$Config)
    $errors = New-Object System.Collections.ArrayList
    $warnings = New-Object System.Collections.ArrayList
    $defaults = Get-SallahaDefaultConfig
    $merged = @{}
    foreach ($k in $defaults.Keys) { $merged[$k] = $defaults[$k] }
    foreach ($k in $Config.Keys) {
        if ($k.StartsWith('_')) { continue }
        if (-not $defaults.ContainsKey($k)) { [void]$warnings.Add("Unknown setting '$k' ignored") ; continue }
        $merged[$k] = $Config[$k]
    }

    # secret lint (a lint only: cannot prove absence of secrets)
    $secretRx = '(?i)(passw(or)?d|pwd|secret|token|api[_-]?key|connectionstring|bearer)'
    foreach ($k in $Config.Keys) {
        if ($k -match $secretRx) { [void]$errors.Add("Setting name '$k' looks like a secret. Secrets are not allowed in config") }
        $v = $Config[$k]
        if ($v -is [string] -and $v -match $secretRx) { [void]$errors.Add("Value of '$k' looks like a secret") }
    }

    foreach ($b in @('KillSwitch','DryRun','AllowSilentFixes','SendAutoFixedEmails','AllowLocalSharePaths')) {
        if (-not ($merged[$b] -is [bool])) { [void]$errors.Add("'$b' must be true or false") }
    }
    if (@('ar-EG','en') -notcontains $merged.Language) { [void]$errors.Add("'Language' must be 'ar-EG' or 'en'") }

    $ranges = @{ CheckIntervalMinutes = @(5,240); NotifyCooldownMinutes = @(10,1440); ConsentTimeoutSeconds = @(15,600)
                 MaxAutoFixEmailsPerDay = @(0,50); DiskFreePercentWarn = @(1,50); DiskFreeGBWarn = @(1,500)
                 RebootReminderDays = @(1,60); TempMinAgeDays = @(1,365); QuarantineRetentionDays = @(1,30); LogRetentionDays = @(1,365)
                 ExpiryWarnDays = @(1,30); TicketMaxPerDay = @(1,50); DownloadsMinAgeDays = @(7,365)
                 MinutesPerFix = @(1,240); FollowUpHours = @(1,168); OutageHosts = @(2,500) }
    if (@('system','light','dark') -notcontains [string]$merged.Theme) { [void]$errors.Add("'Theme' must be 'system', 'light' or 'dark'") }
    if (@('display','send') -notcontains [string]$merged.TicketSendMode) { [void]$errors.Add("'TicketSendMode' must be 'display' or 'send'") }
    foreach ($k in $ranges.Keys) {
        $v = $merged[$k]; $lo = $ranges[$k][0]; $hi = $ranges[$k][1]
        if (-not ($v -is [int] -or $v -is [long]) ) { [void]$errors.Add("'$k' must be a whole number"); continue }
        if ($v -lt $lo -or $v -gt $hi) { [void]$errors.Add("'$k' must be between $lo and $hi") }
    }

    $pu = [string]$merged.TicketPortalUrl
    if ($pu -ne '' -and -not (Test-SallahaPortalUrl $pu)) { [void]$errors.Add("'TicketPortalUrl' must be an https:// address") }
    $nTeams = @($merged.TicketTeams | Where-Object { $null -ne $_ }).Count
    if ($nTeams -gt 0 -and @((Get-SallahaTicketTeams -Config $merged)).Count -ne $nTeams) { [void]$errors.Add("'TicketTeams': every team needs an Id (a-z, 0-9, -), a Name and 1-20 valid e-mail addresses in Members") }

    $mb = [string]$merged.HelpdeskMailbox
    if ($mb -ne '' -and $mb -notmatch '^[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}$') { [void]$errors.Add("'HelpdeskMailbox' is not a valid email address") }
    if ($mb -eq '') { [void]$warnings.Add("'HelpdeskMailbox' is empty: emails to the helpdesk are disabled") }

    $hosts = @($merged.InternalHosts)
    if ($hosts.Count -gt 20) { [void]$errors.Add("'InternalHosts' allows at most 20 entries") }
    $hostNames = @()
    foreach ($h in $hosts) {
        if (-not ($h -is [hashtable])) { [void]$errors.Add("Each InternalHosts entry must be an object {Name, Host, Port}"); continue }
        $hn = [string]$h['Host']
        if (-not (Test-SallahaHostName $hn)) { [void]$errors.Add("InternalHosts: '$hn' is not a valid host name or IP") } else { $hostNames += $hn.ToLowerInvariant() }
        if ([string]$h['Name'] -notmatch '^[\w .-]{1,40}$') { [void]$errors.Add("InternalHosts: name '$($h['Name'])' is invalid") }
        $port = $h['Port']
        if (-not (($port -is [int] -or $port -is [long]) -and $port -ge 1 -and $port -le 65535)) { [void]$errors.Add("InternalHosts: port for '$hn' must be 1-65535") }
    }

    foreach ($p in @($merged.KillableProcesses)) {
        if ([string]$p -notmatch '^[\w.-]{1,40}$') { [void]$errors.Add("KillableProcesses: '$p' is not a valid process name"); continue }
        if ($script:NeverKill -contains ([string]$p).ToLowerInvariant()) { [void]$errors.Add("KillableProcesses: '$p' is a protected system process and can never be killed") }
    }
    foreach ($f in @($merged.EnabledFixes)) { if ($script:KnownFixIds -notcontains $f) { [void]$errors.Add("EnabledFixes: unknown fix '$f'") } }
    foreach ($c in @($merged.EnabledChecks)) { if ($script:KnownCheckIds -notcontains $c) { [void]$errors.Add("EnabledChecks: unknown check '$c'") } }

    $ks = [string]$merged.CentralKillSwitchPath
    if ($ks -ne '') {
        if ($ks -notmatch '^\\\\([A-Za-z0-9.-]+)\\[^\\/:*?"<>|]+(\\[^\\/:*?"<>|]+)*$') { [void]$errors.Add("'CentralKillSwitchPath' must be a UNC folder like \\server\share\sallaha") }
        elseif ($hostNames -notcontains $Matches[1].ToLowerInvariant()) { [void]$errors.Add("'CentralKillSwitchPath' server must be listed in InternalHosts") }
    }

    $sp = [string]$merged.StatsSharePath
    if ($sp -ne '' -and $merged.AllowLocalSharePaths -eq $true -and $sp -match '^[A-Za-z]:\\[^:*?"<>|]*$' -and $sp -notmatch '\.\.') { [void]$warnings.Add("'StatsSharePath' is a local folder (AllowLocalSharePaths is on: pilot/test only)") }
    elseif ($sp -ne '') {
        if ($sp -notmatch '^\\\\([A-Za-z0-9.-]+)\\[^\\/:*?"<>|]+(\\[^\\/:*?"<>|]+)*$') { [void]$errors.Add("'StatsSharePath' must be a UNC folder like \\server\share\sallaha-stats") }
        elseif ($hostNames -notcontains $Matches[1].ToLowerInvariant()) { [void]$errors.Add("'StatsSharePath' server must be listed in InternalHosts") }
    }

    $ap = [string]$merged.AnnouncementsPath
    if ($ap -ne '' -and $merged.AllowLocalSharePaths -eq $true -and $ap -match '^[A-Za-z]:\\[^:*?"<>|]*$' -and $ap -notmatch '\.\.') { [void]$warnings.Add("'AnnouncementsPath' is a local folder (AllowLocalSharePaths is on: pilot/test only)") }
    elseif ($ap -ne '') {
        if ($ap -notmatch '^\\\\([A-Za-z0-9.-]+)\\[^\\/:*?"<>|]+(\\[^\\/:*?"<>|]+)*$') { [void]$errors.Add("'AnnouncementsPath' must be a UNC folder like \\server\share\sallaha") }
        elseif ($hostNames -notcontains $Matches[1].ToLowerInvariant()) { [void]$errors.Add("'AnnouncementsPath' server must be listed in InternalHosts") }
    }

    # v4 central files (roster, rollout rings, updates, approved no-code playbooks): UNC on a listed server.
    # AllowLocalSharePaths (pilot and tests only) also accepts an absolute local folder.
    foreach ($k in @('RosterPath','RolloutPath','UpdateSharePath','NoCodePlaybooksPath')) {
        $v = [string]$merged[$k]
        if ($v -eq '') { continue }
        if ($v -match '^\\\\([A-Za-z0-9.-]+)\\[^\\/:*?"<>|]+(\\[^\\/:*?"<>|]+)*$') {
            if ($hostNames -notcontains $Matches[1].ToLowerInvariant()) { [void]$errors.Add("'$k' server must be listed in InternalHosts") }
        } elseif ($merged.AllowLocalSharePaths -eq $true -and $v -match '^[A-Za-z]:\\[^:*?"<>|]*$' -and $v -notmatch '\.\.') {
            [void]$warnings.Add("'$k' is a local folder (AllowLocalSharePaths is on: pilot/test only)")
        } else { [void]$errors.Add("'$k' must be a UNC folder like \\server\share\sallaha") }
    }

    return @{ Valid = ($errors.Count -eq 0); Errors = @($errors); Warnings = @($warnings); Config = $merged }
}

function Import-SallahaConfig {
    param([Parameter(Mandatory)][string]$Path)
    try { $raw = Read-SallahaJson -Path $Path }
    catch { return @{ Valid = $false; Errors = @("Config file cannot be read: $($_.Exception.Message)"); Warnings = @(); Config = (Get-SallahaDefaultConfig) } }
    if (-not ($raw -is [hashtable])) { return @{ Valid = $false; Errors = @('Config root must be a JSON object'); Warnings = @(); Config = (Get-SallahaDefaultConfig) } }
    return Test-SallahaConfig -Config (Update-SallahaConfigVersion $raw)
}

function Update-SallahaConfigVersion {
    # v1 -> v2: a v1 file lists its fixes/checks explicitly, so the v2 features would stay off after an upgrade.
    # Add them once (ConfigVersion < 2). From ConfigVersion 2 on, IT's lists are kept exactly as written.
    param([hashtable]$Raw)
    $v = 1; try { if ($Raw.ContainsKey('ConfigVersion')) { $v = [int]$Raw['ConfigVersion'] } } catch { }
    if ($v -ge 4) { return $Raw }
    if ($v -eq 3) { return (Add-SallahaV4Features $Raw) }
    if ($v -lt 2) {
        if ($Raw.ContainsKey('EnabledFixes')) { $Raw['EnabledFixes'] = @(@($Raw['EnabledFixes']) + @('downloads.cleanup', 'outlook.mailbox') | Select-Object -Unique) }
        if ($Raw.ContainsKey('EnabledChecks')) { $Raw['EnabledChecks'] = @(@($Raw['EnabledChecks']) + @('password') | Select-Object -Unique) }
    }
    # v2 -> v3 (4.0): the two new fixes (always ask first) join an explicit list once
    if ($Raw.ContainsKey('EnabledFixes')) { $Raw['EnabledFixes'] = @(@($Raw['EnabledFixes']) + @('credentials.office', 'office.resiliency') | Select-Object -Unique) }
    $Raw['ConfigVersion'] = 3
    return (Add-SallahaV4Features $Raw)
}

function Add-SallahaV4Features {
    # v3 -> v4 (4.1): the read-only device and updates checks join an explicit list once
    param([hashtable]$Raw)
    if ($Raw.ContainsKey('EnabledFixes')) { $Raw['EnabledFixes'] = @(@($Raw['EnabledFixes']) + @('devices.report', 'updates.check') | Select-Object -Unique) }
    if ($Raw.ContainsKey('EnabledChecks')) { $Raw['EnabledChecks'] = @(@($Raw['EnabledChecks']) + @('devices', 'restart') | Select-Object -Unique) }
    $Raw['ConfigVersion'] = 4
    return $Raw
}

# ----------------------------------------------------------------- logging
function Write-SallahaLog {
    param([Parameter(Mandatory)][string]$LogDir, [Parameter(Mandatory)][Alias('Event')][string]$EventName, [hashtable]$Data = @{}, [string]$Level = 'info')
    try {
        if (-not (Test-Path -LiteralPath $LogDir)) { [void](New-Item -ItemType Directory -Path $LogDir -Force) }
        $file = Join-Path $LogDir ('sallaha-' + (Get-Date).ToString('yyyyMMdd', [Globalization.CultureInfo]::InvariantCulture) + '.jsonl')
        if ((Test-Path -LiteralPath $file) -and ((Get-Item -LiteralPath $file).Length -gt 5MB)) { return }
        $entry = [ordered]@{ ts = (Get-Date).ToString('o'); level = $Level; event = $EventName; user = $env:USERNAME; host = $env:COMPUTERNAME; data = $Data }
        $line = ($entry | ConvertTo-Json -Compress -Depth 8) + "`n"
        [System.IO.File]::AppendAllText($file, $line, (New-Object System.Text.UTF8Encoding($false)))
    } catch { }   # logging must never break a fix
}

function Remove-SallahaOldFiles {
    param([string]$Dir, [int]$Days, [string]$Filter = '*')
    if (-not (Test-Path -LiteralPath $Dir)) { return 0 }
    $cut = (Get-Date).AddDays(-$Days); $n = 0
    foreach ($i in @(Get-ChildItem -LiteralPath $Dir -Filter $Filter -Force -ErrorAction SilentlyContinue)) {
        if ($i.LastWriteTime -lt $cut) {
            try { Remove-Item -LiteralPath $i.FullName -Recurse -Force -ErrorAction Stop; $n++ } catch { }
        }
    }
    return $n
}

# ----------------------------------------------------------------- text / intent
function ConvertTo-SallahaSafeText {
    param([AllowNull()][string]$Text, [int]$MaxLength = 300, [switch]$SingleLine)
    if ($null -eq $Text) { return '' }
    $sb = New-Object System.Text.StringBuilder
    foreach ($ch in $Text.ToCharArray()) {
        $c = [int]$ch
        if ($c -eq 10 -or $c -eq 13 -or $c -eq 9) { if ($SingleLine) { [void]$sb.Append(' ') } else { [void]$sb.Append($ch) }; continue }
        if ($c -lt 32 -or $c -eq 127) { continue }
        if ($c -ge 0x202A -and $c -le 0x202E) { continue }   # bidi override chars (spoofing)
        if ($c -ge 0x2066 -and $c -le 0x2069) { continue }
        [void]$sb.Append($ch)
    }
    $s = $sb.ToString().Trim()
    if ($SingleLine) { $s = $s -replace ' {2,}', ' ' }
    if ($s.Length -gt $MaxLength) { $s = $s.Substring(0, $MaxLength) }
    return $s
}

$script:ArPrefixes = @(
    ([string][char]0x0648 + [char]0x0627 + [char]0x0644), ([string][char]0x0628 + [char]0x0627 + [char]0x0644),
    ([string][char]0x0641 + [char]0x0627 + [char]0x0644), ([string][char]0x0643 + [char]0x0627 + [char]0x0644),
    ([string][char]0x0644 + [char]0x0644), ([string][char]0x0627 + [char]0x0644),
    ([string][char]0x0648), ([string][char]0x0641), ([string][char]0x0628), ([string][char]0x0644))
$script:CharMap = @{ 0x0622 = 0x0627; 0x0623 = 0x0627; 0x0625 = 0x0627; 0x0671 = 0x0627; 0x0629 = 0x0647; 0x0649 = 0x064A; 0x0624 = 0x0648; 0x0626 = 0x064A }

function ConvertTo-NormalizedText {
    param([AllowNull()][string]$Text)
    if ([string]::IsNullOrEmpty($Text)) { return '' }
    $sb = New-Object System.Text.StringBuilder
    foreach ($ch in $Text.ToLowerInvariant().ToCharArray()) {
        $c = [int]$ch
        if (($c -ge 0x064B -and $c -le 0x0652) -or $c -eq 0x0670 -or $c -eq 0x0640) { continue }
        if ($c -ge 0x0660 -and $c -le 0x0669) { $ch = [char]($c - 0x0660 + 48) }
        elseif ($c -ge 0x06F0 -and $c -le 0x06F9) { $ch = [char]($c - 0x06F0 + 48) }
        elseif ($script:CharMap.ContainsKey($c)) { $ch = [char]$script:CharMap[$c] }
        if ([char]::IsLetterOrDigit($ch)) { [void]$sb.Append($ch) } else { [void]$sb.Append(' ') }
    }
    return (($sb.ToString() -split '\s+') | Where-Object { $_ -ne '' }) -join ' '
}

function Get-SallahaStem {
    param([string]$Token)
    foreach ($p in $script:ArPrefixes) {
        if ($Token.StartsWith($p, [System.StringComparison]::Ordinal) -and ($Token.Length - $p.Length) -ge 3) { return $Token.Substring($p.Length) }
    }
    return $Token
}

function Get-SallahaLevenshtein {
    param([string]$A, [string]$B)
    if ([math]::Abs($A.Length - $B.Length) -gt 1) { return 2 }
    $prev = 0..$B.Length
    for ($i = 1; $i -le $A.Length; $i++) {
        $cur = New-Object int[] ($B.Length + 1); $cur[0] = $i
        for ($j = 1; $j -le $B.Length; $j++) {
            $cost = 1; if ($A[$i-1] -eq $B[$j-1]) { $cost = 0 }
            $cur[$j] = [math]::Min([math]::Min($prev[$j] + 1, $cur[$j-1] + 1), $prev[$j-1] + $cost)
        }
        $prev = $cur
    }
    return $prev[$B.Length]
}

function New-SallahaDoc {
    param([string]$Text)
    $tokens = @((ConvertTo-NormalizedText $Text) -split ' ' | Where-Object { $_ -ne '' })
    $stems = @($tokens | ForEach-Object { Get-SallahaStem $_ })
    $set = New-Object 'System.Collections.Generic.HashSet[string]'
    foreach ($t in $tokens) { [void]$set.Add($t) }
    foreach ($t in $stems) { [void]$set.Add($t) }
    return @{ Tokens = $tokens; Set = $set; P = ' ' + ($tokens -join ' ') + ' '; P2 = ' ' + ($stems -join ' ') + ' ' }
}

$script:TermCache = New-Object 'System.Collections.Generic.Dictionary[string,object]'
function Get-SallahaTermForm {
    # vocabulary terms are normalized once and cached (the matcher checks hundreds of terms per sentence;
    # without this a sentence took seconds on Windows PowerShell 5.1)
    param([string]$Term)
    $f = $null
    if ($script:TermCache.TryGetValue($Term, [ref]$f)) { return $f }
    $t = ConvertTo-NormalizedText $Term
    $parts = @(); if ($t) { $parts = @($t -split ' ') }
    $f = @{ T = $t; Single = ($parts.Count -eq 1); Stem = ''; StemPhrase = '' }
    if ($parts.Count -eq 1) { $f.Stem = Get-SallahaStem $t } elseif ($parts.Count -gt 1) { $f.StemPhrase = ' ' + (($parts | ForEach-Object { Get-SallahaStem $_ }) -join ' ') + ' ' }
    if ($script:TermCache.Count -gt 20000) { $script:TermCache.Clear() }
    $script:TermCache[$Term] = $f
    return $f
}
function Test-SallahaDocHas {
    param([hashtable]$Doc, [string]$Term, [switch]$Fuzzy)
    if (-not $Term) { return $false }
    $f = Get-SallahaTermForm $Term
    $t = $f.T
    if ($t -eq '') { return $false }
    if ($f.Single) {
        if ($Doc.Set.Contains($t) -or $Doc.Set.Contains($f.Stem)) { return $true }
        if ($Fuzzy -and $t.Length -ge 6) {
            foreach ($x in $Doc.Tokens) { if ($x.Length -ge 5 -and (Get-SallahaLevenshtein $x $t) -le 1) { return $true } }
        }
        return $false
    }
    if ($Doc.P.Contains(' ' + $t + ' ')) { return $true }
    return $Doc.P2.Contains($f.StemPhrase)
}

function Find-SallahaIntent {
    # Rule-based scorer. Mirrors tools/intent_eval.py exactly - change both together.
    # v2: optional -Tickets (topics) and -HowTo (answers). One of them wins only when its score is STRICTLY above the best
    # playbook score (a fix beats an answer, an answer beats a ticket). Result gains Kind / TopicId / HowToId / Prefill.
    param([AllowNull()][string]$Text, [Parameter(Mandatory)][hashtable]$Vocab, [hashtable]$Tickets = @{}, [hashtable]$HowTo = @{})
    $clean = ConvertTo-SallahaSafeText -Text $Text -MaxLength 300 -SingleLine
    $doc = New-SallahaDoc $clean
    $generic = @($Vocab['genericSymptoms'])
    $genericHit = $false
    foreach ($g in $generic) { if (Test-SallahaDocHas $doc $g) { $genericHit = $true; break } }
    $gnorm = @{}; foreach ($g in $generic) { $gnorm[(Get-SallahaTermForm $g).T] = $true }

    $scores = @()
    foreach ($name in ($Vocab['intents'].Keys | Sort-Object)) {
        $it = $Vocab['intents'][$name]
        $s = Get-SallahaIntentScore -Doc $doc -It $it -GenericHit $genericHit -GNorm $gnorm
        $scores += ,@{ Intent = $name; Score = $s; Playbook = $it['playbook'] }
    }
    $ranked = @($scores | Sort-Object -Property @{Expression = { $_.Score }; Descending = $true }, @{Expression = { $_.Intent }; Descending = $false })
    $th = 2; if ($Vocab.ContainsKey('threshold')) { $th = [int]$Vocab['threshold'] }
    $gap = 1; if ($Vocab.ContainsKey('ambiguityGap')) { $gap = [int]$Vocab['ambiguityGap'] }
    $top = $ranked[0]; $second = $ranked[1]
    $status = 'match'; $intent = $top.Intent; $choices = @($top)
    if ($top.Score -lt $th) { $status = 'unknown'; $intent = 'unknown'; $choices = @() }
    elseif ($second.Score -ge $th -and ($top.Score - $second.Score) -lt $gap) { $status = 'ambiguous'; $choices = @($top, $second) }
    $res = @{ Status = $status; Intent = $intent; Choices = $choices; Ranked = @($ranked | Select-Object -First 3); Text = $clean
              Kind = 'playbook'; TopicId = ''; HowToId = ''; Prefill = @{} }
    if ($status -eq 'unknown') { $res.Kind = 'unknown' }
    if ($Tickets.Count -eq 0 -and $HowTo.Count -eq 0) { return $res }
    $best = $null
    foreach ($pair in @(@('howto', $HowTo), @('ticket', $Tickets))) {
        $kind = $pair[0]; $set = $pair[1]
        foreach ($id in ($set.Keys | Sort-Object)) {
            $sc = Get-SallahaIntentScore -Doc $doc -It $set[$id] -GenericHit $genericHit -GNorm $gnorm
            if (-not $best -or $sc -gt $best.Score) { $best = @{ Kind = $kind; Id = $id; Score = $sc } }
        }
    }
    # answers and tickets need a subject or a phrase hit (>= 3): a symptom word alone ('create', 'need') is not enough
    if ($best -and $best.Score -ge [math]::Max($th, 3) -and $best.Score -gt $top.Score) {
        $res.Status = 'match'; $res.Kind = $best.Kind; $res.Intent = ($best.Kind + ':' + $best.Id); $res.Choices = @()
        if ($best.Kind -eq 'ticket') { $res.TopicId = $best.Id; $res.Prefill = Get-SallahaTicketPrefill -Topic $Tickets[$best.Id] -Text $clean }
        else { $res.HowToId = $best.Id }
    }
    return $res
}

# ----------------------------------------------------------------- path guard / quarantine
function Test-SallahaUnderRoot {
    param([string]$Path, [string]$Root)
    $sep = [System.IO.Path]::DirectorySeparatorChar
    $r = $Root.TrimEnd('\', '/') + $sep
    return $Path.StartsWith($r, [System.StringComparison]::OrdinalIgnoreCase)
}

function Test-SallahaSafePath {
    <# Returns @{Ok; Reason}. Target must be strictly UNDER an allowed root, never under a forbidden root,
       no '..', no 8.3 short names, no UNC / \\?\ paths, no reparse point anywhere in the chain, no protected extension. #>
    param([Parameter(Mandatory)][AllowEmptyString()][string]$Path, [Parameter(Mandatory)][string[]]$AllowedRoots,
          [string[]]$ForbiddenRoots = @(), [switch]$RequireDriveLetter, [switch]$Strict)
    if ([string]::IsNullOrWhiteSpace($Path)) { return @{ Ok = $false; Reason = 'empty path' } }
    if ($Path.StartsWith('\\') -or $Path.StartsWith('//')) { return @{ Ok = $false; Reason = 'UNC or device path' } }
    $segs = $Path -split '[\\/]'
    if ($segs -contains '..' -or $segs -contains '.') { return @{ Ok = $false; Reason = 'relative segment' } }
    foreach ($s in $segs) { if ($s -match '^[^~]{1,6}~\d+(\.[^.]{0,3})?$') { return @{ Ok = $false; Reason = '8.3 short name' } } }
    if ($RequireDriveLetter -and $Path -notmatch '^[A-Za-z]:\\') { return @{ Ok = $false; Reason = 'not on a local drive letter' } }
    try { $full = [System.IO.Path]::GetFullPath($Path) } catch { return @{ Ok = $false; Reason = 'invalid path' } }
    foreach ($f in $ForbiddenRoots) {
        if ([string]::IsNullOrWhiteSpace($f)) { continue }
        if ($full.TrimEnd('\','/') -ieq $f.TrimEnd('\','/') -or (Test-SallahaUnderRoot $full $f)) { return @{ Ok = $false; Reason = "under forbidden root $f" } }
    }
    $root = $null
    foreach ($a in $AllowedRoots) { if (-not [string]::IsNullOrWhiteSpace($a) -and (Test-SallahaUnderRoot $full $a)) { $root = $a; break } }
    if (-not $root) { return @{ Ok = $false; Reason = 'not under an allowed cache root' } }
    $ext = [System.IO.Path]::GetExtension($full).ToLowerInvariant()
    $protList = $script:DocExtensions; if ($Strict) { $protList = $script:ProtectedExtensions }
    if ($ext -and $protList -contains $ext) { return @{ Ok = $false; Reason = "protected file type $ext" } }
    # reparse points: the item itself and every ancestor up to the volume root
    $cur = $full
    while ($cur) {
        if (Test-Path -LiteralPath $cur) {
            try {
                $it = Get-Item -LiteralPath $cur -Force -ErrorAction Stop
                if ($it.Attributes -band [System.IO.FileAttributes]::ReparsePoint) { return @{ Ok = $false; Reason = "reparse point (junction/symlink) at $cur" } }
            } catch { return @{ Ok = $false; Reason = "cannot inspect $cur" } }
        }
        $parent = [System.IO.Path]::GetDirectoryName($cur)
        if ($parent -eq $cur) { break }
        $cur = $parent
    }
    return @{ Ok = $true; Reason = '' }
}

function Test-SallahaTreeHasLinkOrProtected {
    # A directory we move must not contain a junction/symlink or a protected file anywhere inside it.
    param([string]$Dir)
    $stack = New-Object System.Collections.Stack
    $stack.Push($Dir)
    $count = 0
    while ($stack.Count -gt 0) {
        $d = $stack.Pop()
        foreach ($i in @(Get-ChildItem -LiteralPath $d -Force -ErrorAction SilentlyContinue)) {
            $count++
            if ($count -gt 200000) { return 'too many items' }
            if ($i.Attributes -band [System.IO.FileAttributes]::ReparsePoint) { return "link inside: $($i.FullName)" }
            if ($i.PSIsContainer) { $stack.Push($i.FullName) }
            elseif ($script:DocExtensions -contains $i.Extension.ToLowerInvariant()) { return "protected file inside: $($i.Name)" }
        }
    }
    return ''
}

function Move-SallahaToQuarantine {
    param([Parameter(Mandatory)][string[]]$Items, [Parameter(Mandatory)][string]$QuarantineDir,
          [Parameter(Mandatory)][hashtable]$Guard, [switch]$DryRun)
    $moved = New-Object System.Collections.ArrayList
    $failed = New-Object System.Collections.ArrayList
    $skipped = New-Object System.Collections.ArrayList
    $i = 0
    foreach ($src in $Items) {
        $i++
        if (-not (Test-Path -LiteralPath $src)) { [void]$skipped.Add(@{ Path = $src; Reason = 'not present' }); continue }
        $g = Test-SallahaSafePath -Path $src -AllowedRoots $Guard.AllowedRoots -ForbiddenRoots $Guard.ForbiddenRoots -RequireDriveLetter:([bool]$Guard.RequireDriveLetter)
        if (-not $g.Ok) { [void]$failed.Add(@{ Path = $src; Reason = $g.Reason }); continue }
        if ((Get-Item -LiteralPath $src -Force).PSIsContainer) {
            $bad = Test-SallahaTreeHasLinkOrProtected $src
            if ($bad) { [void]$failed.Add(@{ Path = $src; Reason = $bad }); continue }
        }
        $leaf = Split-Path -Leaf $src
        $dest = Join-Path $QuarantineDir ('{0:D3}_{1}' -f $i, $leaf)
        if ($DryRun) { [void]$skipped.Add(@{ Path = $src; Reason = 'dry-run'; Dest = $dest }); continue }
        try {
            if (-not (Test-Path -LiteralPath $QuarantineDir)) { [void](New-Item -ItemType Directory -Path $QuarantineDir -Force) }
            Move-Item -LiteralPath $src -Destination $dest -Force -ErrorAction Stop
            [void]$moved.Add(@{ Source = $src; Dest = $dest })
        } catch {
            # a partial move of a directory leaves pieces in dest: record for rollback
            if (Test-Path -LiteralPath $dest) { [void]$moved.Add(@{ Source = $src; Dest = $dest; Partial = $true }) }
            [void]$failed.Add(@{ Path = $src; Reason = $_.Exception.Message })
        }
    }
    return @{ Moved = @($moved); Failed = @($failed); Skipped = @($skipped); Ok = ($failed.Count -eq 0) }
}

function Move-SallahaPathAtomic {
    # one rename on the same drive: the whole folder moves or nothing does. Move-Item can leave a folder half moved when
    # a file inside is open (it falls back to copying), which made every later undo attempt fail. Other drive: Move-Item.
    param([Parameter(Mandatory)][string]$From, [Parameter(Mandatory)][string]$To)
    try {
        if ((Get-Item -LiteralPath $From -Force).PSIsContainer) { [System.IO.Directory]::Move($From, $To) } else { [System.IO.File]::Move($From, $To) }
        return
    } catch {
        $ex = $_.Exception
        while ($ex -is [System.Management.Automation.MethodInvocationException] -and $ex.InnerException) { $ex = $ex.InnerException }
        if (-not ($ex -is [System.IO.IOException] -and ($ex.HResult -band 0xFFFF) -eq 17)) { throw $ex }   # 17 = not the same drive
    }
    Move-Item -LiteralPath $From -Destination $To -ErrorAction Stop
}

function Restore-SallahaQuarantine {
    param([Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Undo)
    $ok = $true
    $list = @($Undo); [array]::Reverse($list)
    foreach ($u in $list) {
        try {
            if (-not (Test-Path -LiteralPath $u.Dest)) { continue }
            if (Test-Path -LiteralPath $u.Source) {
                if ($u.ContainsKey('Partial') -and $u.Partial -and (Get-Item -LiteralPath $u.Dest -Force).PSIsContainer) {
                    # merge the moved part back into the still-existing source folder
                    $partOk = $true
                    foreach ($c in @(Get-ChildItem -LiteralPath $u.Dest -Force)) {
                        $target = Join-Path $u.Source $c.Name
                        if (-not (Test-Path -LiteralPath $target)) { try { Move-SallahaPathAtomic -From $c.FullName -To $target } catch { $partOk = $false } }
                    }
                    if (-not $partOk) { $ok = $false }
                    continue
                }
                # the app recreated the folder after we moved it: park the new one beside the quarantined original
                # (a fresh name each time, so a retry never trips over an earlier attempt's parked folder)
                $park = $u.Dest + '.recreated'; $n = 1
                while (Test-Path -LiteralPath $park) { $n++; $park = $u.Dest + '.recreated' + $n }
                Move-SallahaPathAtomic -From $u.Source -To $park
            }
            Move-SallahaPathAtomic -From $u.Dest -To $u.Source
        } catch { $ok = $false }
    }
    return $ok
}

function Get-SallahaGuard {
    # AllowForbidden: a narrow, explicit exception for one playbook (downloads.cleanup passes its Downloads folder).
    param([Parameter(Mandatory)][hashtable]$Paths, [Parameter(Mandatory)][string[]]$AllowedRoots, [string[]]$AllowForbidden = @())
    $up = $Paths.UserProfile
    $forbidden = @()
    foreach ($n in @('Documents','Desktop','Pictures','Downloads','Videos','Music','Favorites','Contacts')) { if ($up) { $forbidden += (Join-Path $up $n) } }
    if ($Paths.ContainsKey('Downloads') -and $Paths.Downloads) { $forbidden += $Paths.Downloads }
    foreach ($v in @($env:OneDrive, $env:OneDriveCommercial, $env:OneDriveConsumer, $Paths.Data)) { if ($v) { $forbidden += $v } }
    if ($AllowForbidden.Count -gt 0) {
        $drop = @($AllowForbidden | Where-Object { $_ } | ForEach-Object { $_.TrimEnd('\','/') })
        $forbidden = @($forbidden | Where-Object { $f = $_.TrimEnd('\','/'); -not (@($drop | Where-Object { $_ -ieq $f }).Count) })
    }
    return @{ AllowedRoots = $AllowedRoots; ForbiddenRoots = $forbidden; RequireDriveLetter = ($env:OS -eq 'Windows_NT') }
}

# ----------------------------------------------------------------- state / rate limits
function Read-SallahaState {
    param([string]$Path)
    $default = @{ Emails = @(); Notified = @{}; DriveBackoff = @{}; LastDefaultPrinter = ''; Kill = @{ Active = $false; CheckedAt = '' }
                  Tickets = @(); AnnouncementsSeen = @{}; PasswordNotifiedOn = ''; Requests = @(); DevicesNotifiedSig = ''; DevicesNotifiedOn = ''; RestartNotifiedOn = '' }
    if (-not $Path -or -not (Test-Path -LiteralPath $Path)) { return $default }
    try {
        $s = Read-SallahaJson -Path $Path
        foreach ($k in $default.Keys) { if (-not $s.ContainsKey($k) -or $null -eq $s[$k]) { $s[$k] = $default[$k] } }
        $s.Emails = @($s.Emails); $s.Tickets = @($s.Tickets); $s.Requests = @($s.Requests)
        return $s
    } catch { return $default }   # corrupted state -> start clean, never crash
}

function Save-SallahaState {
    param([string]$Path, [hashtable]$State)
    Write-SallahaTextFile -Path $Path -Text ($State | ConvertTo-Json -Depth 6)
}

function Test-SallahaEmailAllowed {
    param([hashtable]$State, [string]$PlaybookId, [int]$MaxPerDay, [datetime]$Now = (Get-Date))
    $today = $Now.ToString('yyyy-MM-dd', [Globalization.CultureInfo]::InvariantCulture); $countToday = 0
    foreach ($e in @($State.Emails)) {
        if (-not $e) { continue }
        $ts = (ConvertTo-SallahaDate $e.ts)
        if ($ts.ToString('yyyy-MM-dd', [Globalization.CultureInfo]::InvariantCulture) -eq $today) { $countToday++ }
        if ($e.playbook -eq $PlaybookId -and ($Now - $ts).TotalHours -lt 4) { return @{ Ok = $false; Reason = 'duplicate within 4h' } }
    }
    if ($countToday -ge $MaxPerDay) { return @{ Ok = $false; Reason = 'daily cap reached' } }
    return @{ Ok = $true; Reason = '' }
}

function Register-SallahaEmail {
    param([hashtable]$State, [string]$PlaybookId, [datetime]$Now = (Get-Date))
    $keep = @($State.Emails | Where-Object { $_ -and ($Now - (ConvertTo-SallahaDate $_.ts)).TotalDays -lt 2 })
    $State.Emails = @($keep) + @(@{ ts = $Now.ToString('o'); playbook = $PlaybookId })
}

function Test-SallahaNotifyAllowed {
    param([hashtable]$State, [string]$Key, [int]$CooldownMinutes, [datetime]$Now = (Get-Date))
    if ($State.Notified.ContainsKey($Key)) {
        $ts = (ConvertTo-SallahaDate $State.Notified[$Key])
        if (($Now - $ts).TotalMinutes -lt $CooldownMinutes) { return $false }
    }
    $State.Notified[$Key] = $Now.ToString('o')
    return $true
}

function Get-SallahaPolicyValue {
    # HKLM policy (GPO, read-only to users) wins over the user-writable config for trust-relevant paths.
    param([Parameter(Mandatory)][string]$Name)
    try { return [string](Get-ItemProperty -Path 'HKLM:\SOFTWARE\Policies\Sallaha' -Name $Name -ErrorAction Stop).$Name } catch { return '' }
}

function Test-SallahaCentralKill {
    <# Central kill switch: a file named KILL in a UNC folder. Path comes from HKLM policy (GPO, read-only to users)
       or, as fallback, from config. Checked at most every 10 min. Fail-OPEN: unreachable share keeps the last known value. #>
    param([Parameter(Mandatory)][hashtable]$Config, [Parameter(Mandatory)][hashtable]$State, [scriptblock]$Probe = $null, [datetime]$Now = (Get-Date))
    $path = ''
    try { $path = [string](Get-ItemProperty -Path 'HKLM:\SOFTWARE\Policies\Sallaha' -Name 'CentralKillSwitchPath' -ErrorAction Stop).CentralKillSwitchPath } catch { }
    if (-not $path) { $path = [string]$Config.CentralKillSwitchPath }
    if (-not $path) { return $false }
    if ($path -notmatch '^\\\\[A-Za-z0-9.-]+\\[^\\/:*?"<>|]+(\\[^\\/:*?"<>|]+)*$') { return $false }
    if (-not ($State.Kill -is [hashtable])) { $State.Kill = @{ Active = $false; CheckedAt = '' } }
    if ($State.Kill.CheckedAt) {
        $t = (ConvertTo-SallahaDate $State.Kill.CheckedAt)
        if (($Now - $t).TotalMinutes -lt 10) { return [bool]$State.Kill.Active }
    }
    if (-not $Probe) { $Probe = { param($p) if (-not (Test-Path -LiteralPath $p)) { throw 'share unreachable' }; Test-Path -LiteralPath (Join-Path $p 'KILL') } }
    try { $active = [bool](& $Probe $path); $State.Kill = @{ Active = $active; CheckedAt = $Now.ToString('o') } }
    catch { }   # unreachable: keep last value (fail-open on first run)
    return [bool]$State.Kill.Active
}

function Write-SallahaStatRecord {
    <# Second statistics channel that needs no mail client and no secret: one JSON line per event appended to
       <StatsSharePath>\<COMPUTERNAME>.jsonl on an internal file share. Users need only 'create files / append' there.
       Kinds: fix, fix-failed, ticket, feedback (State yes/no), followup (ok/notok), health (State = score), undo.
       When the share cannot be reached the line waits in a local queue (QueuePath) and Send-SallahaStatQueue sends it later. #>
    param([Parameter(Mandatory)][hashtable]$Config, [hashtable]$Result = @{}, [string]$Mail = '', [string]$Kind = 'fix', [string]$Topic = '', [string]$State = 'PortalOpened',
          [string]$QueuePath = '')
    $sp = [string]$Config.StatsSharePath
    if (-not $sp) { return 'skipped:not-configured' }
    $hostName = $env:COMPUTERNAME; if (-not $hostName) { $hostName = [Environment]::MachineName }
    $hostName = $hostName -replace '[^A-Za-z0-9._-]', '_'
    $rec = [ordered]@{ ts = (Get-Date).ToString('o'); site = [string]$Config.SiteName; host = $hostName; user = $env:USERNAME
                       kind = $Kind; playbook = [string]$Result['PlaybookId']; state = [string]$Result['State']; runId = [string]$Result['RunId']; mail = $Mail }
    # a ticket record carries only the topic id and that the portal was opened (never the user's words)
    if ($Kind -eq 'ticket') { $rec.playbook = $Topic; $rec.state = $State; $rec.runId = '' }
    elseif (@('feedback','followup','health','undo') -contains $Kind) { if ($Topic) { $rec.playbook = $Topic }; $rec.state = $State }
    $line = (($rec | ConvertTo-Json -Compress) + "`n")
    try {
        $file = Join-Path $sp ($hostName + '.jsonl')
        [System.IO.File]::AppendAllText($file, $line, (New-Object System.Text.UTF8Encoding($false)))
        return 'written'
    } catch {
        if ($QueuePath) {
            try {
                if ((Test-Path -LiteralPath $QueuePath) -and (Get-Item -LiteralPath $QueuePath).Length -gt 1MB) { return 'error:queue-full' }
                $qd = Split-Path -Parent $QueuePath; if ($qd -and -not (Test-Path -LiteralPath $qd)) { [void](New-Item -ItemType Directory -Path $qd -Force) }
                [System.IO.File]::AppendAllText($QueuePath, $line, (New-Object System.Text.UTF8Encoding($false))); return 'queued'
            } catch { }
        }
        return ('error:' + $_.Exception.Message)
    }
}

function Send-SallahaStatQueue {
    # sends lines that waited while the share was offline; keeps them if it is still offline. Returns the number sent.
    param([Parameter(Mandatory)][hashtable]$Config, [Parameter(Mandatory)][string]$QueuePath)
    $sp = [string]$Config.StatsSharePath
    if (-not $sp -or -not (Test-Path -LiteralPath $QueuePath)) { return 0 }
    $lines = @([System.IO.File]::ReadAllLines($QueuePath) | Where-Object { $_.Trim() })
    if ($lines.Count -eq 0) { Remove-Item -LiteralPath $QueuePath -Force -ErrorAction SilentlyContinue; return 0 }
    $hostName = ($env:COMPUTERNAME -replace '[^A-Za-z0-9._-]', '_'); if (-not $hostName) { $hostName = 'pc' }
    try { [System.IO.File]::AppendAllText((Join-Path $sp ($hostName + '.jsonl')), (($lines -join "`n") + "`n"), (New-Object System.Text.UTF8Encoding($false))) } catch { return 0 }
    Remove-Item -LiteralPath $QueuePath -Force -ErrorAction SilentlyContinue
    return $lines.Count
}

# ----------------------------------------------------------------- strings
function Get-SallahaString {
    param([hashtable]$Strings, [hashtable]$Fallback, [string]$Key, [object[]]$FormatArgs = @())
    $s = $null
    if ($Strings -and $Strings.ContainsKey($Key)) { $s = $Strings[$Key] }
    elseif ($Fallback -and $Fallback.ContainsKey($Key)) { $s = $Fallback[$Key] }
    else { $s = $Key }
    if ($FormatArgs.Count -gt 0) {
        try { $s = $s -f $FormatArgs } catch { }
        # Arabic counted nouns (day, days, two days). The word forms live in the strings file ('_count.forms').
        if ($Strings -and $Strings.ContainsKey('_count.forms')) { $s = Convert-SallahaCounts -Text ([string]$s) -Spec ([string]$Strings['_count.forms']) }
    }
    return $s
}

# _count.forms: groups split by ';', each 'singular|plural (3-10)|dual (2)|one (1)'. A count of 11 or more takes the singular.
$script:CountFormsCache = @{}
function Get-SallahaCountForms {
    param([string]$Spec)
    if ($script:CountFormsCache.ContainsKey($Spec)) { return $script:CountFormsCache[$Spec] }
    $map = @{}
    foreach ($grp in @($Spec -split ';')) {
        $p = @($grp -split '\|' | ForEach-Object { $_.Trim() })
        if ($p.Count -ne 4 -or -not $p[0]) { continue }
        $e = @{ Sg = $p[0]; Pl = $p[1]; Du = $p[2]; One = $p[3] }
        $map[$p[0]] = $e; if ($p[1]) { $map[$p[1]] = $e }
    }
    $script:CountFormsCache[$Spec] = $map
    return $map
}

function Convert-SallahaCounts {
    param([AllowEmptyString()][string]$Text, [AllowEmptyString()][string]$Spec)
    if ([string]::IsNullOrEmpty($Text) -or [string]::IsNullOrEmpty($Spec)) { return $Text }
    $map = Get-SallahaCountForms $Spec
    if ($map.Count -eq 0) { return $Text }
    $rx = $script:CountFormsCache[('rx:' + $Spec)]
    if (-not $rx) {
        $words = @($map.Keys | Sort-Object { $_.Length } -Descending | ForEach-Object { [regex]::Escape([string]$_) }) -join '|'
        # a whole number (not part of 4.6 or 1,200), spaces, then a counted word that is not the start of a longer Arabic word
        $rx = New-Object System.Text.RegularExpressions.Regex(('(?<![0-9.,])([0-9]+)([ \u00A0]+)(' + $words + ')(?![\u0621-\u064A])'))
        $script:CountFormsCache[('rx:' + $Spec)] = $rx
    }
    $ms = $rx.Matches($Text)
    if ($ms.Count -eq 0) { return $Text }
    $sb = New-Object System.Text.StringBuilder; $pos = 0
    foreach ($m in $ms) {
        [void]$sb.Append($Text.Substring($pos, $m.Index - $pos))
        $rep = $m.Value; $n = 0; $e = $map[$m.Groups[3].Value]
        if ($e -and [int]::TryParse($m.Groups[1].Value, [ref]$n)) {
            $num = $m.Groups[1].Value + $m.Groups[2].Value
            if ($n -eq 1 -and $e.One) { $rep = $e.One }
            elseif ($n -eq 2 -and $e.Du) { $rep = $e.Du }
            elseif ($n -ge 3 -and $n -le 10 -and $e.Pl) { $rep = $num + $e.Pl }
            else { $rep = $num + $e.Sg }
        }
        [void]$sb.Append($rep); $pos = $m.Index + $m.Length
    }
    [void]$sb.Append($Text.Substring($pos))
    return $sb.ToString()
}

# ----------------------------------------------------------------- playbooks
function Import-SallahaPlaybooks {
    param([Parameter(Mandatory)][string]$Dir)
    $reg = @{}
    foreach ($f in @(Get-ChildItem -LiteralPath $Dir -Filter '*.ps1' | Sort-Object Name)) {
        $pb = & $f.FullName
        if (-not ($pb -is [hashtable]) -or -not $pb.Id) { continue }
        if ($script:KnownFixIds -notcontains $pb.Id) { continue }   # code allowlist: unknown ids are never loaded
        foreach ($req in @('Diagnose','Fix','Verify')) { if (-not ($pb[$req] -is [scriptblock])) { throw "Playbook $($pb.Id) missing $req" } }
        $reg[$pb.Id] = $pb
    }
    return $reg
}

function New-SallahaContext {
    param([Parameter(Mandatory)][hashtable]$Config, [Parameter(Mandatory)][hashtable]$Paths, [Parameter(Mandatory)][hashtable]$Platform,
          [hashtable]$State = $null, [switch]$Interactive)
    if (-not $State) { $State = Read-SallahaState -Path $Paths.State }
    return @{ Config = $Config; Paths = $Paths; Platform = $Platform; State = $State; Interactive = [bool]$Interactive
              RunId = ''; DryRun = [bool]$Config.DryRun; KillSwitchActive = $false
              VerifyTimeoutSec = 60; LongVerifyTimeoutSec = 300; PollMs = 1000; SampleDelayMs = 5000; LastCount = 0 }
}

function New-SallahaRunId { return ((Get-Date).ToString('yyyyMMdd-HHmmss', [Globalization.CultureInfo]::InvariantCulture) + '-' + ([guid]::NewGuid().ToString('N').Substring(0, 6))) }

function Invoke-SallahaPlaybook {
    <# State machine. Returns a result hashtable. Never throws.
       ConsentProvider: scriptblock param($Playbook, $Diagnosis) -> 'yes' | 'no' | 'timeout'
       Terminal states: Healthy NeedsIT Fixed Declined Disabled DryRunDone RolledBack RollbackFailed DiagnoseError NotApplicable #>
    param([Parameter(Mandatory)][hashtable]$Playbook, [Parameter(Mandatory)][hashtable]$Context,
          [scriptblock]$ConsentProvider, [switch]$Interactive)
    $cfg = $Context.Config
    $r = @{ PlaybookId = $Playbook.Id; RunId = (New-SallahaRunId); State = 'Start'; History = New-Object System.Collections.ArrayList
            Diagnosis = $null; Undo = @(); Error = $null; Escalate = $false; Silent = $false; StartedAt = (Get-Date).ToString('o') }
    $Context.RunId = $r.RunId
    $logDir = $null; if ($Context.Paths) { $logDir = $Context.Paths.Logs }
    $go = {
        param($to, $detail)
        [void]$r.History.Add(@{ from = $r.State; to = $to; at = (Get-Date).ToString('o'); detail = [string]$detail })
        if ($logDir) { Write-SallahaLog -LogDir $logDir -Event 'transition' -Data @{ runId = $r.RunId; playbook = $Playbook.Id; from = $r.State; to = $to; detail = [string]$detail } }
        $r.State = $to
    }

    if ($cfg.KillSwitch -or ($Context.ContainsKey('KillSwitchActive') -and $Context.KillSwitchActive)) { & $go 'Disabled' 'kill switch active'; return $r }
    if (@($cfg.EnabledFixes) -notcontains $Playbook.Id) { & $go 'Disabled' 'not enabled in config'; return $r }

    & $go 'Diagnosing' ''
    try {
        $diag = & $Playbook.Diagnose $Context
        if (-not ($diag -is [hashtable])) { throw 'Diagnose returned no result' }
        $r.Diagnosis = $diag
    } catch { $r.Error = $_.Exception.Message; & $go 'DiagnoseError' $r.Error; $r.Escalate = $true; return $r }

    if ($diag.ContainsKey('NotApplicable') -and $diag.NotApplicable) { & $go 'NotApplicable' (@($diag.Findings) -join '; '); return $r }
    # LogDetail: a playbook whose findings name personal things (device names) logs this short text instead
    $ld = (@($diag.Findings) -join '; '); if ($diag.ContainsKey('LogDetail') -and $diag.LogDetail) { $ld = [string]$diag.LogDetail }
    if ($diag.ContainsKey('EscalateOnly') -and $diag.EscalateOnly) { & $go 'NeedsIT' $ld; $r.Escalate = $true; return $r }
    if (-not $diag.NeedsFix) { & $go 'Healthy' $ld; return $r }
    & $go 'Explained' (@($diag.Findings) -join '; ')

    $isInteractive = ([bool]$Interactive -or ($Context.ContainsKey('Interactive') -and [bool]$Context.Interactive))
    $silent = ([bool]$Playbook.SilentSafe -and [bool]$cfg.AllowSilentFixes -and -not $isInteractive)
    $r.Silent = $silent
    if (-not $silent) {
        & $go 'AwaitingConsent' ''
        $answer = 'no'
        if ($ConsentProvider) { try { $answer = [string](& $ConsentProvider $Playbook $diag) } catch { $answer = 'no' } }
        if ($answer -ne 'yes') { & $go 'Declined' $answer; return $r }
    }

    if ($cfg.DryRun -or ($Context.ContainsKey('DryRun') -and $Context.DryRun)) {
        $plan = 'fix would run'
        if ($Playbook.ContainsKey('Plan') -and $Playbook.Plan -is [scriptblock]) { try { $plan = (& $Playbook.Plan $Context $diag) -join '; ' } catch { $plan = 'plan error: ' + $_.Exception.Message } }
        & $go 'DryRunDone' $plan; return $r
    }

    & $go 'Fixing' ''
    $fixOk = $false
    try {
        $fx = & $Playbook.Fix $Context $diag
        if ($fx -is [hashtable]) {
            if ($fx.ContainsKey('Undo')) { $r.Undo = @($fx.Undo) }
            $fixOk = [bool]$fx.Ok
            if ($fx.ContainsKey('Detail')) { & $go 'Fixing' $fx.Detail }
        }
    } catch { $r.Error = $_.Exception.Message }

    $verified = $false
    if ($fixOk) {
        & $go 'Verifying' ''
        try { $verified = [bool](& $Playbook.Verify $Context $diag) } catch { $r.Error = $_.Exception.Message; $verified = $false }
    }
    if ($verified) { & $go 'Fixed' ''; return $r }

    & $go 'RollingBack' ([string]$r.Error)
    $r.Escalate = $true
    $rb = $true
    try {
        if ($Playbook.ContainsKey('Rollback') -and $Playbook.Rollback -is [scriptblock]) { $rb = [bool](& $Playbook.Rollback $Context $r.Undo) }
        elseif (@($r.Undo).Count -gt 0) { $rb = Restore-SallahaQuarantine -Undo $r.Undo }
    } catch { $rb = $false; $r.Error = [string]$r.Error + ' | rollback: ' + $_.Exception.Message }
    if ($rb) { & $go 'RolledBack' '' } else { & $go 'RollbackFailed' '' }
    return $r
}

function Stop-SallahaApps {
    # Closes the user's own app processes. Refuses any name not in config KillableProcesses.
    param([Parameter(Mandatory)][hashtable]$Context, [Parameter(Mandatory)][string[]]$Names, [int]$GraceSeconds = 10, [int]$WaitSeconds = 20)
    $allowed = @($Context.Config.KillableProcesses | ForEach-Object { ([string]$_).ToLowerInvariant() })
    foreach ($n in $Names) {
        $ln = $n.ToLowerInvariant()
        if ($allowed -notcontains $ln -or $script:NeverKill -contains $ln) { throw "Process '$n' is not allowed to be closed" }
    }
    $plat = $Context.Platform
    foreach ($pr in @(& $plat.GetProcesses $Names)) { if ($pr) { [void](& $plat.StopProcess $pr.Id $GraceSeconds) } }
    return [bool](& $plat.WaitProcessGone $Names $WaitSeconds)
}

# ----------------------------------------------------------------- email
function New-SallahaEmail {
    param([Parameter(Mandatory)][ValidateSet('AutoFixed','Ticket')][string]$Kind, [Parameter(Mandatory)][hashtable]$Result,
          [Parameter(Mandatory)][hashtable]$Config, [string]$UserText = '', [string]$Computer = $env:COMPUTERNAME,
          [string]$User = $env:USERNAME, [hashtable]$Snapshot = @{}, [string]$Ref = '')
    $comp = ConvertTo-SallahaSafeText $Computer -MaxLength 40 -SingleLine
    $usr = ConvertTo-SallahaSafeText $User -MaxLength 60 -SingleLine
    $pb = ConvertTo-SallahaSafeText $Result.PlaybookId -MaxLength 40 -SingleLine
    $tag = '[AUTO-FIXED]'; if ($Kind -eq 'Ticket') { $tag = '[SALLAHA-TICKET]' }
    $hasRef = ($Kind -eq 'Ticket' -and $Ref -cmatch '^[A-Z0-9]{8}$')
    $subject = ConvertTo-SallahaSafeText ("$tag $pb - $comp - $usr") -MaxLength $(if ($hasRef) { 180 } else { 200 }) -SingleLine
    if ($hasRef) { $subject += " [SAL-R:$Ref]" }
    $findings = @()
    if ($Result.ContainsKey('Diagnosis') -and $Result.Diagnosis -and $Result.Diagnosis.ContainsKey('Findings')) { $findings = @($Result.Diagnosis.Findings | Select-Object -First 20) }
    $lines = New-Object System.Collections.ArrayList
    [void]$lines.Add("Sallaha self-healing agent report")
    [void]$lines.Add("Type: $Kind")
    if ($Config.SiteName) { [void]$lines.Add("Site: " + (ConvertTo-SallahaSafeText $Config.SiteName -MaxLength 60 -SingleLine)) }
    [void]$lines.Add("Computer: $comp")
    [void]$lines.Add("User: $usr")
    [void]$lines.Add("Playbook: $pb")
    [void]$lines.Add("Result: $($Result.State)")
    [void]$lines.Add("RunId: $($Result.RunId)")
    if ($hasRef) { [void]$lines.Add("Reference: SAL-R:$Ref") }
    [void]$lines.Add("Time: $((Get-Date).ToString('yyyy-MM-dd HH:mm', [Globalization.CultureInfo]::InvariantCulture))")
    if ($UserText) { [void]$lines.Add("User description: " + (ConvertTo-SallahaSafeText $UserText -MaxLength 300 -SingleLine)) }
    [void]$lines.Add('Findings:')
    foreach ($f in $findings) { [void]$lines.Add(' - ' + (ConvertTo-SallahaSafeText ([string]$f) -MaxLength 300 -SingleLine)) }
    $body = ($lines -join "`r`n")
    $attach = $null
    if ($Kind -eq 'Ticket') {
        $a = New-Object System.Collections.ArrayList
        [void]$a.Add($body); [void]$a.Add(''); [void]$a.Add('State history:')
        $hist = @(); if ($Result.ContainsKey('History')) { $hist = @($Result.History) }
        foreach ($h in $hist) { [void]$a.Add(" $($h.at)  $($h.from) -> $($h.to)  $(ConvertTo-SallahaSafeText $h.detail -MaxLength 500 -SingleLine)") }
        if ($Result.ContainsKey('Error') -and $Result.Error) { [void]$a.Add('Error: ' + (ConvertTo-SallahaSafeText ([string]$Result.Error) -MaxLength 1000 -SingleLine)) }
        [void]$a.Add(''); [void]$a.Add('System snapshot:')
        foreach ($k in ($Snapshot.Keys | Sort-Object)) { [void]$a.Add(" ${k}: " + (ConvertTo-SallahaSafeText ([string]$Snapshot[$k]) -MaxLength 500 -SingleLine)) }
        $attach = ($a -join "`r`n")
    }
    return @{ To = $Config.HelpdeskMailbox; Subject = $subject; Body = $body; AttachmentText = $attach }
}


# ================================================================= v4.1: devices, updates, launches
function Get-SallahaDeviceReason {
    # Device Manager problem code -> short reason id (strings: device.reason.<id>)
    param([int]$Code)
    switch ($Code) {
        28 { 'nodriver' } 10 { 'cantstart' } 43 { 'stopped' }
        { @(1, 18, 31, 39, 48, 52) -contains $_ } { 'driver' }
        default { 'other' }
    }
}

function Get-SallahaClassFromCompatibleIds {
    # USB interface class codes: 0E video (camera), 01 audio, 03 HID (mouse/keyboard), E0 wireless (Bluetooth); BTH* = Bluetooth
    param([object[]]$Ids = @())
    foreach ($i in @($Ids | Where-Object { $_ })) {
        $x = ([string]$i).ToUpperInvariant()
        if ($x -match '^USB\\CLASS_0E') { return 'Camera' }
        if ($x -match '^USB\\CLASS_01') { return 'MEDIA' }
        if ($x -match '^USB\\CLASS_03') { return 'HIDClass' }
        if ($x -match '^USB\\CLASS_E0' -or $x -match '^BTH') { return 'Bluetooth' }
    }
    # any other plugged-in USB device without a driver (storage, card reader, dongle...)
    foreach ($i in @($Ids | Where-Object { $_ })) { if (([string]$i).ToUpperInvariant() -match '^USB\\') { return 'USB' } }
    return ''
}

function Get-SallahaDeviceKind {
    # PnP class -> friendly kind (strings: device.kind.<kind>)
    param([AllowNull()][string]$Class)
    switch -Regex ([string]$Class) {
        '^(Camera|Image)$' { 'camera' } '^Mouse$' { 'mouse' } '^Keyboard$' { 'keyboard' } '^(AudioEndpoint|MEDIA)$' { 'audio' }
        '^Bluetooth$' { 'bluetooth' } '^Net$' { 'network' } '^Printer$' { 'printer' } '^(Display|Monitor)$' { 'display' } '^USB$' { 'usb' }
        default { 'device' }
    }
}

function Select-SallahaProblemDevices {
    <# Raw PnP rows @{ Name; Class; Code; HardwareId } -> the devices worth telling the user about: known classes only,
       codes 22/24/45 ignored (disabled on purpose / not present), de-duplicated, at most $Max, text made safe. #>
    param([object[]]$Devices = @(), [int]$Max = 10)
    $out = New-Object System.Collections.ArrayList; $seen = @{}
    foreach ($d in @($Devices)) {
        if (-not ($d -is [hashtable])) { continue }
        $code = 0; try { $code = [int]$d['Code'] } catch { continue }
        if ($code -le 0 -or $script:DeviceIgnoreCodes -contains $code) { continue }
        $cls = [string]$d['Class']
        if (-not $cls) {
            # a device with no driver often has no class yet ("Other devices"): only USB/Bluetooth devices a user plugs in count
            $cls = Get-SallahaClassFromCompatibleIds @($d['CompatibleIds'])
            if (-not $cls) { continue }
        }
        if ($script:DeviceClasses -notcontains $cls) { continue }
        $name = ConvertTo-SallahaSafeText ([string]$d['Name']) -MaxLength 120 -SingleLine
        if (-not $name) { $name = $cls }
        $hw = ConvertTo-SallahaSafeText ([string]$d['HardwareId']) -MaxLength 120 -SingleLine
        $key = ($name + '|' + $hw).ToLowerInvariant()
        if ($seen.ContainsKey($key)) { continue }
        $seen[$key] = $true
        [void]$out.Add(@{ Name = $name; Class = $cls; Code = $code; HardwareId = $hw; Reason = (Get-SallahaDeviceReason $code); Kind = (Get-SallahaDeviceKind $cls) })
        if ($out.Count -ge $Max) { break }
    }
    return @($out.ToArray())
}

function Get-SallahaDeviceSignature {
    param([object[]]$Devices = @())
    return ((@($Devices | Where-Object { $_ } | ForEach-Object { [string]$_.Name + '|' + [string]$_.Code }) | Sort-Object) -join ';')
}

$script:LaunchTargets = @('windowsupdate', 'officeupdate')
function Test-SallahaLaunchTarget {
    # Only fixed launch targets exist; nothing typed by the user ever reaches a process argument.
    param([AllowNull()][string]$Target)
    return ($script:LaunchTargets -ccontains [string]$Target)
}

# ================================================================= v2: smart tickets, how-to answers, announcements
function Test-SallahaDocAny {
    # True when ANY of the terms is in the document. One call per term list (PowerShell function calls are slow on
    # Windows PowerShell 5.1, so the per-term work is inlined). -SkipNorm: terms whose normal form is in this set are ignored.
    param([hashtable]$Doc, [object[]]$Terms, [switch]$Fuzzy, [hashtable]$SkipNorm = $null)
    $cache = $script:TermCache; $set = $Doc.Set
    foreach ($x in $Terms) {
        if (-not $x) { continue }
        $f = $null
        if (-not $cache.TryGetValue([string]$x, [ref]$f)) { $f = Get-SallahaTermForm ([string]$x) }
        $t = $f.T
        if ($t -eq '') { continue }
        if ($SkipNorm -and $SkipNorm.ContainsKey($t)) { continue }
        if ($f.Single) {
            if ($set.Contains($t) -or $set.Contains($f.Stem)) { return $true }
            if ($Fuzzy -and $t.Length -ge 6) {
                foreach ($y in $Doc.Tokens) {
                    if ($y.Length -ge 5 -and [math]::Abs($y.Length - $t.Length) -le 1 -and $y[0] -eq $t[0] -and (Get-SallahaLevenshtein $y $t) -le 1) { return $true }
                }
            }
        } else {
            if ($Doc.P.Contains(' ' + $t + ' ') -or $Doc.P2.Contains($f.StemPhrase)) { return $true }
        }
    }
    return $false
}
function Get-SallahaIntentScore {
    # One intent-like entry (vocab intent, ticket topic or how-to answer): subject +3, symptom +2 (or generic +1 with a
    # subject), phrase +4, negative -3. Generic symptoms count only together with a subject.
    param([hashtable]$Doc, [hashtable]$It, [bool]$GenericHit, [hashtable]$GNorm)
    $s = 0
    $subj = Test-SallahaDocAny $Doc @($It['subjects']) -Fuzzy
    if ($subj) { $s += 3 }
    $skip = $null; if (-not $subj) { $skip = $GNorm }
    if (Test-SallahaDocAny $Doc @($It['symptoms']) -SkipNorm $skip) { $s += 2 } elseif ($subj -and $GenericHit) { $s += 1 }
    if (Test-SallahaDocAny $Doc @($It['phrases'])) { $s += 4 }
    if (Test-SallahaDocAny $Doc @($It['negatives'])) { $s -= 3 }
    return $s
}

function Test-SallahaTermList {
    param($List, [int]$Max = 200)
    foreach ($x in @($List)) { if (-not ($x -is [string]) -or $x.Length -gt 80) { return $false } }
    return (@($List).Count -le $Max)
}

function Import-SallahaTickets {
    <# tickets.json -> @{ Valid; Errors; Topics } . Invalid file: smart tickets off, v1 ticket path is used. #>
    param([Parameter(Mandatory)][string]$Path)
    $err = New-Object System.Collections.ArrayList
    try { $raw = Read-SallahaJson -Path $Path } catch { return @{ Valid = $false; Errors = @("tickets file cannot be read: $($_.Exception.Message)"); Topics = @{} } }
    if (-not ($raw -is [hashtable]) -or -not ($raw['topics'] -is [hashtable])) { return @{ Valid = $false; Errors = @('tickets: "topics" object missing'); Topics = @{} } }
    $topics = $raw['topics']
    foreach ($id in @($topics.Keys)) {
        $t = $topics[$id]
        if ($id -notmatch '^[a-z][a-z0-9-]{1,30}$') { [void]$err.Add("tickets: bad topic id '$id'"); continue }
        if (-not ($t -is [hashtable])) { [void]$err.Add("tickets: topic '$id' is not an object"); continue }
        foreach ($k in @('title')) { if (-not ($t[$k] -is [hashtable]) -or -not $t[$k]['en'] -or -not $t[$k]['ar']) { [void]$err.Add("tickets: '$id' needs title.en and title.ar") } }
        foreach ($k in @('sdpCategory','sdpSubcategory')) { $v = [string]$t[$k]; if (-not $v -or $v.Length -gt 60 -or $v -match '[\[\]]') { [void]$err.Add("tickets: '$id' $k is invalid") } }
        if ($t.ContainsKey('sdpItem') -and ([string]$t['sdpItem']).Length -gt 80) { [void]$err.Add("tickets: '$id' sdpItem is too long") }
        foreach ($k in @('subjects','symptoms','phrases','negatives')) { if (-not (Test-SallahaTermList $t[$k])) { [void]$err.Add("tickets: '$id' $k must be a list of short strings") } }
        $fields = @($t['fields'] | Where-Object { $_ })
        if ($fields.Count -gt 3) { [void]$err.Add("tickets: '$id' has more than 3 fields") }
        foreach ($f in $fields) {
            if (-not ($f -is [hashtable]) -or [string]$f['id'] -notmatch '^[A-Za-z][A-Za-z0-9]{1,20}$') { [void]$err.Add("tickets: '$id' has a field with a bad id"); continue }
            if (@('choice','digits','text','ipv4') -notcontains [string]$f['type']) { [void]$err.Add("tickets: '$id.$($f['id'])' type must be choice, digits, text or ipv4") }
            if (-not ($f['label'] -is [hashtable]) -or -not $f['label']['en'] -or -not $f['label']['ar']) { [void]$err.Add("tickets: '$id.$($f['id'])' needs label.en and label.ar") }
            if ([string]$f['type'] -eq 'choice') {
                $ch = @($f['choices'] | Where-Object { $_ })
                if ($ch.Count -lt 2 -or $ch.Count -gt 12) { [void]$err.Add("tickets: '$id.$($f['id'])' needs 2-12 choices") }
                foreach ($c in $ch) { if (-not ($c -is [hashtable]) -or [string]$c['value'] -notmatch '^[A-Za-z0-9 ._-]{1,30}$' -or -not (Test-SallahaTermList $c['aliases'] 30)) { [void]$err.Add("tickets: '$id.$($f['id'])' has a bad choice") } }
            }
            if (@('digits','text') -contains [string]$f['type']) { $m = $f['max']; if (-not ($m -is [int] -or $m -is [long]) -or $m -lt 1 -or $m -gt 200) { [void]$err.Add("tickets: '$id.$($f['id'])' needs max 1-200") } }
        }
    }
    if ($err.Count -gt 0) { return @{ Valid = $false; Errors = @($err); Topics = @{} } }
    return @{ Valid = $true; Errors = @(); Topics = $topics }
}

function Import-SallahaHowTo {
    <# howto.json -> @{ Valid; Errors; Items }. Text only; steps max 12 x 200 chars per language. #>
    param([Parameter(Mandatory)][string]$Path, [hashtable]$Topics = @{}, [string[]]$PlaybookIds = @())
    $err = New-Object System.Collections.ArrayList
    try { $raw = Read-SallahaJson -Path $Path } catch { return @{ Valid = $false; Errors = @("howto file cannot be read: $($_.Exception.Message)"); Items = @{} } }
    if (-not ($raw -is [hashtable]) -or -not ($raw['answers'] -is [hashtable])) { return @{ Valid = $false; Errors = @('howto: "answers" object missing'); Items = @{} } }
    $items = $raw['answers']
    foreach ($id in @($items.Keys)) {
        $a = $items[$id]
        if ($id -notmatch '^[a-z][a-z0-9-]{1,30}$' -or -not ($a -is [hashtable])) { [void]$err.Add("howto: bad answer '$id'"); continue }
        if (-not ($a['title'] -is [hashtable]) -or -not $a['title']['en'] -or -not $a['title']['ar']) { [void]$err.Add("howto: '$id' needs title.en and title.ar") }
        foreach ($k in @('subjects','symptoms','phrases','negatives')) { if (-not (Test-SallahaTermList $a[$k])) { [void]$err.Add("howto: '$id' $k must be a list of short strings") } }
        foreach ($lang in @('en','ar')) {
            $st = @(); if ($a['steps'] -is [hashtable]) { $st = @($a['steps'][$lang]) }
            if ($st.Count -lt 1 -or $st.Count -gt 12) { [void]$err.Add("howto: '$id' needs 1-12 steps in '$lang'") }
            foreach ($x in $st) { if (-not ($x -is [string]) -or $x.Length -gt 200) { [void]$err.Add("howto: '$id' has a step longer than 200 characters") } }
        }
        $act = [string]$a['action']
        if ($act) {
            if ($act -match '^ticket:([a-z0-9-]+)$') { if ($Topics.Count -gt 0 -and -not $Topics.ContainsKey($Matches[1])) { [void]$err.Add("howto: '$id' action names unknown topic '$($Matches[1])'") } }
            elseif ($act -match '^playbook:([a-z.]+)$') { if ($PlaybookIds.Count -gt 0 -and $PlaybookIds -notcontains $Matches[1]) { [void]$err.Add("howto: '$id' action names unknown playbook '$($Matches[1])'") } }
            else { [void]$err.Add("howto: '$id' action must be ticket:<topic> or playbook:<id>") }
        }
    }
    if ($err.Count -gt 0) { return @{ Valid = $false; Errors = @($err); Items = @{} } }
    return @{ Valid = $true; Errors = @(); Items = $items }
}

function Get-SallahaTicketPrefill {
    # Pre-fill only what is unambiguous: one matching choice, a 3-8 digit code, a valid IPv4 from the user's own text.
    param([Parameter(Mandatory)][hashtable]$Topic, [AllowNull()][string]$Text)
    $out = @{}
    $clean = ConvertTo-SallahaSafeText -Text $Text -MaxLength 300 -SingleLine
    $doc = New-SallahaDoc $clean
    foreach ($f in @($Topic['fields'] | Where-Object { $_ })) {
        switch ([string]$f['type']) {
            'choice' {
                $hits = @()
                foreach ($c in @($f['choices'])) {
                    if ([string]$c['value'] -eq 'Other') { continue }
                    $terms = @([string]$c['value']) + @($c['aliases'])
                    foreach ($x in $terms) { if ($x -and (Test-SallahaDocHas $doc $x)) { $hits += [string]$c['value']; break } }
                }
                # a 'weak' choice (e.g. plain "SAP") gives way when a more specific one also matched (e.g. "SAP HCM")
                if (@($hits).Count -gt 1) {
                    $weak = @($f['choices'] | Where-Object { $_.ContainsKey('weak') -and $_['weak'] } | ForEach-Object { [string]$_['value'] })
                    $hits = @($hits | Where-Object { $weak -notcontains $_ })
                }
                if (@($hits).Count -eq 1) { $out[$f['id']] = $hits[0] }
            }
            'ipv4' {
                $mm = [regex]::Matches($clean, '(?<![\d.])(\d{1,3})\.(\d{1,3})\.(\d{1,3})\.(\d{1,3})(?![\d.])')
                foreach ($m in $mm) { if ((Test-SallahaFieldValue -Field $f -Value $m.Value).Ok) { $out[$f['id']] = $m.Value; break } }
            }
            'digits' {
                $max = [int]$f['max']
                $norm = ConvertTo-NormalizedText $clean
                $mm = [regex]::Matches(' ' + $norm + ' ', ' (\d{3,' + $max + '}) ')
                if ($mm.Count -gt 0 -and $clean -notmatch '\d+\.\d+\.\d+\.\d+') { $out[$f['id']] = $mm[0].Groups[1].Value }
            }
        }
    }
    return $out
}

function Test-SallahaFieldValue {
    param([Parameter(Mandatory)][hashtable]$Field, [AllowNull()][string]$Value)
    $v = ConvertTo-SallahaSafeText -Text $Value -MaxLength 200 -SingleLine
    if (-not $v) { if ($Field['required']) { return @{ Ok = $false; Value = ''; Reason = 'required' } } else { return @{ Ok = $true; Value = ''; Reason = '' } } }
    switch ([string]$Field['type']) {
        'choice' { if (@($Field['choices'] | ForEach-Object { [string]$_['value'] }) -notcontains $v) { return @{ Ok = $false; Value = ''; Reason = 'not a listed choice' } } }
        'digits' { if ($v -notmatch ('^\d{1,' + [int]$Field['max'] + '}$')) { return @{ Ok = $false; Value = ''; Reason = 'digits only' } } }
        'ipv4' {
            if ($v -notmatch '^(\d{1,3})\.(\d{1,3})\.(\d{1,3})\.(\d{1,3})$') { return @{ Ok = $false; Value = ''; Reason = 'not an IPv4 address' } }
            foreach ($i in 1..4) { if ([int]$Matches[$i] -gt 255) { return @{ Ok = $false; Value = ''; Reason = 'not an IPv4 address' } } }
        }
        'text' { if ($v.Length -gt [int]$Field['max']) { $v = $v.Substring(0, [int]$Field['max']) } }
    }
    return @{ Ok = $true; Value = $v; Reason = '' }
}

function ConvertTo-SallahaSubjectPart {
    # For the e-mail subject: one line, no [ ] (SDP rule tags), no zero-width / bidi marks.
    param([AllowNull()][string]$Text, [int]$MaxLength = 60)
    $s = ConvertTo-SallahaSafeText -Text $Text -MaxLength 300 -SingleLine
    $sb = New-Object System.Text.StringBuilder
    foreach ($ch in $s.ToCharArray()) {
        $c = [int]$ch
        if (($c -ge 0x200B -and $c -le 0x200F) -or $c -eq 0x061C -or ($c -ge 0x2060 -and $c -le 0x2064) -or $c -eq 0xFEFF) { continue }
        if ($ch -eq '[' -or $ch -eq ']') { continue }
        [void]$sb.Append($ch)
    }
    $r = ($sb.ToString() -replace ' {2,}', ' ').Trim()
    if ($r.Length -gt $MaxLength) { $r = $r.Substring(0, $MaxLength).Trim() }
    return $r
}

function New-SallahaTicketEmail {
    <# Smart ticket. Subject carries the topic tag and, at most, one CHOICE value (never free text).
       Body order: description first (mailto keeps it), then fields, then diagnostics. #>
    param([Parameter(Mandatory)][string]$TopicId, [Parameter(Mandatory)][hashtable]$Topic, [hashtable]$Values = @{},
          [AllowNull()][string]$Description = '', [Parameter(Mandatory)][hashtable]$Config, [hashtable]$Result = $null,
          [hashtable]$Snapshot = @{}, [string]$AnnouncementId = '', [string]$Computer = $env:COMPUTERNAME,
          [string]$User = $env:USERNAME, [string]$Version = '', [string]$TeamId = '', [string]$Ref = '')
    $tid = ConvertTo-SallahaSubjectPart $TopicId 30
    $title = ConvertTo-SallahaSubjectPart ([string]$Topic['title']['en']) 60
    $team = $null
    if ($TeamId) {
        $team = @((Get-SallahaTicketTeams -Config $Config) | Where-Object { $_.Id -eq $TeamId })[0]
        if (-not $team) { throw "Unknown team: $TeamId" }
    }
    $subject = "[SAL-T:$tid] $title"
    if ($team) { $subject = "[SAL-T:$tid][TEAM:$($team.Id)] $title" }
    # my-requests reference: random, no personal data; the status exporter on the IT side finds the request by it
    if ($Ref -cmatch '^[A-Z0-9]{8}$') { $subject = $subject -replace '^(\[SAL-T:[^\]]+\](\[TEAM:[^\]]+\])?)', ('$1[SAL-R:' + $Ref + ']') }
    $lines = New-Object System.Collections.ArrayList
    $desc = ConvertTo-SallahaSafeText -Text $Description -MaxLength 2000
    [void]$lines.Add('Request sent with Sallaha (self-healing IT assistant)')
    [void]$lines.Add('')
    [void]$lines.Add('Description:')
    if ($desc) { [void]$lines.Add($desc) } else { [void]$lines.Add('(none)') }
    [void]$lines.Add('')
    [void]$lines.Add("Topic: $title ($tid)")
    if ($Ref -cmatch '^[A-Z0-9]{8}$') { [void]$lines.Add("Reference: SAL-R:$Ref") }
    [void]$lines.Add('Suggested SDP category: ' + (ConvertTo-SallahaSubjectPart ([string]$Topic['sdpCategory']) 60) + ' > ' + (ConvertTo-SallahaSubjectPart ([string]$Topic['sdpSubcategory']) 60))
    if ($team) { [void]$lines.Add('Routed to team: ' + $team.Name.en) }
    $firstChoice = ''; $item = ''; if ($Topic.ContainsKey('sdpItem')) { $item = [string]$Topic['sdpItem'] }
    foreach ($f in @($Topic['fields'] | Where-Object { $_ })) {
        $raw = ''; if ($Values.ContainsKey($f['id'])) { $raw = [string]$Values[$f['id']] }
        $chk = Test-SallahaFieldValue -Field $f -Value $raw
        if (-not $chk.Ok -or -not $chk.Value) { continue }
        [void]$lines.Add(([string]$f['label']['en']).TrimEnd('?') + ': ' + $chk.Value)
        if ([string]$f['type'] -eq 'choice' -and -not $firstChoice) {
            $firstChoice = $chk.Value
            foreach ($c in @($f['choices'])) { if ([string]$c['value'] -eq $chk.Value -and $c.ContainsKey('sdpItem') -and $c['sdpItem']) { $item = [string]$c['sdpItem'] } }
        }
    }
    if ($item) { [void]$lines.Insert(7, 'Suggested SDP item: ' + (ConvertTo-SallahaSubjectPart $item 80)) }
    if ($firstChoice) { $subject += ' - ' + (ConvertTo-SallahaSubjectPart $firstChoice 30) }
    $comp = ConvertTo-SallahaSafeText $Computer -MaxLength 40 -SingleLine
    $usr = ConvertTo-SallahaSafeText $User -MaxLength 60 -SingleLine
    [void]$lines.Add('')
    [void]$lines.Add("User: $usr")
    [void]$lines.Add("Computer: $comp")
    if ($Config.SiteName) { [void]$lines.Add('Site: ' + (ConvertTo-SallahaSafeText $Config.SiteName -MaxLength 60 -SingleLine)) }
    if ($AnnouncementId) { [void]$lines.Add('Sent although IT announcement ' + (ConvertTo-SallahaSubjectPart $AnnouncementId 40) + ' was active') }
    if ($Version) { [void]$lines.Add("Sallaha $Version") }
    if ($Result) { [void]$lines.Add("Related check: $($Result.PlaybookId) -> $($Result.State)") }
    $body = $lines -join "`r`n"
    $base = $Result; if (-not $base) { $base = @{ PlaybookId = "ticket:$tid"; RunId = (New-SallahaRunId); State = 'Ticket' } }
    $att = (New-SallahaEmail -Kind Ticket -Result $base -Config $Config -UserText $desc -Computer $Computer -User $User -Snapshot $Snapshot).AttachmentText
    $to = $Config.HelpdeskMailbox; $cc = ''
    if ($team) { $to = (@($team.Members) -join '; '); if ($Config.HelpdeskMailbox -and @($team.Members) -notcontains [string]$Config.HelpdeskMailbox) { $cc = [string]$Config.HelpdeskMailbox } }
    return @{ To = $to; Cc = $cc; Subject = (ConvertTo-SallahaSafeText $subject -MaxLength 150 -SingleLine); Body = $body; AttachmentText = ($body + "`r`n`r`n" + $att) }
}

function Test-SallahaTicketAllowed {
    # Loop guard per user profile (not a security control): daily cap, and a confirm for the same topic within 10 minutes.
    param([Parameter(Mandatory)][hashtable]$State, [string]$TopicId, [int]$MaxPerDay = 10, [datetime]$Now = (Get-Date))
    $today = $Now.ToString('yyyy-MM-dd', [Globalization.CultureInfo]::InvariantCulture); $n = 0; $recent = $false
    foreach ($t in @($State.Tickets)) {
        if (-not $t) { continue }
        $ts = ConvertTo-SallahaDate $t.ts
        if ($ts.ToString('yyyy-MM-dd', [Globalization.CultureInfo]::InvariantCulture) -eq $today) { $n++ }
        if ($t.topic -eq $TopicId -and ($Now - $ts).TotalMinutes -lt 10) { $recent = $true }
    }
    if ($n -ge $MaxPerDay) { return @{ Ok = $false; Reason = 'daily-cap' } }
    if ($recent) { return @{ Ok = $false; Reason = 'recent-same-topic' } }
    return @{ Ok = $true; Reason = '' }
}

function Register-SallahaTicket {
    param([Parameter(Mandatory)][hashtable]$State, [string]$TopicId, [datetime]$Now = (Get-Date))
    $keep = @($State.Tickets | Where-Object { $_ -and ($Now - (ConvertTo-SallahaDate $_.ts)).TotalDays -lt 2 })
    $State.Tickets = @($keep) + @(@{ ts = $Now.ToString('o'); topic = $TopicId })
}

# ----------------------------------------------------------------- my requests: reference + status from the Service Desk
# The e-mail subject carries [SAL-R:<ref>]. An exporter on the IT side (tools\Export-RequestStatus.ps1, uses the Service Desk
# API with a key that never leaves IT) writes request-status.json next to announcements.json. Sallaha only matches refs it
# created itself and shows one of six fixed statuses: no free text from the share is ever displayed.
$script:RequestStatusIds = @('received', 'inprogress', 'onhold', 'resolved', 'closed', 'cancelled')

function New-SallahaRequestRef {
    $alpha = 'ACDEFGHJKMNPQRTUVWXY2346789'   # no look-alikes (0/O, 1/I/L, 5/S, 8/B)
    $b = New-Object byte[] 8
    $rng = [System.Security.Cryptography.RandomNumberGenerator]::Create()
    try { $rng.GetBytes($b) } finally { $rng.Dispose() }
    $sb = New-Object System.Text.StringBuilder
    foreach ($x in $b) { [void]$sb.Append($alpha[[int]($x % $alpha.Length)]) }
    return $sb.ToString()
}

function Register-SallahaRequest {
    param([Parameter(Mandatory)][hashtable]$State, [Parameter(Mandatory)][string]$Ref, [string]$TopicId = '', [string]$Via = '', [datetime]$Now = (Get-Date))
    if ($Ref -cnotmatch '^[A-Z0-9]{8}$') { return }
    $keep = @(@($State.Requests) | Where-Object { $_ -and $_.ref -and ($Now - (ConvertTo-SallahaDate $_.ts)).TotalDays -lt 45 })
    $all = @($keep) + @(@{ ref = $Ref; topic = $TopicId; ts = $Now.ToString('o'); via = $Via; status = 'prepared'; sdpId = ''; updated = '' })
    if ($all.Count -gt 30) { $all = @($all | Select-Object -Last 30) }
    $State.Requests = @($all)
}

function ConvertTo-SallahaRequestStatus {
    <# request-status.json -> list of @{ Ref; Id; Status; Updated }. Anything that is not exactly the expected shape is dropped. #>
    param([AllowNull()][string]$Json)
    $out = New-Object System.Collections.ArrayList
    if ([string]::IsNullOrWhiteSpace($Json) -or $Json.Length -gt 524288) { return @() }
    try { $raw = ConvertTo-SallahaHashtable ($Json | ConvertFrom-Json) } catch { return @() }
    if (-not ($raw -is [hashtable]) -or -not $raw.ContainsKey('requests')) { return @() }
    foreach ($r in @($raw['requests'])) {
        if (-not ($r -is [hashtable])) { continue }
        $ref = [string]$r['ref']; $id = [string]$r['id']; $st = ([string]$r['status']).ToLowerInvariant()
        if ($ref -cnotmatch '^[A-Z0-9]{8}$' -or $id -notmatch '^[0-9]{1,18}$' -or $script:RequestStatusIds -notcontains $st) { continue }
        $upd = ''; $u = $r['updated']
        if ($u -is [datetime]) { $upd = $u.ToUniversalTime().ToString('o') } else { try { $upd = [DateTimeOffset]::Parse([string]$u, [Globalization.CultureInfo]::InvariantCulture).UtcDateTime.ToString('o') } catch { $upd = '' } }
        [void]$out.Add(@{ Ref = $ref; Id = $id; Status = $st; Updated = $upd })
        if ($out.Count -ge 3000) { break }
    }
    return @($out)
}

function Update-SallahaRequestStatus {
    # Merge the central statuses into this user's own list. Returns the number of requests that changed.
    param([Parameter(Mandatory)][hashtable]$State, [object[]]$Statuses = @(), [datetime]$Now = (Get-Date))
    $map = @{}; foreach ($x in @($Statuses)) { if ($x) { $map[[string]$x.Ref] = $x } }
    $changed = 0
    foreach ($r in @($State.Requests)) {
        if (-not $r -or -not $map.ContainsKey([string]$r.ref)) { continue }
        $x = $map[[string]$r.ref]
        if ([string]$r.status -ne [string]$x.Status -or [string]$r.sdpId -ne [string]$x.Id) { $changed++ }
        $r.status = [string]$x.Status; $r.sdpId = [string]$x.Id; $r.updated = [string]$x.Updated
    }
    return $changed
}

function Get-SallahaRequestView {
    <# What the My requests list shows per request: prepared (just made, give it a moment), notseen (the Service Desk file was
       read but does not list it after 30 minutes: probably not sent yet) or the fixed status. #>
    param([hashtable]$State, [bool]$StatusFileRead = $false, [datetime]$Now = (Get-Date), [int]$Max = 8)
    $rows = New-Object System.Collections.ArrayList
    foreach ($r in @(@($State.Requests) | Where-Object { $_ -and $_.ref } | Sort-Object { ConvertTo-SallahaDate $_.ts } -Descending | Select-Object -First $Max)) {
        $st = [string]$r.status; $ts = ConvertTo-SallahaDate $r.ts
        if ($st -eq 'prepared' -and $StatusFileRead -and ($Now - $ts).TotalMinutes -ge 30) { $st = 'notseen' }
        [void]$rows.Add(@{ Ref = [string]$r.ref; Topic = [string]$r.topic; When = $ts; Status = $st; SdpId = [string]$r.sdpId })
    }
    return @($rows)
}

function ConvertFrom-SallahaSdpRequests {
    <# Service Desk Plus REST v3 answer (requests list) -> the status file content. Used by tools\Export-RequestStatus.ps1 on the IT side.
       Maps SDP status names to the six fixed ids; requests without a [SAL-R:xxxxxxxx] tag in the subject are ignored. #>
    param([AllowNull()][string]$Json, [datetime]$Now = (Get-Date), [int]$KeepDays = 14)
    $list = New-Object System.Collections.ArrayList
    $seen = @{}
    if (-not [string]::IsNullOrWhiteSpace($Json)) {
        $raw = $null; try { $raw = ConvertTo-SallahaHashtable ($Json | ConvertFrom-Json) } catch { }
        if ($raw -is [hashtable] -and $raw.ContainsKey('requests')) {
            foreach ($q in @($raw['requests'])) {
                if (-not ($q -is [hashtable])) { continue }
                $m = [regex]::Match([string]$q['subject'], '\[SAL-R:([A-Z0-9]{8})\]')
                $id = [string]$q['display_id']; if (-not $id) { $id = [string]$q['id'] }   # the number people know (display_id), not the 18-digit internal id
                if (-not $m.Success -or $id -notmatch '^[0-9]{1,18}$' -or $seen.ContainsKey($m.Groups[1].Value)) { continue }
                $sn = ''; if ($q['status'] -is [hashtable]) { $sn = [string]$q['status']['name'] } else { $sn = [string]$q['status'] }
                $sid = 'received'
                switch -Regex ($sn.ToLowerInvariant()) {
                    '(cancel|reject)' { $sid = 'cancelled'; break }
                    '^(closed|close)$' { $sid = 'closed'; break }
                    '^(resolved|solved|completed)$' { $sid = 'resolved'; break }
                    '(hold)' { $sid = 'onhold'; break }
                    '(progress|working|pending|waiting)' { $sid = 'inprogress'; break }
                    default { $sid = 'received' }
                }
                # the live SDP has only Open / On Hold / Resolved / Closed / Canceled: an Open request with a technician assigned is "in progress"
                if ($sid -eq 'received' -and $q['technician'] -is [hashtable] -and ([string]$q['technician']['name'] -or [string]$q['technician']['id'])) { $sid = 'inprogress' }
                $upd = $Now.ToUniversalTime()
                $lu = $q['last_updated_time']
                if ($lu -is [hashtable] -and [string]$lu['value'] -match '^[0-9]{10,13}$') { try { $upd = [DateTimeOffset]::FromUnixTimeMilliseconds([int64]$lu['value']).UtcDateTime } catch { } }
                if (($Now.ToUniversalTime() - $upd).TotalDays -gt $KeepDays) { continue }
                $seen[$m.Groups[1].Value] = $true
                [void]$list.Add([ordered]@{ ref = $m.Groups[1].Value; id = $id; status = $sid; updated = $upd.ToString('yyyy-MM-ddTHH:mm:ssZ', [Globalization.CultureInfo]::InvariantCulture) })
            }
        }
    }
    return (([ordered]@{ updated = $Now.ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ', [Globalization.CultureInfo]::InvariantCulture); requests = @($list) }) | ConvertTo-Json -Depth 5)
}

function ConvertTo-SallahaAnnouncements {
    <# IT announcements file -> list of safe announcements. Text only; rejects links, e-mail addresses and password
       wording (a compromised share must not become a phishing channel); 'until' required, explicit offset, <= 72 h ahead. #>
    param([AllowNull()][string]$Json, [datetime]$Now = (Get-Date), [string[]]$KnownTopics = @(), [string]$SiteName = '')
    $out = New-Object System.Collections.ArrayList
    if ([string]::IsNullOrWhiteSpace($Json) -or $Json.Length -gt 65536) { return @() }
    try { $raw = ConvertTo-SallahaHashtable ($Json | ConvertFrom-Json) } catch { return @() }
    $list = @(); if ($raw -is [hashtable] -and $raw.ContainsKey('announcements')) { $list = @($raw['announcements']) } else { $list = @($raw) }
    $nowUtc = $Now.ToUniversalTime()
    $bad = '(?i)(https?:|www\.|\\\\|[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}|passw|pwd|' + [string][char]0x0628 + [char]0x0627 + [char]0x0633 + [char]0x0648 + [char]0x0631 + ')'
    foreach ($a in $list) {
        if (-not ($a -is [hashtable])) { continue }
        $id = [string]$a['id']; if ($id -notmatch '^[A-Za-z0-9._-]{1,40}$') { continue }
        $sev = [string]$a['severity']; if (@('outage','warning','info') -notcontains $sev) { continue }
        $uv = $a['until']
        if ($uv -is [datetime]) {
            # PowerShell 7 turns ISO strings into DateTime: accept only when the original carried a zone (Kind not Unspecified)
            if ($uv.Kind -eq [DateTimeKind]::Unspecified) { continue }; $until = $uv.ToUniversalTime()
        } else {
            $u = [string]$uv
            if ($u -notmatch '(Z|[+-]\d{2}:\d{2})$') { continue }
            try { $until = [DateTimeOffset]::Parse($u, [Globalization.CultureInfo]::InvariantCulture).UtcDateTime } catch { continue }
        }
        if ($until -le $nowUtc -or ($until - $nowUtc).TotalHours -gt 72) { continue }
        $title = ConvertTo-SallahaSafeText ([string]$a['title']) -MaxLength 300 -SingleLine
        $msg = ConvertTo-SallahaSafeText ([string]$a['message']) -MaxLength 600 -SingleLine
        if (-not $title -or $title.Length -gt 80 -or $msg.Length -gt 300) { continue }
        if (($title + ' ' + $msg) -match $bad) { continue }
        $topics = @(@($a['topics']) | Where-Object { $_ -is [string] -and ($KnownTopics.Count -eq 0 -or $KnownTopics -contains $_) })
        $sites = @(@($a['sites']) | Where-Object { $_ -is [string] -and $_ })
        if ($sites.Count -gt 0 -and $SiteName -and -not (@($sites | Where-Object { $_ -ieq $SiteName }).Count)) { continue }
        [void]$out.Add(@{ Id = $id; Severity = $sev; Title = $title; Message = $msg; Topics = $topics; Until = $until.ToString('o') })
        if ($out.Count -ge 3) { break }
    }
    return @($out)
}

function Get-SallahaDownloadsExtensions { return @($script:DownloadsCleanupExtensions) }

function Find-SallahaAnnouncement {
    # Active announcement that covers an intent name, playbook id or ticket topic id.
    param([object[]]$Announcements = @(), [string[]]$Keys = @())
    foreach ($a in @($Announcements)) { if (-not $a) { continue }; foreach ($k in $Keys) { if ($k -and @($a.Topics) -contains $k) { return $a } } }
    return $null
}

Export-ModuleMember -Function *-Sallaha*, ConvertTo-NormalizedText, Stop-SallahaApps
