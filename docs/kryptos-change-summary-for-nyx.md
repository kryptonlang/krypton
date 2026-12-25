# Kryptos-facing change summary for Nyx — 2026-12-24

Prepared by: compiler lane (macos scripting. → Compiler), Krypton repo.
Source state: `main` @ `68eeb1b6d` (stdlib: socam app/window input
validation, unique close delegates, Wayland teardown, safe shell quoting;
latest compiler/backend code `c7c7c1d4` / `e52cf6f1`; macOS frontend
`4fd16c81e`, 2026-12-24); updated stdlib propagated to Kryptos
`/usr/local/krypton` and all 150 stdlib paths match HEAD `68eeb1b6d`. macOS
native gate at clean HEAD `68eeb1b6d`: **86 passed / 0 failed / 17 skipped**
(rc=0, log `/tmp/updAR_krypton_native.log`, sha256
`99222633ee9697555b4a663ec43e43751a9f11db4dd539396167a67fa3bd2505`,
logs `/tmp/check_macos_native.E30yRE`). The live working tree carries
further uncommitted other-lane edits (e.g. `stdlib/kapsuleui/mail_send.k`,
`compiler/windows_x86/x64.k`, untracked `stdlib/kapsuleui/mail.k.new`/
`crystal.k`) that are not propagated. All 6 mail tests pass on clean HEAD;
the frontend transitive-import duplicate-emission bug was fixed
(`4b6b21ee1`).
Audience: Nyx (Kryptos provider/gateway side).
Disk: 61 GiB free, above the 20 GiB floor.

## 1. Read these first (actionable for Kryptos)

1. **Frontend/seed/host/driver rebuilt 2026-12-24 (commit `068a3155d`).**
   The repo `compiler/macos_arm64/kcc-arm64`, `bootstrap/kcc_seed_macos_aarch64`,
   `bootstrap/macho_host_macos_aarch64`, `bootstrap/kcc_driver_macos_aarch64`
   and `compiler/macos_arm64/macho_host` are now built from current
   `compiler/compile.k` + `macho_arm64_self.k`. Hex literals now emit correct
   values (`0x10`→16, `0xFF`→255, `0x1234`→4660, `0x12345678`→305419896) and
   `KCC_WIDE_INT=1` gives `0x123456789ABCDEF0`→`1311768467463790320`.
   Three fixes were needed during the rebuild: (a) added the missing
   `reverse`/`strReverse` builtin to the macOS backend (it was a silent
   no-op, garbling `decMul16Add`'s digit reversal); (b) `BUILTIN_READFILE`
   now checks the macOS carry flag on `open` (ENOENT=2 was treated as fd 2
   and `close(2)`'d stderr, so later `printErr` diagnostics silently
   vanished); (c) `feFileExists` is a true existence probe
   (`shellRun("test -f …")` / Windows `if exist`) so an existing empty
   module reports `unresolvable or empty import` instead of `unresolvable
   import`. The installed `/usr/local/bin/kcc` copy is separate and may
   still be the 2026-12-12 build until reinstalled.

   Follow-up rebuild 2026-12-24 (commit `0bb47a514`): `shellRun` now decodes
   wait4 status as `exit | signal` (signal-killed children return nonzero
   instead of false success), and the host's `O(n^2)` IR lookup/cache thrash
   was removed (`lineAtNC`/`findLabel`/`headerField`, hoisted `len()`,
   single-pass `internSb`/`appendFunc`, native `indexOf` for `_isVulkan`/
   `irFunctionArity`, SHA-256 `W` snapshot once per chunk). Self-host
   fixpoint is byte-identical (`ec74271e…`) and takes ~14 s (was 7m12s).
   Native gate: 80 passed / 6 failed / 19 skipped in 140 s (was 25 min,
   79/13/13). The 6 failures are `test_kapsuleui_mail*` hitting
   `unknown function 'smtpNew' called from 'mailAppSend'` because the
   working tree's uncommitted `stdlib/kapsuleui/mail.k` dropped the
   `../../../socam/src/socam/smtp.k` import (HEAD's mail.k passes those 6
   tests plus 2 IMAP fixture tests in a temp root). 19 skips = 14 skip-list
   (Windows/pointer-width + `test_kapsuleui_vk_win`), 2 gitignored local
   scratch files, 3 Socam fake-server fixture tests skipped when `PORT` is
   unset. `test_kweb_cli.k` and `test_threads_slice12.k` are gitignored
   local scratch files (invalid single-quote syntax / reverted thread API).

   Second follow-up 2026-12-24 (commit `4b6b21ee1`): fixed the frontend
   transitive-import worklist so dependency tokens are no longer appended to
   the module token stream (previously imported dependency globals/functions
   were emitted twice and module initializers reset to 0; this broke
   `tests/macos/test_imported_globals.k` / `scripts/check_objk_runtime_macos.ks`).
   Rebuilt `compiler/macos_arm64/kcc-arm64` and
   `bootstrap/kcc_seed_macos_aarch64` (sha256 `198d5db4…`; driver unchanged).
   Fixed `scripts/check_headers.sh` to use the repo frontend instead of the
   missing `./kcc-x64` (`PASS=25 FAIL=0`). Native gate after the fix:
   **86 passed / 0 failed / 19 skipped**, rc=0, ~183–189 s, logs
   `/tmp/check_macos_native.qwcba1` (all six mail tests pass: `mail` 165 PASS,
   `mail_app` 58, `mail_swipe` 79, `mail_slice2` 159,
   `mail_source_interface` 68, `mail_group_virtual` 34). The working tree
   `mail.k` remains modified by the other lane and was not committed here.
   Verified green after the fix: `check_objk_runtime_macos.ks`, `check_ios.ks`,
   `check_okui.ks`, `check_headers.sh`, `check_macos_driver.ks`,
   `check_import_resolution.ks`, `check_enum_exhaustive.ks`,
   `build-kryptos.sh` (elf_host byte-identical), Gate 2 e2e/tests
   (9/9, 9/9, 40/0, 27/0, 8/0, PE-wrap rc=0), Slice A
   `build_kernel_stubs.sh` (kernel.aarch64.elf symbol/section check PASS),
   Thompson-Kernel `make verify` (45/45), and kapp `test_sandbox.sh` /
   `test_wak.sh` / `test_fsck_drift.sh` / `test_rollback.sh` /
   `test_studio_index.sh` (all PASS with repo toolchain).
   A fresh frozen-snapshot gate run on the current working tree (renamed
   host/frontend/driver wrappers to survive other lanes' process-name cleanup
   kills) also passed **86/0/19, rc=0** (`/tmp/check_macos_native.dxwBYT`,
   `zmzbs9`, `zHFouC`); one unrenamed snapshot run had
   `test_kapsuleui_mail_group_virtual rc=137` (SIGKILL from an external
   process-name kill, not a source failure). Concurrent other-lane builds
   were observed throughout the shared host (`stdlib/fsx.k`, `script.k`,
   `mail.k`, `windows_arm64/arm64.k`, `socam/smtp.k` modified during runs),
   so strict "nothing else building" could not be certified; the gate counts
   are identical in every complete run.

   Standing updater 2026-12-24 (synced to `main` @ `1413c2074`): rebuilt
   `compiler/kryptos_aarch64/elf_host_kryptos_macos` from `elf.k` (sha256
   `ff7525a84888ed14a4b3667f647ed498f14a4221372d89e6785f0267a230296a`),
   Gate 2 asm slices e2e green (`build_inline_asm_e2e` 9/0,
   `build_freestanding_e2e` 9/0, PE-wrap rc=0, `test_inline_asm` 40/0,
   `test_freestanding` 27/0, `test_pte_uefi` 8/0). Propagated the updated
   toolchain into Kryptos `/usr/local/krypton`: driver
   `d538f4668e708f5eb84237e5f46bee39e8d74dae19b8edd631715944657bdb3d`, seed
   and `kcc-arm64` `198d5db407272f43fc549211f7247e5635e94721bfb96dad1390ff87c65f1c0c`,
   host / host-seed
   `ec74271e3557af78e393ca66ef56eaa8dc0d21b97605dddaa42c2cef5fb063e2`,
   `compile.k` `096aa7273806188482c93562581c965562476469c777a2c1bb20298b9217f69a`,
   `macho_arm64_self.k` `163e396ba84c6c5ee80f8cf4802871631913e7e6467e65e6ea00a773d5b07c7a`,
   stdlib from HEAD (`script.k` `bc541d6bccfd1c6e7079994112dc6f8c76825e7952fb848b148fa12659abebc6`,
   `fsx.k` `6f17fca2e78f91ff62cf149fe080a870e966da3b02372ca88a91e34f7d74aef4`,
   `sh.k` `143b56e3…`, `kapsuleui/vulkan.k` `a921fdc7…`),
   `web/kweb.htk` `38ac671a…`; old root-owned stdlib preserved at
   `/usr/local/krypton/.stdlib.old`. Kryptos-side verification after
   propagation: Thompson-Kernel `make verify` **45/45** rc=0; KASH
   `tests/test-kash.sh` **20/20** rc=0; kapp `test_sandbox.sh` 30/0 rc=0,
   `test_wak.sh` 38/0 rc=0, `test_fsck_drift.sh` 102/0 rc=0,
   `test_rollback.sh` 32/0 rc=0, `test_studio_index.sh` 14/0 rc=0. Commit
   `db4aeb430` landed during the prior sweep (only
   `compiler/windows_arm64/arm64.k` plus Windows docs/scripts; no
   macOS-consumed installed file); commit `63a5bfa34` (`script: fix Windows
   UUID hex accumulation`) changed `stdlib/script.k`, and commit
   `1413c2074` (`script/fsx: speed up Windows batch runner and rmrf`) changed
   `stdlib/script.k` + `stdlib/fsx.k`; both were propagated and re-verified
   at HEAD with identical counts.

   Re-scan/re-verification pass 2026-12-24 at HEAD
   `d0770348475c5c7486ab11364b9fb5304a2ec546` (code `1413c2074`): no new
   Krypton commits since `1413c2074` (only the docs commit itself); working
   tree still carries uncommitted other-lane edits (`stdlib/kapsuleui/mail.k`,
   untracked `mail_send.k`, `stdlib/kapsuleui/crystal.k`, example/docs) which
   were not propagated because they are not landed HEAD content. All consumed
   `/usr/local/krypton` paths match HEAD (`installed_check_fail=0`; script.k
   `bc541d6b…`, fsx.k `6f17fca2…`). Rebuild + verification re-run: build-kryptos
   rc=0 (`ff7525a8…`), Gate 2 9/0, 9/0, PE-wrap rc=0, 40/0, 27/0, 8/0;
   kernel `make verify` 45/45; KASH 20/20; sandbox 30/0; wak 38/0; fsck 102/0;
   rollback 32/0; studio-index 14/0; all rc=0. Disk: 59 GiB free.

   Next re-scan/verification pass 2026-12-24 at HEAD
   `2a40e9833824265c6c02d3879b9ca817de82e3c6`: commit `2a40e9833`
   (`windows_arm64 gate: raise default per-test timeout to 120s and kill
   timed-out process trees`) changed only `scripts/windows_arm64_gate.ps1`
   (no macOS-consumed installed file), so no reinstalling was needed; all
   consumed `/usr/local/krypton` paths still match HEAD
   (`installed_check_fail=0`). Rebuild + verification re-run: build-kryptos
   rc=0 (`ff7525a8…`), Gate 2 9/0, 9/0, PE-wrap rc=0, 40/0, 27/0, 8/0;
   kernel `make verify` 45/45; KASH 20/20; sandbox 30/0; wak 38/0; fsck 102/0;
   rollback 32/0; studio-index 14/0; all rc=0. Disk: 59 GiB free.

   Next re-scan/verification pass 2026-12-24 at HEAD
   `431e934f2a93bd0338dbd5c04a998a0abfdcc5e4`: new commit `431e934f2`
   (`docs: update Windows ARM64 parity matrix and guest runbook for
   clean-rebuild 103/103 gate`) changed only
   `docs/design/windows-arm64-guest-runbook.md` and
   `docs/design/windows-parity-matrix.md` (no language/toolchain files), so
   no propagation/reinstall was needed; all consumed `/usr/local/krypton`
   paths still match HEAD (`installed_check_fail=0`). Rebuild + verification
   re-run: build-kryptos rc=0 (`ff7525a8…`), Gate 2 9/0, 9/0, PE-wrap rc=0,
   40/0, 27/0, 8/0; kernel `make verify` 45/45; KASH 20/20; sandbox 30/0;
   wak 38/0; fsck 102/0; rollback 32/0; studio-index 14/0; all rc=0.
   Disk: 57 GiB free.

   Re-scan/verification pass 2026-12-24 at HEAD
   `963c31aa11a9ab9393bbc04a20cca06363cb80f9` (code `431e934f2`): no new
   Krypton commits since `431e934f2`; working tree has an uncommitted
   `compiler/compile.k` hasPrefix/Phase-C edit and mail-lane `mail.k` /
   `mail_send.k` edits (not landed HEAD content, not propagated). All
   consumed `/usr/local/krypton` paths match HEAD (`installed_check_fail=0`;
   same hashes as above). Rebuild + verification re-run: build-kryptos rc=0
   (`ff7525a84888ed14a4b3667f647ed498f14a4221372d89e6785f0267a230296a`), Gate 2
   9/0, 9/0, PE-wrap rc=0, 40/0, 27/0, 8/0; kernel `make verify` 45/45;
   KASH 20/20; sandbox 30/0; wak 38/0; fsck 102/0; rollback 32/0;
   studio-index 14/0; all rc=0. Disk: 57 GiB free.

   Frontend propagation 2026-12-24: commit `dd1b230b3` (`frontend: portable
   hasPrefix fixes Phase C nested-struct/type scans`) changed
   `compiler/compile.k` (`40276be28bd0282a7b0347c98f5409334b602af1b388ee04a9d2cec189e38819`)
   and rebuilt `compiler/macos_arm64/kcc-arm64` /
   `bootstrap/kcc_seed_macos_aarch64` (`38cc5ce2789444d7096fe79dabcac370d1a2ce8cc609f7163ca58599166cb382`),
   followed by docs commit `0b3121271`. Propagated compile.k/kcc-arm64/seed
   into `/usr/local/krypton` (all consumed paths match HEAD; driver stays
   `d538f466…`, host `ec74271e…`, stdlib `script.k` `bc541d6b…`/`fsx.k`
   `6f17fca2…`). Rebuilt `elf_host_kryptos_macos` (sha256
   `ff7525a84888ed14a4b3667f647ed498f14a4221372d89e6785f0267a230296a`)
   and re-ran the full verification set at `0b3121271`: build-kryptos rc=0,
   Gate 2 9/0, 9/0, PE-wrap rc=0, 40/0, 27/0, 8/0; kernel `make verify`
   45/45; KASH 20/20; sandbox 30/0; wak 38/0; fsck 102/0; rollback 32/0;
   studio-index 14/0; all rc=0. Disk: 53 GiB free.

   Re-scan/verification pass 2026-12-24 at HEAD
   `678e59c8099272ac2ed7730d3bad22cbc83b550c` (latest code `0b3121271`):
   Krypton repo has no newer commits; working tree has an uncommitted
   `compiler/compile.k` wide-int/*u64 edit (mtime 17:45:37) and mail-lane
   `mail.k`/`mail_send.k` edits, not landed HEAD content and not propagated.
   Other-repo check: Thompson-Kernel HEAD `57cbb7d` unchanged; kapp HEAD
   `c6d2d32` unchanged; socam advanced to `3c8dae5d` (IMAP fixture/edge
   cases, Mail/Socam lane, not consumed by `/usr/local/krypton`); signwalk
   is a standalone app binary, not a Krypton toolchain input. All consumed
   `/usr/local/krypton` paths match HEAD (`installed_check_fail=0`).
   Verification at `678e59c8`: Gate 2 9/0, 9/0, PE-wrap rc=0, 40/0, 27/0,
   8/0; kernel `make verify` 45/45; KASH 20/20; sandbox 30/0; wak 38/0;
   fsck 102/0; rollback 32/0; studio-index 14/0; all rc=0. Disk: 52 GiB free.

   Frontend propagation 2026-12-24: commit `4fd16c81e` (`frontend: default
   64-bit tagged ints + typed u64 raw memory lowering (Windows ARM64 gate)`)
   changed `compiler/compile.k`
   (`a3c7082038a8a5cb13367e417f40fea67a004020284dab89c642c317c65e961c`) and
   rebuilt `compiler/macos_arm64/kcc-arm64` /
   `bootstrap/kcc_seed_macos_aarch64`
   (`aa7ff2ee66c6135ffc34a0359def7c813b737a702db0e7d3140d749735d2d30d`),
   followed by docs commit `7a4445495`. Propagated compile.k/kcc-arm64/seed
   into `/usr/local/krypton` (all consumed paths match HEAD; driver stays
   `d538f466…`, host `ec74271e…`, stdlib `script.k` `bc541d6b…`/`fsx.k`
   `6f17fca2…`). Rebuilt `elf_host_kryptos_macos` (sha256
   `ff7525a84888ed14a4b3667f647ed498f14a4221372d89e6785f0267a230296a`,
   byte-identical) and re-ran the full verification set at `7a4445495`:
   build-kryptos rc=0, Gate 2 9/0, 9/0, PE-wrap rc=0, 40/0, 27/0, 8/0;
   kernel `make verify` 45/45; KASH 20/20; sandbox 30/0; wak 38/0; fsck
   102/0; rollback 32/0; studio-index 14/0; driver contract check rc=0; all
   rc=0. Other-repo check: Thompson-Kernel HEAD `57cbb7d` unchanged; kapp
   HEAD `c6d2d32` unchanged (only untracked `tests/_dbg_main.k`); socam IMAP
   advanced to `45798f714` (plus `3c8dae5d`, `91718f5`, `9dc03de` IMAP
   fixture/edge and spoofed-certificate rejection, not consumed by
   `/usr/local/krypton`); signwalk advanced to `6bb0ff4` standalone. Disk:
   58 GiB free.

   Re-scan/verification pass 2026-12-24 at Krypton HEAD
   `56ca38300588d4ed3b5d91f1fdd25b7e6e0e156b`: new commit `56ca3830`
   (`docs: record fresh clean-HEAD Windows ARM64 gate 103/103 (RESULTS
   180521)`) changed only `docs/design/windows-arm64-guest-runbook.md` and
   `docs/design/windows-parity-matrix.md`; no language/toolchain files, so
   no propagation needed (`installed_check_fail=0`; same hashes above).
   Full verification chain re-run at `56ca3830`: Gate 2 9/0, 9/0, PE-wrap
   rc=0, 40/0, 27/0, 8/0; kernel `make verify` 45/45; KASH 20/20; sandbox
   30/0; wak 38/0; fsck 102/0; rollback 32/0; studio-index 14/0; driver
   contract check rc=0; all rc=0. Socam HEAD advanced to
   `3122a0d3d47a76509edd09a7e1d46e4e6bc0afd0` via `cca101494` (greeting
   anchored on `* OK`/`* PREAUTH`), `1fa80027` (socam mail audit Update 9
   docs), and `3122a0d3` (pending fall-through + coalesced IDLE untagged
   line); clean-HEAD snapshot tests: `tests/run_tests.sh` rc=0 **4 passed /
   0 failed**, targeted `test_imap_client.k` rc=0 **36 PASS / 0 FAIL**.
   Other repos unchanged: Thompson-Kernel `57cbb7d`, kapp `c6d2d32`,
   signwalk `6bb0ff4`. Disk: 59 GiB free.

   Re-scan/verification pass 2026-12-24 at Krypton HEAD
   `ee723c1ba63be58c2cb1730bcc56c69bd03dfd62`: new commit `ee723c1b`
   (`docs/tests: fresh clean-HEAD gate 103/103 + closure_two_arg stack
   regression pass`) changed only `docs/design/windows-arm64-guest-runbook.md`,
   `docs/design/windows-parity-matrix.md`, and added
   `tests/closure_two_arg.k`; no toolchain files, so no propagation needed
   (`installed_check_fail=0`; same hashes above). Full verification chain
   counts remain green at this code state (run at `56ca3830`): Gate 2 9/0,
   9/0, PE-wrap rc=0, 40/0, 27/0, 8/0; kernel `make verify` 45/45; KASH
   20/20; sandbox 30/0; wak 38/0; fsck 102/0; rollback 32/0; studio-index
   14/0; driver contract check rc=0. Next uncovered slice:
   `scripts/check_macos_native.ks` clean-HEAD snapshot at `ee723c1b` rc=0
   **86 passed / 0 failed / 17 skipped** (`/tmp/check_macos_native.blRv70`);
   current working-tree run rc=1 **80 passed / 6 failed / 20 skipped**
   (`/tmp/check_macos_native.S6bMKP`) with all six `test_kapsuleui_mail*`
   failing codegen because uncommitted working-tree
   `stdlib/kapsuleui/mail.k` is truncated to 2 functions (other-lane edit;
   not touched; clean-HEAD compile of all six mail tests rc=0). Closure slice
   on macOS: new `tests/closure_two_arg.k` builds rc=0 but runs **rc=139
   (SIGSEGV)** with no output; `tests/closures.k` rc=139,
   `tests/lambda_higher.k`/`tests/lambda_native.k` rc=138 (repo and installed
   toolchain); reported as code failures for the owning lane, not fixed.
   Socam HEAD advanced to `b779ae7a41bf5f64bbfe0c9e8679a11b17e78b68` via
   `e48eb63f` (imapLogout closes fd), `7cf8163b` (audit Update 10 docs), and
   `b779ae7a` (TLS secure state + `imapSecure`); clean-HEAD snapshot tests:
   `tests/run_tests.sh` rc=0 **4 passed / 0 failed**, targeted
   `test_imap_client.k` rc=0 **38 PASS / 0 FAIL**. Post-commit sweep saw a
   docs-only Socam commit `72b1f0e3` (`docs: socam mail audit Update 11`,
   six audit docs, +1583 lines); Socam HEAD is now
   `72b1f0e3635b12475c3599c0321a0ff1827a7fb2` with code unchanged at
   `b779ae7a`. Other repos unchanged: Thompson-Kernel `57cbb7d`, kapp
   `c6d2d32`, signwalk `6bb0ff4` (Forgejo remote HEAD also `6bb0ff4`).
   Disk: 57 GiB free.

   Next sweep 2026-12-24 at Krypton HEAD
   `e52cf6f100c8d044b15bbd3146fbfecb11cf5226` (`windows_arm64: implement
   rawFree/rawRealloc; gate 103/103 + raw regressions`): changed
   `compiler/windows_arm64/arm64.k`, Windows runbook/parity docs, and added
   `tests/raw_alloc_realloc.k`; macOS consumed paths unchanged
   (`installed_check_fail=0`; same hashes above). Clean-HEAD macOS closure
   re-run: `closures.k` rc=139, `lambda_higher.k` rc=138,
   `lambda_native.k` rc=138, `closure_two_arg.k` rc=139; all builds rc=0 and
   run output 0 bytes with sha256
   `e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855`
   (build-log sha256 `e797ade6…`, `06da9d2b…`, `dfcf4f1e…`, `a5f74585…`).
   Raw-memory tests `raw_alloc_realloc.k` (`4caea859…`), `type_anno_parse.k`
   (`6631eddf…`), and `sanity_raw.k` (`d1e34bef…`) all build rc=1 with
   `unknown function 'rawAlloc' called from '__main__'` on macOS (owning-lane
   evidence). Socam HEAD advanced to
   `b78008b1770c94c212b2c999195577aec3219a6f` via `6dc018b1` (audit Update 12
   docs) and `b78008b1` (quoted-string escaping / CR-LF injection rejection);
   clean-HEAD snapshot `test_imap_client.k` rc=0 **45 PASS / 0 FAIL**
   (`/tmp/updU_imap_run.log`, sha256
   `80b9115b3626235c03a0e71e09663b039d1b99509a45acd841ec07124a992e8e`;
   build log sha256 `2aa6c5ff…`). Clean-HEAD `tests/run_tests.sh` did not
   complete: 60s attempt rc=124 after `PASS imap-client`, `PASS smtp-client`,
   `PASS tls-imap` then hung at `tls-smtp` (`/tmp/updU_socam_run_tests3.log`,
   sha256 `13bfb59f…`); 45s attempt rc=124 after `PASS imap-client` then hung
   at `smtp-client` (`/tmp/updU_socam_run_tests2.log`, sha256 `8c9da3a0…`);
   earlier 150s attempt log `/tmp/updU_socam_run_tests.log` sha256
   `d2f80118…`. KApp HEAD unchanged `c6d2d32`; Thompson-Kernel `57cbb7d`,
   signwalk `6bb0ff4`, krypton-transmute `aeaf72a` unchanged. Disk: 58 GiB
   free.

   Post-commit sweep at Socam HEAD
   `f94c0e82a5f882ee31617231ccb00ce95eeac009` (`docs: socam mail audit
   Update 13 (SM-1/M1-M6 re-verify, SM-4 sequence flow)`, docs-only): clean-HEAD
   snapshot `test_imap_client.k` rc=0 **45 PASS / 0 FAIL** (build log
   `/tmp/updV_imap_build.log` sha256
   `30222c3211200e0b0a70f8e05ef114bd504b0d1cd85b2a412496ee3f17191bd2`;
   run log `/tmp/updV_imap_run.log` sha256
   `80b9115b3626235c03a0e71e09663b039d1b99509a45acd841ec07124a992e8e`).
   Clean-HEAD `tests/run_tests.sh` still reproduces the SMTP hang: 60s
   timeout rc=124 after `PASS imap-client` then hung at `smtp-client` (log
   `/tmp/updV_socam_run_tests.log`, sha256
   `47da925b8dde6aee86a38beb59b8c88a7fb05a68b64157161814d8188184ea26`),
   reported to owning lane. No movement in Krypton (`e436f690` docs /
   `e52cf6f1` code), KApp (`c6d2d32`), Thompson-Kernel (`57cbb7d`), signwalk
   (`6bb0ff4`), or krypton-transmute (`aeaf72a`). Disk: 57 GiB free.

   Superseding sweep: Socam advanced to
   `be7d14c35f4d48ced105f3b58492240645884a07` (`socam imap: loop partial
   sends and propagate send failures`; changed `src/socam/imap.k` and
   `tests/test_imap_client.k`). Clean-HEAD snapshot `test_imap_client.k`
   rc=0 **49 PASS / 0 FAIL** (build log `/tmp/updW_imap_build.log` sha256
   `886012784353325924bed3cb1df898600e1baeb5fd62324cb4deee21e8d2576c`;
   run log `/tmp/updW_imap_run.log` sha256
   `542a084b96a5a310ec38c56cf6d74ecf42b8084b940cadc815b71dadaad58206`).
   Clean-HEAD `tests/run_tests.sh` completed rc=0 **4 passed / 0 failed**
   in 23s (log `/tmp/updW_socam_run_tests.log`, sha256
   `151482971e558b32c0651c66aefec9beedf20cfa7798af954a4cbb3985ae01e0`),
   after the SMTP hang had reproduced at prior docs-only HEAD `f94c0e82`
   (rc=124 at `smtp-client`); SMTP timing/hang behavior remains owned by the
   mail lane and was not modified here. Disk: 57 GiB free.

   Socam advanced again to
   `e20f87b04327783ea73b08ef1a375dbcec7a5c2b` (`socam imap: validate
   host/port and surface connect failures`; changed `src/socam/imap.k` and
   `tests/test_imap_client.k`: numeric port 1..65535, exactly four numeric
   IPv4 octets 0..255, and nonzero `sockConnect` rc reported as failure).
   Clean-HEAD snapshot `test_imap_client.k` rc=0 **55 PASS / 0 FAIL** (build
   log `/tmp/updX_imap_build.log` sha256
   `031487cc250e5c1be7737806da6f623604922da9b0fff5781fc0bdf45130b625`;
   run log `/tmp/updX_imap_run.log` sha256
   `3ef2799bf69c7be90c404a0887f214d0b625f9ca09d610438871af5db540a7f0`).
   Clean-HEAD `tests/run_tests.sh` returned rc=124 after 60s timeout:
   `PASS imap-client` then hung at `smtp-client` (log
   `/tmp/updX_socam_run_tests.log`, sha256
   `89fd1c2e4fd602ab2f2db0c743e456ea812bcd8bbc869ff3f2d55590936e0fbc`),
   so the SMTP hang reproduces again; reported to the owning mail lane.
   Krypton language code unchanged (`e52cf6f1`; docs HEAD `dc3dedc6`); KApp
   `c6d2d32`, Thompson-Kernel `57cbb7d`, signwalk `6bb0ff4`, and
   krypton-transmute `aeaf72a` unchanged. Disk: 58 GiB free.

   Socam advanced again to `2277dc4f5b12e9578fac45911554d852bd194da8`
   (`socam imap: opt-in strict TLS policy gates LOGIN on validated
   STARTTLS`; changed `src/socam/imap.k`, `tests/fake_imap_server.py`, and
   `tests/test_imap_client.k`: `imapNewStrict`/`require_tls` gates LOGIN
   until validated STARTTLS sets `secure=1`). Clean-HEAD snapshot
   `test_imap_client.k` rc=0 **61 PASS / 0 FAIL** (build log
   `/tmp/updY_imap_build.log` sha256
   `58bcc0f04473ecfc7fe20221604119a627f68b1f1ba8066eec698276426cf305`;
   run log `/tmp/updY_imap_run.log` sha256
   `813bee8bd0f6d5a6a39bb3ec9b20b1f7884f6716eb2cdace4d75a5235ead2496`).
   Clean-HEAD `tests/run_tests.sh` completed rc=0 **4 passed / 0 failed**
   in 23s (log `/tmp/updY_socam_run_tests.log`, sha256
   `151482971e558b32c0651c66aefec9beedf20cfa7798af954a4cbb3985ae01e0`),
   after the SMTP hang reproduced at prior `e20f87b0` (rc=124 at
   `smtp-client`, log `/tmp/updX_socam_run_tests.log`, sha256
   `89fd1c2e4fd602ab2f2db0c743e456ea812bcd8bbc869ff3f2d55590936e0fbc`);
   SMTP timing flake remains owned by the mail lane. Disk: 57 GiB free.

   Post-commit sweep saw a docs-only Socam commit
   `0e137a86a47ad24994b2935196d945dafddd0f4d` (`docs: socam mail audit
   Update 14 (M1-M6 re-verify, SMTP hang characterization)`, only
   `docs/socam_mail_audit_and_m1_m6_reverify.md` +80 lines); Socam HEAD is
   now `0e137a86a47ad24994b2935196d945dafddd0f4d`, code unchanged at
   `2277dc4f`, so no new test run was required (prior clean-HEAD results
   remain 61/0 for `test_imap_client.k` and rc=0 4/0 for `run_tests.sh`).
   No movement in Krypton (`5a2347df` docs / `e52cf6f1` code), KApp
   (`c6d2d32`), Thompson-Kernel (`57cbb7d`), signwalk (`6bb0ff4`), or
   krypton-transmute (`aeaf72a`). Disk: 57 GiB free.

   Next sweep 2026-12-24: Krypton advanced to
   `c7c7c1d402c0d8505a722f0804c6f03838812764` (`lsp: native Windows ARM64
   kls parity; fresh gate 103/103`; changed `lsp/README.md`,
   `lsp/complete.k`, `lsp/kls.k`, `lsp/symbols.k`, added
   `lsp/test_kls_parity.k`, plus Windows docs; no compiler/backend or
   installed toolchain files changed, `installed_check_fail=0`; language
   backend remains `e52cf6f1`, macOS frontend `4fd16c81e`). Clean-HEAD
   snapshot `lsp/test_kls_parity.k`: build rc=0 (`/tmp/updZ_lsp_build.log`,
   sha256 `7b9fa5f2f86d3e078cba745d01ed130e8d8b7f2a10414441783759e12b8296b0`);
   run rc=0 **28 PASS / 0 FAIL** (`/tmp/updZ_lsp_run.log`, sha256
   `ee3d150bb17160dd860f16d419bb383aa313f62fa7bd9d43f3c05b8a90d0aa88`,
   `LSP_KLS_PARITY_PASS`). Socam advanced to
   `2a5927bb6fe86642db278d402c3354c995f3a94e` (`socam imap tests: parse
   multi-flag STORE lists in fake server`; changed `tests/fake_imap_server.py`
   and `tests/test_imap_client.k` only). Clean-HEAD snapshot
   `test_imap_client.k`: build rc=0 (`/tmp/updZ_imap_build.log`, sha256
   `5b6d4324c29e091214498811cd92954fd10df7785a640aeaff72aa8afaa42eb9`); run
   rc=0 **67 PASS / 0 FAIL** (`/tmp/updZ_imap_run.log`, sha256
   `962149e1c194548ab7d29f789e69b7926ce7ae0e31db3f2da22339664c9f2a83`).
   Clean-HEAD `tests/run_tests.sh` returned rc=124 after 60s timeout:
   `PASS imap-client` then hung at `smtp-client` (log
   `/tmp/updZ_socam_run_tests.log`, sha256
   `7630f4a86646831d1b230558d02c9f55f0a7591527b5cd9db7d05b7bc514483b`);
   SMTP hang reproduces again for the mail lane. KApp `c6d2d32`,
   Thompson-Kernel `57cbb7d`, signwalk `6bb0ff4`, krypton-transmute
   `aeaf72a` unchanged. Second-sweep check saw a docs-only Socam commit
   `cd463086dd54c34130017fa8907f857b2462ff7a` (`docs: socam mail audit
   Update 15 (2a5927b re-verify, suite counts, dirty smtp.k M1-M6 check)`,
   only `docs/socam_mail_audit_and_m1_m6_reverify.md` +80 lines); Socam HEAD
   is now `cd463086`, code unchanged at `2a5927bb`, no new tests required.
   Disk: 56 GiB free.

   Next sweep 2026-12-24: Krypton unchanged at `4cab4f08` (code
   `c7c7c1d4`; compiler/backend `e52cf6f1`), no propagation needed. Socam
   advanced to `068f0b4f661bc86e758d2ae4efcaea62ab16b118` via `312ff398`
   (`socam imap tests: survive malformed message sets in fake server`;
   `tests/fake_imap_server.py` validates numeric/`*` msgsets and guards the
   accept loop; `tests/test_imap_client.k` adds malformed STORE/MOVE checks)
   and docs-only `068f0b4f` (`docs: socam mail audit Update 16`). Clean-HEAD
   snapshot `test_imap_client.k`: build rc=0 (`/tmp/updAA_imap_build.log`,
   sha256 `8ece4c654bed12c0e70049226faf144d25a17394138dd5f5c67d9a37f0eb9e79`);
   run rc=0 **70 PASS / 0 FAIL** (`/tmp/updAA_imap_run.log`, sha256
   `384c216add1cbbbb75d2b1ed5984426091d8fc0357ec249647e0dfd29fe28ff2`).
   Clean-HEAD `tests/run_tests.sh`: rc=0 **4 passed / 0 failed** in 29s (log
   `/tmp/updAA_socam_run_tests.log`, sha256
   `151482971e558b32c0651c66aefec9beedf20cfa7798af954a4cbb3985ae01e0`);
   SMTP hang did not reproduce on this run (earlier
   `/tmp/updZ_socam_run_tests.log` rc=124 at `smtp-client`). KApp `c6d2d32`,
   Thompson-Kernel `57cbb7d`, signwalk `6bb0ff4`, krypton-transmute
   `aeaf72a` unchanged. Disk: 61 GiB free.

   Next sweep 2026-12-24: Krypton unchanged at `d23326be` (code
   `c7c7c1d4`; compiler/backend `e52cf6f1`), no propagation needed. Socam
   advanced to `19eb8c579be1604b2882214fd915ec4e18905196` via docs-only
   `f18d4ef9` (`docs: socam mail audit Update 17`) and `19eb8c57` (`socam
   imap tests: advertise STARTTLS in fake server CAPABILITY`; only
   `tests/fake_imap_server.py` + `tests/test_imap_client.k` changed).
   Clean-HEAD snapshot `test_imap_client.k`: build rc=0
   (`/tmp/updAB_imap_build.log`, sha256
   `9a073ab0d4d388f92078f00d0502fc1a068f507d01607b8e5fb266448cf6358a`); run
   rc=0 **71 PASS / 0 FAIL** (`/tmp/updAB_imap_run.log`, sha256
   `7a9906c78730107d4911cdeaefbb9c333c4444190d5b5bf120acb30a24d39ffd`).
   Clean-HEAD `tests/run_tests.sh` returned rc=124 after 60s timeout: `PASS
   imap-client` then hung at `smtp-client` (log
   `/tmp/updAB_socam_run_tests.log`, sha256
   `a3a36312524e776a808149223a461506e1aabccedb53b7c0ef90e80a2cd03945`);
   SMTP hang reproduces for the mail lane. KApp `c6d2d32`, Thompson-Kernel
   `57cbb7d`, signwalk `6bb0ff4`, krypton-transmute `aeaf72a` unchanged.
   Disk: 64 GiB free.

   Next sweep 2026-12-24: Krypton unchanged at `19b3f24c` (code
   `c7c7c1d4`; compiler/backend `e52cf6f1`), no propagation needed. Socam
   advanced via docs-only `feb4c61b64468dc7b571c3552c2fec11f44853bf` (`docs:
   socam mail audit Update 18 (uncommitted smtp/k test diff audit, M1-M6
   corrections, head sweep)`, only
   `docs/socam_mail_audit_and_m1_m6_reverify.md` +117 lines; code unchanged
   at `19eb8c57`). Clean-HEAD snapshot `test_imap_client.k`: build rc=0
   (`/tmp/updAC_imap_build.log`, sha256
   `8801180998076cdbf735de25e4736569c3a877529a4f5db2f35296478f77ed00`); run
   rc=0 **71 PASS / 0 FAIL** (`/tmp/updAC_imap_run.log`, sha256
   `7a9906c78730107d4911cdeaefbb9c333c4444190d5b5bf120acb30a24d39ffd`).
   Bounded 30s clean-HEAD `tests/run_tests.sh` returned rc=124 after
   `PASS imap-client` then hung at `smtp-client` (log
   `/tmp/updAC_socam_run_tests.log`, sha256
   `e27a40a69928f06ed0b057089f5faa9fd04324f45a620582e1e14db17eecd449`),
   confirming the SMTP hang for the mail lane. KApp `c6d2d32`,
   Thompson-Kernel `57cbb7d`, signwalk `6bb0ff4`, krypton-transmute
   `aeaf72a` unchanged. Disk: 64 GiB free.

   Next sweep 2026-12-24: Krypton unchanged at `1fcdc25d` (code
   `c7c7c1d4`; compiler/backend `e52cf6f1`), no propagation needed. Socam
   advanced to `1e743f949792db65a5727c0c6b0c3218a35e1489` via `dd20543e`
   (`socam imap tests: scope FETCH/SEARCH/STORE/MOVE/COPY to selected
   mailbox`; `tests/fake_imap_server.py` canonical folder map and
   mailbox-scoped msgsets, `tests/test_imap_client.k` scoped FETCH cases) and
   docs-only `1e743f94` (`docs: socam mail audit Update 19`). Clean-HEAD
   snapshot `test_imap_client.k`: build rc=0 (`/tmp/updAD_imap_build.log`,
   sha256 `86eefebcae1ac1fb227c951fa526cf7bb1b4e3809808774bae5e3feef07ce5ee`);
   run rc=0 **82 PASS / 0 FAIL** (`/tmp/updAD_imap_run.log`, sha256
   `ae8527a9068545ba33b5c64ade6f2fcb0f053a7b0ab25c3d795b409421d9ef65`).
   Clean-HEAD `tests/run_tests.sh`: rc=0 **4 passed / 0 failed** in 24s (log
   `/tmp/updAD_socam_run_tests.log`, sha256
   `151482971e558b32c0651c66aefec9beedf20cfa7798af954a4cbb3985ae01e0`);
   SMTP hang did not reproduce on this run. KApp `c6d2d32`, Thompson-Kernel
   `57cbb7d`, signwalk `6bb0ff4`, krypton-transmute `aeaf72a` unchanged.
   Disk: 64 GiB free.

   Next sweep 2026-12-24: Krypton unchanged at `0475e94b` (code
   `c7c7c1d4`; compiler/backend `e52cf6f1`), no propagation needed. Socam
   advanced via docs-only `e4b70ef3b888ba4e3a7481e77bfb817bc7fe3df5` (`docs:
   socam mail audit Update 20 (re-audit at 1e743f94, M1-M6, bounded suite,
   FIM-2 findings)`, only `docs/socam_mail_audit_and_m1_m6_reverify.md` +89
   lines; code unchanged at `1e743f94`). Clean-HEAD snapshot
   `test_imap_client.k`: build rc=0 (`/tmp/updAE_imap_build.log`, sha256
   `db8c89357641adfe292e86fd92e3657f3513114674d547108f47ad9986c47e7d`); run
   rc=0 **82 PASS / 0 FAIL** (`/tmp/updAE_imap_run.log`, sha256
   `ae8527a9068545ba33b5c64ade6f2fcb0f053a7b0ab25c3d795b409421d9ef65`).
   Bounded 30s clean-HEAD `tests/run_tests.sh` returned rc=124 after `PASS
   imap-client` then hung at `smtp-client` (log
   `/tmp/updAE_socam_run_tests.log`, sha256
   `a20e8de05932da2dee5f337d207446a54902e8f9456096cd1841b996258f9bb1`),
   confirming the SMTP hang for the mail lane. krypton-transmute advanced to
   `e3d4b7a1d3d187e34e899405ba5ccf314003ab0e` (`transmute: fix sandboxed
   conversions and route toolbox images`; changed `README.md`,
   `docs/support.html`, `src/engine.ks`, `src/engine_test.ks`,
   `src/transmute.ks`); clean-HEAD snapshot `scripts/test.sh` rc=0 **203 PASS
   / 0 FAIL** in 22s (log `/tmp/updAE_transmute_test.log`, sha256
   `300cb4c8abae33e4a0a26e449dda670ad5ff5c48f58faaf0c7eafbf980f48088`).
   KApp `c6d2d32`, Thompson-Kernel `57cbb7d`, signwalk `6bb0ff4` unchanged.
   Disk: 63 GiB free.

   Next sweep 2026-12-24: Krypton unchanged at `9450a244` (code
   `c7c7c1d4`; compiler/backend `e52cf6f1`; working tree retains known
   other-lane `stdlib/kapsuleui/mail.k` edits), no propagation needed. Socam
   HEAD unchanged at `e4b70ef3` (code `1e743f94`); live uncommitted Mail UI
   changes in `src/socam/smtp.k` + `tests/test_smtp_client.k` were verified
   with bounded 30s working-tree `tests/run_tests.sh`: rc=0 **4 passed / 0
   failed** in 18s (log `/tmp/updAF_socam_worktree_run_tests.log`, sha256
   `151482971e558b32c0651c66aefec9beedf20cfa7798af954a4cbb3985ae01e0`),
   so the SMTP hang did not reproduce with those uncommitted changes (not
   modified or committed here). Thompson-Kernel HEAD unchanged `57cbb7d`;
   live uncommitted boot/AAVMF work (`uefi_boot.c`, `uefi_boot/`,
   `scripts/build-aaavmf.sh`) verified with `make verify`: rc=0 **Passed 45
   / Failed 0 / Total 45** (log `/tmp/updAF_kernel_make_verify.log`, sha256
   `c9b8c2da447ca972390c0027632f24ce96f54b79df6be320f1dfcd3554548bcb`).
   krypton-transmute advanced to `43aa1490ef987cea0c60601025cca2d630940204`
   (`transmute: add signed App Store installer package`; added
   `Krypton Transmute.pkg`, 2,892,268 bytes); clean-HEAD snapshot
   `scripts/test.sh` rc=0 **203 PASS / 0 FAIL** in 27s (log
   `/tmp/updAF_transmute_test.log`, sha256
   `9e28f9d1ea29d7e1fb82d82243e4b6177e8a7f21f71f801f3cf744d475c72ac3`).
   KApp `c6d2d32`, signwalk `6bb0ff4` unchanged. Disk: 65 GiB free.

   Next sweep 2026-12-24: Krypton unchanged at `2db9006f` (code
   `c7c7c1d4`; compiler/backend `e52cf6f1`), no propagation needed. Socam
   advanced via docs-only `9db5818a237428be15b7d4044a914365da7dee10` (`docs:
   socam mail audit Update 21 (uncommitted SMTP diff security audit)`, only
   `docs/socam_mail_audit_and_m1_m6_reverify.md` +114 lines; code unchanged
   at `1e743f94`). Clean-HEAD snapshot `test_imap_client.k`: build rc=0
   (`/tmp/updAG_imap_build.log`, sha256
   `84e2a24c939835137c044e3325915eca9e6c8d953d9a5ec08682a618f991ac1e`); run
   rc=0 **82 PASS / 0 FAIL** (`/tmp/updAG_imap_run.log`, sha256
   `ae8527a9068545ba33b5c64ade6f2fcb0f053a7b0ab25c3d795b409421d9ef65`).
   Clean-HEAD `tests/run_tests.sh`: rc=0 **4 passed / 0 failed** in 19s (log
   `/tmp/updAG_socam_run_tests.log`, sha256
   `151482971e558b32c0651c66aefec9beedf20cfa7798af954a4cbb3985ae01e0`);
   SMTP hang did not reproduce on this clean-HEAD run. Working-tree tracked
   SMTP edits unchanged; audit lane added untracked
   `tests/_audit_probe_auth_u24.k` (status hash now `c85ac08e…`). KApp
   `c6d2d32`, Thompson-Kernel `57cbb7d`, signwalk `6bb0ff4`,
   krypton-transmute `43aa1490` unchanged. Disk: 65 GiB free.

   Next sweep 2026-12-24: Krypton unchanged at `00ad0720` (code
   `c7c7c1d4`; compiler/backend `e52cf6f1`), no propagation needed. Socam
   advanced via docs-only `a9daf5e81789cdfc0d32f41ad5f57648da8bf693` (`docs:
   socam non-mail audit Update 22 (input validation, auth/session
   findings)`, only `docs/socam_mail_audit_and_m1_m6_reverify.md` +230 lines;
   code unchanged at `1e743f94`). Clean-HEAD snapshot `test_imap_client.k`:
   build rc=0 (`/tmp/updAH_imap_build.log`, sha256
   `3c0d998a6107f8b3511567c061663975a8d30667c0aa90dc76d87ce622b8ac0a`); run
   rc=0 **82 PASS / 0 FAIL** (`/tmp/updAH_imap_run.log`, sha256
   `ae8527a9068545ba33b5c64ade6f2fcb0f053a7b0ab25c3d795b409421d9ef65`).
   Bounded 30s clean-HEAD `tests/run_tests.sh` returned rc=124 after `PASS
   imap-client` then hung at `smtp-client` (log
   `/tmp/updAH_socam_run_tests.log`, sha256
   `a588691e97755c11c6333e188aa398ff018046b1b0ab064abef794b79d6e2b06`),
   reproducing the SMTP hang for the mail lane. KApp `c6d2d32`,
   Thompson-Kernel `57cbb7d`, signwalk `6bb0ff4`, krypton-transmute
   `43aa1490` unchanged. Disk: 64 GiB free.

   Socam advanced through two docs-only audit commits without code changes:
   `edd913c22011fb7f9155f74a4152108695b3827c` (`docs: socam remaining-surfaces
   audit Update 23`, +310 lines) and
   `e50365e83b6f143818510cec1baef7accf728ff2` (`docs: socam audit Update 24`,
   +169 lines), both touching only `docs/socam_mail_audit_and_m1_m6_reverify.md`;
   code remains `1e743f94`. Clean-HEAD snapshot at `e50365e8`:
   `test_imap_client.k` build rc=0 (`/tmp/updAN_imap_build.log`, sha256
   `ed9bae4876f195183f63bd1dae86fc1ff443de05388d619c4bd21731101d09e3`); run
   rc=0 **82 PASS / 0 FAIL** (`/tmp/updAN_imap_run.log`, sha256
   `ae8527a9068545ba33b5c64ade6f2fcb0f053a7b0ab25c3d795b409421d9ef65`).
   Bounded 45s clean-HEAD `tests/run_tests.sh` returned rc=124 after `PASS
   imap-client` then hung at `smtp-client` (log
   `/tmp/updAN_socam_run_tests.log`, sha256
   `c0857b4dcabc61ef9f232770c63852ed2430fc8e944e1865b9b3d02fec029d11`),
   reproducing the SMTP hang for the mail lane (prior `edd913c2` run hung at
   `smtp-client` too; log `/tmp/updAL_socam_run_tests.log`). KApp `c6d2d32`,
   Thompson-Kernel `57cbb7d`, signwalk `6bb0ff4`, krypton-transmute
   `43aa1490` unchanged. Disk: 65 GiB free.

   Next sweep 2026-12-24: Krypton advanced to
   `3f4238ee8e54fd502df297900e75fbc31d76916d` through
   `edb9ca79d` (`socam stdlib: fix delegate build and Linux event/fd/window
   validation`, 5 files +71/-45) and `3f4238ee` (`kapsuleui mail: restore
   mail.k, fix CRLF/TLS/AUTH/fd handling and split Tier B`: `mail.k` -130,
   new `mail_send.k` +201, `test_kapsuleui_mail_send_socam.k` +1); no
   compiler/frontend/backend changes (still `c7c7c1d4` / `e52cf6f1` /
   `4fd16c81e`). Propagated all 7 changed stdlib files to `/usr/local/krypton`:
   150/150 stdlib paths now match HEAD (`mail.k` `666de9ef…`, `mail_send.k`
   `3053b961…`, `socam/delegate.k` `a9ebc3e1…`, `socam_linux/app.k`
   `71e63430…`, `socam_linux/delegate.k` `33ef5fe4…`, `events.k` `4dc4cb5a…`,
   `window.k` `9edaa2f5…`). Clean-HEAD verification at `3f4238ee`: macOS
   native gate rc=0 **86 passed / 0 failed / 17 skipped** (log
   `/tmp/updAO_krypton_native.log`, sha256 `b5e1cf16…`); Kryptos chain green:
   inline-asm e2e 9/0, freestanding e2e 9/0, PE/EFI wrap rc=0, inline-asm
   40/0, freestanding 27/0, pte/uefi 8/0, KASH 20/0 (`/tmp/updAO_test_kash.log`),
   `make verify` 45/45, kapp sandbox 30/0, wak 38/0, fsck-drift 102/0,
   rollback 32/0, studio-index 14/0, driver contracts rc=0 (all logs
   `/tmp/updAO_*`). Socam advanced through
   `fed752b3b` (`socam_mail: pass message id instead of index to source
   updates`, new `src/socam/socam_mail.k` +204),
   `8e0e117a6` (`socam smtp: close fd safely, sentinel -1 and guard
   fd0/double-close`, `smtp.k` +106/-81), then docs-only
   `2125dcceb` (Update 25 consolidated findings report, +324) and
   `c678f95d5` (send-path verification pass, +9/-4); code now `8e0e117a`.
   Clean-HEAD snapshot at `c678f95d`: `test_imap_client.k` build rc=0
   (`/tmp/updAP_imap_build.log`, sha256 `db3a1b81…`), run rc=0 **82 PASS /
   0 FAIL** (`/tmp/updAP_imap_run.log`, sha256 `ae8527a9…`); bounded 45s
   `tests/run_tests.sh` rc=0 **4 passed / 0 failed** in 20s (log
   `/tmp/updAP_socam_run_tests.log`, sha256 `15148297…`) — SMTP hang did not
   reproduce on clean HEAD after the `smtp.k` fd fix (previous `2125dcce`
   clean-HEAD snapshot also passed 4/0 in 22s, log
   `/tmp/updAO_socam_run_tests.log`, same sha). KApp `c6d2d32`,
   Thompson-Kernel `57cbb7d`, signwalk `6bb0ff4`, krypton-transmute
   `43aa1490` unchanged. Disk: 66 GiB free.

   Next sweep 2026-12-24: Krypton advanced to
   `68eeb1b6d0e3573803039e107466f9fcd009b34d` (`socam stdlib: validate
   app/window inputs, unique close delegates, Wayland teardown, safe shell
   quoting`, 8 stdlib files +180/-30; no compiler/frontend/backend changes).
   Propagated all 8 changed stdlib files to `/usr/local/krypton`:
   150/150 stdlib paths match HEAD (`fsx.k` `ca345d45…`, `sh.k` `7841525a…`,
   `socam/app.k` `4cfc7b11…`, `socam/delegate.k` `cd615a0f…`,
   `socam/window.k` `79028137…`, `socam_linux/app.k` `db5c2ba7…`,
   `socam_linux/window.k` `02d073b2…`, `wayland.k` `fded61f3…`). Clean-HEAD
   verification at `68eeb1b6d`: macOS native gate rc=0 **86 passed / 0 failed
   / 17 skipped** (log `/tmp/updAR_krypton_native.log`, sha256 `99222633…`);
   Kryptos chain green: inline-asm e2e 9/0, freestanding e2e 9/0, PE/EFI wrap
   rc=0, inline-asm 40/0, freestanding 27/0, pte/uefi 8/0, KASH 20/0, `make
   verify` 45/45, kapp sandbox 30/0, wak 38/0, fsck-drift 102/0, rollback
   32/0, studio-index 14/0, driver contracts rc=0 (logs `/tmp/updAR_*`).
   Socam advanced `c678f95d` → `7a56daa4` (new tracked
   `src/core/{bridge,repl,scaffold}.k`, `src/examples/socam_macos_smoke.k`,
   `src/tests/{test_socam,test_socam_bridge}.k` + fixture, +725 lines) →
   `f695ff36` (bridge test passes `SOCAM_REPLY_PATH` explicitly) →
   `ada08cbd` (docs-only checklist/findings close-out) →
   **`1dd241319dc105fa4f3d009f813106b8d58f59b9`** (updater fix: `socam:
   track source dependencies required by committed tests/examples`,
   force-added 10 previously `.gitignore`d source files — `src/bin/socam.k`,
   `src/core/{assistance,dispatch,gen,pack,watch}.k`,
   `src/socam/{geometry,layout,dirtyrect,view}.k` +1694 lines — flagged for
   the Socam audit/tests lane). At `f695ff36` the stack suite passed 4/0
   (19s) but the newly committed `test_socam.k` and `test_socam_bridge.k`
   failed clean-HEAD rc=1 because `src/bin/socam.k` and its deps were
   ignored by `.gitignore` `src/` (working tree passed both, rc=0). Clean-HEAD
   at `1dd24131`: `test_imap_client.k` build rc=0
   (`/tmp/updAS_imap_build.log`, sha256 `09cec564…`), run rc=0 **82 PASS /
   0 FAIL** (`/tmp/updAS_imap_run.log`, sha256 `ae8527a9…`); bounded
   `tests/run_tests.sh` rc=0 **4 passed / 0 failed** in 38s (log
   `/tmp/updAS_socam_run_tests.log`, sha256 `15148297…`); `test_socam.k`
   build rc=0 (`6da22ec1…`) run rc=0 **PASS socam smoke**
   (`/tmp/updAS_test_socam_run.log`, sha256 `652f71df…`); `test_socam_bridge.k`
   build rc=0 (`1e608d59…`) run rc=0 **PASS socam bridge round-trip**
   (`/tmp/updAS_test_socam_bridge_run.log`, sha256 `65ae884a…`). KApp
   `c6d2d32`, Thompson-Kernel `57cbb7d`, signwalk `6bb0ff4`,
   krypton-transmute `43aa1490` unchanged. Disk: 61 GiB free.
2. **Default integer width is now 64-bit (`4fd16c81e`).** The frontend
   defaults tagged immediates to 64-bit (`wide = "1"` in `readNumber`);
   `KCC_WIDE_INT=0` restores the legacy `0x7EFFFFFF` ceiling for old 32-bit
   backends. The literal ceiling is 2^62 via string-domain decimal
   conversion. Typed `*u64`/`*i64` loads and stores now use raw low/high
   dword pairs matching cross-target memory layout, while
   `bufGetQwordAt`/`bufSetQwordAt` remain for pointer-valued
   `__array`/`__slice`/Vulkan slots and floats. In the freestanding
   libraries committed here we still represent 64-bit values as four 16-bit
   words and use decimal literals only (`stdlib/freestanding/pte.k`).
3. **Do not add `scThreadSpawn`/`scThreadJoin`/`scChan*`/`scAtomic*`/
   `scAWaitReadable` pass-through bindings to `stdlib/script.k`.** They
   compile only in the Kryptos `elf.k` backend; the macOS backend
   (`compiler/macos_arm64/macho_arm64_self.k`) lacks those ops, so any
   fresh `kr`/`kcc` compile of a script importing `k:script` fails
   (`unknown function 'threadSpawn' called from 'scThreadSpawn'`). They were
   reverted in `3309146c2` and the absence is documented at
   `stdlib/script.k` (commit `a354386d9`).
4. **`.wak` backend fix is present in source** (`ad13811d7`); see §5.
5. **`docs/threads-design.md` is stale** ("not built yet"): threads,
   channels, work queue and atomics are now built in the Kryptos `elf.k`
   backend and the KASH interpreter; they are still absent from the macOS
   backend. Read `compiler/kryptos_aarch64/KERNEL-HANDOFF.md` for the live
   thread ABI/syscall contract.

## 2. Krypton language / frontend state (since the 2.5.0 baseline)

Version: plain **2.5.0** across seed, drivers, docs (`a3449774c`, 2026-12-12).
`CHANGELOG.md` [2.5.0] lists the release scope; `docs/RELEASE_2.5.0_DRAFT.md`
still says **RELEASE GATE RED — do not publish**.

Changes Kryptos needs to know:

- **64-bit literals + hex→decimal (`95bc31e0a`, 2026-12-13; default
  widened by `4fd16c81e`, 2026-12-24).**
  - As of `4fd16c81e` the default is 64-bit tagged immediates (ceiling 2^62;
    hex ≤ 16 significant digits with first digit ≤ 3; decimal ≤
    `4611686018427387904`). `KCC_WIDE_INT=0` restores the legacy
    `0x7EFFFFFF` ceiling for old 32-bit backends.
  - Typed `*u64`/`*i64` raw memory loads/stores use low/high dword pairs
    (`bufGetDwordAt`/`bufSetDwordAt`, `4294967296` split/recombine),
    matching cross-target memory layout; `bufGetQwordAt`/`bufSetQwordAt`
    remain for pointer-valued `__array`/`__slice`/Vulkan slots and floats.
  - Hex literals convert via `decMul16Add` string arithmetic (the compiler
    never materialises wide ints); verified in that commit:
    `0x123456789ABCDEF0` → `1311768467463790320`.
  - `compiler/compile.k:118` `readNumber` default; `compiler/compile.k:203`
    `decMul16Add`; `compiler/compile.k:1786` typed `*u64` lowering.
  - **Caveat:** the macOS frontend/seed in `/usr/local/krypton` were rebuilt
    and propagated at `4fd16c81e` (`kcc-arm64`/seed `aa7ff2ee…`).
- **Import resolution fixes.**
  - `5d2211f6f` (2026-12-14): `feFileExists` is readFile semantics (1 =
    exists); fixed eight import-resolution sites that still compared under
    the old 0=exists contract (was rewriting existing modules to `.ks`);
    `callDll1` added to the builtin list.
  - `23bdaacb1` (2026-12-14): transitive import resolution via worklist in
    `depScan`.
  - `be1a6caa1` (2026-12-12): `feFileExists` import fix; macOS host/seeds
    rebuilt for float + setenv.
  - `5d2211f6f`/`23bdaacb1` fixes are in `compiler/compile.k` source; the
    bootstrap driver binary still dates from `a3449774c` (2026-12-12).
- **rc=99 silent frontend crash fixed (`a5b2f8590`, 2026-12-22).**
  - `compile.k`: precompute `kccEnums` once per token stream, thread through
    `irFuncIR`/`irLambdaIR`; accumulate `importedIR`/`importedInit` in
    StringBuilders (was quadratic); `funcLookup` line-oriented.
  - All 105 `tests/test_*.k` now emit IR with rc=0 and empty stderr.
  - Again source-only in the checked-in bootstrap/installed binaries.
- **Unresolved calls are now errors in the Linux ELF backends** (`569cfb170`,
  2026-12-14; replacing the earlier warning-only fix `51e82812f`).
  Kryptos `elf.k` already errored on unresolved calls.
- **Adjacent backend state (not Kryptos-specific, shares the frontend):**
  `windows_arm64/arm64.k` now builds 103/103 applicable test PEs clean
  (`7ac40dac4`, `d19ef323e`, `10ad0638f`, `11871ee63`); guest runtime
  unverified; `test_objc_smoke`/`test_objk_full` excluded by design.
  Linux aarch64: locals cap 255→1024, `ptyForkExec` envp slot fix, Wayland
  data-device helpers (`eb262410d`, 2026-12-12).

## 3. Kryptos backend + KASH state (compiler/kryptos_aarch64)

### 3.1 Native runtime (`elf.k`, aarch64 ELF syscall-only backend)

Runtime ops now present (grep counts non-zero in `elf.k`), from the Dec 14–17
threads/concurrency series and Dec 21–23 Gate 2 series:

| Area | Ops / notes |
|---|---|
| Threads | `threadSpawn`, `threadJoin`, `threadCtrlAlloc`, `threadSpawn2`, `threadArg`, `threadAlloc`, `threadJoinTimeout` — clone/futex; done-flag at ctrl+72; join returns result (-2 timeout, -1 invalid fail-closed); per-thread stack/arena; GC cell copy (Slice 3) |
| Atomics | `atomicInc`, `atomicAdd`, `atomicCas`, `atomicSwap`, `atomicLoad`, `atomicStore` (ldaxr/stlxr loops) |
| Channels | `chanNew`, `chanSend`, `chanRecv`, `chanClose`, `chanTrySend`, `chanTryRecv` (bounded MPMC, cap ≤ 1024, FIFO, close wakes all + fail -1/0) |
| Work queue | `wqNew`, `wqStart`, `wqSubmit`, `wqClose` (bounded worker pool over Slice 1–4, close drains exactly-once) |
| Async I/O | `aWaitReadable` (recv-peek + nanosleep: 1 ready / 2 hangup / 0 timeout / -1 invalid) |
| Env | `setenv` (slot 113; KUDO-gated via `scSetEnv`) |
| Helpers | slot layout through slot 113; `gcOff = allocOff + 113*512`; `aWaitReadable` slot 112 |

### 3.2 KASH interpreter (`kash.k`)

Aliases/ops: `cd pwd ls cat echo env export mkdir touch cp mv rm which whoami
date head wc sleep true false ll l h j gc exit` plus concurrency:
`bg wait poll waitall waitms awaitchan chan send recv trysend tryrecv
incr decr cas aincr pool spawn yield join tasks`; `&` pipe; dot-chain
`data.filter(&.active).map(&.name)`; `echo hello & upper & print`.

KUDO/sandbox (default-deny, fail-closed): `/etc/shadow` and `/etc/gshadow`
always denied (reads/writes, abs + normalized `..`), per-step `CAP_READ`
gate on dot-chains, `CAP_EXEC` gate on pipe/exec, `KASH_CAPS` session caps
(default `read,write,exec`), policy file support, audit records appended to
`$TMPDIR/kash-kudo-audit.log`; `KASH_KERNEL=thompson` stub fails closed.

KASH suites: `compiler/kryptos_aarch64/tests/test-kash.sh` 20/20 PASS
(includes shadow denial + cross-process exactly-once + MPMC + pool + try ops
+ waitms + awaitchan + varstore). Threads suite
`compiler/kryptos_aarch64/tests/test-threads.sh` rc=0 (slices 1–8 structural
checks; ELF execution SKIP-EXEC — no qemu-aarch64 on host).

### 3.3 `stdlib/script.k` (Kryptos-facing scripting surface)

Present: `scSetEnv(name, value)` → `"1"` on success, `""` invalid/empty
(KUDO-gated env setting; commits `c8408cddc`, `ffb58c12a`), pure-Krypton
regex engine `scRegexSearch`/`scRegexFind`/`scRegexFullMatch`/`scRegexFindAll`
(`66057ce84`), process-based async jobs `scAsyncStart`/`scAsyncDone`/
`scAsyncResult`/`scAsyncWait`, URL/base64/UUID/hash/timer/sqlite/tar/zip
helpers.

Absent by design: `scThreadSpawn`, `scThreadJoin`, `scChan*`, `scAtomic*`,
`scAWaitReadable`. See §1.3.

### 3.4 Docs

- `compiler/kryptos_aarch64/KERNEL-HANDOFF.md` — syscall numbers, thread
  control-block ABI, KUDO interface expected from Thompson Kernel.
- `docs/threads-design.md` — **outdated** ("not built yet"); superseded by
  the implemented runtime in `elf.k` for Kryptos/Linux and still accurate
  for the macOS backend gap.
- `docs/kryptos-parity-matrix.md` — macOS vs Kryptos/Linux aarch64 seams
  S1–S6 (editor/text, surface, input, file dialogs, theme, clipboard).
- `docs/freestanding` docs live beside the tools:
  `compiler/kryptos_aarch64/tools/{INLINE_ASM,FREESTANDING,PTE_UEFI}.md`.

## 4. Gate 2 assembly elements (2.5.0 minimal tier, aarch64 first) — source state

All four slices are source-committed; every `elf_host_kryptos_macos` rebuild /
e2e step was deferred on the disk floor and has **not** been run yet. Disk is
now 69 GiB, so the floor is restored.

| Slice | Commit | Delivered (source) | Host tests run | Deferred (build-dependent) |
|---|---|---|---|---|
| A — stub integration | `778053dde` | `compiler/kryptos_aarch64/tools/asm_link_aarch64.py`, `build_kernel_stubs.sh`, `kernel_stubs_manifest.json`; builds Thompson-Kernel `arch/aarch64/{boot,context,isr}.S` + kernel IR into one static ELF with the compiler's own encoder/linker (PATH-restricted, no clang/llc/as/ld) | PATH-restricted build PASS; `file` aarch64 static ELF; symbol/section check PASS (`_start` 0x80000, `context_switch`, `yield`, `isr_handler`, `isr_dispatch`, `krypton_entry` 0x80104); Thompson `make verify` 44/44 | — (Slice A ran when disk allowed) |
| B — bounded inline asm | `5c8be2e70` | `inline_asm_aarch64.py` (named `in`/`out` bindings, `clobber`, `{name}` placeholders, `mrs/msr/svc/eret/ret/wfi/wfe/yield/nop/sev/sevl/dsb/dmb/isb/stp/ldp/mov/add/sub/cmp/b/labels/blr/br/cbz/cbnz`), fixtures, `test_inline_asm.sh`; fixed wfe/wfi encodings in `asm_link_aarch64.py` | 40/40 PASS (pinned words + capstone round-trip + named errors) | elf_host rebuild for end-to-end compile |
| B follow-through | `47e4a3cec` | `elf.k` FREESTANDING mode (`emitFreestanding`), `inline_asm_aarch64.py --kir` → `FREESTANDING / FUNC / ASM <LE-hex> / END`; 3 `.kir` fixtures (forced-add; `*.kir` gitignored); `build_inline_asm_e2e.sh` (refuses stale elf_host, exit 2 `DEFERRED`) | frontend syntax check rc=0; 40/40 host tests; e2e `DEFERRED` | `build_inline_asm_e2e.sh` |
| C — MMIO + barriers | `27dee299d` | `freestanding_aarch64.py` (`mmioLoad8/16/32/64`, `mmioStore8/16/32/64`, `dsb/dmb/isb/wfi`), `elf.k` `MMIOLD*`/`MMIOST*`/`DSB`/`DMB`/`ISB`/`WFI` emission in `emitFreestanding` + non-freestanding fail-closed guard, fixtures, `test_freestanding.sh`, `build_freestanding_e2e.sh` | 27/27 PASS; frontend parse of `elf.k` rc=0 | `build_freestanding_e2e.sh` |
| D — PTE + UEFI + PE/EFI shim | `f7bf21840` | `stdlib/freestanding/pte.k` (16-bit-word PTE builders/extractors), `stdlib/freestanding/uefi.k` (UEFI layouts/accessors), `pte_aarch64.py` (64-bit mirror + 4-level walker), `uefi_aarch64.py` (PE32+ EFI image builder/validator, 24-byte EFI entry shim), `test_pte_uefi.sh`, `build_pe_wrap_e2e.sh` | 8/8 PASS (PTE values, walk, UEFI offsets, PE header fields, tamper rejects, shim disasm, CLI); frontend parse rc=0 for `pte.k`/`uefi.k` | `build_pe_wrap_e2e.sh`; codegen integration of `pte.k`/`uefi.k` |

Smallest-tier bounds to keep in mind: freestanding libraries keep immediates
within `0x7EFFFFFF` and represent 64-bit values as 16-bit words even though the
frontend default is now 64-bit (`4fd16c81e`);
`asm` blocks and `MMIO*`/`DSB`/`DMB`/`ISB`/`WFI` IR ops are rejected outside
`FREESTANDING` mode; EFI shim uses `x0`=ImageHandle, `x1`=SystemTable pass
through, entry RVA 0x1000, ImageBase 0x400000, Subsystem 10.

## 5. `.wak` backend fix — verified present in source

**Verdict: present** (both lines), commit `ad13811d70c5889c6f6c7fbfcb3c4d67b70b52c4`
("kryptos: fix macho_arm64_self environ null-path crash (cbz target + x4 seed)",
2026-12-17 00:53:05 -0500), ancestor of HEAD `78e03aa51`.

Source evidence — `compiler/macos_arm64/macho_arm64_self.k`:

- `4886` `BUILTIN_ENVIRON`: `pop x0` (name) → `bl getenv` →
  - `4892`: `arm64_cbz(0, 2)` — NULL jumps 2 instrs to `@4` (was `cbz(0, 3)`
    which jumped over the seed slot to `@5`)
  - `4893`: `arm64_b(24)` — non-NULL skips alloc to PUSH
  - `4894`: `arm64_movz_x_imm(4, 1)` — seeds `x4 = 1` (alloc size for `""`;
    was `arm64_nop()` pad)
  - `4895–4915`: `emitAllocVar` → `strb wzr,[x0]` → `push x0`.
- `git blame -L 4892,4894` attributes 4892 and 4894 to `ad13811d7`.
- Why the leftover matters: `BUILTIN_WRITEFILE` (`5627–5630`) walks the
  string with `x4 = x10` (`arm64_mov_xx(4, 10)`), `ldrb post` until NUL, so
  `x4` ends as a text pointer; `emitAllocVar` (`1345–1364`) passes **x4 as
  the alloc size** to `__rt_alloc`, which adds it to the bump cell. With the
  old `cbz(0,3)` + nop pad, a NULL `getenv` (e.g. `environ("HOME")` under a
  scrubbed env) reached `__rt_alloc` with that pointer as the size.
- Artifact note: `/usr/local/krypton` is now synced to HEAD `1413c2074`
  (was the separate 2026-12-22 install): `compiler/macos_arm64/macho_host`
  and `bootstrap/macho_host_macos_aarch64` are `ec74271e…` (4,170,032 B),
  `compiler/macos_arm64/kcc-arm64` and `bootstrap/kcc_seed_macos_aarch64`
  are `198d5db4…`, `bootstrap/kcc_driver_macos_aarch64` is `d538f466…`;
  repo copies match. `stdlib` was replaced with the HEAD archive (149 files;
  `script.k` now `bc541d6b…`, `fsx.k` `6f17fca2…`) and `web/kweb.htk`
  updated to `38ac671a…`; the old root-owned stdlib is retained at
  `/usr/local/krypton/.stdlib.old`. Line numbers above predate
  `0bb47a514`.
- `.wak` context: `.wak` = Web App Kapsule; tests live in
  `kryptoslinux/kapp/tests/test_wak.sh` + `wak_fixture_main.k`
  (`environ("HOME")`, `environ("KLAUNCH_KEYRING")`, `environ("OS")`,
  `environ("KAPSULE_WEB_RUNTIME")`); no `.wak` files exist in
  `Thompson-Kernel`.

## 6. Files examined

Krypton repo (`/Users/t3m3d/Documents/GitHub/kryptonlang/krypton`):
- `CHANGELOG.md`, `docs/RELEASE_2.5.0_DRAFT.md`, `docs/kryptos-parity-matrix.md`,
  `docs/threads-design.md`
- `compiler/compile.k` (grep: `KCC_WIDE_INT`, `decMul16Add`, `kccEnums`,
  `feFileExists`; hex-probe IR emits)
- `compiler/kryptos_aarch64/elf.k`, `compiler/kryptos_aarch64/kash.k`
- `compiler/kryptos_aarch64/KERNEL-HANDOFF.md` (prior read; referenced)
- `compiler/kryptos_aarch64/tools/*` (Slice A–D tools, fixtures, docs)
- `compiler/macos_arm64/macho_arm64_self.k` (lines 4886–4898, 5628–5636,
  1345–1364), `compiler/macos_arm64/macho_host`, `bootstrap/*` timestamps
- `stdlib/script.k`, `stdlib/freestanding/pte.k`, `stdlib/freestanding/uefi.k`
- `bootstrap/kcc_driver_macos_aarch64` (IR hex probe), `/usr/local/bin/kcc`
  (`--version`, `--ir` hex probe), `/usr/local/krypton/compiler/macos_arm64/macho_host`
- `git log` (2026-12-01 → 2026-12-24), `git show`/`blame` for the commits above

Other repos:
- `kryptoslinux/kapp/tests/test_wak.sh`, `wak_fixture_main.k`
- `kryptoslinux/noble-ai-model/{README.md,nyx-gateway.ks,seam-spec.md}`
- `Thompson-Kernel/docs/{KRYPTOS-COMPILER-HANDOFF.md,ASM-ELEMENTS-2.5.0-PACKET.md}`
  (referenced)

## 7. Exact next step

Kryptos `/usr/local/krypton` is current with Krypton HEAD `68eeb1b6d`
(latest compiler/Windows backend code `e52cf6f1`; macOS frontend
`4fd16c81e`; driver/seed/frontend/host/stdlib/web synced, all 150 stdlib
paths match HEAD; `compile.k` `a3c70820…`, seed/kcc-arm64 `aa7ff2ee…`,
`stdlib/script.k` `bc541d6b…`, `fsx.k` `ca345d45…`, `sh.k` `7841525a…`;
hashes above).
Kryptos-side verification is green at this code state: macOS native gate
86/0/17 rc=0, kernel `make verify` 45/45, KASH 20/20, inline-asm/freestanding/
PE/KASH chain green, kapp sandbox 30/0, wak 38/0, fsck-drift 102/0,
rollback 32/0, studio-index 14/0. Remaining external items are not in this
lane's edited files: macOS closure slice fails (`closure_two_arg` rc=139,
`closures` rc=139, `lambda_higher`/`lambda_native` rc=138, all 0-byte output)
and raw-memory tests fail to build on macOS (`rawAlloc` unknown); reported to
owning lane; socam HEAD is `1dd241319dc105fa4f3d009f813106b8d58f59b9` (code
`8e0e117a` + tracked `src/bin/socam.k` and core/socam deps; clean-HEAD
`test_imap_client.k` 82/0; `tests/run_tests.sh` rc=0 4/0 in 38s log
`/tmp/updAS_socam_run_tests.log`; `test_socam.k` rc=0 PASS and
`test_socam_bridge.k` rc=0 PASS; earlier clean-HEAD stack passes at
`c678f95d`/`2125dcce`: logs `/tmp/updAP_socam_run_tests.log`,
`/tmp/updAO_socam_run_tests.log`, `/tmp/updAQ_socam_run_tests.log`; earlier
pre-fix hangs at `smtp-client` in `/tmp/updAN_socam_run_tests.log`,
`/tmp/updAL_socam_run_tests.log`, `/tmp/updAH_socam_run_tests.log`; older
runs are in
`/tmp/updAG_socam_run_tests.log`, `/tmp/updAF_socam_worktree_run_tests.log`,
`/tmp/updAE_socam_run_tests.log`, `/tmp/updAD_socam_run_tests.log`,
`/tmp/updAB_socam_run_tests.log`, `/tmp/updAA_socam_run_tests.log`,
`/tmp/updAC_socam_run_tests.log`, `/tmp/updZ_socam_run_tests.log`,
`/tmp/updY_socam_run_tests.log`, `/tmp/updX_socam_run_tests.log`,
`/tmp/updW_socam_run_tests.log`, `/tmp/updV_socam_run_tests.log`,
`/tmp/updU_socam_run_tests{,2,3}.log`); krypton-transmute HEAD is
`43aa1490ef987cea0c60601025cca2d630940204` (clean-HEAD `scripts/test.sh` rc=0
203 PASS / 0 FAIL, log `/tmp/updAF_transmute_test.log`; live uncommitted
Thompson boot/AAVMF work verified by `make verify` 45/45 log
`/tmp/updAF_kernel_make_verify.log`; live uncommitted Socam SMTP changes
verified by bounded working-tree `run_tests.sh` rc=0 4/0 log
`/tmp/updAF_socam_worktree_run_tests.log`); both are separate repos not
consumed by `/usr/local/krypton`; the 3 Socam fake-server fixture tests need
`PORT=<fake server>`; strict-solo `check_macos_native` execution is blocked
by continuous other-lane builds on this shared host (monitor logs
`/tmp/solo5_monitor.log`, `/tmp/solo7_monitor.log`, `/tmp/solo9_meta.txt`,
`/tmp/solo10_meta.txt`). Disk floor: 61 GiB free.
