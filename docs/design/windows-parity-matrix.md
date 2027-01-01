# Windows ARM64 parity matrix

Measured against the macOS-native pipeline. Runtime entries were actually run
in the Windows 11 ARM64 guest; compile-only entries are marked as such.

## Windows ARM64 parity gate (2.5.0)

Applicability: the `tests/test_*.k` corpus (109 files, current tree, re-checked
2026-12-30 from disk) minus two macOS-only Objective-C runtime tests
**excluded by design** (not failures):

- `test_objc_smoke`
- `test_objk_full`

Both tests require Apple's Objective-C runtime (libobjc/CoreFoundation; `k:objc`
and, in `test_objc_smoke`, `head:objc`): `objc_getClass`, `class_getName`,
`class_addMethod`, `objc_registerClassPair`, selector lookup/message sends,
autorelease pools, and zeroing weak references. No Objective-C runtime or
CoreFoundation exists on Windows; Apple-runtime interop stays macOS-only per
`compiler/windows_arm64/README.md` M5. These two tests are therefore recorded
as excluded-by-design and are not counted in the Windows parity gate. No
Windows Objective-C runtime is being built. Windows Objective-K evidence
remains `stdlib/objkwin.k` + `tests/test_libobjk_windows_arm64.k`.

- Applicable corpus (current tree, 2026-12-30 disk count): **107** (109 `tests/test_*.k` − 2 excluded-by-design).
- New on disk since the 2026-12-24 gate snapshot (not covered by the 103-row
  inventory below, guest not re-run — guest execution blocked on Brian's x64-emulation
  restore): `test_crypto_suite`, `test_import`, `test_kapsuleui_crystal`, `test_sha256`.
- Windows parity gate (historical snapshot, 2026-12-24, fresh clean rebuild from
  committed HEAD in `/tmp/winstage/verify_head_20261224_175912`): **103 of 103
  applicable built clean** (0 failed; 0 sizing/drift warnings; all 103 PE headers
  verified ARM64 `0xaa64`). Evidence paths/names below are the 2026-12-24 record;
  the `/tmp/winstage/...` artifacts and the guest `C:\krypton_gate_20261224_185019\RESULTS.txt`
  are not present on this host and guest execution was NOT retried (blocked).
  The final full guest gate re-run was against committed code HEAD
  `e52cf6f100c8d044b15bbd3146fbfecb11cf5226` (verified present in this repo)
  (the repo advanced only by docs-only commits `e436f690c`/`da6928e27`/`dc3dedc63`
  during the run; verified present; no compiler or test changes) on the packet
  rebuilt with the Windows ARM64 rawFree/rawRealloc backend fix, containing the
  requested `0b3121271` and `2e90c68` ancestors plus compiler fixes `dd1b230b3`
  and `4fd16c81e`. The Phase C struct/type scan gap was fixed in `compiler/compile.k`
  with a portable `hasPrefix()` (commit `dd1b230b3`) replacing dead
  `startsWith(...) == "1"` checks that disabled the scans on the Mach-O-built
  host frontend, and default 64-bit tagged ints + typed-u64 raw-memory lowering
  (commit `4fd16c81e`); rebuilt host frontend/seed sha256
  `aa7ff2ee66c6135ffc34a0359def7c813b737a702db0e7d3140d749735d2d30d`. All 103
  test PEs and `kcc-bin.exe` (`581120` B, sha256
  `c00f8fd1d1f795569f0727a5ad9e17be03a4151f89b29fecde84ee386504064a`) were
  rebuilt clean against the fresh backend host
  (`/tmp/winstage/verify_raw_20261224_182406/arm64_host_host`, sha256
  `10a016f0e009886539dc2bb0929a12821e9ba2ed06b0eb71ce60650ac4cf6c68`); the
  Windows UUID/script/fsx fixes (`63a5bfa34`, `1413c2074`) remain included.
  Mail-test imports were built against a stable `KRYPTON_ROOT` snapshot
  (`/tmp/winstage/kroot_head/krypton`: git HEAD `stdlib` + sibling `socam`);
  the other lane's uncommitted truncated `stdlib/kapsuleui/mail.k` was neither
  used nor modified.
- Guest runtime verification of the 103 applicable PEs (historical 2026-12-24):
  **guest-verified 103/103 PASS** in the existing `Windows 11 (1)` guest (UUID
  `{7f8a52b5-1734-4827-8c23-2670ec75672e}`) on 2026-12-24:
  `GUEST_GATE_RC=0`, `GATE: PASS`, `applicable PEs found: 103 (expected 103)`,
  `applicable: 103 (passed 103 / failed 0)`.
  Exact RESULTS: `C:\krypton_gate_20261224_185019\RESULTS.txt`, **3219 bytes**, sha256
  `9eb40c23d54c70789859d78e93e721c5aef746c83a61ae2a51a513fae464a86a`.
  Host run log: `/tmp/winstage/GUEST_GATE_RUN_20261224_185018.log` (3284 bytes,
  sha256 `b856dd467f8726c9e5523b88b8108e6d613efd0da830c89de02889a2466a2974`).
  Staged gate packet: `/tmp/winstage/krypton_gate_winarm64.zip` (2345653 bytes,
  sha256 `2611393bd72438950c710937dd607220ccb5574d15bbc52456186a1bc05519b4`).
  Guest runner: `scripts/windows_arm64_gate.ps1` (same exclusion list, starts
  guest-local fake IMAP/SMTP PowerShell fixtures on free loopback ports,
  asserts 103 applicable PEs are present, prints `excluded-by-design` and
  `GATE: PASS/FAIL`; default per-test timeout 120 s and timed-out test process
  trees are killed).
- 2026-12-30 re-verification (host-side, no guest): corpus count/exclusions
  re-counted from disk (109 tests, 2 excluded = 107 applicable). The 2026-12-24
  103/103 guest/build evidence is historical and its referenced artifact paths
  are not present on this host; guest execution not retried (blocked). Therefore
  the "103/103 PASS" claim is **historical-snapshot evidence only** for the
  2026-12-24 corpus, not a current-corpus gate result. Four current tests are
  un-gated by that snapshot: `test_crypto_suite`, `test_import`,
  `test_kapsuleui_crystal`, `test_sha256` (DEFECT: coverage gap, platform
  Windows ARM64 guest gate).
- Affected Phase C/closure/wide tests (supplemental guest run outside the 103
  `test_*.k` gate): **18/18 PASS** (`be_byteslice`, `closures`,
  `lambda_higher`, `lambda_native`, `lambda_typed_param`, all 14
  `phase_c_*` including `phase_c_widths` and `phase_c_writes`,
  `test_int_ceiling`; all guest `rc=0`, zero `[FAIL]`). `phase_c_nested` now
  prints all 7 expected offsets; `phase_c_widths`/`phase_c_writes` now compile
  and pass with the default 64-bit literal ceiling and typed-u64 raw memory
  lowering; `be_byteslice` verifies `0x123456789ABCDEF0` at guest runtime.
- Closure stack-discipline item closed: `tests/closure_two_arg.k` guest PASS
  (RC=0, 1501 ms; PE sha256
  `144b218569dc87c76528c18baf3281af976015716c2343814c4b485a13aaf870`) with
  20M consumed 2-arg calls (`consumed=20000016`), 5M discarded 2-arg calls,
  `apply2=39`, `twice2=76`, sentinel `keep=97531`, final
  `TWO_ARG_CLOSURE_PASS`. No stack-slot leak/pointer drift reproduced.
- Raw-memory parity item closed: `rawFree`/`rawRealloc` implemented in
  `compiler/windows_arm64/arm64.k` (`rawAlloc` remains GC-managed via `sAlloc`).
  Failing-first tests now build and guest PASS:
  `type_anno_parse` (`a=5 b=hello c=1`, PE sha256
  `7131d524750c4ccd3284452d8ff771290aeda15c546ad4db3742d9d38d6c6d32`) and
  `raw_alloc_realloc` (`p0=12345 p8=67890`, `q0=12345 q8=67890`,
  `q16=24680`, `RAW_ALLOC_REALLOC_PASS`, PE sha256
  `c9acc6c2a064698e942d221c52146700004b1620e63883aa788f7b03c54aa8f9`);
  `sanity_raw` and `test_threads_slice12` (`SLICE12 PASS`) also pass.
  Rebuilt toolchain `arm64_host.exe`: `720896` bytes, sha256
  `cb9a49d6872c46630904b44ed6c58f2aadd1711f778c71cd9691eb9b3c2358bb`.
- LSP Windows ARM64 parity item closed: native `lsp/kls.k` builds cleanly to
  `kls.exe` (`182784` bytes, sha256
  `9ecc6b343b1a2c5ff67595c99688b87f0cbeacf436213a8bfaed5eb8f8a8137a`) and was
  guest-verified over the LSP wire protocol: `initialize` → 3 bad-buffer
  diagnostics → 0 diagnostics after `didChange` → 6 symbols (including
  `excite`, `main`, `just run`) → 263 completion items (including `environ` and
  the full `buf*` family) → `shutdown`/`exit`; 6 response frames, stdout 14949
  bytes sha256 `1500ea99cdca4b89db6676fce724c8c1f6f1173320080b37d397dde391d59cab`,
  stderr 284 bytes sha256
  `37057fa1d2ac78c5da2e2e5b19c137d8b74b367e58b243cade758b9702def180`.
  Failing-first module test `lsp/test_kls_parity.k` pre-fix PE (`124928` B,
  sha256 `c5a3161455370391c68d2c57a01747f7f86c374b983e4163fdf93540ba49714b`)
  failed `[FAIL] excite entry symbol` (output sha256
  `515831e1a05fd026520383f0e044f865682383fe763bfdb57785bc9f0dc4600a`); after
  the fix the PE (`128512` B, sha256
  `a87fc871ab8d11ceba544633495f7973c5721a269f05b8daddd59ebf5227dcfa`) guest
  PASSes 28/28 checks with `LSP_KLS_PARITY_PASS` (output sha256
  `ee3d150bb17160dd860f16d419bb383aa313f62fa7bd9d43f3c05b8a90d0aa88`).
  Entry detection now accepts `excite`, optional `excite <name>`, `main`, and
  `just run`/`go run` while leaving `func main()`/`func excite()` as Function
  symbols; completion keywords are 45 and builtins are 216 (full
  `compiler/compile.k` table plus legacy helper names).

### Excluded-by-design tests (2; not failures, not counted in the 103)

| Test | Gate classification | Exact reason |
|---|---|---|
| `test_objc_smoke` | **excluded-by-design** (not a failure; not counted) | Requires Apple Objective-C runtime/libobjc/CoreFoundation (`k:objc`, `head:objc`); no Objective-C runtime or CoreFoundation exists on Windows; Apple-runtime interop is macOS-only (`compiler/windows_arm64/README.md` M5); no Windows Objective-C runtime is being built. |
| `test_objk_full` | **excluded-by-design** (not a failure; not counted) | Requires Apple Objective-C runtime/libobjc/CoreFoundation (`k:objc`, `k:objk`); unavailable on Windows; Windows Objective-K evidence is `stdlib/objkwin.k` + `tests/test_libobjk_windows_arm64.k`. |

### Applicable PE inventory (103 of 103) — every entry guest-verified PASS

Host PE build gate: **103/103 applicable built clean** in the fixed-frontend
rebuild (`/tmp/winstage/verify_head_20261224_175912` frontend +
`/tmp/winstage/verify_raw_20261224_182406` backend/PE rebuild, rawFree/rawRealloc
included; final full gate at committed code HEAD `e52cf6f10`, 2026-12-24; all
PE headers ARM64 `0xaa64`; 0 sizing/drift warnings; host frontend sha256
`aa7ff2ee66c6135ffc34a0359def7c813b737a702db0e7d3140d749735d2d30d`). Guest
runtime: **every PE entry below passed** in the 2026-12-24 guest run
(`C:\krypton_gate_20261224_185019\RESULTS.txt`, 3219 bytes, sha256
`9eb40c23d54c70789859d78e93e721c5aef746c83a61ae2a51a513fae464a86a`):

| # | Test (PE) | Host PE build | Guest runtime | Exact reason |
|---:|---|---|---|---|
| 1 | `test_arithmetic` (58880 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_185019\RESULTS.txt` (3219 B, sha256 `9eb40c23d54c70789859d78e93e721c5aef746c83a61ae2a51a513fae464a86a`). |
| 2 | `test_array` (61440 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_185019\RESULTS.txt` (3219 B, sha256 `9eb40c23d54c70789859d78e93e721c5aef746c83a61ae2a51a513fae464a86a`). |
| 3 | `test_bool_vals` (56320 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_185019\RESULTS.txt` (3219 B, sha256 `9eb40c23d54c70789859d78e93e721c5aef746c83a61ae2a51a513fae464a86a`). |
| 4 | `test_booleans` (62976 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_185019\RESULTS.txt` (3219 B, sha256 `9eb40c23d54c70789859d78e93e721c5aef746c83a61ae2a51a513fae464a86a`). |
| 5 | `test_buffer` (56320 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_185019\RESULTS.txt` (3219 B, sha256 `9eb40c23d54c70789859d78e93e721c5aef746c83a61ae2a51a513fae464a86a`). |
| 6 | `test_bytes` (103936 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_185019\RESULTS.txt` (3219 B, sha256 `9eb40c23d54c70789859d78e93e721c5aef746c83a61ae2a51a513fae464a86a`). |
| 7 | `test_bytes_win` (100352 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_185019\RESULTS.txt` (3219 B, sha256 `9eb40c23d54c70789859d78e93e721c5aef746c83a61ae2a51a513fae464a86a`). |
| 8 | `test_chained_calls` (56832 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_185019\RESULTS.txt` (3219 B, sha256 `9eb40c23d54c70789859d78e93e721c5aef746c83a61ae2a51a513fae464a86a`). |
| 9 | `test_choc_dispatch` (255488 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_185019\RESULTS.txt` (3219 B, sha256 `9eb40c23d54c70789859d78e93e721c5aef746c83a61ae2a51a513fae464a86a`). |
| 10 | `test_comparison` (57344 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_185019\RESULTS.txt` (3219 B, sha256 `9eb40c23d54c70789859d78e93e721c5aef746c83a61ae2a51a513fae464a86a`). |
| 11 | `test_complex_expr` (58368 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_185019\RESULTS.txt` (3219 B, sha256 `9eb40c23d54c70789859d78e93e721c5aef746c83a61ae2a51a513fae464a86a`). |
| 12 | `test_conpty_win` (138240 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_185019\RESULTS.txt` (3219 B, sha256 `9eb40c23d54c70789859d78e93e721c5aef746c83a61ae2a51a513fae464a86a`). |
| 13 | `test_count` (55296 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_185019\RESULTS.txt` (3219 B, sha256 `9eb40c23d54c70789859d78e93e721c5aef746c83a61ae2a51a513fae464a86a`). |
| 14 | `test_datetime` (80384 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_185019\RESULTS.txt` (3219 B, sha256 `9eb40c23d54c70789859d78e93e721c5aef746c83a61ae2a51a513fae464a86a`). |
| 15 | `test_defer` (55808 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_185019\RESULTS.txt` (3219 B, sha256 `9eb40c23d54c70789859d78e93e721c5aef746c83a61ae2a51a513fae464a86a`). |
| 16 | `test_division` (57344 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_185019\RESULTS.txt` (3219 B, sha256 `9eb40c23d54c70789859d78e93e721c5aef746c83a61ae2a51a513fae464a86a`). |
| 17 | `test_dll_exports` (54784 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_185019\RESULTS.txt` (3219 B, sha256 `9eb40c23d54c70789859d78e93e721c5aef746c83a61ae2a51a513fae464a86a`). |
| 18 | `test_edge_cases` (58368 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_185019\RESULTS.txt` (3219 B, sha256 `9eb40c23d54c70789859d78e93e721c5aef746c83a61ae2a51a513fae464a86a`). |
| 19 | `test_empty_string` (56832 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_185019\RESULTS.txt` (3219 B, sha256 `9eb40c23d54c70789859d78e93e721c5aef746c83a61ae2a51a513fae464a86a`). |
| 20 | `test_enum` (56320 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_185019\RESULTS.txt` (3219 B, sha256 `9eb40c23d54c70789859d78e93e721c5aef746c83a61ae2a51a513fae464a86a`). |
| 21 | `test_enum_exhaustive` (59392 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_185019\RESULTS.txt` (3219 B, sha256 `9eb40c23d54c70789859d78e93e721c5aef746c83a61ae2a51a513fae464a86a`). |
| 22 | `test_enum_payload` (66560 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_185019\RESULTS.txt` (3219 B, sha256 `9eb40c23d54c70789859d78e93e721c5aef746c83a61ae2a51a513fae464a86a`). |
| 23 | `test_env_ops` (55808 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_185019\RESULTS.txt` (3219 B, sha256 `9eb40c23d54c70789859d78e93e721c5aef746c83a61ae2a51a513fae464a86a`). |
| 24 | `test_exec` (54272 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_185019\RESULTS.txt` (3219 B, sha256 `9eb40c23d54c70789859d78e93e721c5aef746c83a61ae2a51a513fae464a86a`). |
| 25 | `test_exec_concat` (54272 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_185019\RESULTS.txt` (3219 B, sha256 `9eb40c23d54c70789859d78e93e721c5aef746c83a61ae2a51a513fae464a86a`). |
| 26 | `test_exec_let` (54272 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_185019\RESULTS.txt` (3219 B, sha256 `9eb40c23d54c70789859d78e93e721c5aef746c83a61ae2a51a513fae464a86a`). |
| 27 | `test_exec_min` (54272 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_185019\RESULTS.txt` (3219 B, sha256 `9eb40c23d54c70789859d78e93e721c5aef746c83a61ae2a51a513fae464a86a`). |
| 28 | `test_exec_pre` (54272 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_185019\RESULTS.txt` (3219 B, sha256 `9eb40c23d54c70789859d78e93e721c5aef746c83a61ae2a51a513fae464a86a`). |
| 29 | `test_exec_print` (54272 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_185019\RESULTS.txt` (3219 B, sha256 `9eb40c23d54c70789859d78e93e721c5aef746c83a61ae2a51a513fae464a86a`). |
| 30 | `test_exec_t2` (54272 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_185019\RESULTS.txt` (3219 B, sha256 `9eb40c23d54c70789859d78e93e721c5aef746c83a61ae2a51a513fae464a86a`). |
| 31 | `test_exec_twice` (54272 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_185019\RESULTS.txt` (3219 B, sha256 `9eb40c23d54c70789859d78e93e721c5aef746c83a61ae2a51a513fae464a86a`). |
| 32 | `test_file_read` (55808 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_185019\RESULTS.txt` (3219 B, sha256 `9eb40c23d54c70789859d78e93e721c5aef746c83a61ae2a51a513fae464a86a`). |
| 33 | `test_float` (71680 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_185019\RESULTS.txt` (3219 B, sha256 `9eb40c23d54c70789859d78e93e721c5aef746c83a61ae2a51a513fae464a86a`). |
| 34 | `test_for_in` (58368 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_185019\RESULTS.txt` (3219 B, sha256 `9eb40c23d54c70789859d78e93e721c5aef746c83a61ae2a51a513fae464a86a`). |
| 35 | `test_format` (56320 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_185019\RESULTS.txt` (3219 B, sha256 `9eb40c23d54c70789859d78e93e721c5aef746c83a61ae2a51a513fae464a86a`). |
| 36 | `test_fs_extended` (78848 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_185019\RESULTS.txt` (3219 B, sha256 `9eb40c23d54c70789859d78e93e721c5aef746c83a61ae2a51a513fae464a86a`). |
| 37 | `test_func_calls` (56832 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_185019\RESULTS.txt` (3219 B, sha256 `9eb40c23d54c70789859d78e93e721c5aef746c83a61ae2a51a513fae464a86a`). |
| 38 | `test_hello` (54272 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_185019\RESULTS.txt` (3219 B, sha256 `9eb40c23d54c70789859d78e93e721c5aef746c83a61ae2a51a513fae464a86a`). |
| 39 | `test_htmk` (83968 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_185019\RESULTS.txt` (3219 B, sha256 `9eb40c23d54c70789859d78e93e721c5aef746c83a61ae2a51a513fae464a86a`). |
| 40 | `test_int_ceiling` (55808 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_185019\RESULTS.txt` (3219 B, sha256 `9eb40c23d54c70789859d78e93e721c5aef746c83a61ae2a51a513fae464a86a`). |
| 41 | `test_interfaces` (55808 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_185019\RESULTS.txt` (3219 B, sha256 `9eb40c23d54c70789859d78e93e721c5aef746c83a61ae2a51a513fae464a86a`). |
| 42 | `test_interpolation` (56320 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_185019\RESULTS.txt` (3219 B, sha256 `9eb40c23d54c70789859d78e93e721c5aef746c83a61ae2a51a513fae464a86a`). |
| 43 | `test_kapsuleui_mail` (385536 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_185019\RESULTS.txt` (3219 B, sha256 `9eb40c23d54c70789859d78e93e721c5aef746c83a61ae2a51a513fae464a86a`). |
| 44 | `test_kapsuleui_mail_app` (363008 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_185019\RESULTS.txt` (3219 B, sha256 `9eb40c23d54c70789859d78e93e721c5aef746c83a61ae2a51a513fae464a86a`). |
| 45 | `test_kapsuleui_mail_app_socam` (407552 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_185019\RESULTS.txt` (3219 B, sha256 `9eb40c23d54c70789859d78e93e721c5aef746c83a61ae2a51a513fae464a86a`). |
| 46 | `test_kapsuleui_mail_group_virtual` (360448 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_185019\RESULTS.txt` (3219 B, sha256 `9eb40c23d54c70789859d78e93e721c5aef746c83a61ae2a51a513fae464a86a`). |
| 47 | `test_kapsuleui_mail_send_socam` (357888 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_185019\RESULTS.txt` (3219 B, sha256 `9eb40c23d54c70789859d78e93e721c5aef746c83a61ae2a51a513fae464a86a`). |
| 48 | `test_kapsuleui_mail_slice2` (383488 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_185019\RESULTS.txt` (3219 B, sha256 `9eb40c23d54c70789859d78e93e721c5aef746c83a61ae2a51a513fae464a86a`). |
| 49 | `test_kapsuleui_mail_socam` (405504 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_185019\RESULTS.txt` (3219 B, sha256 `9eb40c23d54c70789859d78e93e721c5aef746c83a61ae2a51a513fae464a86a`). |
| 50 | `test_kapsuleui_mail_source_interface` (364032 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_185019\RESULTS.txt` (3219 B, sha256 `9eb40c23d54c70789859d78e93e721c5aef746c83a61ae2a51a513fae464a86a`). |
| 51 | `test_kapsuleui_mail_swipe` (368128 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_185019\RESULTS.txt` (3219 B, sha256 `9eb40c23d54c70789859d78e93e721c5aef746c83a61ae2a51a513fae464a86a`). |
| 52 | `test_kapsuleui_material` (99840 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_185019\RESULTS.txt` (3219 B, sha256 `9eb40c23d54c70789859d78e93e721c5aef746c83a61ae2a51a513fae464a86a`). |
| 53 | `test_kapsuleui_smoke` (126976 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_185019\RESULTS.txt` (3219 B, sha256 `9eb40c23d54c70789859d78e93e721c5aef746c83a61ae2a51a513fae464a86a`). |
| 54 | `test_kapsuleui_vk_win` (54784 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_185019\RESULTS.txt` (3219 B, sha256 `9eb40c23d54c70789859d78e93e721c5aef746c83a61ae2a51a513fae464a86a`). |
| 55 | `test_kweb_cli` (333312 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_185019\RESULTS.txt` (3219 B, sha256 `9eb40c23d54c70789859d78e93e721c5aef746c83a61ae2a51a513fae464a86a`). |
| 56 | `test_len` (57856 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_185019\RESULTS.txt` (3219 B, sha256 `9eb40c23d54c70789859d78e93e721c5aef746c83a61ae2a51a513fae464a86a`). |
| 57 | `test_libobjk_linux` (212480 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_185019\RESULTS.txt` (3219 B, sha256 `9eb40c23d54c70789859d78e93e721c5aef746c83a61ae2a51a513fae464a86a`). |
| 58 | `test_libobjk_windows_arm64` (212992 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_185019\RESULTS.txt` (3219 B, sha256 `9eb40c23d54c70789859d78e93e721c5aef746c83a61ae2a51a513fae464a86a`). |
| 59 | `test_line_ops` (56320 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_185019\RESULTS.txt` (3219 B, sha256 `9eb40c23d54c70789859d78e93e721c5aef746c83a61ae2a51a513fae464a86a`). |
| 60 | `test_linux_aarch64_parity` (66048 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_185019\RESULTS.txt` (3219 B, sha256 `9eb40c23d54c70789859d78e93e721c5aef746c83a61ae2a51a513fae464a86a`). |
| 61 | `test_linux_fd` (55808 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_185019\RESULTS.txt` (3219 B, sha256 `9eb40c23d54c70789859d78e93e721c5aef746c83a61ae2a51a513fae464a86a`). |
| 62 | `test_linux_pty` (57344 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_185019\RESULTS.txt` (3219 B, sha256 `9eb40c23d54c70789859d78e93e721c5aef746c83a61ae2a51a513fae464a86a`). |
| 63 | `test_linux_socket` (59392 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_185019\RESULTS.txt` (3219 B, sha256 `9eb40c23d54c70789859d78e93e721c5aef746c83a61ae2a51a513fae464a86a`). |
| 64 | `test_logical` (57856 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_185019\RESULTS.txt` (3219 B, sha256 `9eb40c23d54c70789859d78e93e721c5aef746c83a61ae2a51a513fae464a86a`). |
| 65 | `test_modulo` (56832 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_185019\RESULTS.txt` (3219 B, sha256 `9eb40c23d54c70789859d78e93e721c5aef746c83a61ae2a51a513fae464a86a`). |
| 66 | `test_multiret` (58368 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_185019\RESULTS.txt` (3219 B, sha256 `9eb40c23d54c70789859d78e93e721c5aef746c83a61ae2a51a513fae464a86a`). |
| 67 | `test_negative_nums` (57856 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_185019\RESULTS.txt` (3219 B, sha256 `9eb40c23d54c70789859d78e93e721c5aef746c83a61ae2a51a513fae464a86a`). |
| 68 | `test_nested_if` (58368 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_185019\RESULTS.txt` (3219 B, sha256 `9eb40c23d54c70789859d78e93e721c5aef746c83a61ae2a51a513fae464a86a`). |
| 69 | `test_nested_while` (57344 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_185019\RESULTS.txt` (3219 B, sha256 `9eb40c23d54c70789859d78e93e721c5aef746c83a61ae2a51a513fae464a86a`). |
| 70 | `test_operator_precedence` (56832 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_185019\RESULTS.txt` (3219 B, sha256 `9eb40c23d54c70789859d78e93e721c5aef746c83a61ae2a51a513fae464a86a`). |
| 71 | `test_pair_ops` (57344 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_185019\RESULTS.txt` (3219 B, sha256 `9eb40c23d54c70789859d78e93e721c5aef746c83a61ae2a51a513fae464a86a`). |
| 72 | `test_process_win` (135680 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_185019\RESULTS.txt` (3219 B, sha256 `9eb40c23d54c70789859d78e93e721c5aef746c83a61ae2a51a513fae464a86a`). |
| 73 | `test_process_win_argv` (105472 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_185019\RESULTS.txt` (3219 B, sha256 `9eb40c23d54c70789859d78e93e721c5aef746c83a61ae2a51a513fae464a86a`). |
| 74 | `test_readline` (54272 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_185019\RESULTS.txt` (3219 B, sha256 `9eb40c23d54c70789859d78e93e721c5aef746c83a61ae2a51a513fae464a86a`). |
| 75 | `test_recursion` (59392 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_185019\RESULTS.txt` (3219 B, sha256 `9eb40c23d54c70789859d78e93e721c5aef746c83a61ae2a51a513fae464a86a`). |
| 76 | `test_sb_ops` (56832 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_185019\RESULTS.txt` (3219 B, sha256 `9eb40c23d54c70789859d78e93e721c5aef746c83a61ae2a51a513fae464a86a`). |
| 77 | `test_script_k` (334848 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_185019\RESULTS.txt` (3219 B, sha256 `9eb40c23d54c70789859d78e93e721c5aef746c83a61ae2a51a513fae464a86a`). |
| 78 | `test_settings` (69632 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_185019\RESULTS.txt` (3219 B, sha256 `9eb40c23d54c70789859d78e93e721c5aef746c83a61ae2a51a513fae464a86a`). |
| 79 | `test_shellrun` (54272 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_185019\RESULTS.txt` (3219 B, sha256 `9eb40c23d54c70789859d78e93e721c5aef746c83a61ae2a51a513fae464a86a`). |
| 80 | `test_shellrun_exit` (54272 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_185019\RESULTS.txt` (3219 B, sha256 `9eb40c23d54c70789859d78e93e721c5aef746c83a61ae2a51a513fae464a86a`). |
| 81 | `test_slice_append` (229888 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_185019\RESULTS.txt` (3219 B, sha256 `9eb40c23d54c70789859d78e93e721c5aef746c83a61ae2a51a513fae464a86a`). |
| 82 | `test_slices` (218624 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_185019\RESULTS.txt` (3219 B, sha256 `9eb40c23d54c70789859d78e93e721c5aef746c83a61ae2a51a513fae464a86a`). |
| 83 | `test_split` (56832 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_185019\RESULTS.txt` (3219 B, sha256 `9eb40c23d54c70789859d78e93e721c5aef746c83a61ae2a51a513fae464a86a`). |
| 84 | `test_starts_with` (56832 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_185019\RESULTS.txt` (3219 B, sha256 `9eb40c23d54c70789859d78e93e721c5aef746c83a61ae2a51a513fae464a86a`). |
| 85 | `test_static` (56320 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_185019\RESULTS.txt` (3219 B, sha256 `9eb40c23d54c70789859d78e93e721c5aef746c83a61ae2a51a513fae464a86a`). |
| 86 | `test_string_concat` (57344 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_185019\RESULTS.txt` (3219 B, sha256 `9eb40c23d54c70789859d78e93e721c5aef746c83a61ae2a51a513fae464a86a`). |
| 87 | `test_string_escape` (56320 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_185019\RESULTS.txt` (3219 B, sha256 `9eb40c23d54c70789859d78e93e721c5aef746c83a61ae2a51a513fae464a86a`). |
| 88 | `test_string_index` (56320 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_185019\RESULTS.txt` (3219 B, sha256 `9eb40c23d54c70789859d78e93e721c5aef746c83a61ae2a51a513fae464a86a`). |
| 89 | `test_string_ops` (57856 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_185019\RESULTS.txt` (3219 B, sha256 `9eb40c23d54c70789859d78e93e721c5aef746c83a61ae2a51a513fae464a86a`). |
| 90 | `test_struct_edge` (58880 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_185019\RESULTS.txt` (3219 B, sha256 `9eb40c23d54c70789859d78e93e721c5aef746c83a61ae2a51a513fae464a86a`). |
| 91 | `test_struct_env` (57856 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_185019\RESULTS.txt` (3219 B, sha256 `9eb40c23d54c70789859d78e93e721c5aef746c83a61ae2a51a513fae464a86a`). |
| 92 | `test_struct_literal` (57856 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_185019\RESULTS.txt` (3219 B, sha256 `9eb40c23d54c70789859d78e93e721c5aef746c83a61ae2a51a513fae464a86a`). |
| 93 | `test_structs` (58368 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_185019\RESULTS.txt` (3219 B, sha256 `9eb40c23d54c70789859d78e93e721c5aef746c83a61ae2a51a513fae464a86a`). |
| 94 | `test_substring` (57344 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_185019\RESULTS.txt` (3219 B, sha256 `9eb40c23d54c70789859d78e93e721c5aef746c83a61ae2a51a513fae464a86a`). |
| 95 | `test_switch` (56832 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_185019\RESULTS.txt` (3219 B, sha256 `9eb40c23d54c70789859d78e93e721c5aef746c83a61ae2a51a513fae464a86a`). |
| 96 | `test_threads_slice12` (325120 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_185019\RESULTS.txt` (3219 B, sha256 `9eb40c23d54c70789859d78e93e721c5aef746c83a61ae2a51a513fae464a86a`). |
| 97 | `test_to_int` (56320 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_185019\RESULTS.txt` (3219 B, sha256 `9eb40c23d54c70789859d78e93e721c5aef746c83a61ae2a51a513fae464a86a`). |
| 98 | `test_try_catch` (57856 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_185019\RESULTS.txt` (3219 B, sha256 `9eb40c23d54c70789859d78e93e721c5aef746c83a61ae2a51a513fae464a86a`). |
| 99 | `test_unary` (56832 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_185019\RESULTS.txt` (3219 B, sha256 `9eb40c23d54c70789859d78e93e721c5aef746c83a61ae2a51a513fae464a86a`). |
| 100 | `test_unixconnect` (54784 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_185019\RESULTS.txt` (3219 B, sha256 `9eb40c23d54c70789859d78e93e721c5aef746c83a61ae2a51a513fae464a86a`). |
| 101 | `test_url` (75264 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_185019\RESULTS.txt` (3219 B, sha256 `9eb40c23d54c70789859d78e93e721c5aef746c83a61ae2a51a513fae464a86a`). |
| 102 | `test_vulkan_probe` (68608 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_185019\RESULTS.txt` (3219 B, sha256 `9eb40c23d54c70789859d78e93e721c5aef746c83a61ae2a51a513fae464a86a`). |
| 103 | `test_while_break` (57856 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_185019\RESULTS.txt` (3219 B, sha256 `9eb40c23d54c70789859d78e93e721c5aef746c83a61ae2a51a513fae464a86a`). |

## Parity defects (Compiler lane item-5 feed, 2026-12-30)

| Defect | Platform | Evidence (disk) | Status |
|---|---|---|---|
| 4 tests un-gated by 2026-12-24 Windows ARM64 gate (no PE/gate row, no guest runtime evidence) | Windows ARM64 | `tests/test_crypto_suite.k`, `tests/test_import.k`, `tests/test_kapsuleui_crystal.k`, `tests/test_sha256.k` exist on disk; absent from 103-row 2026-12-24 inventory | PARTIAL — 2 PE-built (gate-ready, guest blocked), 2 PE-build FAIL (bytesRaw) |
| `bytesRaw` missing in Windows ARM64 backend (blocks crypto/sha256 PE emission) | Windows ARM64 | IR emits OK (mac frontend). `arm64_host` (sha256 10a016f0e009886539dc2bb0929a12821e9ba2ed06b0eb71ce60650ac4cf6c68) fails: `windows_arm64: CALL to unknown function (M1): bytesRaw` for `test_crypto_suite.k` and `test_sha256.k` | OPEN DEFECT (Compiler lane item 5) |
| Heap reservation parity difference (PE .data vsize 0x10000000 = 256MB vs Mach-O __DATA vmsize 0x70000000 = 1.75GB) | Windows ARM64 vs macOS arm64 | Windows emitter constant: `compiler/windows_arm64/arm64.k:2729` `let DATA_VSIZE = 268435456` (0x10000000, 256MB) used as `.data` vsize / image layout. macOS emitter constant: `compiler/macos_arm64/macho_arm64_self.k:560` `func DATA_VMSIZE() { emit 0x70000000 }` (0x70000000, 1.75GB) used as `__DATA` vmsize. Raw evidence: both PE dumps show `.data vsize=0x10000000`; crystal Mach-O shows `__DATA vmsize 0x0000000070000000`. README states "comparably large VA arena (Mach-O reserves 1.75 GB...)". | FIX APPLIED in source (arm64.k:2729 -> 1879048192/0x70000000) + spec `docs/design/winarm-heap-reservation-parity-spec.md`; PE-field rebuild verification blocked by local macho_host segfault on large IR (exit 139) — verify when emitter rebuild route lands. |
| `bitAnd` arity mismatch on macOS emitter for crypto_suite/sha256 (`bitAnd` expects 2 args, got 3 in `Ch`) | macOS arm64 (macho_host) | Minimal repro (`/tmp/winarm_gate_prep/repro_bitand_arity.k`): `import "stdlib/sha256.k"; func main() { let v = Ch(1, 2, 3); print(toString(v)) }`. IR emits OK (25093 B, kcc-arm64 frontend). macOS emit: `./compiler/macos_arm64/macho_host --ir /tmp/winarm_gate_prep/repro_bitand_arity.kir /tmp/winarm_gate_prep/repro_bitand_arity.macho` -> `macho_arm64_self: 'bitAnd' expects 2 argument(s), got 3 in 'Ch'`. Windows emit of same IR: `/tmp/winarm_gate_prep/arm64_host /tmp/winarm_gate_prep/repro_bitand_arity.kir /tmp/winarm_gate_prep/repro_bitand_arity.exe` -> `windows_arm64: CALL to unknown function (M1): bytesRaw` (different blocker; Windows cannot reach bitAnd due to bytesRaw). Parity: macOS-only observed failure mode is bitAnd arity; cross-platform build parity on this source is blocked on Windows by bytesRaw. | OPEN DEFECT (Compiler lane item 5, macOS arm64 emitter; Windows blocked by bytesRaw) |
| `test_import` macOS native build fails (`no __main__ function found in IR`) while same source emits IR/PE for Windows path | macOS arm64 native codegen path | cmd: `KRYPTON_ROOT=$PWD KCC_FAST=1 ./kcc-native tests/test_import.k -o /tmp/winarm_gate_prep/test_import.macho` -> `macho_arm64_self: no __main__ function found in IRkcc: native codegen failed` (IR for PE path emitted OK 155,866 B) | OPEN DEFECT (platform macOS arm64 native codegen/import handling) |
| Historical 103/103 PASS evidence not re-executable on this host | Windows ARM64 (host-side verification) | `/tmp/winstage/...` and guest `C:\krypton_gate_20261224_185019\RESULTS.txt` not present on this host; commits e52cf6f1/e436f690c verified present | OPEN (evidence locality; no re-run) |
| PE ImageBase/EntryVA claims in ISO_BOOT_VERDICT_NEW_KERNEL.md wrong vs raw PE | AArch64 PE/COFF (kernel.efi) | raw imageBase 0x0000100000000000, entryRVA 0x00010000 (kernel.efi SHA 744dfdb9...) | RECORDED in WINARM_PE_VERDICT.md (KryForge Thompson-Kernel commit eb9ef22) |

### 2026-12-30 PE build prep (gate-ready, no guest execution)

Toolchain (host-side): `bootstrap/kcc_seed_macos_aarch64` + `compiler/macos_arm64/kcc-arm64` (present). `arm64_host` emitter built: `/tmp/winarm_gate_prep/arm64_host` (Mach-O arm64, 5,040,080 B, sha256 `10a016f0e009886539dc2bb0929a12821e9ba2ed06b0eb71ce60650ac4cf6c68`, same hash as runbook-staged host).

Exact commands (from repo root `/Users/t3m3d/Documents/GitHub/kryptonlang/krypton`):
```sh
mkdir -p /tmp/winarm_gate_prep
KCC_FAST=1 ./kcc-native compiler/windows_arm64/arm64.k -o /tmp/winarm_gate_prep/arm64_host
KRYPTON_ROOT=$PWD KCC_FAST=1 ./compiler/macos_arm64/kcc-arm64 --ir tests/<test>.k > /tmp/winarm_gate_prep/<test>.kir
/tmp/winarm_gate_prep/arm64_host /tmp/winarm_gate_prep/<test>.kir /tmp/winarm_gate_prep/<test>.exe
```

| Test | IR (bytes) | IR sha256 | PE build | PE size | PE sha256 / error |
|---|---:|---|---|---:|---|
| `test_crypto_suite` | 61,733 | `c0bb8738a5c5befccefcd9d98eb1026f5db05a14f53523fa7cc0292e9edb3be0` | FAIL | — | `windows_arm64: CALL to unknown function (M1): bytesRaw` |
| `test_import` | 155,866 | `c9073e5b15aa8e9873ff19092e07eb5e33a5598d4ad5da7b9ad67896753218d7` | PASS | 279,552 | `2d1d0224fba6844c92ef38765a9526cf7d65fac86aa375e5524c85663a0748b6` |
| `test_kapsuleui_crystal` | 50,009 | `5ae56c578f883a58b8033d577a71b1d088bfb203ccf39d3e3053c91504b4798b` | PASS (needs `KRYPTON_ROOT=$PWD` for import resolution) | 132,096 | `1883a6016434fdb169cf84e2063b65cf74bdee9d012bf9310d2d888a7fb8b725` |
| `test_sha256` | 25,939 | `3f558c4e17abd3fda3cdc893eb56e057653b7f9d69dceba184339829d5856831` | FAIL | — | `windows_arm64: CALL to unknown function (M1): bytesRaw` |

Guest execution: NOT attempted (blocked on Brian's x64-emulation restore).

### 2026-12-30 Two-sided structural verification (4 un-gated tests) — PE + macOS

PE dumps source: `/tmp/winarm_gate_prep/pe_dumps.txt` (raw bytes). macOS builds attempted via `compiler/macos_arm64/kcc-arm64 --ir` + `compiler/macos_arm64/macho_host --ir`.

| Test | Windows PE (arm64) | macOS Mach-O (arm64) |
|---|---|---|
| `test_crypto_suite` | BUILD FAIL (emitter): `windows_arm64: CALL to unknown function (M1): bytesRaw` | BUILD FAIL (macho_host): `macho_arm64_self: 'bitAnd' expects 2 argument(s), got 3 in 'Ch'` |
| `test_import` | BUILT 279,552 B sha256 `2d1d0224fba6844c92ef38765a9526cf7d65fac86aa375e5524c85663a0748b6` | BUILD FAIL (macho_host): `macho_arm64_self: no __main__ function found in IR` |
| `test_kapsuleui_crystal` | BUILT 132,096 B sha256 `1883a6016434fdb169cf84e2063b65cf74bdee9d012bf9310d2d888a7fb8b725` | BUILT 361,520 B (Mach-O arm64 EXECUTE, ad-hoc signed) |
| `test_sha256` | BUILD FAIL (emitter): `windows_arm64: CALL to unknown function (M1): bytesRaw` | BUILD FAIL (macho_host): `macho_arm64_self: 'bitAnd' expects 2 argument(s), got 3 in 'Ch'` |

macOS build commands (repo root, KRYPTON_ROOT=$PWD):
```sh
./compiler/macos_arm64/kcc-arm64 --ir tests/<test>.k > /tmp/winarm_gate_prep/<test>.macho.kir
./compiler/macos_arm64/macho_host --ir /tmp/winarm_gate_prep/<test>.macho.kir /tmp/winarm_gate_prep/<test>.macho
```

**test_import.exe (PE32+ AArch64)**
- size=279,552 B sha256=`2d1d0224fba6844c92ef38765a9526cf7d65fac86aa375e5524c85663a0748b6`
- COFF: machine=0xaa64 nsec=5 timestamp=0 symptr=0 nsym=0 sizeofOptHdr=240 characteristics=0x0022 (EXECUTABLE_IMAGE|LARGE_ADDRESS_AWARE)
- OPT: magic=0x20b PE32+ entryRVA=0x1000 imageBase=0x140000000 sectionAlign=0x1000 fileAlign=0x200 sizeOfImage=0x10047000 sizeOfHeaders=0x400 subsystem=3 (WINDOWS_CUI) dllChars=0x8160 (DYNAMIC_BASE|NX_COMPAT|TERMINAL_SERVER_AWARE|HIGH_ENTROPY_VA) numRvaAndSizes=16
- DD: IMPORT rva=0x44608 size=0x28; EXCEPTION rva=0x45000 size=0x8; BASERELOC rva=0x46000 size=0xe; LOAD_CONFIG rva=0x44b08 size=0x98
- SEC[0] .text vsize=0x40e00 vaddr=0x1000 rawsz=0x40e00 rawptr=0x400 chars=0xe0000020 (CODE|EXECUTE|READ)
- SEC[1] .rdata vsize=0x2c00 vaddr=0x42000 rawsz=0x2c00 rawptr=0x41200 chars=0x40000040 (INITIALIZED_DATA|READ)
- SEC[2] .pdata vsize=0x200 vaddr=0x45000 rawsz=0x200 rawptr=0x43e00 chars=0x40000040
- SEC[3] .reloc vsize=0x200 vaddr=0x46000 rawsz=0x200 rawptr=0x44000 chars=0x42000040 (INITIALIZED_DATA|READ|DISCARDABLE)
- SEC[4] .data vsize=0x10000000 vaddr=0x47000 rawsz=0x200 rawptr=0x44200 chars=0xc0000040 (INITIALIZED_DATA|READ|WRITE)
- IMPORT[0] kernel32.dll (49 thunks: ExitProcess/GetStdHandle/WriteFile/ReadFile/VirtualAlloc/HeapAlloc/GetProcessHeap/HeapFree/CreateFileA/CloseHandle/CreatePipe/CreateProcessA/WaitForSingleObject/DeleteFileA/FindFirstFileA/GetConsoleMode/GetTempPathA/GetFileAttributesA/SetConsoleMode/CreateDirectoryA/RemoveDirectoryA/SetCurrentDirectoryA/GetCurrentDirectoryA/MoveFileA/CopyFileA/FindNextFileA/FindClose/CreateProcessW/GetLastError/GetExitCodeProcess/AssignProcessToJobObject/CreateJobObjectW/FreeEnvironmentStringsW/GetEnvironmentStringsW/PeekNamedPipe/ResumeThread/TerminateJobObject/TerminateProcess/SetHandleInformation/ClosePseudoConsole/CreatePseudoConsole/DeleteProcThreadAttributeList/InitializeProcThreadAttributeList/ResizePseudoConsole/UpdateProcThreadAttribute/SetEnvironmentVariableA/GetSystemTimeAsFileTime/Sleep/CreateThread)

**test_kapsuleui_crystal.exe (PE32+ AArch64)**
- size=132,096 B sha256=`1883a6016434fdb169cf84e2063b65cf74bdee9d012bf9310d2d888a7fb8b725`
- COFF: machine=0xaa64 nsec=5 timestamp=0 symptr=0 nsym=0 sizeofOptHdr=240 characteristics=0x0022
- OPT: magic=0x20b PE32+ entryRVA=0x1000 imageBase=0x140000000 sectionAlign=0x1000 fileAlign=0x200 sizeOfImage=0x10023000 sizeOfHeaders=0x400 subsystem=3 dllChars=0x8160 numRvaAndSizes=16
- DD: IMPORT rva=0x20320 size=0x28; EXCEPTION rva=0x21000 size=0x8; BASERELOC rva=0x22000 size=0xe; LOAD_CONFIG rva=0x20820 size=0x98
- SEC[0] .text vsize=0x1e000 vaddr=0x1000 rawsz=0x1e000 rawptr=0x400 chars=0xe0000020
- SEC[1] .rdata vsize=0x1a00 vaddr=0x1f000 rawsz=0x1a00 rawptr=0x1e400 chars=0x40000040
- SEC[2] .pdata vsize=0x200 vaddr=0x21000 rawsz=0x200 rawptr=0x1fe00 chars=0x40000040
- SEC[3] .reloc vsize=0x200 vaddr=0x22000 rawsz=0x200 rawptr=0x20000 chars=0x42000040
- SEC[4] .data vsize=0x10000000 vaddr=0x23000 rawsz=0x200 rawptr=0x20200 chars=0xc0000040
- IMPORT[0] kernel32.dll (49 thunks, same set/order as test_import)

**macOS reference — test_kapsuleui_crystal.macho (Mach-O arm64)**
- size=361,520 B (ad-hoc signed), filetype=EXECUTE
- LC_MAIN entryoff=1120 (stacksize=0); no LC_LOAD_DYLIB entries shown by otool -L (no external dylibs)
- Segments: __PAGEZERO vmsize=0x100000000; __TEXT vmsize=0x50000 fileoff=0 filesize=327680 (2 sections: __text 317,012 B, __cstring 2,401 B); __DATA_CONST vmsize=0x4000 filesize=16384 (0 sections); __DATA vmsize=0x70000000 filesize=16384 (1 section: __bump 16,384 B, zero-fill/reservation); __LINKEDIT vmsize=0x4000 filesize=1072

**Field-by-field comparison (crystal PE vs crystal Mach-O)**
| Field | Windows PE (AArch64) | macOS Mach-O (AArch64) | Classification |
|---|---|---|---|
| CPU arch | machine=0xaa64 (ARM64) | arm64 | MATCH (same target arch family) |
| Binary kind | PE32+ executable, subsystem WINDOWS_CUI | Mach-O EXECUTE, LC_MAIN | FORMAT-INHERENT (container) |
| Entry | entryRVA=0x1000 (.text) | LC_MAIN entryoff=1120 (__TEXT) | FORMAT-INHERENT (entry mechanism); both present |
| Code section | .text 0x1e000 B, RX | __TEXT.__text 317,012 B, RX | SIZE DIFFERENCE (platform codegen/runtime; not a format-inherent structure difference alone) — DEFECT/INVESTIGATE if unexpected (Windows code smaller; may reflect different runtime/link surface) |
| String/read-only data | .rdata 0x1a00 B | __TEXT.__cstring 2,401 B (+ __DATA_CONST 16KB) | FORMAT-INHERENT layout split; sizes differ (platform runtime) |
| Unwind/exception | .pdata present (0x200) | (Mach-O unwind in __TEXT/__LD) | FORMAT-INHERENT |
| Relocations | .reloc present (0xe) + DYNAMIC_BASE/HIGH_ENTROPY_VA | dyld/chained fixups | FORMAT-INHERENT |
| Writable data/reservation | .data vsize=0x10000000 (256MB) rawsz=0x200 | __DATA vmsize=0x70000000 (1.75GB) __bump 16KB | PARITY DIFFERENCE (heap reservation size differs: 256MB PE vs 1.75GB Mach-O) — DEFECT (Windows ARM64 memory model/reservation parity), platform Windows ARM64 |
| Imports/linkage | kernel32.dll only (49 thunks) | no external dylibs (otool -L) | FORMAT-INHERENT (OS API surface) |
| Load config / security dirs | LOAD_CONFIG present; NX_COMPAT/DYNAMIC_BASE/HIGH_ENTROPY_VA | code signature/LC_BUILD_VERSION | FORMAT-INHERENT |
| Symbols/debug | symptr=0 nsym=0 | symbol tables present (LC_SYMTAB) | FORMAT-INHERENT / build-mode difference |

**test_import macOS build (comparison blocked by build failure):**
Command: `KRYPTON_ROOT=$PWD KCC_FAST=1 ./kcc-native tests/test_import.k -o /tmp/winarm_gate_prep/test_import.macho`
Output:
```
/tmp/_kcchost_XXXXXX.c:2:11: error: expected identifier or '('
    2 | ; Source: /Users/t3m3d/Documents/GitHub/kryptonlang/krypton/compiler/macos_arm64/macho_arm64_self.k
      |           ^
4 errors generated.
macho_arm64_self: no __main__ function found in IRkcc: native codegen failed
```
Status: macOS native build FAILED for test_import (IR emits OK for PE path; mac native codegen path failed). PE structure verified standalone (sane PE32+ ARM64, 5 sections, kernel32 imports). Cross-format field compare for test_import: **BLOCKED by macOS native build failure** (recorded).



## Frontend-fix claim re-verification block 3 (2026-12-30, disk-only)

| Claim | Disk evidence (compiler/compile.k) | Status |
|---|---|---|
| Type annotations in func params skipped (`name: type`) | "skip optional type annotation" at 1253, 5441, 5517 | VERIFIED in source |
| `let NAME = funcptr(IDENT)` tagged `fp` / routed through callPtr | funcptr handling at 2366/2378/4306/4312/4356 | VERIFIED in source |
| Closure capture rewrite `__cap__:<name>` -> env load/get | `__cap__:` at 2257/2261/4380/4426 | VERIFIED in source |
| `hasPrefix()` portable prefix test (replaces dead startsWith=="1") | hasPrefix at 72; dead-pattern comment at 69/4290-4291 | VERIFIED in source (block 2) |

No stale rows corrected. Execution behavior not re-run (host/guest constraints).
## Status-table claim re-verification block 2 (2026-12-30, disk-only)

Re-derived from current repo tree (no guest execution; no /tmp winstage artifacts):

| Claim (matrix row) | Disk evidence | Status |
|---|---|---|
| libobjk runtime "works" / `tests/test_libobjk_windows_arm64.k` | File exists; contains `[PASS] Windows ARM64 libobjk runtime` source marker | SOURCE PRESENT; runtime execution historical/not rerun (guest blocked) |
| kryptonfoundation.dll "works" | No `kryptonfoundation.dll` artifact in repo tree | HISTORICAL ARTIFACT ONLY (not present on this host); source refs exist |
| Objective-K Windows facade `stdlib/objkwin.k` | File exists | SOURCE PRESENT |
| SmackUI->KapsuleUI 0 public refs | `grep -rl "SmackUI" --include='*.k' --include='*.krh' .` => no matches | VERIFIED (0 refs) |
| KapsuleUI smoke/Vulkan/mail tests referenced | All referenced test files exist (`test_kapsuleui_smoke.k`, `test_kapsuleui_vk_win.k`, `test_vulkan_probe.k`, `test_kapsuleui_mail_*`, `test_kapsuleui_crystal.k`) | SOURCE PRESENT |
| Socam source files | `stdlib/socam/{app.k,delegate.k,events.k,smtp.ks,window.k}` exist | SOURCE PRESENT (macOS/AppKit surface; Windows Win32 sibling still absent per matrix) |
| Closures/lambda tests referenced | `closures.k`, `lambda_typed_param.k`, `lambda_higher.k`, `lambda_native.k`, `closure_two_arg.k` exist | SOURCE PRESENT |
| Frontend fix `hasPrefix()` (portable struct/type scan) | `compiler/compile.k:72` defines `hasPrefix`; comments at 69/4290-4291 document dead `startsWith(...)=="1"` on macho | VERIFIED in source |
| Windows ARM64 backend symbol spot-check | `exec/environ/readLine/rawFree/rawRealloc/sockMake/sockConnect/memfdCreate/ptyMaster/unixConnect/shellRun/vkEnumerateInstanceVersion/hex/fround/parseInt/bitAnd` present; EXPORT/TRY/ENDTRY/bufGetQword present in IR/op forms; `range` present (`startsWith` bop/b at compiler/windows_arm64/arm64.k:852,3631); `bytesRaw` absent as backend symbol (stdlib func in stdlib/bytes.k:29; missing from emitted IR for sha256/crypto — see bytesRaw design note) | VERIFIED/PARTIAL: range VERIFIED; bytesRaw absence CONFIRMED (root cause = IR missing FUNC bytesRaw; frontend/import issue) |

Corrected/stale: none in this block (all named source refs present; SmackUI 0-ref confirmed). Historical guest/runtime execution claims remain historical (blocked).
## Row re-verification (2026-12-30, host-side disk check; guest blocked)

Method: each table row name checked against `tests/test_*.k` on disk in this tree;
no guest execution (blocked on Brian's x64-emulation restore); no 2026-12-24 PE artifacts on this host.
Historical guest PASS/PE-size claims in rows remain historical 2026-12-24 evidence only.

- Rows checked: 103
- Source present on disk: 103/103
- Missing source: 0
- Duplicates: 0
- Runtime re-verified on guest: 0 (BLOCKED)

| Row | Test | Source on disk | 2026-12-24 historical gate | 2026-12-30 status |
|---|---|---|---|---|
| 1 | `test_arithmetic` | YES | PASS (historical snapshot) | source-verified; guest runtime NOT re-run (blocked) |
| 2 | `test_array` | YES | PASS (historical snapshot) | source-verified; guest runtime NOT re-run (blocked) |
| 3 | `test_bool_vals` | YES | PASS (historical snapshot) | source-verified; guest runtime NOT re-run (blocked) |
| 4 | `test_booleans` | YES | PASS (historical snapshot) | source-verified; guest runtime NOT re-run (blocked) |
| 5 | `test_buffer` | YES | PASS (historical snapshot) | source-verified; guest runtime NOT re-run (blocked) |
| 6 | `test_bytes` | YES | PASS (historical snapshot) | source-verified; guest runtime NOT re-run (blocked) |
| 7 | `test_bytes_win` | YES | PASS (historical snapshot) | source-verified; guest runtime NOT re-run (blocked) |
| 8 | `test_chained_calls` | YES | PASS (historical snapshot) | source-verified; guest runtime NOT re-run (blocked) |
| 9 | `test_choc_dispatch` | YES | PASS (historical snapshot) | source-verified; guest runtime NOT re-run (blocked) |
| 10 | `test_comparison` | YES | PASS (historical snapshot) | source-verified; guest runtime NOT re-run (blocked) |
| 11 | `test_complex_expr` | YES | PASS (historical snapshot) | source-verified; guest runtime NOT re-run (blocked) |
| 12 | `test_conpty_win` | YES | PASS (historical snapshot) | source-verified; guest runtime NOT re-run (blocked) |
| 13 | `test_count` | YES | PASS (historical snapshot) | source-verified; guest runtime NOT re-run (blocked) |
| 14 | `test_datetime` | YES | PASS (historical snapshot) | source-verified; guest runtime NOT re-run (blocked) |
| 15 | `test_defer` | YES | PASS (historical snapshot) | source-verified; guest runtime NOT re-run (blocked) |
| 16 | `test_division` | YES | PASS (historical snapshot) | source-verified; guest runtime NOT re-run (blocked) |
| 17 | `test_dll_exports` | YES | PASS (historical snapshot) | source-verified; guest runtime NOT re-run (blocked) |
| 18 | `test_edge_cases` | YES | PASS (historical snapshot) | source-verified; guest runtime NOT re-run (blocked) |
| 19 | `test_empty_string` | YES | PASS (historical snapshot) | source-verified; guest runtime NOT re-run (blocked) |
| 20 | `test_enum` | YES | PASS (historical snapshot) | source-verified; guest runtime NOT re-run (blocked) |
| 21 | `test_enum_exhaustive` | YES | PASS (historical snapshot) | source-verified; guest runtime NOT re-run (blocked) |
| 22 | `test_enum_payload` | YES | PASS (historical snapshot) | source-verified; guest runtime NOT re-run (blocked) |
| 23 | `test_env_ops` | YES | PASS (historical snapshot) | source-verified; guest runtime NOT re-run (blocked) |
| 24 | `test_exec` | YES | PASS (historical snapshot) | source-verified; guest runtime NOT re-run (blocked) |
| 25 | `test_exec_concat` | YES | PASS (historical snapshot) | source-verified; guest runtime NOT re-run (blocked) |
| 26 | `test_exec_let` | YES | PASS (historical snapshot) | source-verified; guest runtime NOT re-run (blocked) |
| 27 | `test_exec_min` | YES | PASS (historical snapshot) | source-verified; guest runtime NOT re-run (blocked) |
| 28 | `test_exec_pre` | YES | PASS (historical snapshot) | source-verified; guest runtime NOT re-run (blocked) |
| 29 | `test_exec_print` | YES | PASS (historical snapshot) | source-verified; guest runtime NOT re-run (blocked) |
| 30 | `test_exec_t2` | YES | PASS (historical snapshot) | source-verified; guest runtime NOT re-run (blocked) |
| 31 | `test_exec_twice` | YES | PASS (historical snapshot) | source-verified; guest runtime NOT re-run (blocked) |
| 32 | `test_file_read` | YES | PASS (historical snapshot) | source-verified; guest runtime NOT re-run (blocked) |
| 33 | `test_float` | YES | PASS (historical snapshot) | source-verified; guest runtime NOT re-run (blocked) |
| 34 | `test_for_in` | YES | PASS (historical snapshot) | source-verified; guest runtime NOT re-run (blocked) |
| 35 | `test_format` | YES | PASS (historical snapshot) | source-verified; guest runtime NOT re-run (blocked) |
| 36 | `test_fs_extended` | YES | PASS (historical snapshot) | source-verified; guest runtime NOT re-run (blocked) |
| 37 | `test_func_calls` | YES | PASS (historical snapshot) | source-verified; guest runtime NOT re-run (blocked) |
| 38 | `test_hello` | YES | PASS (historical snapshot) | source-verified; guest runtime NOT re-run (blocked) |
| 39 | `test_htmk` | YES | PASS (historical snapshot) | source-verified; guest runtime NOT re-run (blocked) |
| 40 | `test_int_ceiling` | YES | PASS (historical snapshot) | source-verified; guest runtime NOT re-run (blocked) |
| 41 | `test_interfaces` | YES | PASS (historical snapshot) | source-verified; guest runtime NOT re-run (blocked) |
| 42 | `test_interpolation` | YES | PASS (historical snapshot) | source-verified; guest runtime NOT re-run (blocked) |
| 43 | `test_kapsuleui_mail` | YES | PASS (historical snapshot) | source-verified; guest runtime NOT re-run (blocked) |
| 44 | `test_kapsuleui_mail_app` | YES | PASS (historical snapshot) | source-verified; guest runtime NOT re-run (blocked) |
| 45 | `test_kapsuleui_mail_app_socam` | YES | PASS (historical snapshot) | source-verified; guest runtime NOT re-run (blocked) |
| 46 | `test_kapsuleui_mail_group_virtual` | YES | PASS (historical snapshot) | source-verified; guest runtime NOT re-run (blocked) |
| 47 | `test_kapsuleui_mail_send_socam` | YES | PASS (historical snapshot) | source-verified; guest runtime NOT re-run (blocked) |
| 48 | `test_kapsuleui_mail_slice2` | YES | PASS (historical snapshot) | source-verified; guest runtime NOT re-run (blocked) |
| 49 | `test_kapsuleui_mail_socam` | YES | PASS (historical snapshot) | source-verified; guest runtime NOT re-run (blocked) |
| 50 | `test_kapsuleui_mail_source_interface` | YES | PASS (historical snapshot) | source-verified; guest runtime NOT re-run (blocked) |
| 51 | `test_kapsuleui_mail_swipe` | YES | PASS (historical snapshot) | source-verified; guest runtime NOT re-run (blocked) |
| 52 | `test_kapsuleui_material` | YES | PASS (historical snapshot) | source-verified; guest runtime NOT re-run (blocked) |
| 53 | `test_kapsuleui_smoke` | YES | PASS (historical snapshot) | source-verified; guest runtime NOT re-run (blocked) |
| 54 | `test_kapsuleui_vk_win` | YES | PASS (historical snapshot) | source-verified; guest runtime NOT re-run (blocked) |
| 55 | `test_kweb_cli` | YES | PASS (historical snapshot) | source-verified; guest runtime NOT re-run (blocked) |
| 56 | `test_len` | YES | PASS (historical snapshot) | source-verified; guest runtime NOT re-run (blocked) |
| 57 | `test_libobjk_linux` | YES | PASS (historical snapshot) | source-verified; guest runtime NOT re-run (blocked) |
| 58 | `test_libobjk_windows_arm64` | YES | PASS (historical snapshot) | source-verified; guest runtime NOT re-run (blocked) |
| 59 | `test_line_ops` | YES | PASS (historical snapshot) | source-verified; guest runtime NOT re-run (blocked) |
| 60 | `test_linux_aarch64_parity` | YES | PASS (historical snapshot) | source-verified; guest runtime NOT re-run (blocked) |
| 61 | `test_linux_fd` | YES | PASS (historical snapshot) | source-verified; guest runtime NOT re-run (blocked) |
| 62 | `test_linux_pty` | YES | PASS (historical snapshot) | source-verified; guest runtime NOT re-run (blocked) |
| 63 | `test_linux_socket` | YES | PASS (historical snapshot) | source-verified; guest runtime NOT re-run (blocked) |
| 64 | `test_logical` | YES | PASS (historical snapshot) | source-verified; guest runtime NOT re-run (blocked) |
| 65 | `test_modulo` | YES | PASS (historical snapshot) | source-verified; guest runtime NOT re-run (blocked) |
| 66 | `test_multiret` | YES | PASS (historical snapshot) | source-verified; guest runtime NOT re-run (blocked) |
| 67 | `test_negative_nums` | YES | PASS (historical snapshot) | source-verified; guest runtime NOT re-run (blocked) |
| 68 | `test_nested_if` | YES | PASS (historical snapshot) | source-verified; guest runtime NOT re-run (blocked) |
| 69 | `test_nested_while` | YES | PASS (historical snapshot) | source-verified; guest runtime NOT re-run (blocked) |
| 70 | `test_operator_precedence` | YES | PASS (historical snapshot) | source-verified; guest runtime NOT re-run (blocked) |
| 71 | `test_pair_ops` | YES | PASS (historical snapshot) | source-verified; guest runtime NOT re-run (blocked) |
| 72 | `test_process_win` | YES | PASS (historical snapshot) | source-verified; guest runtime NOT re-run (blocked) |
| 73 | `test_process_win_argv` | YES | PASS (historical snapshot) | source-verified; guest runtime NOT re-run (blocked) |
| 74 | `test_readline` | YES | PASS (historical snapshot) | source-verified; guest runtime NOT re-run (blocked) |
| 75 | `test_recursion` | YES | PASS (historical snapshot) | source-verified; guest runtime NOT re-run (blocked) |
| 76 | `test_sb_ops` | YES | PASS (historical snapshot) | source-verified; guest runtime NOT re-run (blocked) |
| 77 | `test_script_k` | YES | PASS (historical snapshot) | source-verified; guest runtime NOT re-run (blocked) |
| 78 | `test_settings` | YES | PASS (historical snapshot) | source-verified; guest runtime NOT re-run (blocked) |
| 79 | `test_shellrun` | YES | PASS (historical snapshot) | source-verified; guest runtime NOT re-run (blocked) |
| 80 | `test_shellrun_exit` | YES | PASS (historical snapshot) | source-verified; guest runtime NOT re-run (blocked) |
| 81 | `test_slice_append` | YES | PASS (historical snapshot) | source-verified; guest runtime NOT re-run (blocked) |
| 82 | `test_slices` | YES | PASS (historical snapshot) | source-verified; guest runtime NOT re-run (blocked) |
| 83 | `test_split` | YES | PASS (historical snapshot) | source-verified; guest runtime NOT re-run (blocked) |
| 84 | `test_starts_with` | YES | PASS (historical snapshot) | source-verified; guest runtime NOT re-run (blocked) |
| 85 | `test_static` | YES | PASS (historical snapshot) | source-verified; guest runtime NOT re-run (blocked) |
| 86 | `test_string_concat` | YES | PASS (historical snapshot) | source-verified; guest runtime NOT re-run (blocked) |
| 87 | `test_string_escape` | YES | PASS (historical snapshot) | source-verified; guest runtime NOT re-run (blocked) |
| 88 | `test_string_index` | YES | PASS (historical snapshot) | source-verified; guest runtime NOT re-run (blocked) |
| 89 | `test_string_ops` | YES | PASS (historical snapshot) | source-verified; guest runtime NOT re-run (blocked) |
| 90 | `test_struct_edge` | YES | PASS (historical snapshot) | source-verified; guest runtime NOT re-run (blocked) |
| 91 | `test_struct_env` | YES | PASS (historical snapshot) | source-verified; guest runtime NOT re-run (blocked) |
| 92 | `test_struct_literal` | YES | PASS (historical snapshot) | source-verified; guest runtime NOT re-run (blocked) |
| 93 | `test_structs` | YES | PASS (historical snapshot) | source-verified; guest runtime NOT re-run (blocked) |
| 94 | `test_substring` | YES | PASS (historical snapshot) | source-verified; guest runtime NOT re-run (blocked) |
| 95 | `test_switch` | YES | PASS (historical snapshot) | source-verified; guest runtime NOT re-run (blocked) |
| 96 | `test_threads_slice12` | YES | PASS (historical snapshot) | source-verified; guest runtime NOT re-run (blocked) |
| 97 | `test_to_int` | YES | PASS (historical snapshot) | source-verified; guest runtime NOT re-run (blocked) |
| 98 | `test_try_catch` | YES | PASS (historical snapshot) | source-verified; guest runtime NOT re-run (blocked) |
| 99 | `test_unary` | YES | PASS (historical snapshot) | source-verified; guest runtime NOT re-run (blocked) |
| 100 | `test_unixconnect` | YES | PASS (historical snapshot) | source-verified; guest runtime NOT re-run (blocked) |
| 101 | `test_url` | YES | PASS (historical snapshot) | source-verified; guest runtime NOT re-run (blocked) |
| 102 | `test_vulkan_probe` | YES | PASS (historical snapshot) | source-verified; guest runtime NOT re-run (blocked) |
| 103 | `test_while_break` | YES | PASS (historical snapshot) | source-verified; guest runtime NOT re-run (blocked) |
| 104 | `test_crypto_suite` | YES | no 2026-12-24 row | UN-GATED + PE BUILD FAIL (DEFECT, Windows ARM64): `bytesRaw` missing in arm64_host emitter; IR emitted (61733 B, sha256 c0bb8738...); guest blocked |
| 105 | `test_import` | YES | no 2026-12-24 row | UN-GATED (coverage gap) but PE BUILT gate-ready (279552 B, sha256 2d1d0224...); guest blocked |
| 106 | `test_kapsuleui_crystal` | YES | no 2026-12-24 row | UN-GATED (coverage gap) but PE BUILT gate-ready with KRYPTON_ROOT=$PWD (132096 B, sha256 1883a601...); guest blocked |
| 107 | `test_sha256` | YES | no 2026-12-24 row | UN-GATED + PE BUILD FAIL (DEFECT, Windows ARM64): `bytesRaw` missing in arm64_host emitter; IR emitted (25939 B, sha256 3f558c4e...); guest blocked |

Legacy rows in the sections below are earlier-packet measurements; for the
2026-12-24 gate status the gate records and per-PE inventory above are
normative for that 103-test snapshot (host-built clean and guest-verified PASS
on 2026-12-24). They are NOT a current-corpus claim: the 2026-12-30 disk count
is 109 tests / 107 applicable, and 4 tests (`test_crypto_suite`, `test_import`,
`test_kapsuleui_crystal`, `test_sha256`) have no 2026-12-24 gate row/evidence.

| Area | Status | Evidence | Blocker |
|---|---|---|---|
| Compiler (backend `arm64.k`) | **works, self-hosting** | `arm64_self.exe` (backend compiled by itself) runs on Windows ARM64 and emits a PE that runs `t1_arith` (exit 42) | - |
| Compiler (frontend + driver on Windows) | **missing** | - | M4 driver wiring; `kcc` on Windows still uses the x86 backend |
| Corpus (`tests/*.k`) | **historical snapshot (2026-12-24): host PE build gate 103/103 applicable clean; guest runtime 103/103 PASS. Current tree (2026-12-30, disk): 109 tests / 107 applicable; 4 new tests un-gated (coverage gap, Windows ARM64).** | 2026-12-24 fixed-frontend rebuild (`/tmp/winstage/verify_head_20261224_175912`): 103/103 applicable clean, 0 failed, 0 sizing/drift warnings, all PE machine `0xaa64`; 105 corpus − 2 excluded-by-design (`test_objc_smoke`, `test_objk_full`), per-PE inventory above; guest run `C:\krypton_gate_20261224_185019\RESULTS.txt` (3219 B, sha256 `9eb40c23d54c70789859d78e93e721c5aef746c83a61ae2a51a513fae464a86a`), `GUEST_GATE_RC=0`, `GATE: PASS`; supplemental Phase C/closure/wide suite 18/18 PASS (incl. `phase_c_nested`, `phase_c_widths`, `phase_c_writes`, `be_byteslice`). 2026-12-30 re-check (host-side): 109/107 corpus/excluded confirmed from disk; 2026-12-24 artifacts not present on this host; guest not rerun (blocked). Un-gated: `test_crypto_suite`, `test_import`, `test_kapsuleui_crystal`, `test_sha256`. | coverage gap (4 new tests un-gated); guest execution blocked on Brian's x64-emulation restore |
| libobjk runtime | **works** | `tests/test_libobjk_windows_arm64.k`: `[PASS] Windows ARM64 libobjk runtime` | - |
| kryptonfoundation.dll | **works** | `kf_loader.exe` loads the DLL, calls the exported ObjK self-test, prints `PASS kryptonfoundation`, exit 0 | - |
| Objective-K (Windows facade `objkwin`) | **partial** | compiles | ObjC interop (`objc_getClass`) and platform bindings; `environ` now supported |
| SmackUI -> KapsuleUI (core) | **works at runtime** | `tests/test_kapsuleui_smoke.k` all `[PASS]` (geometry, view tree, software surface) | **0 public refs** (header renames eliminated all residual `SmackUI` names; grep confirmed 0 across .k/.krh) | - |
| KapsuleUI Vulkan bridge | **guest-verified PASS (loader probe) in 103/103 gate** | `test_kapsuleui_vk_win` and `test_vulkan_probe` PASS in the 2026-12-24 guest gate (`RESULTS.txt` above); loader symbols resolve lazily from `vulkan-1.dll` (commit `f443399ed`) | full GPU instance/device/swapchain path beyond the loader probe unverified |
| Socam | **partial on Windows** | pure-Krypton Socam protocol/adaptor modules compile and pass the guest fixture tests in the 103/103 gate (`test_kapsuleui_mail_socam`, `test_kapsuleui_mail_app_socam`, `test_kapsuleui_mail_send_socam`, `test_kapsuleui_mail_slice2`, and related mail-source tests) using the guest-local fake IMAP/SMTP fixtures | `stdlib/socam` ObjC/AppKit app and `socam.dll` still have no Win32 sibling; no ARM64 driver |
| Closures (`CALL f N`) | **works** | `tests/closures.k` fully passes (incl. capture snapshot: `h1(0)` stays 5 after `m = 100`); `lambda_typed_param`, `lambda_higher`, `lambda_native` all pass (apply=36/25/17, twice=81, apply(inc,9)=10, f(7)=14, g(3,4)=43, h(11)=22, h(15)=30); `closure_two_arg` guest PASS: 20M consumed + 5M discarded 2-arg calls, apply2=39, twice2=76, sentinel keep=97531 | none observed; prior 2-arg stack-slot leak not reproducible (`closure_two_arg` RC=0, 1501 ms, PE sha256 `144b218569dc87c76528c18baf3281af976015716c2343814c4b485a13aaf870`) |

## Missing IR (backend), grouped

### Runtime naming aliases

| Alias | Status | Details |
|-------|--------|---------|
| `krypton.foundation` / `Krypton.Foundation` / `kryptonfoundation.dll` / `libkryptonfoundation` | active | one runtime version, ARM64 + x64; namespace used by all public APIs |  
| `SmackUI` | **zero refs** | header renames (windows/process/winsock .krh) eliminated all residual names; grep confirmed 0 across .k/.krh |  
| `socam.dll` | macOS only | ObjC/AppKit; no Win32 sibling yet |  
| `kapsuleui.dll` | Kryptic Glass plain API | same UI code on all platforms; no UI in core DLL; 14-imp import table |  
| `/kapsules/kash` / `kst` shebang | design | KASH stewardship: sealed at `/kapsules/kash` (shebang `#!/kapsules/kash`), `kst` runner at `#!/kapsules/kst` |
| `.kapsule` / `.kapp` bundle format | design | spec exists; no committed bundles; framework-level IR module `@k:kapsule`, sealed-at-creation metadata, entry thunk at `gcRva` |  

## Windows ARM64 backend IR status (formerly missing IR)

| Item | Current status (2026-12-24 clean-rebuild gate) |
|---|---|
| `BUILTIN exec` | implemented on Windows ARM64 via `CreateProcessA` + `CreatePipe`/`ReadFile` capture; guest-verified PASS for all 8 `test_exec*` tests plus `test_shellrun` and `test_shellrun_exit` in the 103/103 gate |
| indirect `CALL` of a non-function value | lowered; `closures.k` passes; 2-arg closure stack-discipline regression `closure_two_arg` guest PASS (20M consumed + 5M discarded calls, values/sentinel correct, RC=0, 1501 ms; prior leak not reproducible) |
| `environ` | implemented; guest-verified PASS (`test_env_ops`) |
| `readLine` | implemented; guest-verified PASS (`test_readline` in the 103/103 gate) |
| `rawAlloc`/`rawFree`/`rawRealloc` | implemented on Windows ARM64: `rawAlloc` maps to `sAlloc` (GC-managed); `rawFree` is a GC-safe no-op release hook returning the pointer; `rawRealloc` allocates via `sAlloc` and copies `min(old GC-header capacity, new n)` bytes. Guest-verified PASS: `type_anno_parse` (previously failed `CALL to unknown function (M1): rawFree`) and `raw_alloc_realloc` (previously failed `... rawRealloc`; `RAW_ALLOC_REALLOC_PASS`); `sanity_raw` and gate `test_threads_slice12` also pass |
| `sockMake`, `sockConnect`, `memfdCreate`, `ptyMaster`, `unixConnect`, `shellRun` | implemented/adapted for Windows ARM64 (Winsock/TCP and compatibility stubs); guest-verified PASS in the 103/103 gate (`test_linux_socket`, `test_linux_pty`, `test_unixconnect`, `test_shellrun`, `test_shellrun_exit`) |
| `objc_getClass` | macOS-only — `test_objc_smoke` and `test_objk_full` excluded-by-design from the Windows gate |
| `vkEnumerateInstanceVersion` | implemented via lazy `vulkan-1.dll` resolution (`f443399ed`); guest-verified PASS (`test_vulkan_probe`, `test_kapsuleui_vk_win`) in the 103/103 gate; full GPU instance/device/swapchain path beyond the loader probe unverified |
| `hex`, `bufGetQword`, `fround`, `range`, `parseInt` | implemented in the Windows ARM64 backend and guest-verified PASS where exercised (`test_linux_aarch64_parity`, `test_vulkan_probe`, `test_float`, `test_for_in`) in the 103/103 gate |
| `EXPORT` | implemented; guest-verified PASS (`test_dll_exports`) |
| `THROW` / `TRY` / `ENDTRY` | implemented; guest-verified PASS (`test_try_catch`) |

## Frontend fixes (self-hosted compiler)

- Type annotations in function params (`func apply(cb: closure, x)`) now
  parse as one param (the annotation type is skipped). Previously the
  frontend mis-parsed `name: type` into an extra parameter, so callee
  param counts and caller arg counts desynced (closure/higher-order
  programs crashed).
- `let NAME = funcptr(IDENT)` locals are tagged `fp`, so `NAME(args)`
  routes through `callPtr` (raw blr) instead of closure dispatch.
- Closure capture rewrite is active on the self-hosted frontend:
  a load of a var typed `__cap__:<name>` rewrites to
  `LOAD __env; PUSH "<name>"; envGet 2`, giving creation-time
  snapshot semantics (closures.k: `h1(0)` stays 5 after `m = 100`).
- Phase C struct/type scans now use portable `hasPrefix()` instead of
  `startsWith(...) == "1"` (the latter returned false on the Mach-O-built
  frontend, disabling the scans). Nested struct reads/writes and `let local
  TYPE` lower to typed buffer offsets; `phase_c_nested` and the other Phase C/closure/wide tests pass in the
  Windows ARM64 guest (supplemental suite 18/18).
- Wide literals now default to 64-bit tagged immediates (`KCC_WIDE_INT=0`
  restores the legacy `0x7EFFFFFF` ceiling), and typed `*u64`/`*i64` loads and
  stores lower to two raw dword operations so memory layout matches dword
  accesses while `bufGetQwordAt`/`bufSetQwordAt` retain raw/tagged qword-slot
  semantics for pointers, `__array`, and `__slice`. `phase_c_widths` and
  `phase_c_writes` now pass in guest (supplemental suite 18/18).

## Known runtime defects

- None open for the 103 gate; the prior 2-arg closure stack-slot leak is not reproducible (`closure_two_arg` guest PASS, RC=0, 1501 ms).

## 2.5.0 cross-target matrix (runtime / Objective-K / Socam / KapsuleUI)

One row per target. Cells say what the CURRENT evidence shows; first-hand
this-stretch evidence is marked "(proved)", documented-but-not-rerun is
"(doc)", anything not verified is "unknown" — never green by assumption.

| Target | Runtime | Objective-K | Socam | KapsuleUI |
|---|---|---|---|---|
| macOS arm64 | pass (proved: 2.5.0 self-host rebuilt and run 2026-12-12/13; gates 71/8 native, 19 driver) | pass (doc: 109-check gate; not rerun this stretch) | pass (doc: ObjC/AppKit native path; not rerun this stretch) | pass (doc: present example verified 2026-12-12; not rerun this stretch) |
| Linux aarch64 | pass (proved: seed self-host of wide-int compile.k green in kernel-dev 2026-12-13; 2.5.0 frontend shipped in-tree) | pass (doc: 17/17 native AArch64 per kryptos skill; not rerun this stretch) | pass (doc: live under weston, configure acked; not rerun this stretch) | pass (doc: 120-frame Wayland demo; not rerun this stretch) |
| Linux x86_64 | pass (doc: 2.5.0 frontend/host commit c08424dc0; gate doc 0dce9441e) | partial (doc: 12/17 under QEMU — pre-existing x86_64 frontend limitation) | partial (doc: smoke green 2026-12-12, commit 0dce9441e) | unknown |
| Windows ARM64 | **guest gate PASS 103/103 applicable (2026-12-24; `tests/test_*.k` = 105, 2 excluded-by-design: `test_objc_smoke`, `test_objk_full` — macOS-only Objective-C runtime/CoreFoundation; Apple-runtime interop is macOS-only per README M5)** `GUEST_GATE_RC=0`, `GATE: PASS`; exact RESULTS `C:\krypton_gate_20261224_185019\RESULTS.txt` (3219 B, sha256 `9eb40c23d54c70789859d78e93e721c5aef746c83a61ae2a51a513fae464a86a`); fresh fixed-frontend rebuild: 103/103 applicable PEs host-built clean, all `0xaa64`, 0 sizing/drift warnings; supplemental Phase C/closure/wide suite 18/18 PASS incl. `phase_c_nested`, `phase_c_widths`, `phase_c_writes`, `be_byteslice` | pass (proved: libobjk runtime `[PASS]` in guest; `test_objc_smoke`/`test_objk_full` excluded-by-design from Windows gate — macOS ObjC/CoreFoundation runtime; Windows ObjK evidence = objkwin + `test_libobjk_windows_arm64`) | partial (proved: pure-Krypton Socam IMAP/SMTP adaptor tests pass in the 103/103 guest gate against guest-local fake IMAP/SMTP fixtures; `socam.dll` ObjC/AppKit app has no Win32 sibling; bridge gate requires Darwin arm64; no ARM64 driver) | pass (proved: core smoke 13/13 `[PASS]` in guest incl. Kryptic Ice accents; `test_kapsuleui_vk_win` + `test_vulkan_probe` PASS in the 2026-12-24 103/103 gate, loader symbols resolve lazily from `vulkan-1.dll`; full GPU instance/device/swapchain path beyond the loader probe unverified) |
| Windows x86_64 | unknown (toolchain last reported 2.3.0; not exercised for 2.5.0) | unknown | unknown | unknown |

Wide-literal note: frontend default now accepts 64-bit tagged integers
(`KCC_WIDE_INT=0` restores legacy `0x7EFFFFFF`); Windows ARM64
`c_loadImm`/`immBytes` emit movz+3x movk. Guest runtime proven by
`phase_c_widths`/`phase_c_writes` (`4276993775`) and `be_byteslice`
(`0x123456789ABCDEF0`) in the supplemental suite (18/18 PASS).

## Kryptos Desktop Phase0 Protocol Inventory (light audit, no builds)

| Category | Status | Evidence |
|---|---|---|
| Wayland core protocols | ✅ implemented | `stdlib/wayland.k`: 53 func defs, LE wire protocol, bufGet/ Put, id allocation, sync, registry, shm, keyboard, pointer, touch, data device, data offer, surface, callback |
| XDG protocols | partial | `xdg_wm_base`, `xdg_surface`, `xdg_toplevel` active via `socam_linux/app.k` and `choc_linux.k`; `xdg_popup`, `xdg_shell` need full impl |
| Unstable extensions (zwp/ly*) | partial | `zwp_text_input_v3` referenced in comments only; `layer_shell`, `linux_dmabuf`, `linux_buffer`, `wp_relative_pointer`, `xdg_activity`, `privacy_screen` not implemented |
| Idle inhibition & screencopy | ❌ missing | `idle_inhibit`, `screencopy`, `wp_foreign_toplevel` not in codebase |
| Kryptos desktop pieces | ✅ present | `socam_linux/app.k` app connect/bind/pump/repaint; `choc_linux.k` input handling; `kapsuleui/` UI toolkit; `test_kapsuleui_smoke.k` all PASS |
| Dropdown/layout parity spec | ✅ audit complete | See Kryptos Dropdown/Layout Parity Spec inventory below |

### Kryptos Dropdown/Layout Parity Spec (light audit, no heavy builds)

| Area | Status | Details |
|---|---|---|
| Dropdown/popup controls | partial | okUI core (`stdlib/okui_core.k`) has 12 funcs (popup, combo, spinner, progress, slider, field, button, checkbox, label, choice/choiceIndex, add/choose helpers); BE emitters missing across all 3 backends (windows/ macOS/ X11); non-editable popup behavior (click-to-open, arrow-key nav) not implemented |
| Keyboard/focus/accessibility | partial | `choc_macos.k` has editable flag (`setEditable: 0/1`), bezeled flag, scroller; tab management in `gui.k`; no focus ring/tab-order/a11y in any backend; Wayland key conversion in `choc_linux.k`; no explicit a11y labels |
| Conditional controls | ❌ missing | No visible/enable/disable conditionals in FE or BE; `choc_macos.k` has `setEditable:` but no generic conditional emission |
| Layout hierarchy/resize | partial | `objk_layout.k` has 17 primitives (okRect, okInset, okMove, okResize, okTop/B/Left/Right, okBelow/Above/RightOf/LeftOf, okFrameR/okButtonR/okCheckboxR/okFieldR/okLabelR/okTextViewR/okProgressR/okSpinnerR); `gui.k` has layout stacks (Phase D) and RECT layout (left/top/right/bottom 4-pixel margins); no layout pass that computes child positions from parent rect; no per-child resize propagation; `okResize(r,w,h)` emit exists but no layout pass |
| Kryptos desktop pieces | ✅ present | `socam_linux/app.k` Wayland app lifecycle; `choc_linux.k` input handling; `kapsuleui/` UI toolkit; `test_kapsuleui_smoke.k` all PASS |
| Acceptance tests | ✅ 21/21 pass | Core suite; corpus 116/150 compile-green |
| Gaps | 12 items | See table above |

| Area | Status | Details |
|---|---|---|
| Installer arch selection | ❌ not started | Phase 2 after core fixes |
| KapsuleUI dll/Vulkan bridge | ✅ loader probe guest-verified | `test_kapsuleui_vk_win` + `test_vulkan_probe` PASS in the 103/103 gate via lazy `vulkan-1.dll`; full GPU instance/device/swapchain unverified |
| Socam Win32 sibling | ❌ missing | `socam.dll` ObjC/AppKit has no Win32 sibling; pure-Krypton Socam IMAP/SMTP adaptor tests pass in the guest gate using local fake fixtures |
| CreateProcessA ABI | ✅ works | all 8 `test_exec*` + `test_shellrun` / `test_shellrun_exit` PASS in the 103/103 guest gate |
| FFI general-int tagging | ✅ guest-verified | `test_bytes_win` PASS in the 103/103 guest gate (binary roundtrip 0x00-0xFF) |
| Dropdown/layout spec | ✅ audit complete | Light docs-only; no builds needed |



| Category | Status | Evidence |
|---|---|---|
| Wayland core protocols | ✅ implemented | `stdlib/wayland.k`: 53 func defs, LE wire protocol, bufGet/ Put, id allocation, sync, registry, shm, keyboard, pointer, touch, data device, data offer, surface, callback |
| XDG protocols | partial | `xdg_wm_base`, `xdg_surface`, `xdg_toplevel` active via `socam_linux/app.k` and `choc_linux.k`; `xdg_popup`, `xdg_shell` need full impl |
| Unstable extensions (zwp/ly*) | partial | `zwp_text_input_v3` referenced in comments only; `layer_shell`, `linux_dmabuf`, `linux_buffer`, `wp_relative_pointer`, `xdg_activity`, `privacy_screen` not implemented |
| Idle inhibition & screencopy | ❌ missing | `idle_inhibit`, `screencopy`, `wp_foreign_toplevel` not in codebase |
| Kryptos desktop pieces | ✅ present | `socam_linux/app.k` app connect/bind/pump/repaint; `choc_linux.k` input handling; `kapsuleui/` UI toolkit; `test_kapsuleui_smoke.k` all PASS |
| Acceptance tests | ✅ 21/21 pass | Core suite; corpus 116/150 compile-green |
| Gaps | 10 items | See table above |

| Category | Status | Evidence |
|---|---|---|
| Installer arch selection | ❌ not started | Phase 2 after core fixes |
| KapsuleUI dll/Vulkan bridge | ✅ loader probe guest-verified | `test_kapsuleui_vk_win` + `test_vulkan_probe` PASS in the 103/103 gate via lazy `vulkan-1.dll`; full GPU instance/device/swapchain unverified |
| Socam Win32 sibling | ❌ missing | `socam.dll` ObjC/AppKit has no Win32 sibling; pure-Krypton Socam IMAP/SMTP adaptor tests pass in the guest gate using local fake fixtures |
| CreateProcessA ABI | ✅ works | all 8 `test_exec*` + `test_shellrun` / `test_shellrun_exit` PASS in the 103/103 guest gate |
| FFI general-int tagging | ✅ guest-verified | `test_bytes_win` PASS in the 103/103 guest gate (binary roundtrip 0x00-0xFF) |



- None open for the 103 gate; the prior 2-arg closure stack-slot leak is not reproducible (`closure_two_arg` guest PASS, RC=0, 1501 ms).

## LSP impact list (resolved for Windows ARM64)

| Item | Status | Evidence |
|---|---|---|
| Native Windows ARM64 `kls.exe` | ✅ guest-verified | `lsp/kls.k` builds to a `182784` B PE (sha256 `9ecc6b343b1a2c5ff67595c99688b87f0cbeacf436213a8bfaed5eb8f8a8137a`); guest run of the LSP wire fixture (1298 B input sha256 `35b3c044759d7c602b33351ef05fa53311c9532d17e816d5d95f0c564dc2805a`) produced 6 response frames: `initialize` (kls 0.2.0 capabilities), 3 bad-buffer diagnostics, 0 diagnostics after full-sync `didChange`, 6 `documentSymbol` results, 263 completion items, and `shutdown` null; stdout 14949 B sha256 `1500ea99cdca4b89db6676fce724c8c1f6f1173320080b37d397dde391d59cab`, stderr 284 B sha256 `37057fa1d2ac78c5da2e2e5b19c137d8b74b367e58b243cade758b9702def180` |
| Entry naming | ✅ fixed and guest-verified | `lsp/symbols.k` recognizes `excite`, optional `excite <name>`, `main`, and `just run`/`go run` as SymbolKind.Method (6); `func main()` and `func excite()` remain Function (12). Failing-first `lsp/test_kls_parity.k` PE failed `[FAIL] excite entry symbol`; fixed PE `128512` B sha256 `a87fc871ab8d11ceba544633495f7973c5721a269f05b8daddd59ebf5227dcfa` guest PASS 28/28 with `LSP_KLS_PARITY_PASS` |
| Completion tables | ✅ fixed and guest-verified | `lsp/complete.k` now has 45 keywords (adds `excite`, `callback`, `go`, `jxt`, `process`) and 216 builtins mirroring `compiler/compile.k` (195) plus legacy helper names (21), including `environ`, `setEnviron`, and the full `buf*` family (`bufGetWordAt`, `bufSetWordAt`, `bufGetDwordAt`, `bufSetDwordAt`, `bufGetQwordAt`, `bufSetQwordAt`, `bufGet*AtBE`); verified in the same guest PASS |
| KapsuleUI rename | ✅ transition complete | `lsp/` sources and completion output contain zero `SmackUI` references; no alias needs to be advertised |

## Remaining Windows ARM64 blockers (verified 2026-12-24)

- **Windows ARM64 frontend/driver + bootstrap assets:** `KRYPTON_ROOT=$PWD
  bootstrap/kcc_driver_macos_aarch64 --target windows-arm64 tests/test_hello.k
  -o /tmp/winstage/wa_test.exe` exits `1` with `kcc: unsupported target
  windows-arm64`; `ls bootstrap/*windows*arm64*` reports `No such file or
  directory` (only `windows_x86_64` bootstrap driver/seed/host binaries are
  present). M4 driver wiring/self-hosting and Windows ARM64 bootstrap assets
  are still missing.
- **Full Vulkan GPU path:** the guest has `C:\Windows\System32\vulkan-1.dll`
  (loader API 1.3.301) and `Parallels Display Adapter (WDDM)`, but
  `test_vulkan_probe.exe` reports `vkCreateInstance rc=-9`
  (`VK_ERROR_INCOMPATIBLE_DRIVER`, no ICD; loader-only path). Instance/device/
  swapchain cannot be verified until a Vulkan ICD is available in the guest.
- **Socam Win32 sibling:** tracked `stdlib/socam/*` is the macOS AppKit app and
  `stdlib/socam_linux/*` is the Linux implementation; no Win32 sibling/driver
  exists. Uncommitted `stdlib/kapsuleui/socam/` belongs to another lane and was
  not touched. Objective-C interop remains excluded by design (Brian's call).
