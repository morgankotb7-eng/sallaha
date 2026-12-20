# Close allowlisted apps of the current user that stay "Not Responding" across 3 samples.
@{
    Id = 'apps.hung'; TitleKey = 'pb.apps.hung'; SilentSafe = $false; Reversible = $false
    Diagnose = {
        param($ctx)
        $names = @($ctx.Config.KillableProcesses)
        $counts = @{}; $info = @{}
        for ($i = 0; $i -lt 3; $i++) {
            foreach ($pr in @(& $ctx.Platform.GetProcesses $names)) {
                if (-not $pr) { continue }
                $info[$pr.Id] = $pr
                if (-not $pr.Responding) { $counts[$pr.Id] = 1 + [int]$counts[$pr.Id] }
            }
            if ($i -lt 2) { Start-Sleep -Milliseconds ([int]$ctx.SampleDelayMs) }
        }
        $hung = @(); foreach ($id in $counts.Keys) { if ($counts[$id] -ge 3) { $hung += $info[$id] } }
        $f = @(); foreach ($h in $hung) { $f += "$($h.Name) (pid $($h.Id)) not responding" }
        if ($hung.Count -eq 0) { $f += 'No hung apps found' }
        @{ NeedsFix = ($hung.Count -gt 0); Findings = $f; Data = @{ Hung = $hung }; MessageKey = 'diag.apps' }
    }
    Plan = { param($ctx, $diag) @($diag.Data.Hung | ForEach-Object { "close $($_.Name) pid $($_.Id)" }) }
    Fix = {
        param($ctx, $diag)
        $allowed = @($ctx.Config.KillableProcesses | ForEach-Object { ([string]$_).ToLowerInvariant() })
        $ok = $true
        foreach ($h in @($diag.Data.Hung)) {
            if ($allowed -notcontains ([string]$h.Name).ToLowerInvariant()) { $ok = $false; continue }
            if (-not (& $ctx.Platform.StopProcess $h.Id 5)) { $ok = $false }
        }
        @{ Ok = $ok; Undo = @(); Detail = "closed $(@($diag.Data.Hung).Count)" }
    }
    Verify = {
        param($ctx, $diag)
        $ids = @($diag.Data.Hung | ForEach-Object { $_.Id })
        @(& $ctx.Platform.GetProcesses @($diag.Data.Hung | ForEach-Object { $_.Name }) | Where-Object { $_ -and $ids -contains $_.Id }).Count -eq 0
    }
    Rollback = { param($ctx, $undo) $true }
}
