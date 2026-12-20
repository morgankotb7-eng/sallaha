# Helper for Live-Extras.ps1: sends a 2-page document to a local virtual printer and keeps it in the queue
# (page 2 waits while spooling). Prints to a temp file, so no "Save as" dialog and no paper.
param([Parameter(Mandatory)][string]$Printer, [int]$HoldSeconds = 120)
Add-Type -AssemblyName System.Drawing
$d = New-Object System.Drawing.Printing.PrintDocument
$d.PrinterSettings.PrinterName = $Printer
$d.PrinterSettings.PrintToFile = $true
$d.PrinterSettings.PrintFileName = (Join-Path $env:TEMP 'sallaha-printtest.out')
$d.DocumentName = 'Sallaha print-queue test'
$d.PrintController = New-Object System.Drawing.Printing.StandardPrintController
$global:SallahaPage = 0
$global:SallahaHold = $HoldSeconds
$d.add_PrintPage({
    param($s, $e)
    $e.Graphics.DrawString('Sallaha print-queue test', (New-Object System.Drawing.Font('Arial', 12)), [System.Drawing.Brushes]::Black, 50, 50)
    $global:SallahaPage++
    if ($global:SallahaPage -lt 2) { $e.HasMorePages = $true } else { Start-Sleep -Seconds $global:SallahaHold; $e.HasMorePages = $false }
})
try { $d.Print() } catch { }
Remove-Item (Join-Path $env:TEMP 'sallaha-printtest.out') -ErrorAction SilentlyContinue
