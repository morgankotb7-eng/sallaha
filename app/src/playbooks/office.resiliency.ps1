# Word / Excel / PowerPoint / Outlook: an add-in disappeared, or the app keeps offering "safe mode" after a crash.
# Office keeps a per-user crash memory under HKCU\Software\Microsoft\Office\16.0\<App>\Resiliency (DisabledItems,
# StartupItems). Each key is exported to a .reg file in quarantine first, then removed; undo imports it back.
@{
    Id = 'office.resiliency'; TitleKey = 'pb.office.resiliency'; SilentSafe = $false; Reversible = $true
    Diagnose = {
        param($ctx)
        $p = $ctx.Platform; $items = @(); $findings = @()
        foreach ($app in @('Word','Excel','PowerPoint','Outlook')) {
            $k = "HKCU:\Software\Microsoft\Office\16.0\$app\Resiliency"
            if (-not (& $p.RegKeyExists $k)) { continue }
            $n = 0; foreach ($sub in @('DisabledItems','StartupItems','CrashingAddinList')) { $n += [int](& $p.CountRegValues "$k\$sub") }
            if ($n -gt 0) { $items += @{ App = $app; Key = $k; Count = $n }; $findings += "$app has $n remembered crash/disabled entries" }
        }
        if ($items.Count -eq 0) { $findings += 'no disabled add-ins or crash records' }
        @{ NeedsFix = ($items.Count -gt 0); Findings = $findings; Data = @{ Items = $items }
           ConsentKey = 'consent.office.resiliency'; ConsentArgs = @((@($items | ForEach-Object { $_.App }) -join ', ')); MessageKey = 'diag.officeres' }
    }
    Plan = { param($ctx, $diag) @('close ' + (@($diag.Data.Items | ForEach-Object { $_.App }) -join ', ')) + @($diag.Data.Items | ForEach-Object { "back up and clear $($_.Key)" }) }
    Fix = {
        param($ctx, $diag)
        $procMap = @{ Word = 'WINWORD'; Excel = 'EXCEL'; PowerPoint = 'POWERPNT'; Outlook = 'OUTLOOK' }
        $names = @($diag.Data.Items | ForEach-Object { $procMap[$_.App] })
        $closed = $false; try { $closed = [bool](Stop-SallahaApps -Context $ctx -Names $names -GraceSeconds 10) } catch { return @{ Ok = $false; Undo = @(); Detail = 'not allowed to close Office: ' + $_.Exception.Message } }
        if (-not $closed) { return @{ Ok = $false; Undo = @(); Detail = 'Office did not close' } }
        $q = Join-Path $ctx.Paths.Quarantine $ctx.RunId
        if (-not (Test-Path -LiteralPath $q)) { [void](New-Item -ItemType Directory -Path $q -Force) }
        $undo = @()
        foreach ($i in @($diag.Data.Items)) {
            $file = Join-Path $q ("office-resiliency-$($i.App).reg")
            if (-not (& $ctx.Platform.ExportRegKey $i.Key $file)) { return @{ Ok = $false; Undo = $undo; Detail = "backup of $($i.App) failed" } }
            if (-not (& $ctx.Platform.RemoveRegKey $i.Key)) { return @{ Ok = $false; Undo = $undo + @(@{ RegFile = $file; Key = $i.Key }); Detail = "clear of $($i.App) failed" } }
            $undo += @{ RegFile = $file; Key = $i.Key }
        }
        @{ Ok = $true; Undo = $undo; Detail = "cleared $($undo.Count)" }
    }
    Verify = { param($ctx, $diag) foreach ($i in @($diag.Data.Items)) { if (& $ctx.Platform.RegKeyExists $i.Key) { return $false } }; return $true }
    Rollback = {
        param($ctx, $undo)
        $ok = $true
        foreach ($u in @($undo)) { if ($u -and $u.RegFile -and (Test-Path -LiteralPath $u.RegFile)) { if (-not (& $ctx.Platform.ImportRegFile $u.RegFile)) { $ok = $false } } }
        return $ok
    }
}
