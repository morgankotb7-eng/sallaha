# Outlook / Teams keep asking for the password (very often right after a password change).
# Removes the user's SAVED Office and Teams sign-ins from Windows Credential Manager (cmdkey, no admin), so the apps ask
# once and save the new password. Mail, files and settings are not touched. Not reversible (an old saved password is
# useless anyway), so it always asks first and never runs silently.
@{
    Id = 'credentials.office'; TitleKey = 'pb.credentials.office'; SilentSafe = $false; Reversible = $false
    Diagnose = {
        param($ctx)
        $rx = '(?i)(MicrosoftOffice1[56]_Data|msteams|Microsoft_Teams|MSTeams_|teams\.microsoft)'
        $all = @(& $ctx.Platform.ListCredentials)
        $targets = @($all | Where-Object { [string]$_ -match $rx })
        $findings = @("saved Office/Teams sign-ins: $($targets.Count)")
        $names = @($targets | ForEach-Object { ([string]$_ -replace '^(LegacyGeneric|Domain|Generic):target=', '') })
        @{ NeedsFix = ($targets.Count -gt 0); Findings = $findings; Data = @{ Targets = $targets }
           ConsentKey = 'consent.credentials.office'; ConsentArgs = @($targets.Count); ConsentList = $names; MessageKey = 'diag.credentials' }
    }
    Plan = { param($ctx, $diag) @('close Outlook and Teams') + @($diag.Data.Targets | ForEach-Object { "remove saved sign-in: $_" }) + @('start Outlook') }
    Fix = {
        param($ctx, $diag)
        $wasOutlook = (@(& $ctx.Platform.GetProcesses @('OUTLOOK')).Count -gt 0)
        if (-not (Stop-SallahaApps -Context $ctx -Names @('OUTLOOK','ms-teams','Teams') -GraceSeconds 10)) { return @{ Ok = $false; Undo = @(); Detail = 'Outlook or Teams did not close' } }
        $ok = 0; $bad = 0
        foreach ($t in @($diag.Data.Targets)) { if (& $ctx.Platform.DeleteCredential ([string]$t)) { $ok++ } else { $bad++ } }
        if ($wasOutlook) { [void](& $ctx.Platform.Start 'outlook.exe' '') }
        @{ Ok = ($bad -eq 0); Undo = @(); Detail = "removed $ok, failed $bad" }
    }
    Verify = {
        param($ctx, $diag)
        $left = @(& $ctx.Platform.ListCredentials | Where-Object { @($diag.Data.Targets) -contains $_ })
        return ($left.Count -eq 0)
    }
}
