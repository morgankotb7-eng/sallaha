# Delete the user's own %LOCALAPPDATA%\Temp files older than TempMinAgeDays. Files only, never links,
# never document types, skip files in use. The only true delete in Sallaha (zero-value data).
@{
    Id = 'temp.cleanup'; TitleKey = 'pb.temp.cleanup'; SilentSafe = $true; Reversible = $false
    Diagnose = {
        param($ctx)
        $root = Join-Path $ctx.Paths.LocalAppData 'Temp'
        $cut = (Get-Date).AddDays(-[int]$ctx.Config.TempMinAgeDays)
        $guard = Get-SallahaGuard -Paths $ctx.Paths -AllowedRoots @($root)
        $cand = New-Object System.Collections.ArrayList; $bytes = [long]0
        foreach ($f in @(& $ctx.Platform.GetTempFiles $root)) {
            if (-not $f) { continue }
            if ($f.Newest -ge $cut) { continue }
            if ($cand.Count -ge 5000 -or $bytes -ge 2GB) { break }
            $g = Test-SallahaSafePath -Path $f.Path -AllowedRoots $guard.AllowedRoots -ForbiddenRoots $guard.ForbiddenRoots -RequireDriveLetter:([bool]$guard.RequireDriveLetter) -Strict
            if (-not $g.Ok) { continue }
            [void]$cand.Add($f.Path); $bytes += [long]$f.Length
        }
        $mb = [math]::Round($bytes / 1MB, 1)
        $need = ($cand.Count -gt 0 -and ($mb -ge 50 -or $ctx.Interactive))
        @{ NeedsFix = $need; Findings = @("Old temp files: $($cand.Count) ($mb MB)"); Data = @{ Files = @($cand); MB = $mb; Root = $root }; MessageKey = 'diag.temp' }
    }
    Plan = { param($ctx, $diag) @("delete $(@($diag.Data.Files).Count) old temp files ($($diag.Data.MB) MB)") }
    Fix = {
        param($ctx, $diag)
        $guard = Get-SallahaGuard -Paths $ctx.Paths -AllowedRoots @($diag.Data.Root)
        $n = 0; $skip = 0
        foreach ($f in @($diag.Data.Files)) {
            $g = Test-SallahaSafePath -Path $f -AllowedRoots $guard.AllowedRoots -ForbiddenRoots $guard.ForbiddenRoots -RequireDriveLetter:([bool]$guard.RequireDriveLetter) -Strict
            if ($g.Ok -and (& $ctx.Platform.TryDeleteFile $f)) { $n++ } else { $skip++ }
        }
        $ctx.LastCount = $n
        @{ Ok = $true; Undo = @(); Detail = "deleted $n, skipped $skip (in use or protected)" }
    }
    Verify = { param($ctx, $diag) ([int]$ctx.LastCount -gt 0) -or (@($diag.Data.Files).Count -eq 0) }
    Rollback = { param($ctx, $undo) $true }
}
