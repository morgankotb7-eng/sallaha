# Read-only updates check: is a restart waiting for installed updates, how long since the last restart, is Office Click-to-Run
# installed (its own updater works without admin). The result card offers "Update Office" and "Open Windows Update".
# Sallaha never restarts the PC and never installs updates itself.
@{
    Id = 'updates.check'; TitleKey = 'pb.updates.check'; SilentSafe = $false; Reversible = $false
    Diagnose = {
        param($ctx)
        $p = $ctx.Platform; $f = @()
        $rs = @{ Pending = $false; Reasons = @() }; try { $rs = & $p.GetPendingRestart } catch { $f += 'Restart status: could not be read' }
        if ($rs.Pending) { $f += ('Restart needed to finish installing updates (' + (@($rs.Reasons) -join ', ') + ')') } else { $f += 'No restart waiting for updates' }
        try { $days = & $p.GetUptimeDays; $f += ('Last restart: {0} days ago' -f $days) } catch { }
        $o = @{ Present = $false; Client = $null; Version = ''; Managed = $false }; try { $o = & $p.GetOfficeC2R } catch { }
        if ($o.Present) { $f += ('Office (Click-to-Run) ' + $(if ($o.Version) { $o.Version } else { 'version unknown' }) + $(if ($o.Managed) { ', updates managed by IT' } else { '' })) } else { $f += 'Office Click-to-Run not found' }
        if ($rs.ContainsKey('Unknown') -and $rs.Unknown) { $f += 'Restart status: partly unreadable on this PC' }
        @{ NeedsFix = $false; EscalateOnly = $false; Findings = $f; MessageKey = 'diag.updates'
           Data = @{ RestartPending = [bool]$rs.Pending; OfficeC2R = [bool]$o.Present; OfficeManaged = [bool]$o.Managed; OfficeVersion = [string]$o.Version } }
    }
    Fix = { param($ctx, $diag) @{ Ok = $false; Detail = 'read-only playbook' } }
    Verify = { param($ctx, $diag) $false }
}
