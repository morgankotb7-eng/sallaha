# Teams cache reset (classic + new Teams). Caches are MOVED to quarantine (rollback = move back).
@{
    Id = 'teams.cache'; TitleKey = 'pb.teams.cache'; SilentSafe = $false; Reversible = $true
    Diagnose = {
        param($ctx)
        $p = $ctx.Platform; $findings = @(); $items = @()
        $classicSub = @('Cache','blob_storage','databases','GPUCache','IndexedDB','Local Storage','tmp','Code Cache')
        $roots = @( (Join-Path $ctx.Paths.AppData 'Microsoft\Teams'),
                    (Join-Path $ctx.Paths.LocalAppData 'Packages\MSTeams_8wekyb3d8bbwe\LocalCache\Microsoft\MSTeams') )
        foreach ($s in $classicSub) { $c = Join-Path $roots[0] $s; if (& $p.PathExists $c) { $items += $c } }
        $newItems = @(& $p.ListChildren $roots[1])
        $items += $newItems
        $procs = @(& $p.GetProcesses @('ms-teams','Teams'))
        $hung = @($procs | Where-Object { $_ -and -not $_.Responding })
        if ($procs.Count -eq 0) { $findings += 'Teams is not running' }
        if ($hung.Count -gt 0) { $findings += "Teams not responding (pid $(@($hung | ForEach-Object { $_.Id }) -join ','))" }
        $findings += "Cache items found: $($items.Count)"
        $kind = 'classic'; if ($newItems.Count -gt 0) { $kind = 'new' }
        @{ NeedsFix = ($items.Count -gt 0); Findings = $findings; Data = @{ Items = $items; Roots = $roots; Kind = $kind }; MessageKey = 'diag.teams' }
    }
    Plan = { param($ctx, $diag) @('close Teams') + @($diag.Data.Items | ForEach-Object { "quarantine $_" }) + @('start Teams') }
    Fix = {
        param($ctx, $diag)
        if (-not (Stop-SallahaApps -Context $ctx -Names @('ms-teams','Teams') -GraceSeconds 8)) { return @{ Ok = $false; Undo = @(); Detail = 'Teams did not close' } }
        $guard = Get-SallahaGuard -Paths $ctx.Paths -AllowedRoots $diag.Data.Roots
        $q = Move-SallahaToQuarantine -Items $diag.Data.Items -QuarantineDir (Join-Path $ctx.Paths.Quarantine $ctx.RunId) -Guard $guard
        $detail = "moved $(@($q.Moved).Count), failed $(@($q.Failed).Count)"
        if ($q.Ok) {
            if ($diag.Data.Kind -eq 'new') { [void](& $ctx.Platform.Start 'explorer.exe' 'shell:AppsFolder\MSTeams_8wekyb3d8bbwe!MSTeams') }
            else { [void](& $ctx.Platform.Start (Join-Path $ctx.Paths.LocalAppData 'Microsoft\Teams\Update.exe') '--processStart "Teams.exe"') }
        }
        @{ Ok = $q.Ok; Undo = $q.Moved; Detail = $detail }
    }
    Verify = {
        param($ctx, $diag)
        $deadline = (Get-Date).AddSeconds([int]$ctx.VerifyTimeoutSec)
        do { if (@(& $ctx.Platform.GetProcesses @('ms-teams','Teams')).Count -gt 0) { return $true }; Start-Sleep -Milliseconds ([int]$ctx.PollMs) } while ((Get-Date) -lt $deadline)
        return $false
    }
    Rollback = {
        param($ctx, $undo)
        [void](Stop-SallahaApps -Context $ctx -Names @('ms-teams','Teams') -GraceSeconds 5)
        Restore-SallahaQuarantine -Undo $undo
    }
}
