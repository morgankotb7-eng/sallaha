<#
  Sallaha / Sallha - self-healing IT helper (per-user, no admin).
  Start:      powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -WindowStyle Hidden -File Sallaha.ps1
  Self-test:  powershell.exe -NoProfile -ExecutionPolicy Bypass -File Sallaha.ps1 -SelfTest   (read-only, changes nothing)
  Options:    -DryRun (no changes at all), -CheckOnce (run proactive checks once, print, exit; read-only),
              -Show (open the main window; if Sallaha is already running, bring its window up)
              -Stop (ask the running Sallaha of this user session to exit cleanly; used by install/uninstall)
              -WaitForExit (wait up to 20 s for the running copy to close first; used when the user changes language or colour)
#>
[CmdletBinding()]
param([switch]$SelfTest, [switch]$CheckOnce, [switch]$DryRun, [switch]$Show, [switch]$Stop, [switch]$WaitForExit)

$ErrorActionPreference = 'Stop'
$AppRoot = $PSScriptRoot
# ---- fast path (v3): Sallaha is already running -> only ask it to show its window. Done before any module loads,
#      so the Start Menu shortcut brings the window up in about a second instead of three.
if ($WaitForExit) {
    # restart after a language/colour change: let the closing copy finish (it holds the mutex until it is gone)
    $deadline = (Get-Date).AddSeconds(20)
    while ((Get-Date) -lt $deadline) {
        $m0 = $null
        if (-not [System.Threading.Mutex]::TryOpenExisting(('Local\Sallaha.' + $env:USERNAME), [ref]$m0)) { break }
        $m0.Dispose(); Start-Sleep -Milliseconds 300
    }
}
if (-not ($SelfTest -or $CheckOnce -or $Stop)) {
    $running = $null
    if ([System.Threading.Mutex]::TryOpenExisting(('Local\Sallaha.' + $env:USERNAME), [ref]$running)) {
        $running.Dispose()
        if ($Show) { $ev = $null; if ([System.Threading.EventWaitHandle]::TryOpenExisting(('Local\Sallaha.Show.' + $env:USERNAME), [ref]$ev)) { [void]$ev.Set(); $ev.Dispose() } }
        exit 0
    }
}
Import-Module (Join-Path $AppRoot 'src\Sallaha.Core.psm1') -Force -DisableNameChecking -Global
Import-Module (Join-Path $AppRoot 'src\Sallaha.Ops.psm1') -Force -DisableNameChecking -Global
try { Import-Module (Join-Path $AppRoot 'src\Sallaha.Shell.psm1') -Force -DisableNameChecking -Global; [void](Set-SallahaProcessAppId) } catch { }   # own taskbar identity + icon, not PowerShell's
if ($SelfTest -or $CheckOnce) {   # the window needs neither: the background worker imports them itself (faster start)
    Import-Module (Join-Path $AppRoot 'src\Sallaha.Platform.psm1') -Force -DisableNameChecking -Global
    Import-Module (Join-Path $AppRoot 'src\Sallaha.Checks.psm1') -Force -DisableNameChecking -Global
}

$paths = Get-SallahaPaths
$stopEvent = New-Object System.Threading.EventWaitHandle($false, [System.Threading.EventResetMode]::ManualReset, ('Local\Sallaha.Stop.' + $env:USERNAME))
if ($Stop) { [void]$stopEvent.Set(); Start-Sleep -Milliseconds 1500; [void]$stopEvent.Reset(); exit 0 }
$cfgRes = Import-SallahaConfig -Path (Join-Path $AppRoot 'config\sallaha.config.json')
# the user's own choices (About page) override the IT config: language and theme only
try {
    if (Test-Path -LiteralPath $paths.Prefs) {
        $up = Read-SallahaJson -Path $paths.Prefs
        if ($up -is [hashtable]) {
            $ul = [string]$up['Language']
            if ((@('en', 'ar-EG') -contains $ul) -and (Test-Path -LiteralPath (Join-Path $AppRoot ("config\strings.$ul.json")))) { $cfgRes.Config.Language = $ul }
            if (@('system', 'light', 'dark') -contains [string]$up['Theme']) { $cfgRes.Config.Theme = [string]$up['Theme'] }
        }
    }
} catch { }
$lang = $cfgRes.Config.Language
$strings = Read-SallahaJson -Path (Join-Path $AppRoot ("config\strings.$lang.json"))
$stringsEn = Read-SallahaJson -Path (Join-Path $AppRoot 'config\strings.en.json')
function T([string]$Key, [object[]]$A = @()) { Get-SallahaString -Strings $strings -Fallback $stringsEn -Key $Key -FormatArgs $A }

# ---- guard: AppLocker/WDAC Constrained Language Mode blocks COM/.NET -> exit cleanly
if ([string]$ExecutionContext.SessionState.LanguageMode -ne 'FullLanguage') {
    Write-SallahaLog -LogDir $paths.Logs -Event 'language-mode' -Level 'error' -Data @{ mode = [string]$ExecutionContext.SessionState.LanguageMode }
    if ($SelfTest -or $CheckOnce) { Write-Output "FAIL: PowerShell LanguageMode is $($ExecutionContext.SessionState.LanguageMode). Sign the scripts / allow them in AppLocker-WDAC." }
    exit 3
}

# ================================================================ console modes (read-only)
if ($SelfTest -or $CheckOnce) {
    Write-Output "Sallaha self-test  (read-only: nothing is changed)"
    Write-Output ("PowerShell {0}, LanguageMode {1}, Apartment {2}" -f $PSVersionTable.PSVersion, $ExecutionContext.SessionState.LanguageMode, [Threading.Thread]::CurrentThread.ApartmentState)
    Write-Output ("Config valid: {0}" -f $cfgRes.Valid)
    foreach ($e in $cfgRes.Errors) { Write-Output "  CONFIG ERROR: $e" }
    foreach ($w in $cfgRes.Warnings) { Write-Output "  config warning: $w" }
    $plat = New-SallahaPlatform
    $ctx = New-SallahaContext -Config $cfgRes.Config -Paths $paths -Platform $plat
    $ctx.SampleDelayMs = 1000
    Write-Output "`n-- Proactive checks --"
    foreach ($f in @(Invoke-SallahaChecks -Context $ctx)) {
        $flag = 'ok  '; if ($f.Problem) { $flag = 'WARN' }
        Write-Output ("[{0}] {1,-9} {2}  -> {3}" -f $flag, $f.Check, $f.Detail, $f.Playbook)
    }
    if ($SelfTest) {
        Write-Output "`n-- Playbook diagnosis (Diagnose step only, read-only) --"
        $pbs = Import-SallahaPlaybooks -Dir (Join-Path $AppRoot 'src\playbooks')
        foreach ($id in ($pbs.Keys | Sort-Object)) {
            try {
                $d = & $pbs[$id].Diagnose $ctx
                $st = 'healthy'; if ($d.NeedsFix) { $st = 'NEEDS-FIX' }; if ($d.ContainsKey('NotApplicable') -and $d.NotApplicable) { $st = 'n/a' }; if ($d.ContainsKey('EscalateOnly') -and $d.EscalateOnly) { $st = 'NEEDS-IT' }
                Write-Output ("{0,-17} {1,-9} {2}" -f $id, $st, (@($d.Findings) -join ' | '))
            } catch { Write-Output ("{0,-17} ERROR     {1}" -f $id, $_.Exception.Message) }
        }
        Write-Output "`n-- Intent matcher --"
        $vocab = Read-SallahaJson -Path (Join-Path $AppRoot 'config\vocab.json')
        foreach ($s in @('outlook not opening', 'el net fasel', 'printer not printing', 'teams stuck on loading')) {
            $m = Find-SallahaIntent -Text $s -Vocab $vocab
            Write-Output ("{0} -> {1} ({2})" -f $m.Text, $m.Intent, $m.Status)
        }
        $wpf = 'not available'
        try { Import-Module (Join-Path $AppRoot 'ui\Sallaha.Wpf.psm1') -Force -DisableNameChecking; if (Test-SallahaWpf -AppRoot $AppRoot) { $wpf = 'available, window XAML parses' } } catch { $wpf = 'not available: ' + $_.Exception.Message }
        Write-Output "Window (WPF): $wpf"
        Write-Output "`nOutlook classic COM registered: $(Test-Path 'Registry::HKEY_CLASSES_ROOT\Outlook.Application')"
        Write-Output "Logs: $($paths.Logs)"
    }
    exit 0
}

# ================================================================ tray app
if ([Threading.Thread]::CurrentThread.GetApartmentState() -ne 'STA') {
    # WPF + Outlook COM need STA: relaunch ourselves correctly
    $self = Join-Path $AppRoot 'Sallaha.ps1'
    $relaunch = @('-NoProfile','-STA','-ExecutionPolicy','Bypass','-WindowStyle','Hidden','-File', ('"' + $self + '"'))
    if ($Show) { $relaunch += '-Show' }
    if ($WaitForExit) { $relaunch += '-WaitForExit' }
    if ($DryRun) { $relaunch += '-DryRun' }
    Start-Process -FilePath 'powershell.exe' -ArgumentList $relaunch -WindowStyle Hidden
    exit 0
}

$created = $false
$mutex = New-Object System.Threading.Mutex($true, ('Local\Sallaha.' + $env:USERNAME), [ref]$created)
$showEvent = New-Object System.Threading.EventWaitHandle($false, [System.Threading.EventResetMode]::AutoReset, ('Local\Sallaha.Show.' + $env:USERNAME))
if (-not $created) {
    # already running in this session: ask the running copy to show its window (Start Menu shortcut uses -Show)
    if ($Show) { [void]$showEvent.Set() }
    exit 0
}

# ---- the window (WPF) is the only UI; if it cannot start, the user is told and the error is logged for IT
$appVersion = ''; try { $appVersion = [string](Read-SallahaJson -Path (Join-Path $AppRoot 'version.json')).version } catch { }
Write-SallahaLog -LogDir $paths.Logs -Event 'start' -Data @{ version = $appVersion; configValid = $cfgRes.Valid; errors = $cfgRes.Errors; dryRun = [bool]($DryRun -or $cfgRes.Config.DryRun); ui = 'wpf' }
$uiArgs = @{ AppRoot = $AppRoot; Paths = $paths; CfgRes = $cfgRes; Strings = $strings; StringsEn = $stringsEn; ShowEvent = $showEvent; StopEvent = $stopEvent; DryRun = $DryRun; Show = $Show }
try {
    try {
        Import-Module (Join-Path $AppRoot 'ui\Sallaha.Wpf.psm1') -Force -DisableNameChecking -Global
        Start-SallahaUI @uiArgs
    } catch {
        $err = $_.Exception.GetType().FullName + ': ' + $_.Exception.Message
        Write-SallahaLog -LogDir $paths.Logs -Event 'ui-error' -Level 'error' -Data @{ where = 'start'; error = $err }
        try {
            Add-Type -AssemblyName System.Windows.Forms
            $msg = 'Sallaha could not open its window on this PC. Please contact IT; the details are in the log.'
            try { if ($strings -and $strings['ui.startFailed']) { $msg = [string]$strings['ui.startFailed'] } } catch { }
            [void][System.Windows.Forms.MessageBox]::Show($msg, 'Sallaha')
        } catch { }
    }
} finally {
    Write-SallahaLog -LogDir $paths.Logs -Event 'stop'
    try { $mutex.ReleaseMutex() } catch { }
    $mutex.Dispose()
}
