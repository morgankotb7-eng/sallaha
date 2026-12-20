# Sallaha.Platform.psm1 - the ONLY module that touches Windows. Every call is standard-user safe.
# Returned as a hashtable of scriptblocks so tests can replace any entry with a mock.
# ASCII only (see Core).
Set-StrictMode -Version 2.0


function Invoke-SallahaTimed {
    <# Runs a script block in a throw-away STA runspace and waits at most TimeoutMs. A call that hangs (dead UNC path,
       LDAP bind, Outlook busy with a modal dialog) is abandoned instead of blocking the worker.
       Returns @{ Ok; Value; TimedOut; Error } #>
    param([Parameter(Mandatory)][scriptblock]$Script, [object[]]$ArgumentList = @(), [int]$TimeoutMs = 8000)
    $rs = [runspacefactory]::CreateRunspace()
    $rs.ApartmentState = 'STA'; $rs.ThreadOptions = 'ReuseThread'; $rs.Open()
    $ps = [powershell]::Create(); $ps.Runspace = $rs
    [void]$ps.AddScript($Script.ToString())
    foreach ($a in $ArgumentList) { [void]$ps.AddArgument($a) }
    try {
        $h = $ps.BeginInvoke()
        if (-not $h.AsyncWaitHandle.WaitOne($TimeoutMs)) {
            try { [void]$ps.BeginStop($null, $null) } catch { }   # do not wait: the call may never return
            return @{ Ok = $false; Value = $null; TimedOut = $true; Error = 'timeout' }
        }
        $v = $ps.EndInvoke($h)
        $err = $null; if ($ps.Streams.Error.Count -gt 0) { $err = [string]$ps.Streams.Error[0] }
        $val = $null; if ($v.Count -eq 1) { $val = $v[0] } elseif ($v.Count -gt 1) { $val = @($v) }
        $ps.Dispose(); $rs.Close()
        return @{ Ok = ($null -eq $err); Value = $val; TimedOut = $false; Error = $err }
    } catch {
        return @{ Ok = $false; Value = $null; TimedOut = $false; Error = $_.Exception.Message }
    }
}

function New-SallahaPlatform {
    $p = @{}

    $p.SessionId = { [System.Diagnostics.Process]::GetCurrentProcess().SessionId }

    # Processes of the CURRENT session only, matching names (without .exe)
    $p.GetProcesses = {
        param([string[]]$Names)
        $sid = [System.Diagnostics.Process]::GetCurrentProcess().SessionId
        $out = @()
        foreach ($n in $Names) {
            foreach ($pr in @(Get-Process -Name $n -ErrorAction SilentlyContinue)) {
                if ($pr.SessionId -ne $sid) { continue }
                $resp = $true; try { $resp = $pr.Responding } catch { }
                $out += @{ Name = $pr.ProcessName; Id = $pr.Id; SessionId = $pr.SessionId; Responding = $resp; Title = [string]$pr.MainWindowTitle }
            }
        }
        return $out
    }

    # Polite close first (lets Office save drafts), then kill. Only own-session processes.
    $p.StopProcess = {
        param([int]$Id, [int]$GraceSeconds = 10)
        $sid = [System.Diagnostics.Process]::GetCurrentProcess().SessionId
        $pr = Get-Process -Id $Id -ErrorAction SilentlyContinue
        if (-not $pr) { return $true }
        if ($pr.SessionId -ne $sid) { return $false }
        try { [void]$pr.CloseMainWindow() } catch { }
        if ($pr.WaitForExit($GraceSeconds * 1000)) { return $true }
        try { $pr.Kill(); [void]$pr.WaitForExit(5000) } catch { }
        return ($null -eq (Get-Process -Id $Id -ErrorAction SilentlyContinue))
    }

    $p.WaitProcessGone = {
        param([string[]]$Names, [int]$TimeoutSeconds = 20)
        $sid = [System.Diagnostics.Process]::GetCurrentProcess().SessionId
        $deadline = (Get-Date).AddSeconds($TimeoutSeconds)
        do {
            $left = @(foreach ($n in $Names) { Get-Process -Name $n -ErrorAction SilentlyContinue | Where-Object { $_.SessionId -eq $sid } })
            if ($left.Count -eq 0) { return $true }
            Start-Sleep -Milliseconds 500
        } while ((Get-Date) -lt $deadline)
        return $false
    }

    $p.Start = {
        param([string]$Target, [string]$Arguments = '')
        try {
            if ($Arguments) { Start-Process -FilePath $Target -ArgumentList $Arguments -ErrorAction Stop } else { Start-Process -FilePath $Target -ErrorAction Stop }
            return $true
        } catch { return $false }
    }

    $p.FindExe = {
        param([string[]]$Candidates)
        foreach ($c in $Candidates) { if ($c -and (Test-Path -LiteralPath $c)) { return $c } }
        return $null
    }

    $p.PathExists = { param([string]$Path) Test-Path -LiteralPath $Path }
    $p.ListChildren = { param([string]$Path) if (Test-Path -LiteralPath $Path) { @(Get-ChildItem -LiteralPath $Path -Force -ErrorAction SilentlyContinue | ForEach-Object { $_.FullName }) } else { @() } }

    $p.GetDisk = {
        $drive = $env:SystemDrive; if (-not $drive) { $drive = 'C:' }
        $d = Get-CimInstance -ClassName Win32_LogicalDisk -Filter "DeviceID='$drive'" -OperationTimeoutSec 15 -ErrorAction Stop
        $free = [double]$d.FreeSpace; $size = [double]$d.Size; if ($size -le 0) { $size = 1 }   # UInt64 -> double (no Int32 overflow)
        return @{ Drive = $drive; FreeGB = [math]::Round($free / 1GB, 1); SizeGB = [math]::Round($size / 1GB, 1)
                  FreePercent = [math]::Round(100 * $free / $size, 1) }
    }

    $p.GetUptimeDays = {
        $os = Get-CimInstance -ClassName Win32_OperatingSystem -OperationTimeoutSec 15 -ErrorAction Stop
        return [math]::Round(((Get-Date) - $os.LastBootUpTime).TotalDays, 1)
    }

    # v4.1: devices with a Device Manager problem (read-only, works as a standard user). HardwareID only: DeviceID can carry serials.
    $p.GetProblemDevices = {
        $rows = @(Get-CimInstance -ClassName Win32_PnPEntity -Filter 'ConfigManagerErrorCode <> 0' -OperationTimeoutSec 15 -ErrorAction Stop)
        $out = @()
        foreach ($r in $rows) {
            if (-not $r) { continue }
            $hw = ''; try { $hw = [string](@($r.HardwareID) | Where-Object { $_ } | Select-Object -First 1) } catch { }
            $cid = @(); try { $cid = @(@($r.CompatibleID) | Where-Object { $_ } | Select-Object -First 6 | ForEach-Object { [string]$_ }) } catch { }
            $out += @{ Name = [string]$r.Name; Class = [string]$r.PNPClass; Code = [int]$r.ConfigManagerErrorCode; HardwareId = $hw; CompatibleIds = $cid }
        }
        return $out
    }

    # v4.1: updates installed and waiting for a restart (standard users can read these keys)
    $p.GetPendingRestart = {
        # Test-Path hides "access denied" as $false, so read the key and tell "not there" apart from "could not read"
        $reasons = @(); $unknown = $false
        foreach ($kv in @(@('HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired', 'windows-update'),
                          @('HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending', 'servicing'))) {
            try { [void](Get-Item -LiteralPath $kv[0] -ErrorAction Stop); $reasons += $kv[1] }
            catch [System.Management.Automation.ItemNotFoundException] { }
            catch { $unknown = $true }
        }
        return @{ Pending = ($reasons.Count -gt 0); Reasons = $reasons; Unknown = $unknown }
    }

    # v4.1: Office Click-to-Run (its own updater works without admin: the ClickToRun service does the install)
    $p.GetOfficeC2R = {
        $cands = @()
        foreach ($v in @($env:CommonProgramW6432, $env:CommonProgramFiles, ${env:CommonProgramFiles(x86)})) {
            if ($v) { $cands += (Join-Path $v 'microsoft shared\ClickToRun\OfficeC2RClient.exe') }
        }
        $client = $null; foreach ($c in $cands) { if (Test-Path -LiteralPath $c) { $client = $c; break } }
        $ver = ''; $managed = $false
        try {
            $k = Get-ItemProperty -LiteralPath 'HKLM:\SOFTWARE\Microsoft\Office\ClickToRun\Configuration' -ErrorAction Stop
            $ver = [string]$k.VersionToReport
            if ([string]$k.UpdatesEnabled -eq 'False') { $managed = $true }
        } catch { }
        # IT manages Office updates (policy or SCCM): Sallaha then offers no Office update button
        foreach ($pk in @('HKLM:\SOFTWARE\Policies\Microsoft\office\16.0\common\officeupdate', 'HKCU:\SOFTWARE\Policies\Microsoft\office\16.0\common\officeupdate')) {
            try {
                $pv = Get-ItemProperty -LiteralPath $pk -ErrorAction Stop
                if (($pv.PSObject.Properties.Name -contains 'EnableAutomaticUpdates' -and [int]$pv.EnableAutomaticUpdates -eq 0) -or
                    ($pv.PSObject.Properties.Name -contains 'OfficeMgmtCOM' -and [int]$pv.OfficeMgmtCOM -eq 1)) { $managed = $true }
            } catch { }
        }
        return @{ Present = [bool]$client; Client = $client; Version = $ver; Managed = $managed }
    }

    $p.GetTempFiles = {
        param([string]$Root)
        # files only, never following links; directories are not descended if they are reparse points
        $out = New-Object System.Collections.ArrayList
        $stack = New-Object System.Collections.Stack; $stack.Push($Root)
        while ($stack.Count -gt 0 -and $out.Count -lt 20000) {
            $d = $stack.Pop()
            foreach ($i in @(Get-ChildItem -LiteralPath $d -Force -ErrorAction SilentlyContinue)) {
                if ($i.Attributes -band [IO.FileAttributes]::ReparsePoint) { continue }
                if ($i.PSIsContainer) { $stack.Push($i.FullName); continue }
                $t = $i.LastWriteTime; if ($i.CreationTime -gt $t) { $t = $i.CreationTime }
                [void]$out.Add(@{ Path = $i.FullName; Length = $i.Length; Newest = $t; Extension = $i.Extension.ToLowerInvariant() })
            }
        }
        return @($out)
    }

    $p.TryDeleteFile = {
        param([string]$Path)
        try {
            # exclusive open proves nobody is using it
            $fs = [System.IO.File]::Open($Path, 'Open', 'ReadWrite', 'None'); $fs.Close()
            Remove-Item -LiteralPath $Path -Force -ErrorAction Stop
            return $true
        } catch { return $false }
    }

    # ---- printers (standard user: own jobs + own default printer)
    $p.GetPrinters = {
        @(Get-CimInstance -ClassName Win32_Printer -OperationTimeoutSec 15 -ErrorAction Stop | ForEach-Object {
            @{ Name = $_.Name; Default = [bool]$_.Default; WorkOffline = [bool]$_.WorkOffline; Status = [int]$_.PrinterStatus; Network = [bool]$_.Network }
        })
    }
    $p.GetMyPrintJobs = {
        param([string]$Printer)
        $me = $env:USERNAME
        # a job already marked 'Deleting' is on its way out (Windows finishes it when the app stops spooling)
        @(Get-PrintJob -PrinterName $Printer -ErrorAction SilentlyContinue | Where-Object { $_.UserName -eq $me -and [string]$_.JobStatus -notmatch 'Deleting' } |
          ForEach-Object { @{ Id = $_.Id; Document = '(document)'; Status = [string]$_.JobStatus; Submitted = $_.SubmittedTime } })
    }
    $p.RemoveMyPrintJob = {
        param([string]$Printer, [int]$Id)
        # Remove-PrintJob is 'Access denied' for a standard user even on his own job (seen on a real Windows 11 PC);
        # deleting the Win32_PrintJob instance works for the job owner without admin.
        try {
            $me = $env:USERNAME
            $jobs = @(Get-CimInstance -ClassName Win32_PrintJob -Filter ("JobId=" + [int]$Id) -OperationTimeoutSec 15 -ErrorAction Stop |
                      Where-Object { $_.Owner -eq $me -and ([string]$_.Name).StartsWith($Printer + ',') })
            if ($jobs.Count -eq 0) { return $false }
            $jobs | Remove-CimInstance -ErrorAction Stop
            return $true
        } catch {
            try { Remove-PrintJob -PrinterName $Printer -ID $Id -ErrorAction Stop; return $true } catch { return $false }
        }
    }
    $p.SetDefaultPrinter = {
        param([string]$Name)
        try {
            # stop Windows from re-picking the "last used" printer (HKCU, no admin)
            New-ItemProperty -Path 'HKCU:\Software\Microsoft\Windows NT\CurrentVersion\Windows' -Name 'LegacyDefaultPrinterMode' -Value 1 -PropertyType DWord -Force -ErrorAction SilentlyContinue | Out-Null
            (New-Object -ComObject WScript.Network).SetDefaultPrinter($Name)
            return $true
        } catch { return $false }
    }

    # ---- mapped drives (HKCU\Network = the user's persistent mappings)
    $p.GetMappedDrives = {
        $out = @()
        if (Test-Path 'HKCU:\Network') {
            foreach ($k in @(Get-ChildItem 'HKCU:\Network' -ErrorAction SilentlyContinue)) {
                $rp = (Get-ItemProperty -Path $k.PSPath -Name RemotePath -ErrorAction SilentlyContinue).RemotePath
                if ($rp) {
                    $letter = $k.PSChildName.ToUpperInvariant() + ':'
                    $out += @{ Letter = $letter; Remote = $rp; Connected = (Test-Path -LiteralPath ($letter + '\')) }
                }
            }
        }
        return $out
    }
    $p.ReconnectDrive = {
        param([string]$Letter, [string]$Remote)
        if ($Letter -notmatch '^[A-Z]:$' -or $Remote -notmatch '^\\\\[^\\]+\\[^\\]+') { return $false }
        # single attempt, current credentials only, never prompts (avoids AD lockouts)
        $null = & net.exe use $Letter /delete /y 2>&1
        $null = & net.exe use $Letter $Remote /persistent:yes 2>&1
        return ($LASTEXITCODE -eq 0)
    }

    # ---- network (read-only)
    $p.GetNetInfo = {
        # .NET NetworkInterface: no admin, ~10 ms (Get-NetIPConfiguration took ~20 s on a real laptop)
        $gw = $null; $ip = $null; $dns = @(); $alias = $null
        foreach ($nic in [System.Net.NetworkInformation.NetworkInterface]::GetAllNetworkInterfaces()) {
            if ($nic.OperationalStatus -ne 'Up' -or $nic.NetworkInterfaceType -eq 'Loopback') { continue }
            $props = $nic.GetIPProperties()
            $g = @($props.GatewayAddresses | Where-Object { $_.Address.AddressFamily -eq 'InterNetwork' -and $_.Address.ToString() -ne '0.0.0.0' }) | Select-Object -First 1
            if (-not $g) { continue }
            $gw = $g.Address.ToString(); $alias = $nic.Name
            $ip = (@($props.UnicastAddresses | Where-Object { $_.Address.AddressFamily -eq 'InterNetwork' }) | Select-Object -First 1).Address.ToString()
            $dns = @($props.DnsAddresses | Where-Object { $_.AddressFamily -eq 'InterNetwork' } | ForEach-Object { $_.ToString() })
            break
        }
        return @{ Gateway = $gw; IP = $ip; Dns = ($dns -join ','); Interface = $alias }
    }
    $p.Ping = {
        param([string]$Target)
        try { $r = (New-Object System.Net.NetworkInformation.Ping).Send($Target, 1500); return ($r.Status -eq 'Success') } catch { return $false }
    }
    $p.ResolveDns = {
        param([string]$HostName)
        try { $a = [System.Net.Dns]::GetHostAddresses($HostName); return ($a.Count -gt 0) } catch { return $false }
    }
    $p.TcpTest = {
        param([string]$HostName, [int]$Port, [int]$TimeoutMs = 2000)
        $c = New-Object System.Net.Sockets.TcpClient
        try {
            $ar = $c.BeginConnect($HostName, $Port, $null, $null)
            if (-not $ar.AsyncWaitHandle.WaitOne($TimeoutMs)) { return $false }
            $c.EndConnect($ar); return $true
        } catch { return $false } finally { $c.Close() }
    }

    # ---- OneDrive
    $p.OneDriveInfo = {
        $exe = $null
        foreach ($c in @((Join-Path $env:LOCALAPPDATA 'Microsoft\OneDrive\OneDrive.exe'),
                         (Join-Path ${env:ProgramFiles} 'Microsoft OneDrive\OneDrive.exe'),
                         (Join-Path ${env:ProgramFiles(x86)} 'Microsoft OneDrive\OneDrive.exe'))) { if ($c -and (Test-Path -LiteralPath $c)) { $exe = $c; break } }
        $configured = $false
        if (Test-Path 'HKCU:\Software\Microsoft\OneDrive\Accounts') {
            foreach ($a in @(Get-ChildItem 'HKCU:\Software\Microsoft\OneDrive\Accounts' -ErrorAction SilentlyContinue)) {
                if ((Get-ItemProperty -Path $a.PSPath -Name UserFolder -ErrorAction SilentlyContinue)) { $configured = $true }
            }
        }
        return @{ Exe = $exe; Configured = $configured }
    }

    # ---- Outlook mail (classic Outlook COM). Returns 'sent' | 'displayed' | 'no-outlook' | 'error:<msg>'
    $p.OutlookMail = {
        param([string]$To, [string]$Subject, [string]$Body, [string]$AttachmentPath, [switch]$DisplayOnly, [switch]$KeepSentCopy, [string]$Cc = '')
        $ol = $null; $mail = $null
        try {
            if (-not (Test-Path 'Registry::HKEY_CLASSES_ROOT\Outlook.Application')) { return 'no-outlook' }
            $ol = New-Object -ComObject Outlook.Application
            $mail = $ol.CreateItem(0)
            $mail.To = $To; $mail.Subject = $Subject; $mail.Body = $Body
            if ($Cc) { $mail.CC = $Cc }
            if ($AttachmentPath -and (Test-Path -LiteralPath $AttachmentPath)) { [void]$mail.Attachments.Add($AttachmentPath) }
            if ($DisplayOnly) { $mail.Display($false); return 'displayed' }
            if (-not $KeepSentCopy) { $mail.DeleteAfterSubmit = $true }     # statistics mails: keep Sent Items clean; tickets keep a copy
            $mail.Send(); return 'sent'
        } catch { return ('error:' + $_.Exception.Message) }
        finally {
            foreach ($o in @($mail, $ol)) { if ($o) { try { [void][Runtime.InteropServices.Marshal]::ReleaseComObject($o) } catch { } } }
        }
    }
    $p.OpenMailto = {
        param([string]$To, [string]$Subject, [string]$Body, [string]$Cc = '')
        $b = $Body; if ($b.Length -gt 1200) { $b = $b.Substring(0, 1200) + ' ...' }
        $uri = 'mailto:' + ($To -replace ';\s*', ',') + '?subject=' + [Uri]::EscapeDataString($Subject) + '&body=' + [Uri]::EscapeDataString($b)
        if ($Cc) { $uri += '&cc=' + [Uri]::EscapeDataString(($Cc -replace ';\s*', ',')) }
        try { Start-Process $uri; return $true } catch { return $false }
    }
    $p.OpenFolder = { param([string]$Path) try { Start-Process explorer.exe -ArgumentList ('"' + $Path + '"'); $true } catch { $false } }
    # IT portal: open an https address in the default browser; copy text for the user to paste (runs in an STA runspace)
    $p.OpenUrl = { param([string]$Url) try { if ($Url -notmatch '^https://') { return $false }; Start-Process $Url; $true } catch { $false } }
    $p.SetClipboard = {
        param([string]$Text)
        try { Add-Type -AssemblyName System.Windows.Forms -ErrorAction Stop } catch { return $false }
        for ($i = 0; $i -lt 3; $i++) {
            try { [System.Windows.Forms.Clipboard]::SetDataObject($Text, $true); return $true }
            catch { Start-Sleep -Milliseconds 200 }
        }
        return $false
    }


    # ================================================================= v2
    # Downloads known folder (may be redirected); '' when it cannot be read
    $p.GetDownloadsPath = {
        try {
            $v = (Get-ItemProperty -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\User Shell Folders' -Name '{374DE290-123F-4565-9164-39C4925E467B}' -ErrorAction Stop).'{374DE290-123F-4565-9164-39C4925E467B}'
            return [Environment]::ExpandEnvironmentVariables([string]$v)
        } catch { return (Join-Path $env:USERPROFILE 'Downloads') }
    }
    # top-level files of a folder (no recursion, no links)
    $p.ListTopFiles = {
        param([string]$Root)
        $out = New-Object System.Collections.ArrayList
        foreach ($i in @(Get-ChildItem -LiteralPath $Root -File -Force -ErrorAction SilentlyContinue | Select-Object -First 5000)) {
            if ($i.Attributes -band [IO.FileAttributes]::ReparsePoint) { continue }
            [void]$out.Add(@{ Path = $i.FullName; Name = $i.Name; Length = $i.Length; LastWrite = $i.LastWriteTime; Extension = $i.Extension.ToLowerInvariant() })
        }
        return @($out)
    }

    # Windows password expiry from AD (no admin). $null = unknown / off domain / never expires.
    $p.GetPasswordExpiry = {
        $r = Invoke-SallahaTimed -TimeoutMs 8000 -ArgumentList @($env:USERNAME) -Script {
            param($u)
            $sb = New-Object System.Text.StringBuilder
            foreach ($ch in $u.ToCharArray()) { if ('\*()'.IndexOf($ch) -ge 0 -or [int]$ch -eq 0) { [void]$sb.Append(('\{0:x2}' -f [int]$ch)) } else { [void]$sb.Append($ch) } }
            $esc = $sb.ToString()
            $ds = New-Object System.DirectoryServices.DirectorySearcher
            $ds.Filter = "(&(objectCategory=person)(sAMAccountName=$esc))"
            [void]$ds.PropertiesToLoad.Add('msDS-UserPasswordExpiryTimeComputed')
            $ds.ClientTimeout = [TimeSpan]::FromSeconds(7); $ds.ServerTimeLimit = [TimeSpan]::FromSeconds(7)
            $one = $ds.FindOne()
            if (-not $one) { return 'notfound' }
            return [string]$one.Properties['msds-userpasswordexpirytimecomputed'][0]
        }
        if (-not $r.Ok -or -not $r.Value -or $r.Value -eq 'notfound') { return $null }
        $ft = [int64]0; if (-not [int64]::TryParse([string]$r.Value, [ref]$ft)) { return $null }
        if ($ft -eq 0) { return @{ Expires = (Get-Date); Days = 0.0; MustChange = $true } }
        if ($ft -ge [int64]0x7FFFFFFFFFFFFFFF -or $ft -lt 0) { return $null }
        $exp = [DateTime]::FromFileTime($ft)
        return @{ Expires = $exp; Days = [math]::Round(($exp - (Get-Date)).TotalDays, 1); MustChange = $false }
    }

    # IT announcements: TCP 445 probe, folder ACL must not let ordinary users write, file read with a timeout.
    $p.ReadAnnouncements = {
        param([string]$Folder, [string]$FileName = 'announcements.json')
        if (@('announcements.json', 'request-status.json') -notcontains $FileName) { return @{ Text = $null; Error = 'bad-name' } }
        $maxBytes = 65536; if ($FileName -eq 'request-status.json') { $maxBytes = 524288 }
        if ($Folder -notmatch '^\\\\([^\\]+)\\') { return @{ Text = $null; Error = 'bad-path' } }
        $h = $Matches[1]
        $c = New-Object System.Net.Sockets.TcpClient
        try { $ar = $c.BeginConnect($h, 445, $null, $null); if (-not $ar.AsyncWaitHandle.WaitOne(2000)) { return @{ Text = $null; Error = 'unreachable' } }; $c.EndConnect($ar) }
        catch { return @{ Text = $null; Error = 'unreachable' } } finally { $c.Close() }
        $r = Invoke-SallahaTimed -TimeoutMs 5000 -ArgumentList @($Folder, $FileName, $maxBytes) -Script {
            param($f, $name, $max)
            $acl = Get-Acl -LiteralPath $f -ErrorAction Stop
            foreach ($a in $acl.Access) {
                $who = [string]$a.IdentityReference
                $sid = $null; try { $sid = $a.IdentityReference.Translate([System.Security.Principal.SecurityIdentifier]).Value } catch { }
                $broad = ($sid -eq 'S-1-1-0' -or $sid -eq 'S-1-5-11' -or $sid -match '^S-1-5-21-.+-513$' -or $who -match '(?i)\\(Domain Users|Everyone|Authenticated Users)$')
                $write = ([int]$a.FileSystemRights -band 0x116) -ne 0    # WriteData|AppendData|WriteAttributes|WriteEA
                if ($broad -and $write -and [string]$a.AccessControlType -eq 'Allow') { return 'acl-too-open' }
            }
            $file = Join-Path $f $name
            if (-not (Test-Path -LiteralPath $file)) { return 'no-file' }
            if ((Get-Item -LiteralPath $file).Length -gt $max) { return 'too-big' }
            return 'OK:' + [System.IO.File]::ReadAllText($file, [System.Text.Encoding]::UTF8)
        }
        if ($r.TimedOut) { return @{ Text = $null; Error = 'timeout' } }
        if (-not $r.Ok) { return @{ Text = $null; Error = 'read-error' } }
        $v = [string]$r.Value
        if ($v.StartsWith('OK:')) { return @{ Text = $v.Substring(3); Error = '' } }
        return @{ Text = $null; Error = $v }
    }

    # Classic Outlook mailbox health (read-only). Outlook must already run; we never start it.
    $p.OutlookMailboxStats = {
        if (-not (Get-Process -Name OUTLOOK -ErrorAction SilentlyContinue)) { return @{ Running = $false } }
        $r = Invoke-SallahaTimed -TimeoutMs 20000 -Script {
            $ol = [Runtime.InteropServices.Marshal]::GetActiveObject('Outlook.Application')
            $ns = $ol.GetNamespace('MAPI'); $tag = 'http://schemas.microsoft.com/mapi/proptag/0x0E080014'
            $size = { param($o) try { [int64]$o.PropertyAccessor.GetProperty($tag) } catch { [int64]-1 } }
            $st = $ns.DefaultStore
            $junk = $ns.GetDefaultFolder(23); $del = $ns.GetDefaultFolder(3)
            $res = @{ Running = $true; StoreBytes = (& $size $st); JunkCount = [int]$junk.Items.Count; JunkBytes = (& $size $junk)
                      DeletedCount = [int]$del.Items.Count; DeletedBytes = (& $size $del); HasArchive = $false }
            foreach ($s in @($ns.Stores)) { if ([string]$s.DisplayName -match '(?i)^(Online Archive|In-Place Archive)') { $res.HasArchive = $true } }
            foreach ($o in @($junk, $del, $st, $ns, $ol)) { try { [void][Runtime.InteropServices.Marshal]::ReleaseComObject($o) } catch { } }
            return $res
        }
        if ($r.TimedOut) { return @{ Running = $true; Busy = $true } }
        if (-not $r.Ok -or -not ($r.Value -is [hashtable])) { return @{ Running = $true; Busy = $true; Error = [string]$r.Error } }
        return $r.Value
    }
    # Empties Junk (moves to Deleted Items) then Deleted Items (Exchange keeps them as Recoverable Items). Max items per run.
    $p.OutlookEmptyJunkDeleted = {
        param([int]$Max = 5000)
        if (-not (Get-Process -Name OUTLOOK -ErrorAction SilentlyContinue)) { return @{ Ok = $false; Error = 'outlook-not-running' } }
        $r = Invoke-SallahaTimed -TimeoutMs 180000 -ArgumentList @($Max) -Script {
            param($max)
            $ol = [Runtime.InteropServices.Marshal]::GetActiveObject('Outlook.Application')
            $ns = $ol.GetNamespace('MAPI'); $n = 0
            foreach ($fid in @(23, 3)) {
                $f = $ns.GetDefaultFolder($fid); $items = $f.Items
                for ($i = $items.Count; $i -ge 1 -and $n -lt $max; $i--) { try { $items.Item($i).Delete(); $n++ } catch { } }
                foreach ($o in @($items, $f)) { try { [void][Runtime.InteropServices.Marshal]::ReleaseComObject($o) } catch { } }
            }
            return $n
        }
        if ($r.TimedOut) { return @{ Ok = $false; Error = 'timeout' } }
        if (-not $r.Ok) { return @{ Ok = $false; Error = [string]$r.Error } }
        return @{ Ok = $true; Deleted = [int]$r.Value }
    }

    # ---- v4: saved Windows credentials of the user (cmdkey, no admin). Targets only; secrets are never read.
    $p.ListCredentials = {
        $out = @()
        try {
            $txt = & cmd.exe /c 'cmdkey.exe /list 2>nul'
            foreach ($l in @($txt)) { if ([string]$l -match '^\s*Target:\s*(.+?)\s*$') { $out += $Matches[1] } }
        } catch { }
        return $out
    }
    $p.DeleteCredential = {
        param([string]$Target)
        if (-not $Target -or $Target -match '["\r\n]') { return $false }
        $t = $Target -replace '^(LegacyGeneric|Domain|Generic):target=', ''
        try { $null = & cmd.exe /c ('cmdkey.exe "/delete:' + $t + '" >nul 2>&1'); return ($LASTEXITCODE -eq 0) } catch { return $false }
    }
    # ---- v4: per-user registry (HKCU only) for Office's crash memory ("Resiliency")
    $p.GetRegSubKeys = {
        param([string]$Path)
        if ($Path -notlike 'HKCU:\*') { return @() }
        try { return @(Get-ChildItem -LiteralPath $Path -ErrorAction Stop | ForEach-Object { $_.PSChildName }) } catch { return @() }
    }
    $p.CountRegValues = {
        param([string]$Path)
        if ($Path -notlike 'HKCU:\*') { return 0 }
        try { return @((Get-Item -LiteralPath $Path -ErrorAction Stop).GetValueNames()).Count } catch { return 0 }
    }
    $p.ExportRegKey = {
        param([string]$Path, [string]$File)
        if ($Path -notlike 'HKCU:\*') { return $false }
        $k = 'HKCU\' + $Path.Substring(6)
        # through cmd.exe: reg.exe writes its success line to stderr, which PowerShell 5.1 turns into an error under 'Stop'
        try { $null = & cmd.exe /c ('reg.exe export "' + $k + '" "' + $File + '" /y >nul 2>&1'); return ($LASTEXITCODE -eq 0 -and (Test-Path -LiteralPath $File)) } catch { return $false }
    }
    $p.ImportRegFile = {
        param([string]$File)
        try { $head = [System.IO.File]::ReadAllText($File); if ($head -match '\[HKEY_(?!CURRENT_USER)') { return $false } } catch { return $false }   # HKCU only
        try { $null = & cmd.exe /c ('reg.exe import "' + $File + '" >nul 2>&1'); return ($LASTEXITCODE -eq 0) } catch { return $false }
    }
    $p.RemoveRegKey = {
        param([string]$Path)
        if ($Path -notlike 'HKCU:\Software\Microsoft\Office\*') { return $false }
        try { Remove-Item -LiteralPath $Path -Recurse -Force -ErrorAction Stop; return $true } catch { return $false }
    }
    $p.RegKeyExists = { param([string]$Path) if ($Path -notlike 'HKCU:\*') { return $false }; return (Test-Path -LiteralPath $Path) }

    $p.LanguageMode = { [string]$ExecutionContext.SessionState.LanguageMode }

    $p.Snapshot = {
        $s = @{}
        try { $os = Get-CimInstance Win32_OperatingSystem -OperationTimeoutSec 10; $s.OS = "$($os.Caption) $($os.Version)"; $s.LastBoot = [string]$os.LastBootUpTime } catch { }
        try { $cs = Get-CimInstance Win32_ComputerSystem -OperationTimeoutSec 10; $s.Model = "$($cs.Manufacturer) $($cs.Model)"; $s.RAMGB = [math]::Round($cs.TotalPhysicalMemory / 1GB, 1) } catch { }
        try { $b = Get-CimInstance Win32_BIOS -OperationTimeoutSec 10; $s.Serial = [string]$b.SerialNumber } catch { }
        try { $e = @(Get-CimInstance Win32_SystemEnclosure -OperationTimeoutSec 10)[0]; if ($e) { $s.AssetTag = [string]$e.SMBIOSAssetTag } } catch { }
        try {
            $nc = @(Get-CimInstance Win32_NetworkAdapterConfiguration -Filter 'IPEnabled=true' -OperationTimeoutSec 10 | Where-Object { $_.DefaultIPGateway })[0]
            if ($nc) { $s.IPv4 = [string]@($nc.IPAddress | Where-Object { $_ -match '^\d{1,3}(\.\d{1,3}){3}$' })[0]; $s.MAC = [string]$nc.MACAddress }
        } catch { }
        $s.Computer = $env:COMPUTERNAME; $s.User = $env:USERNAME; $s.Domain = $env:USERDOMAIN
        return $s
    }
    return $p
}

Export-ModuleMember -Function New-SallahaPlatform
