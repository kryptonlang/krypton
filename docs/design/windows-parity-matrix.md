# Windows ARM64 parity matrix

Measured against the macOS-native pipeline. Runtime entries were actually run
in the Windows 11 ARM64 guest; compile-only entries are marked as such.

## Windows ARM64 parity gate (2.5.0)

Applicability: the `tests/test_*.k` corpus (105 files) minus two macOS-only
Objective-C runtime tests **excluded by design** (not failures):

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

- Applicable corpus: **103** (105 `tests/test_*.k` − 2 excluded-by-design).
- Windows parity gate (host PE build, 2026-12-24, `arm64_host_b14` / Windows
  ARM64 toolchain): **103 of 103 applicable built clean** (0 failed; 0
  sizing/drift warnings; all 103 PE headers verified ARM64 `0xaa64`).
- Guest runtime verification of the 103 applicable PEs: **guest-verified
  103/103 PASS** in the existing `Windows 11 (1)` guest (UUID
  `{7f8a52b5-1734-4827-8c23-2670ec75672e}`) on 2026-12-24:
  `GUEST_GATE_RC=0`, `GATE: PASS`, `applicable PEs found: 103 (expected 103)`,
  `applicable: 103 (passed 103 / failed 0)`.
  Exact RESULTS: `C:\krypton_gate_20261224_152116\RESULTS.txt`, **3219 bytes**, sha256
  `7617fbea6cf49b9eb9fb44b02c14c24ef13109e03d4d30226413535368d953f6`.
  Staged gate packet: `/tmp/winstage/krypton_gate_winarm64.zip` (2340660 bytes,
  sha256 `1dd5b6320f5642ef71585f1333409a2d14b6b3a1245d2b4bae6c7d048209f7dc`).
  Guest runner: `scripts/windows_arm64_gate.ps1` (same exclusion list, starts
  guest-local fake IMAP/SMTP PowerShell fixtures on free loopback ports,
  asserts 103 applicable PEs are present, prints `excluded-by-design` and
  `GATE: PASS/FAIL`).

### Excluded-by-design tests (2; not failures, not counted in the 103)

| Test | Gate classification | Exact reason |
|---|---|---|
| `test_objc_smoke` | **excluded-by-design** (not a failure; not counted) | Requires Apple Objective-C runtime/libobjc/CoreFoundation (`k:objc`, `head:objc`); no Objective-C runtime or CoreFoundation exists on Windows; Apple-runtime interop is macOS-only (`compiler/windows_arm64/README.md` M5); no Windows Objective-C runtime is being built. |
| `test_objk_full` | **excluded-by-design** (not a failure; not counted) | Requires Apple Objective-C runtime/libobjc/CoreFoundation (`k:objc`, `k:objk`); unavailable on Windows; Windows Objective-K evidence is `stdlib/objkwin.k` + `tests/test_libobjk_windows_arm64.k`. |

### Applicable PE inventory (103 of 103) — every entry guest-verified PASS

Host PE build gate: **103/103 applicable built clean** with `arm64_host_b14`
(2026-12-24; all PE headers ARM64 `0xaa64`; 0 sizing/drift warnings). Guest
runtime: **every PE entry below passed** in the 2026-12-24 guest run
(`C:\krypton_gate_20261224_152116\RESULTS.txt`, 3219 bytes, sha256
`7617fbea6cf49b9eb9fb44b02c14c24ef13109e03d4d30226413535368d953f6`):

| # | Test (PE) | Host PE build | Guest runtime | Exact reason |
|---:|---|---|---|---|
| 1 | `test_arithmetic` (58880 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_152116\RESULTS.txt` (3219 B, sha256 `7617fbea6cf49b9eb9fb44b02c14c24ef13109e03d4d30226413535368d953f6`). |
| 2 | `test_array` (61440 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_152116\RESULTS.txt` (3219 B, sha256 `7617fbea6cf49b9eb9fb44b02c14c24ef13109e03d4d30226413535368d953f6`). |
| 3 | `test_bool_vals` (56320 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_152116\RESULTS.txt` (3219 B, sha256 `7617fbea6cf49b9eb9fb44b02c14c24ef13109e03d4d30226413535368d953f6`). |
| 4 | `test_booleans` (62976 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_152116\RESULTS.txt` (3219 B, sha256 `7617fbea6cf49b9eb9fb44b02c14c24ef13109e03d4d30226413535368d953f6`). |
| 5 | `test_buffer` (56320 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_152116\RESULTS.txt` (3219 B, sha256 `7617fbea6cf49b9eb9fb44b02c14c24ef13109e03d4d30226413535368d953f6`). |
| 6 | `test_bytes` (103936 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_152116\RESULTS.txt` (3219 B, sha256 `7617fbea6cf49b9eb9fb44b02c14c24ef13109e03d4d30226413535368d953f6`). |
| 7 | `test_bytes_win` (100352 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_152116\RESULTS.txt` (3219 B, sha256 `7617fbea6cf49b9eb9fb44b02c14c24ef13109e03d4d30226413535368d953f6`). |
| 8 | `test_chained_calls` (56832 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_152116\RESULTS.txt` (3219 B, sha256 `7617fbea6cf49b9eb9fb44b02c14c24ef13109e03d4d30226413535368d953f6`). |
| 9 | `test_choc_dispatch` (255488 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_152116\RESULTS.txt` (3219 B, sha256 `7617fbea6cf49b9eb9fb44b02c14c24ef13109e03d4d30226413535368d953f6`). |
| 10 | `test_comparison` (57344 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_152116\RESULTS.txt` (3219 B, sha256 `7617fbea6cf49b9eb9fb44b02c14c24ef13109e03d4d30226413535368d953f6`). |
| 11 | `test_complex_expr` (58368 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_152116\RESULTS.txt` (3219 B, sha256 `7617fbea6cf49b9eb9fb44b02c14c24ef13109e03d4d30226413535368d953f6`). |
| 12 | `test_conpty_win` (138240 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_152116\RESULTS.txt` (3219 B, sha256 `7617fbea6cf49b9eb9fb44b02c14c24ef13109e03d4d30226413535368d953f6`). |
| 13 | `test_count` (55296 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_152116\RESULTS.txt` (3219 B, sha256 `7617fbea6cf49b9eb9fb44b02c14c24ef13109e03d4d30226413535368d953f6`). |
| 14 | `test_datetime` (80384 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_152116\RESULTS.txt` (3219 B, sha256 `7617fbea6cf49b9eb9fb44b02c14c24ef13109e03d4d30226413535368d953f6`). |
| 15 | `test_defer` (55808 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_152116\RESULTS.txt` (3219 B, sha256 `7617fbea6cf49b9eb9fb44b02c14c24ef13109e03d4d30226413535368d953f6`). |
| 16 | `test_division` (57344 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_152116\RESULTS.txt` (3219 B, sha256 `7617fbea6cf49b9eb9fb44b02c14c24ef13109e03d4d30226413535368d953f6`). |
| 17 | `test_dll_exports` (54784 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_152116\RESULTS.txt` (3219 B, sha256 `7617fbea6cf49b9eb9fb44b02c14c24ef13109e03d4d30226413535368d953f6`). |
| 18 | `test_edge_cases` (58368 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_152116\RESULTS.txt` (3219 B, sha256 `7617fbea6cf49b9eb9fb44b02c14c24ef13109e03d4d30226413535368d953f6`). |
| 19 | `test_empty_string` (56832 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_152116\RESULTS.txt` (3219 B, sha256 `7617fbea6cf49b9eb9fb44b02c14c24ef13109e03d4d30226413535368d953f6`). |
| 20 | `test_enum` (56320 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_152116\RESULTS.txt` (3219 B, sha256 `7617fbea6cf49b9eb9fb44b02c14c24ef13109e03d4d30226413535368d953f6`). |
| 21 | `test_enum_exhaustive` (59392 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_152116\RESULTS.txt` (3219 B, sha256 `7617fbea6cf49b9eb9fb44b02c14c24ef13109e03d4d30226413535368d953f6`). |
| 22 | `test_enum_payload` (66560 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_152116\RESULTS.txt` (3219 B, sha256 `7617fbea6cf49b9eb9fb44b02c14c24ef13109e03d4d30226413535368d953f6`). |
| 23 | `test_env_ops` (55808 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_152116\RESULTS.txt` (3219 B, sha256 `7617fbea6cf49b9eb9fb44b02c14c24ef13109e03d4d30226413535368d953f6`). |
| 24 | `test_exec` (54272 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_152116\RESULTS.txt` (3219 B, sha256 `7617fbea6cf49b9eb9fb44b02c14c24ef13109e03d4d30226413535368d953f6`). |
| 25 | `test_exec_concat` (54272 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_152116\RESULTS.txt` (3219 B, sha256 `7617fbea6cf49b9eb9fb44b02c14c24ef13109e03d4d30226413535368d953f6`). |
| 26 | `test_exec_let` (54272 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_152116\RESULTS.txt` (3219 B, sha256 `7617fbea6cf49b9eb9fb44b02c14c24ef13109e03d4d30226413535368d953f6`). |
| 27 | `test_exec_min` (54272 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_152116\RESULTS.txt` (3219 B, sha256 `7617fbea6cf49b9eb9fb44b02c14c24ef13109e03d4d30226413535368d953f6`). |
| 28 | `test_exec_pre` (54272 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_152116\RESULTS.txt` (3219 B, sha256 `7617fbea6cf49b9eb9fb44b02c14c24ef13109e03d4d30226413535368d953f6`). |
| 29 | `test_exec_print` (54272 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_152116\RESULTS.txt` (3219 B, sha256 `7617fbea6cf49b9eb9fb44b02c14c24ef13109e03d4d30226413535368d953f6`). |
| 30 | `test_exec_t2` (54272 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_152116\RESULTS.txt` (3219 B, sha256 `7617fbea6cf49b9eb9fb44b02c14c24ef13109e03d4d30226413535368d953f6`). |
| 31 | `test_exec_twice` (54272 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_152116\RESULTS.txt` (3219 B, sha256 `7617fbea6cf49b9eb9fb44b02c14c24ef13109e03d4d30226413535368d953f6`). |
| 32 | `test_file_read` (55808 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_152116\RESULTS.txt` (3219 B, sha256 `7617fbea6cf49b9eb9fb44b02c14c24ef13109e03d4d30226413535368d953f6`). |
| 33 | `test_float` (71680 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_152116\RESULTS.txt` (3219 B, sha256 `7617fbea6cf49b9eb9fb44b02c14c24ef13109e03d4d30226413535368d953f6`). |
| 34 | `test_for_in` (58368 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_152116\RESULTS.txt` (3219 B, sha256 `7617fbea6cf49b9eb9fb44b02c14c24ef13109e03d4d30226413535368d953f6`). |
| 35 | `test_format` (56320 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_152116\RESULTS.txt` (3219 B, sha256 `7617fbea6cf49b9eb9fb44b02c14c24ef13109e03d4d30226413535368d953f6`). |
| 36 | `test_fs_extended` (78848 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_152116\RESULTS.txt` (3219 B, sha256 `7617fbea6cf49b9eb9fb44b02c14c24ef13109e03d4d30226413535368d953f6`). |
| 37 | `test_func_calls` (56832 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_152116\RESULTS.txt` (3219 B, sha256 `7617fbea6cf49b9eb9fb44b02c14c24ef13109e03d4d30226413535368d953f6`). |
| 38 | `test_hello` (54272 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_152116\RESULTS.txt` (3219 B, sha256 `7617fbea6cf49b9eb9fb44b02c14c24ef13109e03d4d30226413535368d953f6`). |
| 39 | `test_htmk` (83968 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_152116\RESULTS.txt` (3219 B, sha256 `7617fbea6cf49b9eb9fb44b02c14c24ef13109e03d4d30226413535368d953f6`). |
| 40 | `test_int_ceiling` (55808 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_152116\RESULTS.txt` (3219 B, sha256 `7617fbea6cf49b9eb9fb44b02c14c24ef13109e03d4d30226413535368d953f6`). |
| 41 | `test_interfaces` (55808 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_152116\RESULTS.txt` (3219 B, sha256 `7617fbea6cf49b9eb9fb44b02c14c24ef13109e03d4d30226413535368d953f6`). |
| 42 | `test_interpolation` (56320 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_152116\RESULTS.txt` (3219 B, sha256 `7617fbea6cf49b9eb9fb44b02c14c24ef13109e03d4d30226413535368d953f6`). |
| 43 | `test_kapsuleui_mail` (384512 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_152116\RESULTS.txt` (3219 B, sha256 `7617fbea6cf49b9eb9fb44b02c14c24ef13109e03d4d30226413535368d953f6`). |
| 44 | `test_kapsuleui_mail_app` (361984 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_152116\RESULTS.txt` (3219 B, sha256 `7617fbea6cf49b9eb9fb44b02c14c24ef13109e03d4d30226413535368d953f6`). |
| 45 | `test_kapsuleui_mail_app_socam` (399872 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_152116\RESULTS.txt` (3219 B, sha256 `7617fbea6cf49b9eb9fb44b02c14c24ef13109e03d4d30226413535368d953f6`). |
| 46 | `test_kapsuleui_mail_group_virtual` (359424 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_152116\RESULTS.txt` (3219 B, sha256 `7617fbea6cf49b9eb9fb44b02c14c24ef13109e03d4d30226413535368d953f6`). |
| 47 | `test_kapsuleui_mail_send_socam` (357376 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_152116\RESULTS.txt` (3219 B, sha256 `7617fbea6cf49b9eb9fb44b02c14c24ef13109e03d4d30226413535368d953f6`). |
| 48 | `test_kapsuleui_mail_slice2` (382464 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_152116\RESULTS.txt` (3219 B, sha256 `7617fbea6cf49b9eb9fb44b02c14c24ef13109e03d4d30226413535368d953f6`). |
| 49 | `test_kapsuleui_mail_socam` (397312 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_152116\RESULTS.txt` (3219 B, sha256 `7617fbea6cf49b9eb9fb44b02c14c24ef13109e03d4d30226413535368d953f6`). |
| 50 | `test_kapsuleui_mail_source_interface` (363520 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_152116\RESULTS.txt` (3219 B, sha256 `7617fbea6cf49b9eb9fb44b02c14c24ef13109e03d4d30226413535368d953f6`). |
| 51 | `test_kapsuleui_mail_swipe` (367104 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_152116\RESULTS.txt` (3219 B, sha256 `7617fbea6cf49b9eb9fb44b02c14c24ef13109e03d4d30226413535368d953f6`). |
| 52 | `test_kapsuleui_material` (99840 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_152116\RESULTS.txt` (3219 B, sha256 `7617fbea6cf49b9eb9fb44b02c14c24ef13109e03d4d30226413535368d953f6`). |
| 53 | `test_kapsuleui_smoke` (126976 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_152116\RESULTS.txt` (3219 B, sha256 `7617fbea6cf49b9eb9fb44b02c14c24ef13109e03d4d30226413535368d953f6`). |
| 54 | `test_kapsuleui_vk_win` (54784 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_152116\RESULTS.txt` (3219 B, sha256 `7617fbea6cf49b9eb9fb44b02c14c24ef13109e03d4d30226413535368d953f6`). |
| 55 | `test_kweb_cli` (333312 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_152116\RESULTS.txt` (3219 B, sha256 `7617fbea6cf49b9eb9fb44b02c14c24ef13109e03d4d30226413535368d953f6`). |
| 56 | `test_len` (57856 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_152116\RESULTS.txt` (3219 B, sha256 `7617fbea6cf49b9eb9fb44b02c14c24ef13109e03d4d30226413535368d953f6`). |
| 57 | `test_libobjk_linux` (212480 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_152116\RESULTS.txt` (3219 B, sha256 `7617fbea6cf49b9eb9fb44b02c14c24ef13109e03d4d30226413535368d953f6`). |
| 58 | `test_libobjk_windows_arm64` (212992 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_152116\RESULTS.txt` (3219 B, sha256 `7617fbea6cf49b9eb9fb44b02c14c24ef13109e03d4d30226413535368d953f6`). |
| 59 | `test_line_ops` (56320 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_152116\RESULTS.txt` (3219 B, sha256 `7617fbea6cf49b9eb9fb44b02c14c24ef13109e03d4d30226413535368d953f6`). |
| 60 | `test_linux_aarch64_parity` (66048 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_152116\RESULTS.txt` (3219 B, sha256 `7617fbea6cf49b9eb9fb44b02c14c24ef13109e03d4d30226413535368d953f6`). |
| 61 | `test_linux_fd` (55808 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_152116\RESULTS.txt` (3219 B, sha256 `7617fbea6cf49b9eb9fb44b02c14c24ef13109e03d4d30226413535368d953f6`). |
| 62 | `test_linux_pty` (57344 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_152116\RESULTS.txt` (3219 B, sha256 `7617fbea6cf49b9eb9fb44b02c14c24ef13109e03d4d30226413535368d953f6`). |
| 63 | `test_linux_socket` (59392 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_152116\RESULTS.txt` (3219 B, sha256 `7617fbea6cf49b9eb9fb44b02c14c24ef13109e03d4d30226413535368d953f6`). |
| 64 | `test_logical` (57856 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_152116\RESULTS.txt` (3219 B, sha256 `7617fbea6cf49b9eb9fb44b02c14c24ef13109e03d4d30226413535368d953f6`). |
| 65 | `test_modulo` (56832 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_152116\RESULTS.txt` (3219 B, sha256 `7617fbea6cf49b9eb9fb44b02c14c24ef13109e03d4d30226413535368d953f6`). |
| 66 | `test_multiret` (58368 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_152116\RESULTS.txt` (3219 B, sha256 `7617fbea6cf49b9eb9fb44b02c14c24ef13109e03d4d30226413535368d953f6`). |
| 67 | `test_negative_nums` (57856 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_152116\RESULTS.txt` (3219 B, sha256 `7617fbea6cf49b9eb9fb44b02c14c24ef13109e03d4d30226413535368d953f6`). |
| 68 | `test_nested_if` (58368 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_152116\RESULTS.txt` (3219 B, sha256 `7617fbea6cf49b9eb9fb44b02c14c24ef13109e03d4d30226413535368d953f6`). |
| 69 | `test_nested_while` (57344 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_152116\RESULTS.txt` (3219 B, sha256 `7617fbea6cf49b9eb9fb44b02c14c24ef13109e03d4d30226413535368d953f6`). |
| 70 | `test_operator_precedence` (56832 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_152116\RESULTS.txt` (3219 B, sha256 `7617fbea6cf49b9eb9fb44b02c14c24ef13109e03d4d30226413535368d953f6`). |
| 71 | `test_pair_ops` (57344 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_152116\RESULTS.txt` (3219 B, sha256 `7617fbea6cf49b9eb9fb44b02c14c24ef13109e03d4d30226413535368d953f6`). |
| 72 | `test_process_win` (135680 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_152116\RESULTS.txt` (3219 B, sha256 `7617fbea6cf49b9eb9fb44b02c14c24ef13109e03d4d30226413535368d953f6`). |
| 73 | `test_process_win_argv` (105472 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_152116\RESULTS.txt` (3219 B, sha256 `7617fbea6cf49b9eb9fb44b02c14c24ef13109e03d4d30226413535368d953f6`). |
| 74 | `test_readline` (54272 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_152116\RESULTS.txt` (3219 B, sha256 `7617fbea6cf49b9eb9fb44b02c14c24ef13109e03d4d30226413535368d953f6`). |
| 75 | `test_recursion` (59392 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_152116\RESULTS.txt` (3219 B, sha256 `7617fbea6cf49b9eb9fb44b02c14c24ef13109e03d4d30226413535368d953f6`). |
| 76 | `test_sb_ops` (56832 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_152116\RESULTS.txt` (3219 B, sha256 `7617fbea6cf49b9eb9fb44b02c14c24ef13109e03d4d30226413535368d953f6`). |
| 77 | `test_script_k` (333824 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_152116\RESULTS.txt` (3219 B, sha256 `7617fbea6cf49b9eb9fb44b02c14c24ef13109e03d4d30226413535368d953f6`). |
| 78 | `test_settings` (69632 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_152116\RESULTS.txt` (3219 B, sha256 `7617fbea6cf49b9eb9fb44b02c14c24ef13109e03d4d30226413535368d953f6`). |
| 79 | `test_shellrun` (54272 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_152116\RESULTS.txt` (3219 B, sha256 `7617fbea6cf49b9eb9fb44b02c14c24ef13109e03d4d30226413535368d953f6`). |
| 80 | `test_shellrun_exit` (54272 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_152116\RESULTS.txt` (3219 B, sha256 `7617fbea6cf49b9eb9fb44b02c14c24ef13109e03d4d30226413535368d953f6`). |
| 81 | `test_slice_append` (229888 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_152116\RESULTS.txt` (3219 B, sha256 `7617fbea6cf49b9eb9fb44b02c14c24ef13109e03d4d30226413535368d953f6`). |
| 82 | `test_slices` (218624 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_152116\RESULTS.txt` (3219 B, sha256 `7617fbea6cf49b9eb9fb44b02c14c24ef13109e03d4d30226413535368d953f6`). |
| 83 | `test_split` (56832 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_152116\RESULTS.txt` (3219 B, sha256 `7617fbea6cf49b9eb9fb44b02c14c24ef13109e03d4d30226413535368d953f6`). |
| 84 | `test_starts_with` (56832 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_152116\RESULTS.txt` (3219 B, sha256 `7617fbea6cf49b9eb9fb44b02c14c24ef13109e03d4d30226413535368d953f6`). |
| 85 | `test_static` (56320 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_152116\RESULTS.txt` (3219 B, sha256 `7617fbea6cf49b9eb9fb44b02c14c24ef13109e03d4d30226413535368d953f6`). |
| 86 | `test_string_concat` (57344 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_152116\RESULTS.txt` (3219 B, sha256 `7617fbea6cf49b9eb9fb44b02c14c24ef13109e03d4d30226413535368d953f6`). |
| 87 | `test_string_escape` (56320 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_152116\RESULTS.txt` (3219 B, sha256 `7617fbea6cf49b9eb9fb44b02c14c24ef13109e03d4d30226413535368d953f6`). |
| 88 | `test_string_index` (56320 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_152116\RESULTS.txt` (3219 B, sha256 `7617fbea6cf49b9eb9fb44b02c14c24ef13109e03d4d30226413535368d953f6`). |
| 89 | `test_string_ops` (57856 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_152116\RESULTS.txt` (3219 B, sha256 `7617fbea6cf49b9eb9fb44b02c14c24ef13109e03d4d30226413535368d953f6`). |
| 90 | `test_struct_edge` (58880 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_152116\RESULTS.txt` (3219 B, sha256 `7617fbea6cf49b9eb9fb44b02c14c24ef13109e03d4d30226413535368d953f6`). |
| 91 | `test_struct_env` (57856 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_152116\RESULTS.txt` (3219 B, sha256 `7617fbea6cf49b9eb9fb44b02c14c24ef13109e03d4d30226413535368d953f6`). |
| 92 | `test_struct_literal` (57856 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_152116\RESULTS.txt` (3219 B, sha256 `7617fbea6cf49b9eb9fb44b02c14c24ef13109e03d4d30226413535368d953f6`). |
| 93 | `test_structs` (58368 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_152116\RESULTS.txt` (3219 B, sha256 `7617fbea6cf49b9eb9fb44b02c14c24ef13109e03d4d30226413535368d953f6`). |
| 94 | `test_substring` (57344 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_152116\RESULTS.txt` (3219 B, sha256 `7617fbea6cf49b9eb9fb44b02c14c24ef13109e03d4d30226413535368d953f6`). |
| 95 | `test_switch` (56832 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_152116\RESULTS.txt` (3219 B, sha256 `7617fbea6cf49b9eb9fb44b02c14c24ef13109e03d4d30226413535368d953f6`). |
| 96 | `test_threads_slice12` (324608 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_152116\RESULTS.txt` (3219 B, sha256 `7617fbea6cf49b9eb9fb44b02c14c24ef13109e03d4d30226413535368d953f6`). |
| 97 | `test_to_int` (56320 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_152116\RESULTS.txt` (3219 B, sha256 `7617fbea6cf49b9eb9fb44b02c14c24ef13109e03d4d30226413535368d953f6`). |
| 98 | `test_try_catch` (57856 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_152116\RESULTS.txt` (3219 B, sha256 `7617fbea6cf49b9eb9fb44b02c14c24ef13109e03d4d30226413535368d953f6`). |
| 99 | `test_unary` (56832 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_152116\RESULTS.txt` (3219 B, sha256 `7617fbea6cf49b9eb9fb44b02c14c24ef13109e03d4d30226413535368d953f6`). |
| 100 | `test_unixconnect` (54784 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_152116\RESULTS.txt` (3219 B, sha256 `7617fbea6cf49b9eb9fb44b02c14c24ef13109e03d4d30226413535368d953f6`). |
| 101 | `test_url` (75264 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_152116\RESULTS.txt` (3219 B, sha256 `7617fbea6cf49b9eb9fb44b02c14c24ef13109e03d4d30226413535368d953f6`). |
| 102 | `test_vulkan_probe` (68608 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_152116\RESULTS.txt` (3219 B, sha256 `7617fbea6cf49b9eb9fb44b02c14c24ef13109e03d4d30226413535368d953f6`). |
| 103 | `test_while_break` (57856 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_152116\RESULTS.txt` (3219 B, sha256 `7617fbea6cf49b9eb9fb44b02c14c24ef13109e03d4d30226413535368d953f6`). |

Legacy rows in the sections below are earlier-packet measurements; for the
2026-12-24 gate status the gate records and per-PE inventory above are
normative: all 103 applicable PEs are host-built clean and guest-verified PASS.

| Area | Status | Evidence | Blocker |
|---|---|---|---|
| Compiler (backend `arm64.k`) | **works, self-hosting** | `arm64_self.exe` (backend compiled by itself) runs on Windows ARM64 and emits a PE that runs `t1_arith` (exit 42) | - |
| Compiler (frontend + driver on Windows) | **missing** | - | M4 driver wiring; `kcc` on Windows still uses the x86 backend |
| Corpus (`tests/*.k`) | **host PE build gate 103/103 applicable clean; guest runtime 103/103 PASS** | 2026-12-24 `arm64_host_b14` build: 103/103 applicable clean, 0 failed, 0 sizing/drift warnings, all PE machine `0xaa64`; 105 corpus − 2 excluded-by-design (`test_objc_smoke`, `test_objk_full`), per-PE inventory above; guest run `C:\krypton_gate_20261224_152116\RESULTS.txt` (3219 B, sha256 `7617fbea6cf49b9eb9fb44b02c14c24ef13109e03d4d30226413535368d953f6`), `GUEST_GATE_RC=0`, `GATE: PASS` | - |
| libobjk runtime | **works** | `tests/test_libobjk_windows_arm64.k`: `[PASS] Windows ARM64 libobjk runtime` | - |
| kryptonfoundation.dll | **works** | `kf_loader.exe` loads the DLL, calls the exported ObjK self-test, prints `PASS kryptonfoundation`, exit 0 | - |
| Objective-K (Windows facade `objkwin`) | **partial** | compiles | ObjC interop (`objc_getClass`) and platform bindings; `environ` now supported |
| SmackUI -> KapsuleUI (core) | **works at runtime** | `tests/test_kapsuleui_smoke.k` all `[PASS]` (geometry, view tree, software surface) | **0 public refs** (header renames eliminated all residual `SmackUI` names; grep confirmed 0 across .k/.krh) | - |
| KapsuleUI Vulkan bridge | **guest-verified PASS (loader probe) in 103/103 gate** | `test_kapsuleui_vk_win` and `test_vulkan_probe` PASS in the 2026-12-24 guest gate (`RESULTS.txt` above); loader symbols resolve lazily from `vulkan-1.dll` (commit `f443399ed`) | full GPU instance/device/swapchain path beyond the loader probe unverified |
| Socam | **missing on Windows** | `stdlib/socam` compiles but is ObjC/AppKit | no ObjC runtime on Windows; no Win32 Socam sibling yet |
| Closures (`CALL f N`) | **works** | `tests/closures.k` fully passes (incl. capture snapshot: `h1(0)` stays 5 after `m = 100`); `lambda_typed_param`, `lambda_higher`, `lambda_native` all pass (apply=36/25/17, twice=81, apply(inc,9)=10, f(7)=14, g(3,4)=43, h(11)=22, h(15)=30) | 2-arg closure calls leak stack slots (value-correct, pointer drift) |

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

## Missing IR (backend), grouped

| Item | Tests |
|---|---|
| `BUILTIN exec` | 10 compile; runtime crashes inside CreateProcessA in KERNELBASE even with dwFlags=0, bInheritHandles=0, writable command line, correct &SI/&PI; CreatePipe and the post-call path are proven by patching the call out |
| indirect `CALL` of a non-function value | lowered; `closures.k` passes, higher-order cases crash, one slot drifts per call |
| `environ` | 3 (now implemented; re-sweep pending) |
| `readLine` | implemented and runtime-proven (`test_readline`: `Hello, hello world!`) |
| `rawAlloc`/`rawFree`/`rawRealloc` | 3 |
| `sockMake`, `sockConnect`, `memfdCreate`, `ptyMaster`, `unixConnect`, `shellRun` | POSIX-only: not applicable to Windows |
| `objc_getClass` | macOS-only — `test_objc_smoke` and `test_objk_full` excluded-by-design from the Windows gate |
| `vkEnumerateInstanceVersion` | implemented via lazy `vulkan-1.dll` resolution (`f443399ed`); guest runtime unverified |
| `hex`, `bufGetQword`, `fround`, `range`, `parseInt` | 1 each (several now implemented) |
| `EXPORT` | implemented |
| `THROW` / `TRY` / `ENDTRY` | 1 |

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

## Known runtime defects

- `phase_c_nested`: nested struct field chain (`p.pos.x`) passes a non-env
  value to `sGetField`.
- Frontend enforces the old `0x7EFFFFFF` integer ceiling for large literals
  unless the target opts in.

## 2.5.0 cross-target matrix (runtime / Objective-K / Socam / KapsuleUI)

One row per target. Cells say what the CURRENT evidence shows; first-hand
this-stretch evidence is marked "(proved)", documented-but-not-rerun is
"(doc)", anything not verified is "unknown" — never green by assumption.

| Target | Runtime | Objective-K | Socam | KapsuleUI |
|---|---|---|---|---|
| macOS arm64 | pass (proved: 2.5.0 self-host rebuilt and run 2026-12-12/13; gates 71/8 native, 19 driver) | pass (doc: 109-check gate; not rerun this stretch) | pass (doc: ObjC/AppKit native path; not rerun this stretch) | pass (doc: present example verified 2026-12-12; not rerun this stretch) |
| Linux aarch64 | pass (proved: seed self-host of wide-int compile.k green in kernel-dev 2026-12-13; 2.5.0 frontend shipped in-tree) | pass (doc: 17/17 native AArch64 per kryptos skill; not rerun this stretch) | pass (doc: live under weston, configure acked; not rerun this stretch) | pass (doc: 120-frame Wayland demo; not rerun this stretch) |
| Linux x86_64 | pass (doc: 2.5.0 frontend/host commit c08424dc0; gate doc 0dce9441e) | partial (doc: 12/17 under QEMU — pre-existing x86_64 frontend limitation) | partial (doc: smoke green 2026-12-12, commit 0dce9441e) | unknown |
| Windows ARM64 | **guest gate PASS 103/103 applicable (2026-12-24; `tests/test_*.k` = 105, 2 excluded-by-design: `test_objc_smoke`, `test_objk_full` — macOS-only Objective-C runtime/CoreFoundation; Apple-runtime interop is macOS-only per README M5)** `GUEST_GATE_RC=0`, `GATE: PASS`; exact RESULTS `C:\krypton_gate_20261224_152116\RESULTS.txt` (3219 B, sha256 `7617fbea6cf49b9eb9fb44b02c14c24ef13109e03d4d30226413535368d953f6`); 103/103 applicable PEs host-built clean with 0 sizing/drift warnings | pass (proved: libobjk runtime `[PASS]` in guest; `test_objc_smoke`/`test_objk_full` excluded-by-design from Windows gate — macOS ObjC/CoreFoundation runtime; Windows ObjK evidence = objkwin + `test_libobjk_windows_arm64`) | missing (measured 2026-12-17: all 4 socam modules FE-red rc=99 silent; no Win32 sibling; bridge gate requires Darwin arm64; no ARM64 driver) | pass (proved 2026-12-14: core smoke 13/13 `[PASS]` in guest incl. Kryptic Ice accents; Vulkan bridge probe live - loader 1.3.301 resolved via loadLibrary/getProcAddress/callDll1, rc=0; full GPU instance/device/swapchain path beyond the probe unverified) |
| Windows x86_64 | unknown (toolchain last reported 2.3.0; not exercised for 2.5.0) | unknown | unknown | unknown |

Wide-literal note: `KCC_WIDE_INT=1` frontend gate + Windows ARM64
`c_loadImm`/`immBytes` 64-bit tagged immediates are verified at the IR level
(hex 0x123456789ABCDEF0 -> PUSH 1311768467463790320 exact); PE runtime proof
in the guest is the open acceptance step.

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
| KapsuleUI dll/Vulkan bridge | ❌ missing | `vkEnumerateInstanceVersion` import needed; plain API only |
| Socam Win32 sibling | ❌ missing | macOS ObjC/AppKit only; no Win32 code path |
| CreateProcessA ABI | ❌ crash inside KERNELBASE | 10 exec tests fault in guest |
| FFI general-int tagging | ⚠️ type-directed krh info | `test_bytes_win` compiles but `[FAIL] binary file write` |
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
| KapsuleUI dll/Vulkan bridge | ❌ missing | `vkEnumerateInstanceVersion` import needed; plain API only |
| Socam Win32 sibling | ❌ missing | macOS ObjC/AppKit only; no Win32 code path |
| CreateProcessA ABI | ❌ crash inside KERNELBASE | 10 exec tests fault in guest |
| FFI general-int tagging | ⚠️ type-directed krh info | `test_bytes_win` compiles but `[FAIL] binary file write` |



- `phase_c_nested`: nested struct field chain (`p.pos.x`) passes a non-env
  value to `sGetField`.
- Frontend enforces the old `0x7EFFFFFF` integer ceiling for large literals
  unless the target opts in.
- 2-arg closure calls leak stack slots (value-correct, pointer drift).

## LSP impact list

- `lsp/kls.k` imports `head:windows`; a Windows ARM64 `kls.exe` is gated by the
  same backend gaps (closures, sockets, exec, exceptions, environ).
- KapsuleUI rename: LSP docs/completions referencing SmackUI need the alias
  transition.
- Entry naming: LSP entry detection should accept `excite`, `main`, and
  `just run`.
- New builtins (`environ`, `buf*` family) belong in completion/builtin tables.
