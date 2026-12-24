# Windows ARM64 guest verification runbook (2.5.0)

Purpose: run the already-staged Windows ARM64 parity gate in the existing
`Windows 11 (1)` guest and collect evidence for the 103 applicable PEs.
**Latest guest verification: PASS 103/103 applicable** on 2026-12-24 in
`Windows 11 (1)` (UUID `{7f8a52b5-1734-4827-8c23-2670ec75672e}`):
`GUEST_GATE_RC=0`, `GATE: PASS`, `applicable: 103 (passed 103 / failed 0)`.
Exact RESULTS: `C:\krypton_gate_20261224_181254\RESULTS.txt`, **3219 bytes**,
sha256 `d06416adaac9b0df6f89f8d950869539ee8fe1b0991e32ae448065a7df7a5eb3`.
The 2026-12-24 host build gate is complete via a fixed-frontend clean
rebuild in `/tmp/winstage/verify_head_20261224_175912` (103/103 applicable
PEs built clean, ARM64 `0xaa64`, 0 sizing/drift warnings; includes frontend
gate re-run against clean HEAD `56ca38300588d4ed3b5d91f1fdd25b7e6e0e156b` on clean rebuild `7a4445495` (contains `0b3121271` and `2e90c68` ancestors plus `hasPrefix()` fix `dd1b230b3` and wide-int/typed-u64 fix `4fd16c81e`), rebuilt host
frontend/seed sha256
`aa7ff2ee66c6135ffc34a0359def7c813b737a702db0e7d3140d749735d2d30d`, and the
Windows UUID/script/fsx fixes `63a5bfa34` and `1413c2074`); details are
recorded in `docs/design/windows-parity-matrix.md`. Supplemental affected Phase C/closure/wide tests:
**18/18 PASS** (`phase_c_nested`, `phase_c_widths`, `phase_c_writes`, `be_byteslice`, `test_int_ceiling` included). Host run
log: `/tmp/winstage/GUEST_GATE_RUN_20261224_181252.log` (3284 bytes, sha256
`f0710f45f30c3949ff7d8b5b2adaffca1909f2a4936b11bed90d239311c157e4`).
2-arg closure stack-discipline regression `tests/closure_two_arg.k`: guest PASS
(RC=0, 1501 ms; PE sha256
`144b218569dc87c76528c18baf3281af976015716c2343814c4b485a13aaf870`; 20M
consumed + 5M discarded calls, `TWO_ARG_CLOSURE_PASS`); prior listed
stack-slot leak not reproducible.

Scope rules:
- Use only the existing guest named `Windows 11 (1)` (UUID
  `{7f8a52b5-1734-4827-8c23-2670ec75672e}`). Never create a VM, never use
  `Windows 11`, never touch Ghostty or the ISO.
- Do not run or build anything unless host disk is >= 20 GiB free and a guest
  window is available. Stop before touching the guest if any preflight fails.
- Do not change the exclusion list or add an Objective-C runtime. Only
  `test_objc_smoke` and `test_objk_full` are excluded-by-design (not failures,
  not counted). The applicable gate is **103 of 103**.

## Staged artifacts (host)

All paths are on the macOS host. Use these exact names and hashes from the
2026-12-24 staging packet:

| Artifact | Exact value |
|---|---|
| Host staging directory | `/tmp/winstage` |
| Staged gate directory | `/tmp/winstage/gate_final` (103 `test_*.exe` + support files, fixtures, `kweb.exe`, `toolchain/tc/` incl. stdlib; 272 archive entries) |
| Staged gate zip | `/tmp/winstage/krypton_gate_winarm64.zip` |
| Zip size / sha256 | `2344495` bytes / `99959a0028c62962f888c1947d4b4a69aeaf04d5e9b89d2197df04bdc0740c8e` |
| Zip contents | 103 `test_*.exe` + `test_file_read.k` + `windows_arm64_gate.ps1` + `fake_imap.ps1` + `fake_smtp.ps1` + `kweb.exe` + `toolchain/tc/{kcc-bin.exe,arm64_host.exe,stdlib/...}` + `MANIFEST.txt` + `README_GATE.txt` |
| Excluded PEs inside zip | none (`test_objc_smoke.exe` and `test_objk_full.exe` must be absent) |
| Gate runner inside zip | `windows_arm64_gate.ps1` sha256 `aecb1b2ff0d384014fe2b6f2ab14968d7608ab96b60bfd1e3f2b6a17f53c09b2` |
| Committed runner | `scripts/windows_arm64_gate.ps1` (same sha256) |
| Host guest helper | `/tmp/winstage/guest_fetch_and_run.ps1` sha256 `0b0f1d074ad522c1c6a175d9b277438fb03330bc6d29c16f4729c725c5fc76ef` |
| Host frontend used for rebuild | `/tmp/winstage/verify_head_20261224_175912/kcc-arm64-fresh` (now committed as `compiler/macos_arm64/kcc-arm64` / `bootstrap/kcc_seed_macos_aarch64`) sha256 `aa7ff2ee66c6135ffc34a0359def7c813b737a702db0e7d3140d749735d2d30d` |
| Staged toolchain `kcc-bin.exe` | `581120` bytes, sha256 `c00f8fd1d1f795569f0727a5ad9e17be03a4151f89b29fecde84ee386504064a` |
| Host HTTP helper | `/tmp/winstage/serve.sh` (serves `/tmp/winstage` on port 8471) |
| Guest download URLs | `http://10.211.55.2:8471/guest_fetch_and_run.ps1` and `http://10.211.55.2:8471/krypton_gate_winarm64.zip` |

The guest helper downloads the zip into a fresh `C:\krypton_gate_<timestamp>`
directory (never deletes existing directories), expands it, and runs
`windows_arm64_gate.ps1` with `-Dir <dir> -TimeoutSec 120` (runner default `-ExpectedCount 103`). The runner
starts guest-local PowerShell fake IMAP/SMTP fixtures on free loopback ports
for the three Socam fixture tests, sets PATH/KRYPTON_ROOT to the staged
Windows ARM64 toolchain for `test_kweb_cli`, writes `RESULTS.txt` into that
directory, and prints it to stdout.

## Preflight checks (host, macOS zsh)

Run these before resuming the guest. Every check must pass; if any fails, stop
and report the blocker instead of running the gate.

1. **Disk floor (>= 20 GiB free):**
   ```zsh
   df -g / | awk 'NR==2{print "free_GiB=" $4}'
   ```
   Required: `free_GiB` >= `20`. Record the exact value in evidence.

2. **Existing guest only:**
   ```zsh
   prlctl list -a
   ```
   Required: `Windows 11 (1)` with UUID
   `{7f8a52b5-1734-4827-8c23-2670ec75672e}` exists. `Windows 11`
   (`{8d16ed9a-1e83-455a-a396-b323d2614805}`) is not a gate target. If
   `Windows 11 (1)` is `suspended`, resume only that guest with
   `prlctl resume "Windows 11 (1)"`; if it is missing, stop. Never create or
   start a new VM. Before launching the gate, inspect the guest for stale
   high-CPU `test_*.exe`/probe loops left by earlier debugging and stop them;
   such orphan loops can starve the guest and cause false timeouts (observed
   2026-12-24: four leftover probe loops consumed all 4 cores; they were
   stopped before the clean 103/103 run). The runner kills timed-out test
   process trees and uses a 120 s per-test timeout.

3. **Staged artifacts and hashes:**
   ```zsh
   test -f /tmp/winstage/krypton_gate_winarm64.zip
   test -f /tmp/winstage/guest_fetch_and_run.ps1
   shasum -a 256 /tmp/winstage/krypton_gate_winarm64.zip
   shasum -a 256 /tmp/winstage/guest_fetch_and_run.ps1
   shasum -a 256 /tmp/winstage/gate_final/windows_arm64_gate.ps1
   stat -f %z /tmp/winstage/krypton_gate_winarm64.zip
   ```
   Required exact values:
   - zip sha256 = `99959a0028c62962f888c1947d4b4a69aeaf04d5e9b89d2197df04bdc0740c8e`
     and size = `2344495` bytes;
   - helper sha256 = `0b0f1d074ad522c1c6a175d9b277438fb03330bc6d29c16f4729c725c5fc76ef`;
   - runner sha256 = `aecb1b2ff0d384014fe2b6f2ab14968d7608ab96b60bfd1e3f2b6a17f53c09b2`.

4. **Zip integrity, counts, exclusions:**
   ```zsh
   unzip -t /tmp/winstage/krypton_gate_winarm64.zip | tail -1
   unzip -Z1 /tmp/winstage/krypton_gate_winarm64.zip | wc -l
   unzip -Z1 /tmp/winstage/krypton_gate_winarm64.zip | grep -c '^test_.*\.exe$'
   unzip -Z1 /tmp/winstage/krypton_gate_winarm64.zip | grep -E '^test_(objc_smoke|objk_full)\.exe$' || true
   ```
   Required: `No errors detected in compressed data`; `272` entries;
   `103` `test_*.exe` PEs; no excluded-by-design PE listed.

5. **HTTP staging server:**
   ```zsh
   /tmp/winstage/serve.sh
   curl -sI http://127.0.0.1:8471/krypton_gate_winarm64.zip | grep -i '^Content-Length:'
   ```
   Required: `Content-Length: 2344495`. `serve.sh` is idempotent and starts
   `python3 -m http.server 8471 --directory /tmp/winstage` only if :8471 is
   not already listening.

If `/tmp/winstage` or any hash is missing/different, stop and report the
mismatch; do not substitute a different zip or regenerate the gate on the
fly.

## One-paste host run (preflight -> existing guest -> gate -> host log)

When host disk is >= 20 GiB free and the guest window is approved, paste this
entire block into a host zsh shell. It exits before touching the guest if any
preflight fails, resumes only the existing `Windows 11 (1)` if suspended,
waits for guest exec readiness, downloads the helper in the guest, and runs
the gate. It writes the host log to
`/tmp/winstage/GUEST_GATE_RUN_<timestamp>.log`.

```zsh
set -euo pipefail
GUEST="Windows 11 (1)"
GUEST_UUID="7f8a52b5-1734-4827-8c23-2670ec75672e"
ZIP="/tmp/winstage/krypton_gate_winarm64.zip"
HELPER="/tmp/winstage/guest_fetch_and_run.ps1"
ZIP_SHA="99959a0028c62962f888c1947d4b4a69aeaf04d5e9b89d2197df04bdc0740c8e"
HELPER_SHA="0b0f1d074ad522c1c6a175d9b277438fb03330bc6d29c16f4729c725c5fc76ef"
RUNNER_SHA="aecb1b2ff0d384014fe2b6f2ab14968d7608ab96b60bfd1e3f2b6a17f53c09b2"

free=$(df -g / | awk 'NR==2{print $4}')
echo "preflight: free_GiB=$free floor=20"
[ "$free" -ge 20 ] || { echo "BLOCKED: host disk below 20 GiB floor"; exit 1; }

test -f "$ZIP" && test -f "$HELPER"
[ "$(shasum -a 256 "$ZIP" | awk '{print $1}')" = "$ZIP_SHA" ] || { echo "BLOCKED: zip sha256 mismatch"; exit 1; }
[ "$(shasum -a 256 "$HELPER" | awk '{print $1}')" = "$HELPER_SHA" ] || { echo "BLOCKED: helper sha256 mismatch"; exit 1; }
[ "$(stat -f %z "$ZIP")" = "2344495" ] || { echo "BLOCKED: zip size mismatch"; exit 1; }
unzip -t "$ZIP" >/dev/null || { echo "BLOCKED: unzip -t failed"; exit 1; }
[ "$(unzip -Z1 "$ZIP" | wc -l | tr -d ' ')" = "272" ] || { echo "BLOCKED: archive entry count != 272"; exit 1; }
[ "$(unzip -Z1 "$ZIP" | grep -c '^test_.*\.exe$' || true)" = "103" ] || { echo "BLOCKED: PE count != 103"; exit 1; }
if unzip -Z1 "$ZIP" | grep -Eq '^test_(objc_smoke|objk_full)\.exe$'; then echo "BLOCKED: excluded-by-design PE present"; exit 1; fi
[ "$(shasum -a 256 /tmp/winstage/gate_final/windows_arm64_gate.ps1 | awk '{print $1}')" = "$RUNNER_SHA" ] || { echo "BLOCKED: staged runner sha256 mismatch"; exit 1; }

/tmp/winstage/serve.sh
curl -fsS -I http://127.0.0.1:8471/krypton_gate_winarm64.zip | grep -qi '^Content-Length: 2344495' || { echo "BLOCKED: HTTP zip Content-Length mismatch"; exit 1; }

guest_line=$(prlctl list -a | grep -F "$GUEST_UUID" || true)
[ -n "$guest_line" ] || { echo "BLOCKED: existing $GUEST ($GUEST_UUID) not found"; exit 1; }
echo "$guest_line" | grep -qF "$GUEST" || { echo "BLOCKED: guest name/UUID mismatch"; exit 1; }
if echo "$guest_line" | grep -q 'suspended'; then prlctl resume "$GUEST"; fi
prlctl list -a | grep -F "$GUEST_UUID" | grep -q 'running' || { echo "BLOCKED: $GUEST not running"; exit 1; }
ready=0
for i in $(seq 1 30); do
  if prlctl exec "$GUEST" cmd.exe /c ver >/dev/null 2>&1; then ready=1; break; fi
  sleep 2
done
[ "$ready" = "1" ] || { echo "BLOCKED: $GUEST exec not ready after resume"; exit 1; }

stamp=$(date +%Y%m%d_%H%M%S)
log="/tmp/winstage/GUEST_GATE_RUN_${stamp}.log"
prlctl exec "$GUEST" powershell.exe -NoProfile -ExecutionPolicy Bypass -Command 'for($i=0;$i -lt 10;$i++){try{Invoke-WebRequest -Uri "http://10.211.55.2:8471/guest_fetch_and_run.ps1" -OutFile "C:\guest_fetch_and_run.ps1" -UseBasicParsing;break}catch{Start-Sleep 2}}; powershell.exe -NoProfile -ExecutionPolicy Bypass -File "C:\guest_fetch_and_run.ps1"' | tee "$log"
echo "HOST_LOG=$log"
```

If `prlctl exec` returns before the guest gate finishes or the host command
times out, **do not rerun the gate**. Inspect the guest for the fresh
`C:\krypton_gate_<timestamp>` directory and its `RESULTS.txt` (the helper
prints `GUEST_GATE_DIR=...` at the end if stdout was captured; otherwise pick
the newest `C:\krypton_gate_*` created by this run):

```zsh
prlctl exec "Windows 11 (1)" powershell.exe -NoProfile -ExecutionPolicy Bypass -Command 'Get-ChildItem -Path "C:\" -Directory -Filter "krypton_gate_*" | Sort-Object LastWriteTime -Descending | Select-Object -First 1 | ForEach-Object { $r = Join-Path $_.FullName "RESULTS.txt"; Write-Output ("LATEST_GATE_DIR=" + $_.FullName); if (Test-Path -LiteralPath $r) { Get-Content -Raw -LiteralPath $r } else { Write-Output "NO_RESULTS_YET" } }'
```

## Pass/fail criteria for all 103 applicable PEs

The runner (`windows_arm64_gate.ps1`) uses:
- `-ExpectedCount 103` (105 `tests/test_*.k` minus `test_objc_smoke` and
  `test_objk_full` excluded-by-design);
- `-TimeoutSec 120` per test, working directory = the guest gate directory;
- stdin line `release test` for every test (`test_readline` requires stdin);
- `--force --mode=fast alpha` for `test_script_k`;
- `"<gate dir>\test_file_read.k"` as the source argument for `test_file_read`
  (the source is staged in the zip; without it that test would print `[SKIP]`
  and fail the gate);
- exclusion handling: `test_objc_smoke` and `test_objk_full` are never counted
  as failures; if present in the directory they are skipped and logged, but
  the staged zip must not contain them.

**PASS (all must hold):**
1. Preflight above passed (disk >= 20 GiB, exact zip/helper/runner hashes,
   zip size 2,341,181, `unzip -t` clean, 272 entries, 103 PEs, no excluded PE,
   HTTP Content-Length 2344495, existing `Windows 11 (1)` running).
2. Helper output shows `GUEST_GATE_DIR=C:\krypton_gate_<timestamp>` and
   `GUEST_GATE_RC=0`.
3. Runner output shows:
   - `applicable PEs found: 103 (expected 103)`;
   - `applicable: 103 (passed 103 / failed 0)`;
   - `excluded-by-design: test_objc_smoke, test_objk_full (not failures; macOS-only Objective-C runtime/CoreFoundation; README M5)`;
   - `GATE: PASS`;
   - no `FAIL ` result lines and no `ERROR:` lines.
   Observed 2026-12-24: `C:\krypton_gate_20261224_181254\RESULTS.txt`,
   3219 bytes, sha256
   `d06416adaac9b0df6f89f8d950869539ee8fe1b0991e32ae448065a7df7a5eb3`.
4. All 103 applicable tests individually have a `PASS <name> rc=0` line.
   `excluded PEs present (skipped): ...` should be absent; excluded-by-design
   tests are never failures and never counted.

**FAIL (any one makes the gate red):**
- Any preflight failure (disk < 20 GiB, missing/wrong hash/size/entry count,
  wrong guest, or HTTP mismatch) -- stop before guest execution.
- Helper failure: download fails after 10 retries (`exit 20`), runner missing
  after expand (`exit 21`), or `GUEST_GATE_RC` is nonzero.
- `applicable PEs found` != 103, missing `test_file_read.k`, or `ERROR:` line.
- Any applicable PE times out (> 120 s), fails to launch, exits with rc != 0,
  or its combined stdout/stderr contains `[FAIL]`, `[SKIP]`, or a line
  starting `FAIL ` (the runner treats these markers as failures even if rc=0).
- `GATE: FAIL`, `failed > 0`, or `passed != 103`.
- `test_objc_smoke` and `test_objk_full` are **not** failure cases and are not
  counted; do not mask any other failure by editing the exclusion list. Any
  non-excluded failure is a real gate failure: preserve the exact `FAIL`
  block (test name, rc, timeout flag, captured stdout/stderr) in the report
  and do not update matrix rows to PASS.

## Evidence to collect and report back

Record all of the following after the run:
1. **Run metadata:** date/time, host disk free GiB from preflight, exact
   `prlctl list -a` line for `Windows 11 (1)` (status/name/UUID), and repo HEAD
   at run time.
2. **Preflight artifacts:** zip sha256 `99959a0028c62962f888c1947d4b4a69aeaf04d5e9b89d2197df04bdc0740c8e`
   and size `2344495`; `unzip -t` result; entry counts `272` / `103 PEs`;
   absence of excluded PEs; helper sha256 `0b0f1d074ad522c1c6a175d9b277438fb03330bc6d29c16f4729c725c5fc76ef`;
   runner sha256 `aecb1b2ff0d384014fe2b6f2ab14968d7608ab96b60bfd1e3f2b6a17f53c09b2`;
   HTTP `Content-Length: 2344495`.
3. **Guest result lines:** `GUEST_GATE_DIR=...`, `GUEST_GATE_RC=...`,
   `applicable PEs found: ...`, `applicable: ... (passed ... / failed ...)`,
   exclusion line(s), `GATE: PASS` or `GATE: FAIL`, and `HOST_LOG=...` path.
4. **`RESULTS.txt`:** copy the guest `C:\krypton_gate_<timestamp>\RESULTS.txt`
   back to the host (timestamped host file) or attach full contents, including
   its path, byte size, and sha256; include every `FAIL` block verbatim if
   any. The guest can print the path/hash/content with:
   ```zsh
   prlctl exec "Windows 11 (1)" powershell.exe -NoProfile -ExecutionPolicy Bypass -Command '$d = "C:\krypton_gate_<timestamp>"; $r = Join-Path $d "RESULTS.txt"; $h = (Get-FileHash -Algorithm SHA256 -LiteralPath $r).Hash.ToLower(); $s = (Get-Item -LiteralPath $r).Length; Write-Output ("RESULTS=" + $r); Write-Output ("RESULTS_BYTES=" + $s); Write-Output ("RESULTS_SHA256=" + $h); Get-Content -Raw -LiteralPath $r'
   ```
   Replace `<timestamp>` with the exact value from `GUEST_GATE_DIR` printed by
   the helper; do not delete old gate directories.
5. **Matrix update (only after observing the guest run):** if and only if all
   103 applicable tests pass, update the per-PE inventory in
   `docs/design/windows-parity-matrix.md` from `guest-unverified` to observed
   PASS with the run date and exact counts, and update the gate bullet to
   "guest-verified 103/103". If any non-excluded test fails, record the exact
   failed test(s)/rc/output and keep the matrix honest (failed status, not
   PASS); report the failure and blocker.

## Stop conditions

- Host disk < 20 GiB free -> stop before resuming the guest; report exact
  `free_GiB` and that no guest/build was run.
- `Windows 11 (1)` missing or not resumable -> stop; never create/start a
  different VM.
- Any staged hash/size/count mismatch or missing `/tmp/winstage` artifact ->
  stop; report the exact mismatch and do not substitute artifacts.
- Guest download failure persists after helper retries, or gate reports
  `GATE: FAIL` -> capture the full guest log and `RESULTS.txt` (if written),
  report the exact failed tests, and leave matrix statuses unverified/failed.
