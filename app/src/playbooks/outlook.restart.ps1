# Restart a hung/closed Outlook - classic (OUTLOOK.EXE) or New Outlook (olk.exe, MSIX).
# Classic: second attempt within an hour opens Safe Mode (outlook.exe /safe). New Outlook has no safe mode.
@{
    Id = 'outlook.restart'; TitleKey = 'pb.outlook.restart'; SilentSafe = $false; Reversible = $false
    Diagnose = {
        param($ctx)
        $classic = @(& $ctx.Platform.GetProcesses @('OUTLOOK'))
        $newOl = @(& $ctx.Platform.GetProcesses @('olk'))
        $kind = 'classic'; $procs = $classic
        if ($classic.Count -eq 0 -and $newOl.Count -gt 0) { $kind = 'new'; $procs = $newOl }
        $f = @()
        if ($procs.Count -eq 0) { $f += 'Outlook is not running' }
        elseif (@($procs | Where-Object { $_ -and -not $_.Responding }).Count -gt 0) { $f += "Outlook ($kind) is not responding" }
        else { $f += "Outlook ($kind) is running and responding" }
        $safe = $false
        if ($kind -eq 'classic' -and $ctx.State -and $ctx.State.ContainsKey('OutlookRestartAt') -and $ctx.State.OutlookRestartAt) {
            $t = (ConvertTo-SallahaDate $ctx.State.OutlookRestartAt)
            if (((Get-Date) - $t).TotalMinutes -lt 60) { $safe = $true; $f += 'Restarted recently: will use Safe Mode' }
        }
        @{ NeedsFix = $true; Findings = $f; Data = @{ SafeMode = $safe; Running = ($procs.Count -gt 0); Kind = $kind }; MessageKey = 'diag.outlook' }
    }
    Plan = {
        param($ctx, $diag)
        if ($diag.Data.Kind -eq 'new') { @('close New Outlook (olk)', 'start New Outlook') }
        elseif ($diag.Data.SafeMode) { @('close Outlook', 'start outlook.exe /safe') } else { @('close Outlook', 'start outlook.exe') }
    }
    Fix = {
        param($ctx, $diag)
        if ($diag.Data.Kind -eq 'new') {
            if (-not (Stop-SallahaApps -Context $ctx -Names @('olk') -GraceSeconds 10 -WaitSeconds 30)) { return @{ Ok = $false; Detail = 'New Outlook did not close' } }
            return @{ Ok = [bool](& $ctx.Platform.Start 'explorer.exe' 'shell:AppsFolder\Microsoft.OutlookForWindows_8wekyb3d8bbwe!Microsoft.OutlookforWindows'); Detail = 'new outlook restarted' }
        }
        if (-not (Stop-SallahaApps -Context $ctx -Names @('OUTLOOK') -GraceSeconds 10 -WaitSeconds 30)) { return @{ Ok = $false; Detail = 'Outlook did not close' } }
        $args2 = ''; if ($diag.Data.SafeMode) { $args2 = '/safe' }
        if ($ctx.State) { $ctx.State.OutlookRestartAt = (Get-Date).ToString('o') }
        @{ Ok = [bool](& $ctx.Platform.Start 'outlook.exe' $args2); Detail = "safe=$($diag.Data.SafeMode)" }
    }
    Verify = {
        param($ctx, $diag)
        $name = 'OUTLOOK'; if ($diag.Data.Kind -eq 'new') { $name = 'olk' }
        $deadline = (Get-Date).AddSeconds([int]$ctx.VerifyTimeoutSec)
        do {
            $p = @(& $ctx.Platform.GetProcesses @($name))
            if ($p.Count -gt 0 -and @($p | Where-Object { $_.Responding }).Count -gt 0) { return $true }
            Start-Sleep -Milliseconds ([int]$ctx.PollMs)
        } while ((Get-Date) -lt $deadline)
        return $false
    }
    Rollback = { param($ctx, $undo) $true }   # nothing to undo; escalation follows
}
