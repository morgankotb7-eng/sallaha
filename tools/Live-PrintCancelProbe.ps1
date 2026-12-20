# Finds which way a STANDARD user can cancel his OWN print job on this PC.
# For each method: queue a held test job on a local virtual printer (no paper), try to cancel it, check it is gone.
# Results: <kit>\_results\printprobe.txt
$ErrorActionPreference = 'Continue'
$root = Split-Path -Parent $PSScriptRoot
$out = Join-Path $root '_results\printprobe.txt'
"print cancel probe $(Get-Date -Format s) user=$env:USERNAME" | Out-File $out -Encoding utf8
function Note([string]$m) { $m | Out-File $out -Append -Encoding utf8 }
$printer = 'Microsoft Print to PDF'
$helper = Join-Path $PSScriptRoot 'Live-PrintJob.ps1'

Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class SallahaSpoolProbe {
    [StructLayout(LayoutKind.Sequential)]
    public struct PRINTER_DEFAULTS { public IntPtr pDatatype; public IntPtr pDevMode; public int DesiredAccess; }
    [DllImport("winspool.drv", CharSet = CharSet.Unicode, SetLastError = true)]
    static extern bool OpenPrinter(string name, out IntPtr h, ref PRINTER_DEFAULTS d);
    [DllImport("winspool.drv", SetLastError = true)]
    static extern bool SetJob(IntPtr h, int jobId, int level, IntPtr job, int command);
    [DllImport("winspool.drv", SetLastError = true)]
    static extern bool ClosePrinter(IntPtr h);
    // returns 0 on success, else the Win32 error code. access 8 = PRINTER_ACCESS_USE; command 1 pause, 3 cancel, 5 delete
    public static int Control(string printer, int jobId, int command, int access) {
        PRINTER_DEFAULTS d = new PRINTER_DEFAULTS(); d.DesiredAccess = access;
        IntPtr h;
        if (!OpenPrinter(printer, out h, ref d)) return Marshal.GetLastWin32Error();
        try { return SetJob(h, jobId, 0, IntPtr.Zero, command) ? 0 : Marshal.GetLastWin32Error(); }
        finally { ClosePrinter(h); }
    }
}
'@

function New-HeldJob {
    $p = Start-Process powershell.exe -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-WindowStyle', 'Hidden', '-File', ('"' + $helper + '"'), '-Printer', ('"' + $printer + '"'), '-HoldSeconds', '60') -PassThru
    $j = $null
    for ($i = 0; $i -lt 30 -and -not $j; $i++) { Start-Sleep 1; $j = @(Get-PrintJob -PrinterName $printer -ErrorAction SilentlyContinue | Where-Object { $_.UserName -eq $env:USERNAME }) | Select-Object -Last 1 }
    return @{ Proc = $p; Job = $j }
}
function Test-Gone([int]$id) { Start-Sleep 2; return (@(Get-PrintJob -PrinterName $printer -ErrorAction SilentlyContinue | Where-Object { $_.Id -eq $id }).Count -eq 0) }

$methods = [ordered]@{
    'A Remove-PrintJob (PrintManagement CIM)'       = { param($id) Remove-PrintJob -PrinterName $printer -ID $id -ErrorAction Stop; 'ok' }
    'B Win32_PrintJob Remove-CimInstance'           = { param($id) Get-CimInstance Win32_PrintJob -ErrorAction Stop | Where-Object { $_.JobId -eq $id } | Remove-CimInstance -ErrorAction Stop; 'ok' }
    'C winspool SetJob DELETE (PRINTER_ACCESS_USE)' = { param($id) 'rc=' + [SallahaSpoolProbe]::Control($printer, $id, 5, 8) }
    'D winspool SetJob CANCEL (PRINTER_ACCESS_USE)' = { param($id) 'rc=' + [SallahaSpoolProbe]::Control($printer, $id, 3, 8) }
    'E winspool SetJob DELETE (default access)'     = { param($id) 'rc=' + [SallahaSpoolProbe]::Control($printer, $id, 5, 0) }
}
foreach ($name in $methods.Keys) {
    $h = New-HeldJob
    if (-not $h.Job) { Note "$name : no test job appeared"; continue }
    $id = $h.Job.Id
    $res = ''
    try { $res = & $methods[$name] $id } catch { $res = 'EXCEPTION: ' + $_.Exception.Message }
    $gone = Test-Gone $id
    Note ("{0} : job {1} status '{2}' -> {3} ; gone={4}" -f $name, $id, $h.Job.JobStatus, $res, $gone)
    try { if (-not $h.Proc.HasExited) { Stop-Process -Id $h.Proc.Id -Force } } catch { }
    Start-Sleep 3
}
# pause as the user (for the diagnose rule 'Paused')
$h = New-HeldJob
if ($h.Job) {
    $rc = [SallahaSpoolProbe]::Control($printer, $h.Job.Id, 1, 8)
    Start-Sleep 1
    Note ("P winspool SetJob PAUSE (PRINTER_ACCESS_USE) : rc=$rc ; status now '" + (@(Get-PrintJob -PrinterName $printer -ID $h.Job.Id -ErrorAction SilentlyContinue).JobStatus) + "'")
    try { if (-not $h.Proc.HasExited) { Stop-Process -Id $h.Proc.Id -Force } } catch { }
}
Start-Sleep 3
$left = @(Get-PrintJob -PrinterName $printer -ErrorAction SilentlyContinue | Where-Object { $_.UserName -eq $env:USERNAME })
Note ("jobs of this user left on '$printer': " + $left.Count + " " + (($left | ForEach-Object { "$($_.Id):$($_.JobStatus)" }) -join ','))
foreach ($j in $left) { Note ("cleanup job $($j.Id): rc=" + [SallahaSpoolProbe]::Control($printer, $j.Id, 5, 8)) }
Remove-Item (Join-Path $env:TEMP 'sallaha-printtest.out') -ErrorAction SilentlyContinue
Note "DONE $(Get-Date -Format s)"
