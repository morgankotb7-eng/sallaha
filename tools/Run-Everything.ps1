# Runs the full test suite and the read-only self-test with Windows PowerShell 5.1 and saves the output to _results\.
$root = Split-Path -Parent $PSScriptRoot
$out = Join-Path $root '_results'
New-Item -ItemType Directory $out -Force | Out-Null
# only this script's own result files are replaced (other runs keep their results and log folders; no prompt)
foreach ($f in @('env.txt', 'tests.txt', 'selftest.txt', 'done.txt')) { Remove-Item -LiteralPath (Join-Path $out $f) -Force -ErrorAction SilentlyContinue }
Get-ChildItem $root -Recurse -File | Unblock-File -ErrorAction SilentlyContinue
$ps = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
"PSVersion $($PSVersionTable.PSVersion); LanguageMode $($ExecutionContext.SessionState.LanguageMode); ExecPolicy $(Get-ExecutionPolicy -List | Out-String)" | Out-File (Join-Path $out 'env.txt') -Encoding utf8
& $ps -NoProfile -ExecutionPolicy Bypass -File (Join-Path $root 'tests\Run-Tests.ps1') *>&1 | Out-File (Join-Path $out 'tests.txt') -Encoding utf8
"exit=$LASTEXITCODE" | Out-File (Join-Path $out 'tests.txt') -Encoding utf8 -Append
& $ps -NoProfile -ExecutionPolicy Bypass -File (Join-Path $root 'app\Sallaha.ps1') -SelfTest *>&1 | Out-File (Join-Path $out 'selftest.txt') -Encoding utf8
"exit=$LASTEXITCODE" | Out-File (Join-Path $out 'selftest.txt') -Encoding utf8 -Append
'DONE' | Out-File (Join-Path $out 'done.txt') -Encoding utf8
