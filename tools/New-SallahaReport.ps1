<#
  Builds the IT manager report from the statistics share, without the Sallaha window (e.g. as a weekly scheduled task).
  Usage: powershell -NoProfile -ExecutionPolicy Bypass -File tools\New-SallahaReport.ps1 -StatsPath \\server\share\sallaha-stats [-Period weekly|monthly] [-MinutesPerFix 20] [-Out <folder>]
  weekly  = the last 7 days, HTML.   monthly = the previous calendar month, HTML + PDF (Edge print-to-PDF, no extra software).
  Every number is counted from the records; only MinutesPerFix (IT's estimate of one avoided ticket) is an input, and the report shows it.
#>
param([Parameter(Mandatory)][string]$StatsPath, [ValidateSet('weekly', 'monthly')][string]$Period = 'weekly', [int]$MinutesPerFix = 20, [int]$OutageHosts = 5, [string]$Out = '')
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
Import-Module (Join-Path $root 'app\src\Sallaha.Core.psm1') -Force -DisableNameChecking
Import-Module (Join-Path $root 'app\src\Sallaha.Ops.psm1') -Force -DisableNameChecking
if (-not $Out) { $Out = Join-Path ([Environment]::GetFolderPath('MyDocuments')) 'Sallaha Reports' }
if (-not (Test-Path -LiteralPath $Out)) { [void](New-Item -ItemType Directory -Path $Out -Force) }
$today = (Get-Date).Date
if ($Period -eq 'monthly') { $to = $today.AddDays(1 - $today.Day); $from = $to.AddMonths(-1); $title = 'Sallaha monthly report - ' + $from.ToString('MMMM yyyy', [Globalization.CultureInfo]::InvariantCulture) }
else { $to = $today.AddDays(1); $from = $to.AddDays(-7); $title = 'Sallaha weekly report' }
$files = @(Get-ChildItem -LiteralPath $StatsPath -Filter '*.jsonl' -File | ForEach-Object { $_.FullName })
$recs = Import-SallahaStatRecords -Files $files -From $from -To $to
$known = @(Get-ChildItem -LiteralPath (Join-Path $root 'app\src\playbooks') -Filter '*.ps1' | ForEach-Object { $_.BaseName })
$sum = Get-SallahaStatsSummary -Records $recs -MinutesPerFix @{ default = $MinutesPerFix } -OutageHosts $OutageHosts -PlaybookTopics $known
$ver = [string](Read-SallahaJson -Path (Join-Path $root 'app\version.json')).version
$base = Join-Path $Out ('Sallaha-' + $Period + '-' + $from.ToString('yyyy-MM-dd') + '_' + $to.AddDays(-1).ToString('yyyy-MM-dd'))
Write-SallahaTextFile -Path ($base + '.html') -Text (ConvertTo-SallahaReportHtml -Summary $sum -Title $title -From $from -To $to -Version $ver)
"HTML: $base.html  ($($sum.Records) records, $($sum.Hosts) PCs, $($sum.Fixed) fixes, $($sum.HoursReturned) IT hours returned at $MinutesPerFix min each)"
if ($Period -eq 'monthly') {
    $edge = @(@("${env:ProgramFiles(x86)}\Microsoft\Edge\Application\msedge.exe", "$env:ProgramFiles\Microsoft\Edge\Application\msedge.exe") | Where-Object { Test-Path -LiteralPath $_ }) | Select-Object -First 1
    if (-not $edge) { 'PDF skipped: Microsoft Edge not found (open the HTML and print to PDF).'; exit 0 }
    $p = Start-Process -FilePath $edge -ArgumentList @('--headless', '--disable-gpu', '--no-pdf-header-footer', ('--print-to-pdf="' + $base + '.pdf"'), ([System.Uri]($base + '.html')).AbsoluteUri) -PassThru -WindowStyle Hidden
    if (-not $p.WaitForExit(60000)) { try { $p.Kill() } catch { } }
    if (Test-Path -LiteralPath ($base + '.pdf')) { "PDF:  $base.pdf" } else { 'PDF was not created (Edge policy?). Open the HTML and print to PDF.' }
}
