# macOS release checklist — exact pass/fail

Probed 2026-12-12 on this Mac: macOS arm64 (Darwin 27.3.0), checkout
`2.5.0-alpha` at `~/Documents/GitHub/krypton`, `KRYPTON_ROOT` pinned to the
checkout for every compile. Native host only — no VM was used.
Each row is an actually-run result, not an expectation.

## Preflight

| Item | Result |
|---|---|
| Host free disk ≥ 20 GB floor | PASS — 28–33 GiB free across the run |
| Git identity `t3m3d <brian@kryptonbytes.com>` | PASS — verified before every commit this session |
| Ghostty terminal untouched | PASS — no changes made to it |

## Compiler self-host rebuild

| Item | Result |
|---|---|
| Frontend rebuilt from `compiler/compile.k` (seed frontend IR → seed host) | PASS — new `kcc-arm64` reports `kcc version 2.5.0-alpha` |
| Backend rebuilt from `compiler/macos_arm64/macho_arm64_self.k` | PASS — new `macho_host` contains the libvulkan routing the shipped host lacked |
| Fixpoint: new frontend reproduces its own IR for `compile.k` | PASS — byte-identical IR |
| Fixpoint: new frontend reproduces backend IR for `macho_arm64_self.k` | PASS — byte-identical IR |
| Bootstrap seeds updated to rebuilt frontend/host | PASS — `bootstrap/kcc_seed_macos_aarch64`, `bootstrap/macho_host_macos_aarch64` |
| Frontend fix: index expressions ending in `- identifier` (e.g. `a[la - i]`) were misclassified as objk message sends by `bracketClass` | PASS after fix — top-level binary operators in brackets now classify as index expressions; `stdlib/string_utils.k` compiles again |
| Backend fix: `_isVulkan` prefix match misrouted local `vk*` helpers (`vkProbe`, `vkHasExtension`, …) to libvulkan imports | PASS after fix — exact loader entry-point list mirroring `headers/vulkan.krh` |

## libobjk / Objective-K runtime

| Item | Result |
|---|---|
| libobjk presence in `/usr/local/{lib,krypton/lib}` | **FAIL (absent)** — no `libobjk` dylib anywhere searched; `/usr/local/krypton` stdlib is an older snapshot (no `k:script`, `objk_runtime*.k` differ from checkout) |
| What libobjk is in this repo | Pure-Krypton `stdlib/objk_runtime.k` (+ macOS `objk_runtime_macos.k`); there is no separate dylib build target |
| System install to `/usr/local/krypton` | **BLOCKED** — `sudo` requires an interactive password on this host; Brian command: `sudo rsync -a --delete bootstrap compiler headers stdlib kr /usr/local/krypton/` plus the `kryptscript` symlink (verify with the gate rows below against `KRYPTON_ROOT=/usr/local/krypton`) |
| Local-prefix install (fresh copy of checkout toolchain) | PASS — prefix driver `--version` = 2.5.0-alpha; `tests/test_libobjk_linux.k` compiled against the prefix stdlib runs `[PASS] Linux libobjk runtime` on macOS; `tests/test_script_k.k` against the prefix prints `script-mac-ok` |
| macOS ObjK gate `scripts/check_objk_runtime_macos.ks` | **FAIL** — 29 OK checks, then SIGBUS (138) in `tests/macos/test_objk_lifecycle.k` at the proxy `application:openFile:` dispatch (`_chocAppOpenFile` in `stdlib/choc_macos.k`; minimal repro: register `okAppOnOpenFile`, then `msg_2(proxy, "application:openFile:", …)` crashes nondeterministically inside the `callPtr` callback — GC/rooting across the ObjC boundary). The backup (pre-rebuild) toolchain cannot compile this test at all, so this is a Dec-11 ObjK-path bug, not a rebuild regression |
| Smallest ObjK GUI runnable | PASS — skill `app.ks` (field/label/button/menus) compiled, launched, window verified on screen (Name field + Clear button, Quit menu), terminated cleanly |

## Socam (macOS)

| Item | Result |
|---|---|
| Socam binary presence | PASS — sibling checkout `~/Documents/GitHub/socam/bin/socam` = `socam 0.6.0` |
| `stdlib/socam/*` macOS modules | PASS — probe importing `k:socam/app` + `k:socam/window`: shared app created, accessory policy set, exit 0 |
| `tools/socam_bridge.ks check` | **FAIL (socam-side)** — socam `version` exits nonzero (112–176 across runs) and `explain` reports "no krypton toolchain found" although every probed path exists and is executable, with both the seed and rebuilt frontends. The binary lives in the sibling socam repo (untouched here); bridge and Krypton-side sources are consistent with it |

## KapsuleUI (Kryptic Glass)

| Item | Result |
|---|---|
| Former-name grep (tracked files, worktree and HEAD) | PASS — 0 matches |
| `tests/test_kapsuleui_smoke.k` | PASS — all checks incl. approved `glass*` tokens |
| `examples/kapsuleui_hello.k` | PASS — prints `kapsuleui-iso-ok` |
| `tests/test_vulkan_probe.k` | PASS — loader API 1.4.363, `vkCreateInstance` rc=0 (MoltenVK), 1 device: `Apple M4 (discrete)` |
| `examples/kapsuleui_present.k` | PASS — compiles and presents 90 frames (MoltenVK swapchain, exit 0) |
| Kryptic Glass scheme approval | PASS — Brian approved the proposed dark/light token table; baked into `docs/kapsuleui.md` + `glass*()` in `geometry.k` |

## Gates and scripting suites

| Item | Result |
|---|---|
| `scripts/check_macos_driver.ks` | PASS — `[PASS] macOS compiler driver contracts` |
| `scripts/check_macos_native.ks` | 78 passed / 1 failed / 13 skipped — sole failure `test_float` (below). Harness fixed this run: Linux-only tests added to macOS skip list, `test_script_k` now receives its required args |
| `tests/test_float.k` | **FAIL** — segfault (139) at `fadd(-2, 2.5)` (negative int promotion; exact minimal repro recorded); also `fround(2.5)` returns 2.00 ties-to-even vs the test's 3.0 expectation. Pre-rebuild toolchain failed to compile the same case at all |
| `tests/kr_smoke.sh` (shebang, cache, REPL, args/exit) | PASS — `kr-smoke-ok` |
| `tests/test_script_http.sh` (Phase 2/3, localhost, cache reuse) | PASS — `script-http-ok` |
| Phase 1 everyday example | PASS — `phase1_everyday.ks` prints `phase1-ok` |
| Phase 3 power example | PASS — timer/SQLite/zip/tar round-trips |
| Import-search example | PASS — `phase-import-ok` |

## Foundation / KASH / excite notes

- KASH naming/shebang rules are unchanged and locked (`docs/roadmap.md`):
  sealed kapsule, install-first, `#!/kapsules/kash` entry. Nothing in this
  release run alters KASH layout or the `excite` entry point.
- Foundation alignment: the `kryptonfoundation` track lives in
  `docs/design/kfoundation-architecture.md` (separate in-progress edits by
  its owner remain uncommitted; only the KapsuleUI rename lines were staged
  from it this session).

## Remaining blockers (exact)

1. `test_float`: `fadd(-2, 2.5)` segfaults; `fround(2.5)` ties-to-even (2.00) vs expected 3.0 — backend float promotion/rounding in Dec-11 compiler source.
2. ObjK gate lifecycle: SIGBUS in `_chocAppOpenFile` `callPtr` dispatch (above).
3. System install: needs Brian's interactive `sudo` (command above); local-prefix install is verified instead.
4. Socam binary: `version`/`explain` chain failures inside the sibling socam repo binary.
5. Threads: no runtime thread primitive (compiler/backend decision); async is process-based (`scAsync*`). Own-process `setenv`: no builtin (`scEnvRun` for children only).
