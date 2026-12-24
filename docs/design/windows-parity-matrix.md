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
- Windows parity gate (fresh clean rebuild from committed HEAD, 2026-12-24,
  in `/tmp/winstage/verify_head_20261224_175912`): **103 of 103 applicable
  built clean** (0 failed; 0 sizing/drift warnings; all 103 PE headers verified
  ARM64 `0xaa64`). Final gate re-run is against clean HEAD
  `4545fec4a8ea0f46121854638f0783b3650fc9f9` on the packet rebuilt with the
  Windows ARM64 rawFree/rawRealloc backend fix (source code through
  `ee723c1ba`; later commits are docs-only), containing the requested
  `0b3121271` and `2e90c68` ancestors plus compiler fixes `dd1b230b3` and
  `4fd16c81e`. The Phase C struct/type scan gap was fixed in `compiler/compile.k`
  with a portable `hasPrefix()` (commit `dd1b230b3`) replacing dead
  `startsWith(...) == "1"` checks that disabled the scans on the Mach-O-built
  host frontend, and default 64-bit tagged ints + typed-u64 raw-memory lowering
  (commit `4fd16c81e`); rebuilt host frontend/seed sha256
  `aa7ff2ee66c6135ffc34a0359def7c813b737a702db0e7d3140d749735d2d30d`. All 103
  test PEs and `kcc-bin.exe` (`581120` B, sha256
  `c00f8fd1d1f795569f0727a5ad9e17be03a4151f89b29fecde84ee386504064a`) were
  rebuilt clean against the fresh backend host
  (`/tmp/winstage/verify_raw_20261224_182406/arm64_host_host`, sha256
  `ff8381aba01fa148d23a00e928a53d7d0a4c7e3e219339dd336847cbe3575956`); the
  Windows UUID/script/fsx fixes (`63a5bfa34`, `1413c2074`) remain included.
  Mail-test imports were built against a stable `KRYPTON_ROOT` snapshot
  (`/tmp/winstage/kroot_head/krypton`: git HEAD `stdlib` + sibling `socam`);
  the other lane's uncommitted truncated `stdlib/kapsuleui/mail.k` was neither
  used nor modified.
- Guest runtime verification of the 103 applicable PEs: **guest-verified
  103/103 PASS** in the existing `Windows 11 (1)` guest (UUID
  `{7f8a52b5-1734-4827-8c23-2670ec75672e}`) on 2026-12-24:
  `GUEST_GATE_RC=0`, `GATE: PASS`, `applicable PEs found: 103 (expected 103)`,
  `applicable: 103 (passed 103 / failed 0)`.
  Exact RESULTS: `C:\krypton_gate_20261224_182947\RESULTS.txt`, **3219 bytes**, sha256
  `1a201c181174b4b4c322e6cc91878779920ada26ade3b31c9e00503d783b366f`.
  Host run log: `/tmp/winstage/GUEST_GATE_RUN_20261224_182945.log` (3284 bytes,
  sha256 `f515ed778399c20d0e9799ba3637f6278273d104c94ee922c220ade6c1132996`).
  Staged gate packet: `/tmp/winstage/krypton_gate_winarm64.zip` (2345641 bytes,
  sha256 `fc448762bb65c4b88ba9733992511e321d75c346470c93314ac9c120de403dc8`).
  Guest runner: `scripts/windows_arm64_gate.ps1` (same exclusion list, starts
  guest-local fake IMAP/SMTP PowerShell fixtures on free loopback ports,
  asserts 103 applicable PEs are present, prints `excluded-by-design` and
  `GATE: PASS/FAIL`; default per-test timeout 120 s and timed-out test process
  trees are killed).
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

### Excluded-by-design tests (2; not failures, not counted in the 103)

| Test | Gate classification | Exact reason |
|---|---|---|
| `test_objc_smoke` | **excluded-by-design** (not a failure; not counted) | Requires Apple Objective-C runtime/libobjc/CoreFoundation (`k:objc`, `head:objc`); no Objective-C runtime or CoreFoundation exists on Windows; Apple-runtime interop is macOS-only (`compiler/windows_arm64/README.md` M5); no Windows Objective-C runtime is being built. |
| `test_objk_full` | **excluded-by-design** (not a failure; not counted) | Requires Apple Objective-C runtime/libobjc/CoreFoundation (`k:objc`, `k:objk`); unavailable on Windows; Windows Objective-K evidence is `stdlib/objkwin.k` + `tests/test_libobjk_windows_arm64.k`. |

### Applicable PE inventory (103 of 103) — every entry guest-verified PASS

Host PE build gate: **103/103 applicable built clean** in the fixed-frontend
rebuild (`/tmp/winstage/verify_head_20261224_175912`, clean rebuild at HEAD
`ee723c1ba` code + working-tree rawFree/rawRealloc backend fix, final gate at clean HEAD `4545fec4a`, 2026-12-24; all PE
headers ARM64 `0xaa64`; 0 sizing/drift warnings; host frontend sha256
`aa7ff2ee66c6135ffc34a0359def7c813b737a702db0e7d3140d749735d2d30d`). Guest
runtime: **every PE entry below passed** in the 2026-12-24 guest run
(`C:\krypton_gate_20261224_182947\RESULTS.txt`, 3219 bytes, sha256
`1a201c181174b4b4c322e6cc91878779920ada26ade3b31c9e00503d783b366f`):

| # | Test (PE) | Host PE build | Guest runtime | Exact reason |
|---:|---|---|---|---|
| 1 | `test_arithmetic` (58880 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_182947\RESULTS.txt` (3219 B, sha256 `1a201c181174b4b4c322e6cc91878779920ada26ade3b31c9e00503d783b366f`). |
| 2 | `test_array` (61440 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_182947\RESULTS.txt` (3219 B, sha256 `1a201c181174b4b4c322e6cc91878779920ada26ade3b31c9e00503d783b366f`). |
| 3 | `test_bool_vals` (56320 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_182947\RESULTS.txt` (3219 B, sha256 `1a201c181174b4b4c322e6cc91878779920ada26ade3b31c9e00503d783b366f`). |
| 4 | `test_booleans` (62976 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_182947\RESULTS.txt` (3219 B, sha256 `1a201c181174b4b4c322e6cc91878779920ada26ade3b31c9e00503d783b366f`). |
| 5 | `test_buffer` (56320 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_182947\RESULTS.txt` (3219 B, sha256 `1a201c181174b4b4c322e6cc91878779920ada26ade3b31c9e00503d783b366f`). |
| 6 | `test_bytes` (103936 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_182947\RESULTS.txt` (3219 B, sha256 `1a201c181174b4b4c322e6cc91878779920ada26ade3b31c9e00503d783b366f`). |
| 7 | `test_bytes_win` (100352 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_182947\RESULTS.txt` (3219 B, sha256 `1a201c181174b4b4c322e6cc91878779920ada26ade3b31c9e00503d783b366f`). |
| 8 | `test_chained_calls` (56832 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_182947\RESULTS.txt` (3219 B, sha256 `1a201c181174b4b4c322e6cc91878779920ada26ade3b31c9e00503d783b366f`). |
| 9 | `test_choc_dispatch` (255488 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_182947\RESULTS.txt` (3219 B, sha256 `1a201c181174b4b4c322e6cc91878779920ada26ade3b31c9e00503d783b366f`). |
| 10 | `test_comparison` (57344 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_182947\RESULTS.txt` (3219 B, sha256 `1a201c181174b4b4c322e6cc91878779920ada26ade3b31c9e00503d783b366f`). |
| 11 | `test_complex_expr` (58368 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_182947\RESULTS.txt` (3219 B, sha256 `1a201c181174b4b4c322e6cc91878779920ada26ade3b31c9e00503d783b366f`). |
| 12 | `test_conpty_win` (138240 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_182947\RESULTS.txt` (3219 B, sha256 `1a201c181174b4b4c322e6cc91878779920ada26ade3b31c9e00503d783b366f`). |
| 13 | `test_count` (55296 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_182947\RESULTS.txt` (3219 B, sha256 `1a201c181174b4b4c322e6cc91878779920ada26ade3b31c9e00503d783b366f`). |
| 14 | `test_datetime` (80384 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_182947\RESULTS.txt` (3219 B, sha256 `1a201c181174b4b4c322e6cc91878779920ada26ade3b31c9e00503d783b366f`). |
| 15 | `test_defer` (55808 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_182947\RESULTS.txt` (3219 B, sha256 `1a201c181174b4b4c322e6cc91878779920ada26ade3b31c9e00503d783b366f`). |
| 16 | `test_division` (57344 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_182947\RESULTS.txt` (3219 B, sha256 `1a201c181174b4b4c322e6cc91878779920ada26ade3b31c9e00503d783b366f`). |
| 17 | `test_dll_exports` (54784 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_182947\RESULTS.txt` (3219 B, sha256 `1a201c181174b4b4c322e6cc91878779920ada26ade3b31c9e00503d783b366f`). |
| 18 | `test_edge_cases` (58368 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_182947\RESULTS.txt` (3219 B, sha256 `1a201c181174b4b4c322e6cc91878779920ada26ade3b31c9e00503d783b366f`). |
| 19 | `test_empty_string` (56832 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_182947\RESULTS.txt` (3219 B, sha256 `1a201c181174b4b4c322e6cc91878779920ada26ade3b31c9e00503d783b366f`). |
| 20 | `test_enum` (56320 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_182947\RESULTS.txt` (3219 B, sha256 `1a201c181174b4b4c322e6cc91878779920ada26ade3b31c9e00503d783b366f`). |
| 21 | `test_enum_exhaustive` (59392 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_182947\RESULTS.txt` (3219 B, sha256 `1a201c181174b4b4c322e6cc91878779920ada26ade3b31c9e00503d783b366f`). |
| 22 | `test_enum_payload` (66560 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_182947\RESULTS.txt` (3219 B, sha256 `1a201c181174b4b4c322e6cc91878779920ada26ade3b31c9e00503d783b366f`). |
| 23 | `test_env_ops` (55808 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_182947\RESULTS.txt` (3219 B, sha256 `1a201c181174b4b4c322e6cc91878779920ada26ade3b31c9e00503d783b366f`). |
| 24 | `test_exec` (54272 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_182947\RESULTS.txt` (3219 B, sha256 `1a201c181174b4b4c322e6cc91878779920ada26ade3b31c9e00503d783b366f`). |
| 25 | `test_exec_concat` (54272 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_182947\RESULTS.txt` (3219 B, sha256 `1a201c181174b4b4c322e6cc91878779920ada26ade3b31c9e00503d783b366f`). |
| 26 | `test_exec_let` (54272 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_182947\RESULTS.txt` (3219 B, sha256 `1a201c181174b4b4c322e6cc91878779920ada26ade3b31c9e00503d783b366f`). |
| 27 | `test_exec_min` (54272 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_182947\RESULTS.txt` (3219 B, sha256 `1a201c181174b4b4c322e6cc91878779920ada26ade3b31c9e00503d783b366f`). |
| 28 | `test_exec_pre` (54272 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_182947\RESULTS.txt` (3219 B, sha256 `1a201c181174b4b4c322e6cc91878779920ada26ade3b31c9e00503d783b366f`). |
| 29 | `test_exec_print` (54272 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_182947\RESULTS.txt` (3219 B, sha256 `1a201c181174b4b4c322e6cc91878779920ada26ade3b31c9e00503d783b366f`). |
| 30 | `test_exec_t2` (54272 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_182947\RESULTS.txt` (3219 B, sha256 `1a201c181174b4b4c322e6cc91878779920ada26ade3b31c9e00503d783b366f`). |
| 31 | `test_exec_twice` (54272 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_182947\RESULTS.txt` (3219 B, sha256 `1a201c181174b4b4c322e6cc91878779920ada26ade3b31c9e00503d783b366f`). |
| 32 | `test_file_read` (55808 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_182947\RESULTS.txt` (3219 B, sha256 `1a201c181174b4b4c322e6cc91878779920ada26ade3b31c9e00503d783b366f`). |
| 33 | `test_float` (71680 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_182947\RESULTS.txt` (3219 B, sha256 `1a201c181174b4b4c322e6cc91878779920ada26ade3b31c9e00503d783b366f`). |
| 34 | `test_for_in` (58368 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_182947\RESULTS.txt` (3219 B, sha256 `1a201c181174b4b4c322e6cc91878779920ada26ade3b31c9e00503d783b366f`). |
| 35 | `test_format` (56320 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_182947\RESULTS.txt` (3219 B, sha256 `1a201c181174b4b4c322e6cc91878779920ada26ade3b31c9e00503d783b366f`). |
| 36 | `test_fs_extended` (78848 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_182947\RESULTS.txt` (3219 B, sha256 `1a201c181174b4b4c322e6cc91878779920ada26ade3b31c9e00503d783b366f`). |
| 37 | `test_func_calls` (56832 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_182947\RESULTS.txt` (3219 B, sha256 `1a201c181174b4b4c322e6cc91878779920ada26ade3b31c9e00503d783b366f`). |
| 38 | `test_hello` (54272 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_182947\RESULTS.txt` (3219 B, sha256 `1a201c181174b4b4c322e6cc91878779920ada26ade3b31c9e00503d783b366f`). |
| 39 | `test_htmk` (83968 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_182947\RESULTS.txt` (3219 B, sha256 `1a201c181174b4b4c322e6cc91878779920ada26ade3b31c9e00503d783b366f`). |
| 40 | `test_int_ceiling` (55808 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_182947\RESULTS.txt` (3219 B, sha256 `1a201c181174b4b4c322e6cc91878779920ada26ade3b31c9e00503d783b366f`). |
| 41 | `test_interfaces` (55808 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_182947\RESULTS.txt` (3219 B, sha256 `1a201c181174b4b4c322e6cc91878779920ada26ade3b31c9e00503d783b366f`). |
| 42 | `test_interpolation` (56320 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_182947\RESULTS.txt` (3219 B, sha256 `1a201c181174b4b4c322e6cc91878779920ada26ade3b31c9e00503d783b366f`). |
| 43 | `test_kapsuleui_mail` (385536 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_182947\RESULTS.txt` (3219 B, sha256 `1a201c181174b4b4c322e6cc91878779920ada26ade3b31c9e00503d783b366f`). |
| 44 | `test_kapsuleui_mail_app` (363008 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_182947\RESULTS.txt` (3219 B, sha256 `1a201c181174b4b4c322e6cc91878779920ada26ade3b31c9e00503d783b366f`). |
| 45 | `test_kapsuleui_mail_app_socam` (407552 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_182947\RESULTS.txt` (3219 B, sha256 `1a201c181174b4b4c322e6cc91878779920ada26ade3b31c9e00503d783b366f`). |
| 46 | `test_kapsuleui_mail_group_virtual` (360448 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_182947\RESULTS.txt` (3219 B, sha256 `1a201c181174b4b4c322e6cc91878779920ada26ade3b31c9e00503d783b366f`). |
| 47 | `test_kapsuleui_mail_send_socam` (357888 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_182947\RESULTS.txt` (3219 B, sha256 `1a201c181174b4b4c322e6cc91878779920ada26ade3b31c9e00503d783b366f`). |
| 48 | `test_kapsuleui_mail_slice2` (383488 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_182947\RESULTS.txt` (3219 B, sha256 `1a201c181174b4b4c322e6cc91878779920ada26ade3b31c9e00503d783b366f`). |
| 49 | `test_kapsuleui_mail_socam` (405504 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_182947\RESULTS.txt` (3219 B, sha256 `1a201c181174b4b4c322e6cc91878779920ada26ade3b31c9e00503d783b366f`). |
| 50 | `test_kapsuleui_mail_source_interface` (364032 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_182947\RESULTS.txt` (3219 B, sha256 `1a201c181174b4b4c322e6cc91878779920ada26ade3b31c9e00503d783b366f`). |
| 51 | `test_kapsuleui_mail_swipe` (368128 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_182947\RESULTS.txt` (3219 B, sha256 `1a201c181174b4b4c322e6cc91878779920ada26ade3b31c9e00503d783b366f`). |
| 52 | `test_kapsuleui_material` (99840 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_182947\RESULTS.txt` (3219 B, sha256 `1a201c181174b4b4c322e6cc91878779920ada26ade3b31c9e00503d783b366f`). |
| 53 | `test_kapsuleui_smoke` (126976 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_182947\RESULTS.txt` (3219 B, sha256 `1a201c181174b4b4c322e6cc91878779920ada26ade3b31c9e00503d783b366f`). |
| 54 | `test_kapsuleui_vk_win` (54784 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_182947\RESULTS.txt` (3219 B, sha256 `1a201c181174b4b4c322e6cc91878779920ada26ade3b31c9e00503d783b366f`). |
| 55 | `test_kweb_cli` (333312 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_182947\RESULTS.txt` (3219 B, sha256 `1a201c181174b4b4c322e6cc91878779920ada26ade3b31c9e00503d783b366f`). |
| 56 | `test_len` (57856 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_182947\RESULTS.txt` (3219 B, sha256 `1a201c181174b4b4c322e6cc91878779920ada26ade3b31c9e00503d783b366f`). |
| 57 | `test_libobjk_linux` (212480 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_182947\RESULTS.txt` (3219 B, sha256 `1a201c181174b4b4c322e6cc91878779920ada26ade3b31c9e00503d783b366f`). |
| 58 | `test_libobjk_windows_arm64` (212992 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_182947\RESULTS.txt` (3219 B, sha256 `1a201c181174b4b4c322e6cc91878779920ada26ade3b31c9e00503d783b366f`). |
| 59 | `test_line_ops` (56320 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_182947\RESULTS.txt` (3219 B, sha256 `1a201c181174b4b4c322e6cc91878779920ada26ade3b31c9e00503d783b366f`). |
| 60 | `test_linux_aarch64_parity` (66048 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_182947\RESULTS.txt` (3219 B, sha256 `1a201c181174b4b4c322e6cc91878779920ada26ade3b31c9e00503d783b366f`). |
| 61 | `test_linux_fd` (55808 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_182947\RESULTS.txt` (3219 B, sha256 `1a201c181174b4b4c322e6cc91878779920ada26ade3b31c9e00503d783b366f`). |
| 62 | `test_linux_pty` (57344 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_182947\RESULTS.txt` (3219 B, sha256 `1a201c181174b4b4c322e6cc91878779920ada26ade3b31c9e00503d783b366f`). |
| 63 | `test_linux_socket` (59392 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_182947\RESULTS.txt` (3219 B, sha256 `1a201c181174b4b4c322e6cc91878779920ada26ade3b31c9e00503d783b366f`). |
| 64 | `test_logical` (57856 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_182947\RESULTS.txt` (3219 B, sha256 `1a201c181174b4b4c322e6cc91878779920ada26ade3b31c9e00503d783b366f`). |
| 65 | `test_modulo` (56832 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_182947\RESULTS.txt` (3219 B, sha256 `1a201c181174b4b4c322e6cc91878779920ada26ade3b31c9e00503d783b366f`). |
| 66 | `test_multiret` (58368 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_182947\RESULTS.txt` (3219 B, sha256 `1a201c181174b4b4c322e6cc91878779920ada26ade3b31c9e00503d783b366f`). |
| 67 | `test_negative_nums` (57856 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_182947\RESULTS.txt` (3219 B, sha256 `1a201c181174b4b4c322e6cc91878779920ada26ade3b31c9e00503d783b366f`). |
| 68 | `test_nested_if` (58368 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_182947\RESULTS.txt` (3219 B, sha256 `1a201c181174b4b4c322e6cc91878779920ada26ade3b31c9e00503d783b366f`). |
| 69 | `test_nested_while` (57344 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_182947\RESULTS.txt` (3219 B, sha256 `1a201c181174b4b4c322e6cc91878779920ada26ade3b31c9e00503d783b366f`). |
| 70 | `test_operator_precedence` (56832 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_182947\RESULTS.txt` (3219 B, sha256 `1a201c181174b4b4c322e6cc91878779920ada26ade3b31c9e00503d783b366f`). |
| 71 | `test_pair_ops` (57344 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_182947\RESULTS.txt` (3219 B, sha256 `1a201c181174b4b4c322e6cc91878779920ada26ade3b31c9e00503d783b366f`). |
| 72 | `test_process_win` (135680 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_182947\RESULTS.txt` (3219 B, sha256 `1a201c181174b4b4c322e6cc91878779920ada26ade3b31c9e00503d783b366f`). |
| 73 | `test_process_win_argv` (105472 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_182947\RESULTS.txt` (3219 B, sha256 `1a201c181174b4b4c322e6cc91878779920ada26ade3b31c9e00503d783b366f`). |
| 74 | `test_readline` (54272 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_182947\RESULTS.txt` (3219 B, sha256 `1a201c181174b4b4c322e6cc91878779920ada26ade3b31c9e00503d783b366f`). |
| 75 | `test_recursion` (59392 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_182947\RESULTS.txt` (3219 B, sha256 `1a201c181174b4b4c322e6cc91878779920ada26ade3b31c9e00503d783b366f`). |
| 76 | `test_sb_ops` (56832 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_182947\RESULTS.txt` (3219 B, sha256 `1a201c181174b4b4c322e6cc91878779920ada26ade3b31c9e00503d783b366f`). |
| 77 | `test_script_k` (334848 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_182947\RESULTS.txt` (3219 B, sha256 `1a201c181174b4b4c322e6cc91878779920ada26ade3b31c9e00503d783b366f`). |
| 78 | `test_settings` (69632 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_182947\RESULTS.txt` (3219 B, sha256 `1a201c181174b4b4c322e6cc91878779920ada26ade3b31c9e00503d783b366f`). |
| 79 | `test_shellrun` (54272 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_182947\RESULTS.txt` (3219 B, sha256 `1a201c181174b4b4c322e6cc91878779920ada26ade3b31c9e00503d783b366f`). |
| 80 | `test_shellrun_exit` (54272 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_182947\RESULTS.txt` (3219 B, sha256 `1a201c181174b4b4c322e6cc91878779920ada26ade3b31c9e00503d783b366f`). |
| 81 | `test_slice_append` (229888 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_182947\RESULTS.txt` (3219 B, sha256 `1a201c181174b4b4c322e6cc91878779920ada26ade3b31c9e00503d783b366f`). |
| 82 | `test_slices` (218624 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_182947\RESULTS.txt` (3219 B, sha256 `1a201c181174b4b4c322e6cc91878779920ada26ade3b31c9e00503d783b366f`). |
| 83 | `test_split` (56832 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_182947\RESULTS.txt` (3219 B, sha256 `1a201c181174b4b4c322e6cc91878779920ada26ade3b31c9e00503d783b366f`). |
| 84 | `test_starts_with` (56832 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_182947\RESULTS.txt` (3219 B, sha256 `1a201c181174b4b4c322e6cc91878779920ada26ade3b31c9e00503d783b366f`). |
| 85 | `test_static` (56320 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_182947\RESULTS.txt` (3219 B, sha256 `1a201c181174b4b4c322e6cc91878779920ada26ade3b31c9e00503d783b366f`). |
| 86 | `test_string_concat` (57344 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_182947\RESULTS.txt` (3219 B, sha256 `1a201c181174b4b4c322e6cc91878779920ada26ade3b31c9e00503d783b366f`). |
| 87 | `test_string_escape` (56320 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_182947\RESULTS.txt` (3219 B, sha256 `1a201c181174b4b4c322e6cc91878779920ada26ade3b31c9e00503d783b366f`). |
| 88 | `test_string_index` (56320 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_182947\RESULTS.txt` (3219 B, sha256 `1a201c181174b4b4c322e6cc91878779920ada26ade3b31c9e00503d783b366f`). |
| 89 | `test_string_ops` (57856 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_182947\RESULTS.txt` (3219 B, sha256 `1a201c181174b4b4c322e6cc91878779920ada26ade3b31c9e00503d783b366f`). |
| 90 | `test_struct_edge` (58880 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_182947\RESULTS.txt` (3219 B, sha256 `1a201c181174b4b4c322e6cc91878779920ada26ade3b31c9e00503d783b366f`). |
| 91 | `test_struct_env` (57856 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_182947\RESULTS.txt` (3219 B, sha256 `1a201c181174b4b4c322e6cc91878779920ada26ade3b31c9e00503d783b366f`). |
| 92 | `test_struct_literal` (57856 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_182947\RESULTS.txt` (3219 B, sha256 `1a201c181174b4b4c322e6cc91878779920ada26ade3b31c9e00503d783b366f`). |
| 93 | `test_structs` (58368 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_182947\RESULTS.txt` (3219 B, sha256 `1a201c181174b4b4c322e6cc91878779920ada26ade3b31c9e00503d783b366f`). |
| 94 | `test_substring` (57344 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_182947\RESULTS.txt` (3219 B, sha256 `1a201c181174b4b4c322e6cc91878779920ada26ade3b31c9e00503d783b366f`). |
| 95 | `test_switch` (56832 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_182947\RESULTS.txt` (3219 B, sha256 `1a201c181174b4b4c322e6cc91878779920ada26ade3b31c9e00503d783b366f`). |
| 96 | `test_threads_slice12` (325120 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_182947\RESULTS.txt` (3219 B, sha256 `1a201c181174b4b4c322e6cc91878779920ada26ade3b31c9e00503d783b366f`). |
| 97 | `test_to_int` (56320 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_182947\RESULTS.txt` (3219 B, sha256 `1a201c181174b4b4c322e6cc91878779920ada26ade3b31c9e00503d783b366f`). |
| 98 | `test_try_catch` (57856 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_182947\RESULTS.txt` (3219 B, sha256 `1a201c181174b4b4c322e6cc91878779920ada26ade3b31c9e00503d783b366f`). |
| 99 | `test_unary` (56832 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_182947\RESULTS.txt` (3219 B, sha256 `1a201c181174b4b4c322e6cc91878779920ada26ade3b31c9e00503d783b366f`). |
| 100 | `test_unixconnect` (54784 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_182947\RESULTS.txt` (3219 B, sha256 `1a201c181174b4b4c322e6cc91878779920ada26ade3b31c9e00503d783b366f`). |
| 101 | `test_url` (75264 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_182947\RESULTS.txt` (3219 B, sha256 `1a201c181174b4b4c322e6cc91878779920ada26ade3b31c9e00503d783b366f`). |
| 102 | `test_vulkan_probe` (68608 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_182947\RESULTS.txt` (3219 B, sha256 `1a201c181174b4b4c322e6cc91878779920ada26ade3b31c9e00503d783b366f`). |
| 103 | `test_while_break` (57856 B) | built clean (ARM64 `0xaa64`) | **PASS** | Guest-verified PASS in the 2026-12-24 gate run; exact RESULTS: `C:\krypton_gate_20261224_182947\RESULTS.txt` (3219 B, sha256 `1a201c181174b4b4c322e6cc91878779920ada26ade3b31c9e00503d783b366f`). |

Legacy rows in the sections below are earlier-packet measurements; for the
2026-12-24 gate status the gate records and per-PE inventory above are
normative: all 103 applicable PEs are host-built clean and guest-verified PASS.

| Area | Status | Evidence | Blocker |
|---|---|---|---|
| Compiler (backend `arm64.k`) | **works, self-hosting** | `arm64_self.exe` (backend compiled by itself) runs on Windows ARM64 and emits a PE that runs `t1_arith` (exit 42) | - |
| Compiler (frontend + driver on Windows) | **missing** | - | M4 driver wiring; `kcc` on Windows still uses the x86 backend |
| Corpus (`tests/*.k`) | **host PE build gate 103/103 applicable clean; guest runtime 103/103 PASS** | 2026-12-24 fixed-frontend rebuild (`/tmp/winstage/verify_head_20261224_175912`): 103/103 applicable clean, 0 failed, 0 sizing/drift warnings, all PE machine `0xaa64`; 105 corpus − 2 excluded-by-design (`test_objc_smoke`, `test_objk_full`), per-PE inventory above; guest run `C:\krypton_gate_20261224_182947\RESULTS.txt` (3219 B, sha256 `1a201c181174b4b4c322e6cc91878779920ada26ade3b31c9e00503d783b366f`), `GUEST_GATE_RC=0`, `GATE: PASS`; supplemental Phase C/closure/wide suite 18/18 PASS (incl. `phase_c_nested`, `phase_c_widths`, `phase_c_writes`, `be_byteslice`) | - |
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
| Windows ARM64 | **guest gate PASS 103/103 applicable (2026-12-24; `tests/test_*.k` = 105, 2 excluded-by-design: `test_objc_smoke`, `test_objk_full` — macOS-only Objective-C runtime/CoreFoundation; Apple-runtime interop is macOS-only per README M5)** `GUEST_GATE_RC=0`, `GATE: PASS`; exact RESULTS `C:\krypton_gate_20261224_182947\RESULTS.txt` (3219 B, sha256 `1a201c181174b4b4c322e6cc91878779920ada26ade3b31c9e00503d783b366f`); fresh fixed-frontend rebuild: 103/103 applicable PEs host-built clean, all `0xaa64`, 0 sizing/drift warnings; supplemental Phase C/closure/wide suite 18/18 PASS incl. `phase_c_nested`, `phase_c_widths`, `phase_c_writes`, `be_byteslice` | pass (proved: libobjk runtime `[PASS]` in guest; `test_objc_smoke`/`test_objk_full` excluded-by-design from Windows gate — macOS ObjC/CoreFoundation runtime; Windows ObjK evidence = objkwin + `test_libobjk_windows_arm64`) | partial (proved: pure-Krypton Socam IMAP/SMTP adaptor tests pass in the 103/103 guest gate against guest-local fake IMAP/SMTP fixtures; `socam.dll` ObjC/AppKit app has no Win32 sibling; bridge gate requires Darwin arm64; no ARM64 driver) | pass (proved: core smoke 13/13 `[PASS]` in guest incl. Kryptic Ice accents; `test_kapsuleui_vk_win` + `test_vulkan_probe` PASS in the 2026-12-24 103/103 gate, loader symbols resolve lazily from `vulkan-1.dll`; full GPU instance/device/swapchain path beyond the loader probe unverified) |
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

## LSP impact list

- `lsp/kls.k` imports `head:windows`; a Windows ARM64 `kls.exe` is gated by the
  same backend gaps (closures, sockets, exec, exceptions, environ).
- KapsuleUI rename: LSP docs/completions referencing SmackUI need the alias
  transition.
- Entry naming: LSP entry detection should accept `excite`, `main`, and
  `just run`.
- New builtins (`environ`, `buf*` family) belong in completion/builtin tables.
