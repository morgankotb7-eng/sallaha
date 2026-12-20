# Edge/Chrome cache only: Cache, Code Cache, GPUCache folders per profile. Never cookies, history, passwords, extensions.
@{
    Id = 'browser.cache'; TitleKey = 'pb.browser.cache'; SilentSafe = $false; Reversible = $true
    Diagnose = {
        param($ctx)
        $p = $ctx.Platform
        $roots = @((Join-Path $ctx.Paths.LocalAppData 'Microsoft\Edge\User Data'), (Join-Path $ctx.Paths.LocalAppData 'Google\Chrome\User Data'))
        $items = @()
        foreach ($r in $roots) {
            foreach ($prof in @(& $p.ListChildren $r)) {
                $leaf = Split-Path -Leaf $prof
                if ($leaf -ne 'Default' -and $leaf -notmatch '^Profile \d+$') { continue }
                foreach ($sub in @('Cache','Code Cache','GPUCache')) { $c = Join-Path $prof $sub; if (& $p.PathExists $c) { $items += $c } }
            }
        }
        @{ NeedsFix = ($items.Count -gt 0); Findings = @("Browser cache folders: $($items.Count)"); Data = @{ Items = $items; Roots = $roots }; MessageKey = 'diag.browser' }
    }
    Plan = { param($ctx, $diag) @('close Edge and Chrome') + @($diag.Data.Items | ForEach-Object { "quarantine $_" }) }
    Fix = {
        param($ctx, $diag)
        if (-not (Stop-SallahaApps -Context $ctx -Names @('msedge','chrome') -GraceSeconds 8)) { return @{ Ok = $false; Undo = @(); Detail = 'browser did not close' } }
        $guard = Get-SallahaGuard -Paths $ctx.Paths -AllowedRoots $diag.Data.Roots
        $q = Move-SallahaToQuarantine -Items $diag.Data.Items -QuarantineDir (Join-Path $ctx.Paths.Quarantine $ctx.RunId) -Guard $guard
        @{ Ok = $q.Ok; Undo = $q.Moved; Detail = "moved $(@($q.Moved).Count), failed $(@($q.Failed).Count)" }
    }
    Verify = { param($ctx, $diag) @($diag.Data.Items | Where-Object { & $ctx.Platform.PathExists $_ }).Count -eq 0 }
    Rollback = { param($ctx, $undo) Restore-SallahaQuarantine -Undo $undo }
}
