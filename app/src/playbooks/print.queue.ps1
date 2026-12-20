# Clears ONLY the current user's own stuck jobs on the default printer, and restores the last known-good default printer.
@{
    Id = 'print.queue'; TitleKey = 'pb.print.queue'; SilentSafe = $false; Reversible = $true
    Diagnose = {
        param($ctx)
        $p = $ctx.Platform
        $printers = @(& $p.GetPrinters)
        $def = @($printers | Where-Object { $_ -and $_.Default }) | Select-Object -First 1
        $f = @(); $stuck = @(); $restoreTo = ''
        $last = ''; if ($ctx.State) { $last = [string]$ctx.State.LastDefaultPrinter }
        if (-not $def) {
            $f += 'No default printer'
            if ($last -and @($printers | Where-Object { $_.Name -eq $last }).Count -gt 0) { $restoreTo = $last; $f += "Last known default available: $last" }
        } else {
            if ($def.WorkOffline) { $f += "Default printer is offline: $($def.Name)" }
            $cut = (Get-Date).AddMinutes(-10)
            foreach ($j in @(& $p.GetMyPrintJobs $def.Name)) {
                if (-not $j) { continue }
                if ($j.Status -match 'Error|Paused|Blocked|Offline' -or ($j.Submitted -and $j.Submitted -lt $cut)) { $stuck += $j }
            }
            $f += "My stuck jobs: $($stuck.Count)"
        }
        $defName = ''; if ($def) { $defName = $def.Name }
        $esc = ($def -and $def.WorkOffline -and $stuck.Count -eq 0)
        @{ NeedsFix = ($stuck.Count -gt 0 -or $restoreTo -ne ''); EscalateOnly = [bool]$esc; Findings = $f
           Data = @{ Default = $defName; Stuck = $stuck; RestoreTo = $restoreTo }; MessageKey = 'diag.printer' }
    }
    Plan = { param($ctx, $diag) @($diag.Data.Stuck | ForEach-Object { "cancel my job $($_.Id)" }) + @(if ($diag.Data.RestoreTo) { "set default printer $($diag.Data.RestoreTo)" }) }
    Fix = {
        param($ctx, $diag)
        $ok = $true; $undo = @()
        foreach ($j in @($diag.Data.Stuck)) { if (-not (& $ctx.Platform.RemoveMyPrintJob $diag.Data.Default $j.Id)) { $ok = $false } }
        if ($diag.Data.RestoreTo) {
            if (& $ctx.Platform.SetDefaultPrinter $diag.Data.RestoreTo) { $undo += @{ Kind = 'printer'; Previous = $diag.Data.Default } } else { $ok = $false }
        }
        @{ Ok = $ok; Undo = $undo; Detail = "jobs=$(@($diag.Data.Stuck).Count) restore='$($diag.Data.RestoreTo)'" }
    }
    Verify = {
        param($ctx, $diag)
        $printers = @(& $ctx.Platform.GetPrinters)
        $def = @($printers | Where-Object { $_ -and $_.Default }) | Select-Object -First 1
        if (-not $def) { return $false }
        $ids = @($diag.Data.Stuck | ForEach-Object { $_.Id })
        return (@(& $ctx.Platform.GetMyPrintJobs $def.Name | Where-Object { $_ -and $ids -contains $_.Id }).Count -eq 0)
    }
    Rollback = {
        param($ctx, $undo)
        $ok = $true
        foreach ($u in @($undo)) { if ($u.Kind -eq 'printer' -and $u.Previous) { if (-not (& $ctx.Platform.SetDefaultPrinter $u.Previous)) { $ok = $false } } }
        $ok   # cancelled jobs cannot be restored: the user re-prints
    }
}
