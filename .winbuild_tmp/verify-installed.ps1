$ErrorActionPreference = 'Continue'
Write-Output ("arch=" + $env:PROCESSOR_ARCHITECTURE)
Write-Output ("PATH=" + $env:PATH)
$cands = @()
if (Test-Path 'C:\krypton\kcc.exe') { $cands += 'C:\krypton\kcc.exe' }
if (Test-Path 'C:\krypton\kcc-bin.exe') { $cands += 'C:\krypton\kcc-bin.exe' }
Get-ChildItem 'C:\krypton-build250\kcc*.exe' -ErrorAction SilentlyContinue | ForEach-Object { $cands += $_.FullName }
$cmd = Get-Command kcc -ErrorAction SilentlyContinue
if ($cmd) { Write-Output ("PATH-kcc=" + $cmd.Source); $cands += $cmd.Source }
foreach ($c in ($cands | Select-Object -Unique)) {
    Write-Output ("== " + $c)
    & $c --version 2>&1 | ForEach-Object { Write-Output ("  " + $_) }
    Write-Output ("  exit=" + $LASTEXITCODE)
}
Write-Output ("build250-exists=" + (Test-Path 'C:\krypton-build250'))
Write-Output ("iscc=" + (Test-Path 'C:\Program Files (x86)\Inno Setup 6\ISCC.exe'))
