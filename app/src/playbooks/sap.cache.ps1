# SAP GUI local cache: %LOCALAPPDATA%\SAP\SAP GUI\Cache children EXCEPT Landscape and Security (keeps the systems list).
@{
    Id = 'sap.cache'; TitleKey = 'pb.sap.cache'; SilentSafe = $false; Reversible = $true
    Diagnose = {
        param($ctx)
        $root = Join-Path $ctx.Paths.LocalAppData 'SAP\SAP GUI\Cache'
        if (-not (& $ctx.Platform.PathExists $root)) { return @{ NotApplicable = $true; NeedsFix = $false; Findings = @('SAP GUI cache folder not found') } }
        $items = @(& $ctx.Platform.ListChildren $root | Where-Object { @('landscape','security') -notcontains (Split-Path -Leaf $_).ToLowerInvariant() })
        @{ NeedsFix = ($items.Count -gt 0); Findings = @("SAP GUI cache items: $($items.Count)"); Data = @{ Items = $items; Root = $root }; MessageKey = 'diag.sap' }
    }
    Plan = { param($ctx, $diag) @('close SAP Logon') + @($diag.Data.Items | ForEach-Object { "quarantine $_" }) }
    Fix = {
        param($ctx, $diag)
        if (-not (Stop-SallahaApps -Context $ctx -Names @('saplogon','sapgui') -GraceSeconds 8)) { return @{ Ok = $false; Undo = @(); Detail = 'SAP did not close' } }
        $guard = Get-SallahaGuard -Paths $ctx.Paths -AllowedRoots @($diag.Data.Root)
        $q = Move-SallahaToQuarantine -Items $diag.Data.Items -QuarantineDir (Join-Path $ctx.Paths.Quarantine $ctx.RunId) -Guard $guard
        @{ Ok = $q.Ok; Undo = $q.Moved; Detail = "moved $(@($q.Moved).Count), failed $(@($q.Failed).Count)" }
    }
    Verify = { param($ctx, $diag) @($diag.Data.Items | Where-Object { & $ctx.Platform.PathExists $_ }).Count -eq 0 }
    Rollback = { param($ctx, $undo) Restore-SallahaQuarantine -Undo $undo }
}
