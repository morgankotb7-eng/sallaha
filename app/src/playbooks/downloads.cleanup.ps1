# Removes OLD, RE-DOWNLOADABLE files from the top level of the user's Downloads folder: installers and unfinished
# downloads only (.exe .msi .msix .iso .crdownload .part .tmp). Never archives (.zip may be the only copy of a
# document), never documents, never sub-folders. Permanent delete (like temp files) after the user saw the list.
@{
    Id = 'downloads.cleanup'; TitleKey = 'pb.downloads.cleanup'; SilentSafe = $false; Reversible = $false
    Diagnose = {
        param($ctx)
        $root = [string]$ctx.Paths.Downloads
        if (-not $root -or -not (& $ctx.Platform.PathExists $root)) { return @{ NeedsFix = $false; NotApplicable = $true; Findings = @('Downloads folder not found') } }
        foreach ($od in @($env:OneDrive, $env:OneDriveCommercial)) {
            if (-not $od) { continue }
            $o = $od.TrimEnd('\', '/'); $r0 = $root.TrimEnd('\', '/')
            if (($r0 -ieq $o -or $r0.StartsWith($o + '\', [StringComparison]::OrdinalIgnoreCase) -or $r0.StartsWith($o + '/', [StringComparison]::OrdinalIgnoreCase))) {
                return @{ NeedsFix = $false; NotApplicable = $true; Findings = @('Downloads is inside OneDrive: not cleaned') }
            }
        }
        $guard = Get-SallahaGuard -Paths $ctx.Paths -AllowedRoots @($root) -AllowForbidden @($root)
        $cut = (Get-Date).AddDays(-[int]$ctx.Config.DownloadsMinAgeDays)
        $cand = New-Object System.Collections.ArrayList; $bytes = [long]0
        $files = @(& $ctx.Platform.ListTopFiles $root | Where-Object { $_ } | Sort-Object -Property @{ Expression = { [long]$_.Length }; Descending = $true })
        foreach ($f in $files) {
            if ((Get-SallahaDownloadsExtensions) -notcontains [string]$f.Extension) { continue }
            if ($f.LastWrite -ge $cut) { continue }
            if ($cand.Count -ge 500 -or ($bytes + [long]$f.Length) -gt 20GB) { break }
            $g = Test-SallahaSafePath -Path $f.Path -AllowedRoots $guard.AllowedRoots -ForbiddenRoots $guard.ForbiddenRoots -RequireDriveLetter:([bool]$guard.RequireDriveLetter)
            if (-not $g.Ok) { continue }
            [void]$cand.Add(@{ Path = $f.Path; Name = $f.Name; Length = [long]$f.Length }); $bytes += [long]$f.Length
        }
        $mb = [math]::Round($bytes / 1MB, 0)
        $list = @($cand | Select-Object -First 10 | ForEach-Object { '{0}  ({1} MB)' -f $_.Name, [math]::Round($_.Length / 1MB, 1) })
        if ($cand.Count -gt 10) { $list += ('+ {0} more' -f ($cand.Count - 10)) }
        @{ NeedsFix = ($cand.Count -gt 0); Findings = @("Old installers in Downloads: $($cand.Count) ($mb MB)")
           Data = @{ Files = @($cand); MB = $mb; Root = $root }
           ConsentKey = 'consent.downloads.cleanup'; ConsentArgs = @($cand.Count, $mb, [int]$ctx.Config.DownloadsMinAgeDays); ConsentList = $list }
    }
    Plan = { param($ctx, $diag) @("delete $(@($diag.Data.Files).Count) old installers from Downloads ($($diag.Data.MB) MB)") }
    Fix = {
        param($ctx, $diag)
        $guard = Get-SallahaGuard -Paths $ctx.Paths -AllowedRoots @($diag.Data.Root) -AllowForbidden @($diag.Data.Root)
        $n = 0; $skip = 0; $freed = [long]0
        foreach ($f in @($diag.Data.Files)) {
            $g = Test-SallahaSafePath -Path $f.Path -AllowedRoots $guard.AllowedRoots -ForbiddenRoots $guard.ForbiddenRoots -RequireDriveLetter:([bool]$guard.RequireDriveLetter)
            if ($g.Ok -and (Get-SallahaDownloadsExtensions) -contains ([IO.Path]::GetExtension($f.Path).ToLowerInvariant()) -and (& $ctx.Platform.TryDeleteFile $f.Path)) { $n++; $freed += [long]$f.Length } else { $skip++ }
        }
        $ctx.LastCount = $n
        @{ Ok = $true; Undo = @(); Detail = ("deleted $n ({0} MB), skipped $skip (in use or protected)" -f [math]::Round($freed / 1MB, 0)) }
    }
    Verify = { param($ctx, $diag) ([int]$ctx.LastCount -gt 0) -or (@($diag.Data.Files).Count -eq 0) }
    Rollback = { param($ctx, $undo) $true }
}
