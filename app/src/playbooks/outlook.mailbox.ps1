# Mailbox health for classic Outlook: shows the mailbox size and empties Junk + Deleted Items (Exchange keeps them as
# Recoverable Items for its retention period). No archive to local PST files (company mail stays in Exchange):
# for a large mailbox the result card offers an "Online Archive" request instead. Outlook is never started.
@{
    Id = 'outlook.mailbox'; TitleKey = 'pb.outlook.mailbox'; SilentSafe = $false; Reversible = $false
    Diagnose = {
        param($ctx)
        $s = & $ctx.Platform.OutlookMailboxStats
        if (-not $s -or -not $s.Running) { return @{ NeedsFix = $false; NotApplicable = $true; Findings = @('Classic Outlook is not running (open Outlook and try again)') } }
        if ($s.ContainsKey('Busy') -and $s.Busy) { return @{ NeedsFix = $false; EscalateOnly = $false; NotApplicable = $true; Findings = @('Outlook is busy, try again in a minute') } }
        $gb = [math]::Round([double]$s.StoreBytes / 1GB, 1)
        $junkMb = [math]::Round([double]$s.JunkBytes / 1MB, 0); $delMb = [math]::Round([double]$s.DeletedBytes / 1MB, 0)
        $f = @("Mailbox: $gb GB", "Junk: $($s.JunkCount) items ($junkMb MB)", "Deleted Items: $($s.DeletedCount) items ($delMb MB)")
        if ($s.HasArchive) { $f += 'Online Archive: available' } else { $f += 'Online Archive: not enabled' }
        $n = [int]$s.JunkCount + [int]$s.DeletedCount
        @{ NeedsFix = ($n -gt 0); Findings = $f; Data = @{ Count = $n; MB = ($junkMb + $delMb); StoreGB = $gb; HasArchive = [bool]$s.HasArchive }
           ConsentKey = 'consent.outlook.mailbox'; ConsentArgs = @($s.JunkCount, $s.DeletedCount, ($junkMb + $delMb), $gb) }
    }
    Plan = { param($ctx, $diag) @("empty Junk and Deleted Items ($($diag.Data.Count) items, $($diag.Data.MB) MB)") }
    Fix = {
        param($ctx, $diag)
        $r = & $ctx.Platform.OutlookEmptyJunkDeleted 5000
        if (-not $r.Ok) { return @{ Ok = $false; Undo = @(); Detail = "Outlook: $($r.Error)" } }
        $ctx.LastCount = [int]$r.Deleted
        @{ Ok = $true; Undo = @(); Detail = "deleted $($r.Deleted) items from Junk and Deleted Items" }
    }
    Verify = { param($ctx, $diag) ([int]$ctx.LastCount -gt 0) }
    Rollback = { param($ctx, $undo) $true }
}
