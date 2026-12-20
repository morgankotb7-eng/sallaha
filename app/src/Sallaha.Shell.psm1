# Sallaha.Shell.psm1 - Windows shell identity: a taskbar icon of its own instead of the PowerShell one.
# Per-user only, no admin. ASCII only (see Core). Every function fails soft: a missing icon must never stop Sallaha.
Set-StrictMode -Version 2.0

$script:AppId = 'Sallaha.App'

$script:ShellCs = @'
using System;
using System.Runtime.InteropServices;

public static class SallahaShell
{
    [DllImport("shell32.dll", CharSet = CharSet.Unicode)]
    static extern int SetCurrentProcessExplicitAppUserModelID(string appID);

    [DllImport("shell32.dll", CharSet = CharSet.Unicode)]
    static extern int SHGetPropertyStoreFromParsingName(string path, IntPtr bindCtx, int flags, ref Guid riid, out IPropertyStore store);

    [DllImport("ole32.dll")]
    static extern int PropVariantClear(ref PropVariant pv);

    [StructLayout(LayoutKind.Sequential, Pack = 4)]
    struct PropertyKey { public Guid fmtid; public uint pid; }

    [StructLayout(LayoutKind.Explicit, Size = 24)]
    struct PropVariant
    {
        [FieldOffset(0)] public ushort vt;
        [FieldOffset(8)] public IntPtr ptr;
    }

    [ComImport, InterfaceType(ComInterfaceType.InterfaceIsIUnknown), Guid("886D8EEB-8CF2-4446-8D02-CDBA1DBDCF99")]
    interface IPropertyStore
    {
        [PreserveSig] int GetCount(out uint count);
        [PreserveSig] int GetAt(uint index, out PropertyKey key);
        [PreserveSig] int GetValue(ref PropertyKey key, out PropVariant value);
        [PreserveSig] int SetValue(ref PropertyKey key, ref PropVariant value);
        [PreserveSig] int Commit();
    }

    static PropertyKey AppIdKey()
    {
        PropertyKey k;
        k.fmtid = new Guid("9F4C2855-9F79-4B39-A8D0-E1D42DE1D5F3");
        k.pid = 5;
        return k;
    }

    public static int SetProcessAppId(string id) { return SetCurrentProcessExplicitAppUserModelID(id); }

    public static int SetLinkAppId(string lnkPath, string id)
    {
        Guid iid = new Guid("886D8EEB-8CF2-4446-8D02-CDBA1DBDCF99");
        IPropertyStore store;
        int hr = SHGetPropertyStoreFromParsingName(lnkPath, IntPtr.Zero, 2, ref iid, out store);
        if (hr != 0) return hr;
        try
        {
            PropertyKey key = AppIdKey();
            PropVariant pv = new PropVariant();
            pv.vt = 31;   // VT_LPWSTR
            pv.ptr = Marshal.StringToCoTaskMemUni(id);
            try
            {
                hr = store.SetValue(ref key, ref pv);
                if (hr == 0) hr = store.Commit();
            }
            finally { Marshal.FreeCoTaskMem(pv.ptr); }
            return hr;
        }
        finally { Marshal.ReleaseComObject(store); }
    }

    public static string GetLinkAppId(string lnkPath)
    {
        Guid iid = new Guid("886D8EEB-8CF2-4446-8D02-CDBA1DBDCF99");
        IPropertyStore store;
        if (SHGetPropertyStoreFromParsingName(lnkPath, IntPtr.Zero, 0, ref iid, out store) != 0) return "";
        try
        {
            PropertyKey key = AppIdKey();
            PropVariant pv;
            if (store.GetValue(ref key, out pv) != 0) return "";
            string s = "";
            if (pv.vt == 31 && pv.ptr != IntPtr.Zero) s = Marshal.PtrToStringUni(pv.ptr);
            PropVariantClear(ref pv);
            return s;
        }
        finally { Marshal.ReleaseComObject(store); }
    }
}
'@

function Initialize-SallahaShell {
    if ('SallahaShell' -as [type]) { return $true }
    try { Add-Type -TypeDefinition $script:ShellCs -Language CSharp -ErrorAction Stop; return $true } catch { return $false }
}

function Get-SallahaAppId { return $script:AppId }

function Set-SallahaProcessAppId {
    <# Gives this process its own taskbar identity (otherwise Windows groups it under powershell.exe and shows its icon). #>
    try { if (-not (Initialize-SallahaShell)) { return $false }; return ([SallahaShell]::SetProcessAppId($script:AppId) -eq 0) } catch { return $false }
}

function Set-SallahaShortcutAppId {
    param([Parameter(Mandatory)][string]$LinkPath)
    # A freshly saved .lnk can be briefly locked (antivirus / indexer scanning it): the first write then fails with a sharing violation.
    # Retry for up to ~10 s; the last error code is kept in $script:LastShellHr for the installer's message.
    $script:LastShellHr = 'not-run'
    try {
        if (-not (Initialize-SallahaShell)) { $script:LastShellHr = 'no-shell-type'; return $false }
        for ($i = 0; $i -lt 20; $i++) {
            $hr = [SallahaShell]::SetLinkAppId($LinkPath, $script:AppId)
            if ($hr -eq 0 -or $hr -eq 1) { $script:LastShellHr = 'ok'; return $true }   # 1 = S_FALSE: the id was already set
            $script:LastShellHr = ('0x{0:X8}' -f $hr)
            Start-Sleep -Milliseconds 500
        }
        return $false
    } catch { $script:LastShellHr = 'exception: ' + $_.Exception.Message; return $false }
}

function Get-SallahaShellLastError { return [string]$script:LastShellHr }

function Get-SallahaShortcutAppId {
    param([Parameter(Mandatory)][string]$LinkPath)
    try { if (-not (Initialize-SallahaShell)) { return '' }; return [string][SallahaShell]::GetLinkAppId($LinkPath) } catch { return '' }
}

function New-SallahaBitmap {
    # the app icon at any size: cream tile, graphite hexagon (nut), amber pulse (same drawing as the tray icon)
    param([int]$Size = 32)
    Add-Type -AssemblyName System.Drawing
    $bmp = New-Object System.Drawing.Bitmap $Size, $Size
    $g = [System.Drawing.Graphics]::FromImage($bmp); $g.SmoothingMode = 'AntiAlias'
    $g.ScaleTransform($Size / 32.0, $Size / 32.0)
    $p = New-Object System.Drawing.Drawing2D.GraphicsPath; $r = 8; $d = 2 * $r
    $p.AddArc(0, 0, $d, $d, 180, 90); $p.AddArc(31 - $d, 0, $d, $d, 270, 90); $p.AddArc(31 - $d, 31 - $d, $d, $d, 0, 90); $p.AddArc(0, 31 - $d, $d, $d, 90, 90); $p.CloseFigure()
    $br = New-Object System.Drawing.SolidBrush ([System.Drawing.Color]::FromArgb(248, 244, 236)); $g.FillPath($br, $p)
    $hex = [System.Drawing.PointF[]]@((New-Object System.Drawing.PointF(16, 3.5)), (New-Object System.Drawing.PointF(26.8, 9.75)), (New-Object System.Drawing.PointF(26.8, 22.25)), (New-Object System.Drawing.PointF(16, 28.5)), (New-Object System.Drawing.PointF(5.2, 22.25)), (New-Object System.Drawing.PointF(5.2, 9.75)))
    $pen = New-Object System.Drawing.Pen ([System.Drawing.Color]::FromArgb(37, 35, 32)), 3.0; $pen.LineJoin = 'Round'; $g.DrawPolygon($pen, $hex)
    $pl = [System.Drawing.PointF[]]@((New-Object System.Drawing.PointF(9.5, 16)), (New-Object System.Drawing.PointF(13.5, 16)), (New-Object System.Drawing.PointF(15.3, 11)), (New-Object System.Drawing.PointF(18, 21)), (New-Object System.Drawing.PointF(19.8, 16)), (New-Object System.Drawing.PointF(22.5, 16)))
    $pen2 = New-Object System.Drawing.Pen ([System.Drawing.Color]::FromArgb(229, 154, 12)), 2.4; $pen2.LineJoin = 'Round'; $pen2.StartCap = 'Round'; $pen2.EndCap = 'Round'; $g.DrawLines($pen2, $pl)
    $g.Dispose(); $br.Dispose(); $pen.Dispose(); $pen2.Dispose(); $p.Dispose()
    return $bmp
}

function Save-SallahaIconFile {
    <# Writes a multi-size .ico (16/32/48/256, PNG frames) for the Start Menu shortcut. Returns $true on success. #>
    param([Parameter(Mandatory)][string]$Path)
    try {
        $sizes = @(16, 32, 48, 256)
        $frames = @()
        foreach ($s in $sizes) {
            $b = New-SallahaBitmap -Size $s
            $ms = New-Object System.IO.MemoryStream
            $b.Save($ms, [System.Drawing.Imaging.ImageFormat]::Png); $b.Dispose()
            $frames += , ($ms.ToArray()); $ms.Dispose()
        }
        $out = New-Object System.IO.MemoryStream
        $w = New-Object System.IO.BinaryWriter $out
        $w.Write([uint16]0); $w.Write([uint16]1); $w.Write([uint16]$sizes.Count)
        $offset = 6 + 16 * $sizes.Count
        for ($i = 0; $i -lt $sizes.Count; $i++) {
            $dim = [byte]0; if ($sizes[$i] -lt 256) { $dim = [byte]$sizes[$i] }
            $w.Write($dim); $w.Write($dim); $w.Write([byte]0); $w.Write([byte]0)
            $w.Write([uint16]1); $w.Write([uint16]32)
            $w.Write([uint32]$frames[$i].Length); $w.Write([uint32]$offset)
            $offset += $frames[$i].Length
        }
        foreach ($f in $frames) { $w.Write([byte[]]$f) }
        $w.Flush()
        $bytes = $out.ToArray()
        $w.Dispose(); $out.Dispose()
        # Explorer keeps the icon of a shortcut open: an identical file needs no rewrite, and a locked old one is still a valid icon.
        if (Test-Path -LiteralPath $Path) {
            try { if ([System.Linq.Enumerable]::SequenceEqual([byte[]][System.IO.File]::ReadAllBytes($Path), [byte[]]$bytes)) { return $true } } catch { }
        }
        try { [System.IO.File]::WriteAllBytes($Path, $bytes) }
        catch { if ((Test-Path -LiteralPath $Path) -and ((Get-Item -LiteralPath $Path).Length -gt 0)) { return $true }; throw }
        return $true
    } catch { return $false }
}

Export-ModuleMember -Function Get-SallahaAppId, Set-SallahaProcessAppId, Set-SallahaShortcutAppId, Get-SallahaShellLastError, Get-SallahaShortcutAppId, Save-SallahaIconFile, New-SallahaBitmap
