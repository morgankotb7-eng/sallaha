# Re-map the user's own persistent network drives (HKCU\Network) that show disconnected. One try, 24 h backoff per drive.
@{
    Id = 'drives.reconnect'; TitleKey = 'pb.drives.reconnect'; SilentSafe = $true; Reversible = $false
    Diagnose = {
        param($ctx)
        $drives = @(& $ctx.Platform.GetMappedDrives)
        $todo = @(); $f = @()
        foreach ($d in $drives) {
            if (-not $d -or $d.Connected) { continue }
            $bo = $null
            if ($ctx.State -and $ctx.State.DriveBackoff.ContainsKey($d.Letter)) { $bo = (ConvertTo-SallahaDate $ctx.State.DriveBackoff[$d.Letter]) }
            if ($bo -and ((Get-Date) - $bo).TotalHours -lt 24 -and -not $ctx.Interactive) { $f += "$($d.Letter) disconnected (backoff)"; continue }
            $todo += $d; $f += "$($d.Letter) -> $($d.Remote) disconnected"
        }
        if ($drives.Count -eq 0) { $f += 'No mapped drives' }
        @{ NeedsFix = ($todo.Count -gt 0); Findings = $f; Data = @{ Todo = $todo }; MessageKey = 'diag.drives' }
    }
    Plan = { param($ctx, $diag) @($diag.Data.Todo | ForEach-Object { "net use $($_.Letter) $($_.Remote)" }) }
    Fix = {
        param($ctx, $diag)
        $ok = $true
        foreach ($d in @($diag.Data.Todo)) {
            if (-not (& $ctx.Platform.ReconnectDrive $d.Letter $d.Remote)) {
                $ok = $false
                if ($ctx.State) { $ctx.State.DriveBackoff[$d.Letter] = (Get-Date).ToString('o') }
            }
        }
        @{ Ok = $ok; Undo = @(); Detail = "drives=$(@($diag.Data.Todo).Count)" }
    }
    Verify = {
        param($ctx, $diag)
        $now = @(& $ctx.Platform.GetMappedDrives)
        foreach ($d in @($diag.Data.Todo)) { if (@($now | Where-Object { $_ -and $_.Letter -eq $d.Letter -and $_.Connected }).Count -eq 0) { return $false } }
        $true
    }
    Rollback = { param($ctx, $undo) $true }
}
