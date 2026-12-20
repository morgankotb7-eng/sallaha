<# After an install: checks the INSTALLED Sallaha v4 (read-only). Output: _results\install-v4.txt (no e-mail addresses are printed). #>
$ErrorActionPreference = 'Continue'
$root = Split-Path -Parent $PSScriptRoot
$out = Join-Path $root '_results\install-v4.txt'
"Sallaha v4 install check $(Get-Date -Format s)" | Out-File $out -Encoding utf8
function Note([string]$s) { ('{0:HH:mm:ss}  {1}' -f (Get-Date), $s) | Out-File $out -Append -Encoding utf8 }
$inst = Join-Path $env:LOCALAPPDATA 'Programs\Sallaha'; $data = Join-Path $env:LOCALAPPDATA 'Sallaha'
$ver = ''; try { $ver = (Get-Content (Join-Path $inst 'version.json') -Raw | ConvertFrom-Json).version } catch { }
Note "installed version: $ver"
foreach ($f in @('src\Sallaha.Ops.psm1', 'Sallaha.Update.ps1', 'src\playbooks\credentials.office.ps1', 'src\playbooks\office.resiliency.ps1', 'src\playbooks\devices.report.ps1', 'src\playbooks\updates.check.ps1', 'config\nocode\nc.teams-restart.json', 'uninstall.ps1')) { Note ("file {0}: {1}" -f $f, (Test-Path (Join-Path $inst $f))) }
# every installed program file must be byte-identical to this kit (the local config is the only file allowed to differ)
$kit = Join-Path $root 'app'; $same = 0; $diff = @()
foreach ($k in @(Get-ChildItem -LiteralPath $kit -Recurse -File -Force)) {
    $rel = $k.FullName.Substring($kit.Length + 1); if ($rel -ieq 'config\sallaha.config.json') { continue }
    $i = Join-Path $inst $rel
    if ((Test-Path -LiteralPath $i) -and (Get-FileHash -LiteralPath $i -Algorithm SHA256).Hash -eq (Get-FileHash -LiteralPath $k.FullName -Algorithm SHA256).Hash) { $same++ } else { $diff += $rel }
}
Note ("installed files identical to the kit: {0} of {1}{2}" -f $same, ($same + $diff.Count), $(if ($diff.Count) { ' DIFFERENT: ' + (($diff | Select-Object -First 10) -join ', ') } else { '' }))
$cfg = Join-Path $inst 'config\sallaha.config.json'
if (Test-Path $cfg) { $c = Get-Content $cfg -Raw | ConvertFrom-Json; $nt = 0; try { $nt = @($c.TicketTeams).Count } catch { }; Note ("config: ConfigVersion={0} DryRun={1} Language={2} teams={3} SiteName='{4}'" -f $c.ConfigVersion, $c.DryRun, $c.Language, $nt, $c.SiteName) }
$deadline = (Get-Date).AddSeconds(40); $ready = $null
while ((Get-Date) -lt $deadline) { try { $ready = Get-Content (Join-Path $data 'ready.json') -Raw | ConvertFrom-Json; if ($ready.version -eq $ver) { break } } catch { }; Start-Sleep -Seconds 2 }
if ($ready -and $ready.version -eq $ver) { Note ("ready.json: version={0} theme={1} at={2}" -f $ready.version, $ready.theme, $ready.at) } else { Note 'MISS ready.json with the installed version' }
$procs = @(Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" -ErrorAction SilentlyContinue | Where-Object { $_.CommandLine -like '*Programs\Sallaha\Sallaha.ps1*' })
Note ("running installed Sallaha processes: {0}" -f $procs.Count)
$old = @(Get-ChildItem (Join-Path $env:LOCALAPPDATA 'Programs') -Directory -Filter 'Sallaha*' -ErrorAction SilentlyContinue | ForEach-Object { $_.Name })
Note ("program folders: " + ($old -join ', '))
$log = Join-Path $data ('logs\sallaha-' + (Get-Date).ToString('yyyyMMdd', [Globalization.CultureInfo]::InvariantCulture) + '.jsonl')
$lines = @(); if (Test-Path $log) { $lines = @([System.IO.File]::ReadAllLines($log)) }
$idx = -1; for ($i = $lines.Count - 1; $i -ge 0; $i--) { if ($lines[$i] -like '*"event":"start"*') { $idx = $i; break } }
if ($idx -ge 0) { $after = @($lines[$idx..($lines.Count - 1)]); Note ("since the last start: ui-error={0} worker-error={1}" -f @($after | Where-Object { $_ -like '*"event":"ui-error"*' }).Count, @($after | Where-Object { $_ -like '*"event":"worker-error"*' }).Count)
    foreach ($e in @($after | Where-Object { $_ -like '*"event":"ui-error"*' -or $_ -like '*"event":"worker-error"*' } | Select-Object -First 5)) { Note ('  ' + ([regex]::Match($e, '"data":\{.*\}').Value)) } }
Note 'DONE'
