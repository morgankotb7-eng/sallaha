# OneDrive reset (OneDrive.exe /reset). NOT reversible; full resync can take hours. Off by default in config.
@{
    Id = 'onedrive.reset'; TitleKey = 'pb.onedrive.reset'; SilentSafe = $false; Reversible = $false
    Diagnose = {
        param($ctx)
        $info = & $ctx.Platform.OneDriveInfo
        if (-not $info.Exe) { return @{ NotApplicable = $true; NeedsFix = $false; Findings = @('OneDrive.exe not found') } }
        if (-not $info.Configured) { return @{ NotApplicable = $true; NeedsFix = $false; Findings = @('OneDrive is not signed in on this PC') } }
        $procs = @(& $ctx.Platform.GetProcesses @('OneDrive'))
        $f = @()
        if ($procs.Count -eq 0) { $f += 'OneDrive is not running' } elseif (@($procs | Where-Object { -not $_.Responding }).Count -gt 0) { $f += 'OneDrive is not responding' } else { $f += 'OneDrive is running' }
        @{ NeedsFix = $true; Findings = $f; Data = @{ Exe = $info.Exe; Running = ($procs.Count -gt 0) }; MessageKey = 'diag.onedrive' }
    }
    Plan = { param($ctx, $diag) @("run `"$($diag.Data.Exe)`" /reset", 'wait for OneDrive to restart') }
    Fix = {
        param($ctx, $diag)
        @{ Ok = [bool](& $ctx.Platform.Start $diag.Data.Exe '/reset'); Detail = 'reset issued' }
    }
    Verify = {
        param($ctx, $diag)
        $deadline = (Get-Date).AddSeconds([int]$ctx.LongVerifyTimeoutSec)
        $kicked = $false
        do {
            if (@(& $ctx.Platform.GetProcesses @('OneDrive')).Count -gt 0) { return $true }
            # OneDrive sometimes does not restart by itself after /reset
            if (-not $kicked -and ((Get-Date).AddSeconds([int]$ctx.LongVerifyTimeoutSec / 2) -gt $deadline)) { [void](& $ctx.Platform.Start $diag.Data.Exe ''); $kicked = $true }
            Start-Sleep -Milliseconds ([int]$ctx.PollMs)
        } while ((Get-Date) -lt $deadline)
        return $false
    }
    Rollback = { param($ctx, $undo) $true }
}
