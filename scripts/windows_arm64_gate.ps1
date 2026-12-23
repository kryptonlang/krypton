# Copyright 2026 The Krypton Authors.
# Licensed under the Apache License, Version 2.0 (see LICENSE or
# http://www.apache.org/licenses/LICENSE-2.0).
#
# scripts/windows_arm64_gate.ps1 -- Windows ARM64 parity gate runner (guest).
#
# Gate scope: tests/test_*.k minus the two macOS-only Objective-C runtime
# tests excluded by design:
#   test_objc_smoke, test_objk_full
# They call Apple's libobjc/CoreFoundation runtime (k:objc / head:objc),
# which does not exist on Windows (Apple-runtime interop is macOS-only per
# compiler/windows_arm64/README.md M5). They are recorded as
# excluded-by-design, not failures, and are not counted in the applicable
# gate. Windows Objective-K evidence is objkwin + test_libobjk_windows_arm64.
#
# Usage (staged dir contains the 103 built test_*.exe, test_file_read.k and
# windows_arm64_gate.ps1):
#   powershell -NoProfile -ExecutionPolicy Bypass -File windows_arm64_gate.ps1 -Dir C:\krypton_gate
# Exit 0 only when all 103 applicable tests pass (rc=0 and no [FAIL]/[SKIP]
# markers); writes RESULTS.txt in -Dir and ends with GATE: PASS / GATE: FAIL.

param(
    [string]$Dir = "C:\krypton_gate",
    [string]$Out = "",
    [int]$TimeoutSec = 30,
    [int]$ExpectedCount = 103
)

$ErrorActionPreference = "Stop"
if (-not (Test-Path -LiteralPath $Dir)) { Write-Error "gate dir not found: $Dir"; exit 2 }
if ($Out -eq "") { $Out = Join-Path $Dir "RESULTS.txt" }

$ExcludedDesign = @("test_objc_smoke", "test_objk_full")
$FileReadSource = Join-Path $Dir "test_file_read.k"

$all = Get-ChildItem -LiteralPath $Dir -Filter "test_*.exe" | Sort-Object Name
$excludedSeen = @()
$tests = @()
foreach ($f in $all) {
    $name = [System.IO.Path]::GetFileNameWithoutExtension($f.Name)
    if ($ExcludedDesign -contains $name) {
        $excludedSeen += $name
    } else {
        $tests += $f
    }
}

$lines = New-Object System.Collections.Generic.List[string]
$passed = 0
$failed = 0
$lines.Add("Windows ARM64 parity gate")
$lines.Add("dir: " + $Dir)
$lines.Add("excluded-by-design (not failures, not counted): " + ($ExcludedDesign -join ", "))
$lines.Add("applicable PEs found: " + $tests.Count + " (expected " + $ExpectedCount + ")")

if ($tests.Count -ne $ExpectedCount) {
    $lines.Add("ERROR: applicable PE count mismatch: found " + $tests.Count + ", expected " + $ExpectedCount)
}
if (-not (Test-Path -LiteralPath $FileReadSource)) {
    $lines.Add("ERROR: missing test_file_read.k source argument: " + $FileReadSource)
}

foreach ($f in $tests) {
    $name = [System.IO.Path]::GetFileNameWithoutExtension($f.Name)
    $argLine = ""
    if ($name -eq "test_file_read") { $argLine = '"' + $FileReadSource + '"' }
    if ($name -eq "test_script_k") { $argLine = "--force --mode=fast alpha" }

    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $f.FullName
    $psi.Arguments = $argLine
    $psi.WorkingDirectory = $Dir
    $psi.UseShellExecute = $false
    $psi.RedirectStandardInput = $true
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.CreateNoWindow = $true

    $p = New-Object System.Diagnostics.Process
    $p.StartInfo = $psi
    $outText = ""
    $errText = ""
    $timedOut = $false
    try {
        [void]$p.Start()
        $outTask = $p.StandardOutput.ReadToEndAsync()
        $errTask = $p.StandardError.ReadToEndAsync()
        try { $p.StandardInput.WriteLine("release test"); $p.StandardInput.Close() } catch { }
        $exited = $p.WaitForExit($TimeoutSec * 1000)
        if (-not $exited) {
            $timedOut = $true
            try { $p.Kill() } catch { }
            [void]$p.WaitForExit(5000)
        }
        if ($outTask.Wait(5000)) { $outText = $outTask.Result } else { $outText = "<stdout pipe did not close>" }
        if ($errTask.Wait(5000)) { $errText = $errTask.Result } else { $errText = "<stderr pipe did not close>" }
    } catch {
        $errText = "launch error: " + $_.Exception.Message
        $timedOut = $true
    }
    $rc = -1
    if (-not $timedOut) { $rc = $p.ExitCode }
    $combined = $outText + $errText
    $bad = $false
    if ($timedOut) { $bad = $true }
    if ($rc -ne 0) { $bad = $true }
    if ($combined -match "\[FAIL\]" -or $combined -match "\[SKIP\]") { $bad = $true }
    if ($combined -match "(?m)^FAIL ") { $bad = $true }
    if ($bad) {
        $failed += 1
        $lines.Add("FAIL " + $name + " rc=" + $rc + " timeout=" + $timedOut)
        if ($combined.Trim().Length -gt 0) {
            foreach ($l in ($combined -split "`r?`n")) { if ($l.Length -gt 0) { $lines.Add("  " + $l) } }
        }
    } else {
        $passed += 1
        $lines.Add("PASS " + $name + " rc=" + $rc)
    }
    try { $p.Dispose() } catch { }
}

$lines.Add("applicable: " + $tests.Count + " (passed " + $passed + " / failed " + $failed + ")")
$lines.Add("excluded-by-design: " + ($ExcludedDesign -join ", ") + " (not failures; macOS-only Objective-C runtime/CoreFoundation; README M5)")
if ($excludedSeen.Count -gt 0) {
    $lines.Add("excluded PEs present (skipped): " + ($excludedSeen -join ", "))
}
$countOk = ($tests.Count -eq $ExpectedCount)
$sourceOk = (Test-Path -LiteralPath $FileReadSource)
if ($countOk -and $sourceOk -and $failed -eq 0 -and $passed -eq $tests.Count) { $lines.Add("GATE: PASS") } else { $lines.Add("GATE: FAIL") }
$lines | Out-File -LiteralPath $Out -Encoding ASCII
foreach ($l in $lines) { Write-Output $l }
if (-not $countOk -or -not $sourceOk -or $failed -ne 0) { exit 1 }
exit 0
