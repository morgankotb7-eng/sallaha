<# Summarizes the central stats share (StatsSharePath): one <PC>.jsonl per PC. Read-only.
   Usage: powershell -NoProfile -ExecutionPolicy Bypass -File tools\Summarize-Stats.ps1 -Path \\server\share\sallaha-stats [-Days 30]
   Shows: fixes by playbook and result, failed fixes, tickets opened by topic, busiest PCs. No user text is ever stored in these files. #>
param([Parameter(Mandatory)][string]$Path, [int]$Days = 30)
$cut = (Get-Date).AddDays(-$Days)
$rows = @()
foreach ($f in @(Get-ChildItem -LiteralPath $Path -Filter '*.jsonl' -ErrorAction Stop)) {
    foreach ($line in @([System.IO.File]::ReadAllLines($f.FullName))) {
        if (-not $line.Trim()) { continue }
        try { $r = $line | ConvertFrom-Json } catch { continue }
        $t = $null; try { $t = [datetime]::Parse([string]$r.ts, [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::RoundtripKind) } catch { continue }
        if ($t -lt $cut) { continue }
        $k = [string]$r.kind; if (-not $k) { $k = 'fix' }   # records from 3.2.0 and older have no kind
        $rows += [pscustomobject]@{ Time = $t; Kind = $k; Host = [string]$r.host; Site = [string]$r.site; Name = [string]$r.playbook; State = [string]$r.state }
    }
}
"Last $Days days, $($rows.Count) records from $(@($rows | Select-Object -ExpandProperty Host -Unique).Count) PCs"
"`n-- Fixes (auto and user-started) by playbook and result --"
$rows | Where-Object { $_.Kind -eq 'fix' } | Group-Object Name, State | Sort-Object Count -Descending | ForEach-Object { '{0,5}  {1}' -f $_.Count, $_.Name }
"`n-- Fixes that did not work (IT should look at these) --"
$rows | Where-Object { $_.Kind -eq 'fix-failed' } | Group-Object Name, State | Sort-Object Count -Descending | ForEach-Object { '{0,5}  {1}' -f $_.Count, $_.Name }
"`n-- Tickets opened through Sallaha (portal opened; the user still has to press Submit) --"
$rows | Where-Object { $_.Kind -eq 'ticket' } | Group-Object Name | Sort-Object Count -Descending | ForEach-Object { '{0,5}  {1}' -f $_.Count, $_.Name }
"`n-- Busiest PCs --"
$rows | Group-Object Host | Sort-Object Count -Descending | Select-Object -First 10 | ForEach-Object { '{0,5}  {1}' -f $_.Count, $_.Name }
