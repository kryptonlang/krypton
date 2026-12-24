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
# Usage (staged dir contains the 103 built test_*.exe, test_file_read.k,
# windows_arm64_gate.ps1, the fake IMAP/SMTP PowerShell fixtures, kweb.exe and
# the Windows ARM64 toolchain under toolchain\tc):
#   powershell -NoProfile -ExecutionPolicy Bypass -File windows_arm64_gate.ps1 -Dir C:\krypton_gate
# Exit 0 only when all 103 applicable tests pass (rc=0 and no [FAIL]/[SKIP]
# markers); writes RESULTS.txt in -Dir and ends with GATE: PASS / GATE: FAIL.

param(
    [string]$Dir = "C:\krypton_gate",
    [string]$Out = "",
    [int]$TimeoutSec = 120,
    [int]$ExpectedCount = 103
)

$ErrorActionPreference = "Stop"
if (-not (Test-Path -LiteralPath $Dir)) { Write-Error "gate dir not found: $Dir"; exit 2 }
if ($Out -eq "") { $Out = Join-Path $Dir "RESULTS.txt" }

$ExcludedDesign = @("test_objc_smoke", "test_objk_full")
$FileReadSource = Join-Path $Dir "test_file_read.k"
$ImapFixture = Join-Path $Dir "fake_imap.ps1"
$SmtpFixture = Join-Path $Dir "fake_smtp.ps1"
$ToolRoot = Join-Path $Dir "toolchain\tc"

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
$sourceOk = (Test-Path -LiteralPath $FileReadSource)
if (-not $sourceOk) {
    $lines.Add("ERROR: missing test_file_read.k source argument: " + $FileReadSource)
}
$fixturesOk = ((Test-Path -LiteralPath $ImapFixture) -and (Test-Path -LiteralPath $SmtpFixture))
if (-not $fixturesOk) {
    $lines.Add("ERROR: missing fake IMAP/SMTP fixture scripts in gate dir")
}

function Get-FreeTcpPort {
    $l = New-Object System.Net.Sockets.TcpListener([System.Net.IPAddress]::Loopback, 0)
    $l.Start()
    $port = $l.LocalEndpoint.Port
    $l.Stop()
    return $port
}

function Wait-TcpPort([int]$port, [int]$attempts = 50) {
    for ($i = 0; $i -lt $attempts; $i++) {
        try {
            $c = New-Object System.Net.Sockets.TcpClient
            $c.Connect("127.0.0.1", $port)
            $c.Close()
            return $true
        } catch {
            Start-Sleep -Milliseconds 100
        }
    }
    return $false
}

$ImapPort = 0
$SmtpPort = 0
$ImapProc = $null
$SmtpProc = $null
$FixtureError = $false
if ($fixturesOk) {
    $ImapPort = Get-FreeTcpPort
    $SmtpPort = Get-FreeTcpPort
    try {
        $ImapProc = Start-Process -FilePath "powershell.exe" -ArgumentList @("-NoProfile", "-ExecutionPolicy", "Bypass", "-File", ('"' + $ImapFixture + '"'), "-Port", "$ImapPort") -PassThru -WindowStyle Hidden
        $SmtpProc = Start-Process -FilePath "powershell.exe" -ArgumentList @("-NoProfile", "-ExecutionPolicy", "Bypass", "-File", ('"' + $SmtpFixture + '"'), "-Port", "$SmtpPort") -PassThru -WindowStyle Hidden
        if (-not (Wait-TcpPort $ImapPort) -or -not (Wait-TcpPort $SmtpPort)) {
            $FixtureError = $true
            $lines.Add("ERROR: fake IMAP/SMTP fixtures did not become ready (imap=$ImapPort smtp=$SmtpPort)")
        }
    } catch {
        $FixtureError = $true
        $lines.Add("ERROR: failed to start fake IMAP/SMTP fixtures: " + $_.Exception.Message)
    }
}

try {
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

        if ($name -eq "test_kapsuleui_mail_socam" -or $name -eq "test_kapsuleui_mail_app_socam") {
            $psi.EnvironmentVariables["PORT"] = "$ImapPort"
        }
        if ($name -eq "test_kapsuleui_mail_send_socam") {
            $psi.EnvironmentVariables["PORT"] = "$SmtpPort"
        }
        if ($name -eq "test_kweb_cli") {
            $oldPath = $psi.EnvironmentVariables["PATH"]
            if ($null -eq $oldPath) { $oldPath = $psi.EnvironmentVariables["Path"] }
            $psi.EnvironmentVariables["PATH"] = $Dir + ";" + $ToolRoot + ";" + $oldPath
            $psi.EnvironmentVariables["KRYPTON_ROOT"] = $ToolRoot
        }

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
                # Kill the process tree so timed-out tests cannot leave cmd.exe /
                # kweb.exe children holding stdout/stderr pipes or spinning CPU.
                try { & "$env:SystemRoot\System32\taskkill.exe" /PID $p.Id /T /F 2>$null | Out-Null } catch { }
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
} finally {
    if ($null -ne $ImapProc) { try { Stop-Process -Id $ImapProc.Id -Force -ErrorAction SilentlyContinue } catch { } }
    if ($null -ne $SmtpProc) { try { Stop-Process -Id $SmtpProc.Id -Force -ErrorAction SilentlyContinue } catch { } }
}

$lines.Add("applicable: " + $tests.Count + " (passed " + $passed + " / failed " + $failed + ")")
$lines.Add("excluded-by-design: " + ($ExcludedDesign -join ", ") + " (not failures; macOS-only Objective-C runtime/CoreFoundation; README M5)")
if ($excludedSeen.Count -gt 0) {
    $lines.Add("excluded PEs present (skipped): " + ($excludedSeen -join ", "))
}
$countOk = ($tests.Count -eq $ExpectedCount)
if ($countOk -and $sourceOk -and $fixturesOk -and (-not $FixtureError) -and $failed -eq 0 -and $passed -eq $tests.Count) { $lines.Add("GATE: PASS") } else { $lines.Add("GATE: FAIL") }
$lines | Out-File -LiteralPath $Out -Encoding ASCII
foreach ($l in $lines) { Write-Output $l }
if (-not $countOk -or -not $sourceOk -or -not $fixturesOk -or $FixtureError -or $failed -ne 0) { exit 1 }
exit 0
