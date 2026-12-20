# Sallaha.Checks.psm1 - proactive read-only health checks. Pure logic over $Context.Platform (mockable).
Set-StrictMode -Version 2.0

function Invoke-SallahaChecks {
    <# Returns an array of findings: @{ Check; Problem; Playbook; MessageKey; Detail } #>
    param([Parameter(Mandatory)][hashtable]$Context)
    $cfg = $Context.Config; $p = $Context.Platform
    $enabled = @($cfg.EnabledChecks)
    $out = New-Object System.Collections.ArrayList
    $add = { param($check, $problem, $playbook, $key, $detail) [void]$out.Add(@{ Check = $check; Problem = [bool]$problem; Playbook = $playbook; MessageKey = $key; Detail = [string]$detail }) }

    if ($enabled -contains 'disk') {
        try {
            $d = & $p.GetDisk
            $low = ($d.FreePercent -lt $cfg.DiskFreePercentWarn -or $d.FreeGB -lt $cfg.DiskFreeGBWarn)
            & $add 'disk' $low 'temp.cleanup' 'notify.disk' ("{0} free {1} GB ({2}%)" -f $d.Drive, $d.FreeGB, $d.FreePercent)
        } catch { & $add 'disk' $false $null '' ('check error: ' + $_.Exception.Message) }
    }
    if ($enabled -contains 'onedrive') {
        try {
            $i = & $p.OneDriveInfo
            if ($i.Exe -and $i.Configured) {
                $pr = @(& $p.GetProcesses @('OneDrive'))
                $bad = ($pr.Count -eq 0 -or @($pr | Where-Object { $_ -and -not $_.Responding }).Count -gt 0)
                $det = 'running'; if ($pr.Count -eq 0) { $det = 'not running' } elseif ($bad) { $det = 'not responding' }
                & $add 'onedrive' $bad 'onedrive.reset' 'notify.onedrive' $det
            }
        } catch { & $add 'onedrive' $false $null '' ('check error: ' + $_.Exception.Message) }
    }
    if ($enabled -contains 'apps') {
        try {
            $ol = @(& $p.GetProcesses @('OUTLOOK','olk') | Where-Object { $_ -and -not $_.Responding })
            & $add 'outlook' ($ol.Count -gt 0) 'outlook.restart' 'notify.outlook' ("not responding: $($ol.Count)")
            $tm = @(& $p.GetProcesses @('ms-teams','Teams') | Where-Object { $_ -and -not $_.Responding })
            & $add 'teams' ($tm.Count -gt 0) 'apps.hung' 'notify.teams' ("not responding: $($tm.Count)")
        } catch { & $add 'apps' $false $null '' ('check error: ' + $_.Exception.Message) }
    }
    if ($enabled -contains 'uptime') {
        try {
            $days = & $p.GetUptimeDays
            & $add 'uptime' ($days -ge $cfg.RebootReminderDays) $null 'notify.reboot' ("uptime days: $days")
        } catch { & $add 'uptime' $false $null '' ('check error: ' + $_.Exception.Message) }
    }
    if ($enabled -contains 'network') {
        try {
            $bad = @(); $n = & $p.GetNetInfo
            if (-not $n.Gateway) { $bad += 'no gateway' }
            else {
                foreach ($h in @($cfg.InternalHosts)) {
                    if (-not $h -or -not (Test-SallahaHostName $h.Host)) { continue }
                    if (-not (& $p.TcpTest $h.Host ([int]$h.Port) 2000)) { $bad += $h.Name }
                }
            }
            & $add 'network' ($bad.Count -gt 0) 'network.report' 'notify.network' ('unreachable: ' + ($bad -join ', '))
        } catch { & $add 'network' $false $null '' ('check error: ' + $_.Exception.Message) }
    }
    if ($enabled -contains 'printer') {
        try {
            $printers = @(& $p.GetPrinters)
            $def = @($printers | Where-Object { $_ -and $_.Default }) | Select-Object -First 1
            if ($def -and -not $def.WorkOffline -and $Context.State) { $Context.State.LastDefaultPrinter = $def.Name }   # remember last known-good
            $prob = (-not $def) -or $def.WorkOffline
            $det = 'ok'; if (-not $def) { $det = 'no default printer' } elseif ($def.WorkOffline) { $det = "offline: $($def.Name)" }
            & $add 'printer' ($printers.Count -gt 0 -and $prob) 'print.queue' 'notify.printer' $det
        } catch { & $add 'printer' $false $null '' ('check error: ' + $_.Exception.Message) }
    }
    if ($enabled -contains 'password') {
        # Windows password expiry: LDAP at most every 12 h (1 h near expiry, fresh on the first check after start), cached in state, notify once per calendar day when close.
        try {
            $st = $Context.State; $now = Get-Date; $info = $null; $src = 'cache'
            $c = $null; if ($st -and $st.ContainsKey('Password') -and ($st.Password -is [hashtable])) { $c = $st.Password }
            # people change their password when it gets close, so a cached value goes stale: re-read after 1 h when it is
            # within twice the warning window, and always on the first check after Sallaha starts (FreshPassword)
            $ttl = 12
            if ($c -and ($c.MustChange -or ($c.Expires -and ((ConvertTo-SallahaDate $c.Expires) - $now).TotalDays -le (2 * [int]$cfg.ExpiryWarnDays)))) { $ttl = 1 }
            if ($Context.ContainsKey('FreshPassword') -and $Context.FreshPassword) { $ttl = 0 }
            if ($c -and $c.CheckedAt -and (($now - (ConvertTo-SallahaDate $c.CheckedAt)).TotalHours -lt $ttl)) {
                if ($c.Expires) { $exp = ConvertTo-SallahaDate $c.Expires; $info = @{ Expires = $exp; Days = [math]::Round(($exp - $now).TotalDays, 1); MustChange = [bool]$c.MustChange } }
            } else {
                $src = 'ldap'; $info = & $p.GetPasswordExpiry
                if ($st) { $e = ''; $mc = $false; if ($info) { $e = ([datetime]$info.Expires).ToString('o'); $mc = [bool]$info.MustChange }; $st.Password = @{ CheckedAt = $now.ToString('o'); Expires = $e; MustChange = $mc } }
            }
            if ($info) {
                $days = [double]$info.Days
                $prob = ($info.MustChange -or $days -le [int]$cfg.ExpiryWarnDays)
                $today = $now.ToString('yyyy-MM-dd', [Globalization.CultureInfo]::InvariantCulture)
                $notify = $prob -and $st -and ([string]$st.PasswordNotifiedOn -ne $today)
                if ($notify) { $st.PasswordNotifiedOn = $today }
                $f = @{ Check = 'password'; Problem = [bool]$notify; Playbook = $null; MessageKey = 'notify.password'; Detail = ('{0}' -f [math]::Max(0, [math]::Floor($days)))
                        Data = @{ Days = $days; Expires = ([datetime]$info.Expires).ToString('o'); MustChange = [bool]$info.MustChange; Source = $src } }
                [void]$out.Add($f)
            }
        } catch { & $add 'password' $false $null '' ('check error: ' + $_.Exception.Message) }
    }
    if ($enabled -contains 'devices') {
        # a device without a working driver. Balloon only when the set of devices changes (no daily nagging for a device
        # IT already knows about); Home lists it while it lasts. The worker records the signature once the balloon is queued.
        try {
            $devs = @(Select-SallahaProblemDevices -Devices @(& $p.GetProblemDevices))
            $sig = Get-SallahaDeviceSignature -Devices $devs
            $st = $Context.State
            # balloon only for a device that was not in the last announced set (a device fixed meanwhile is no news)
            $prev = @(); if ($st) { $prev = @(([string]$st.DevicesNotifiedSig) -split ';' | Where-Object { $_ }) }
            $notify = (@(@($sig -split ';' | Where-Object { $_ }) | Where-Object { $prev -notcontains $_ }).Count -gt 0)
            if ($devs.Count -eq 0 -and $st) { $st.DevicesNotifiedSig = '' }   # all fixed: a later problem is news again
            $first = ''; $kind = 'device'; if ($devs.Count -gt 0) { $first = [string]$devs[0].Name; $kind = [string]$devs[0].Kind }
            [void]$out.Add(@{ Check = 'devices'; Problem = ($devs.Count -gt 0); Notify = [bool]$notify; Playbook = 'devices.report'; MessageKey = 'notify.devices'; Detail = $first
                              Data = @{ Count = $devs.Count; Kind = $kind; Sig = $sig } })
        } catch { [void]$out.Add(@{ Check = 'devices'; Problem = $false; Notify = $false; Playbook = $null; MessageKey = ''; Detail = ('check error: ' + $_.Exception.Message); Data = @{ Count = 0; Kind = 'device'; Sig = '' } }) }
    }
    if ($enabled -contains 'restart') {
        # updates installed and waiting for a restart: one balloon per calendar day (Sallaha never restarts the PC)
        try {
            $r = & $p.GetPendingRestart
            $st = $Context.State
            $today = (Get-Date).ToString('yyyy-MM-dd', [Globalization.CultureInfo]::InvariantCulture)
            $pending = [bool]($r -and $r.Pending)
            $notify = ($pending -and -not ($st -and [string]$st.RestartNotifiedOn -eq $today))
            $why = ''; if ($r) { $why = (@($r.Reasons) -join ', ') }
            [void]$out.Add(@{ Check = 'restart'; Problem = $pending; Notify = [bool]$notify; Playbook = 'updates.check'; MessageKey = 'notify.restartpending'; Detail = $why })
            # one restart reminder is enough: the pending-updates one replaces the "not restarted for N days" one
            if ($pending) { foreach ($u in @($out | Where-Object { $_.Check -eq 'uptime' })) { $u.Problem = $false } }
        } catch { & $add 'restart' $false $null '' ('check error: ' + $_.Exception.Message) }
    }
    return $out.ToArray()
}

Export-ModuleMember -Function Invoke-SallahaChecks
