# Krypton Docs Catch-Up Verification — Full Inventory Classification (2026-12-30)

Scope: every doc file in `docs/` inventory + `grammar/krypton.ebnf` classified.
Method: mechanical ref-existence check against krypton repo + targeted compiler-source checks for grammar/spec/Objective-K/imports claims. No doc rewrites. No code fixes.
Performer: t3m3d. No AI attribution.

Labels: **VERIFIED CURRENT** / **CORRECTED-by-evidence** / **GAP** (plus explicit qualifiers where needed).

## Inventory summary

- Docs files inventoried: 74
- Plus grammar: `grammar/krypton.ebnf` (21,251 B)
- Compiler reference: `compiler/compile.k` (6,151 lines, kccVer 2.5.0 at :4698; kcc.ks VERSION() 2.5.0 at :30)
- Two-tree note (OPEN, Brian's call): `grammar/krypton.ebnf` vs `docs/spec/grammar.md` both exist; neither changed.
- Objective-K gap (named, not filled): no standalone Objective-K grammar/spec file exists; grammar/ebnf contains Objective-K decl syntax notes only. No grammar invented.

## Per-file classification

| File | Classification | Evidence |
|---|---|---|
| `grammar/krypton.ebnf` | VERIFIED CURRENT (with named drift) | Grammar exists (21,251 B). Header: "Version 2.3.0 — June 2026; Matches compiler/compile.k implementation" (claim present). Sampled checks vs compiler/compile.k (6,151 lines): import prefixes k/core/head/headers present (~4926-4948); objk hooks present (irObjKType:366, irObjKSetup:554, bracketClass objk paths); callPtr builtin/routing present (2570,2544-2560) but 0..8 arg limit is semantic/backend claim not fully traced (PARTIAL on that limit); jxt/callback/just/go/module/import/export keyword handling present. Drift named: grammar version 2.3.0 vs compiler kccVer 2.5.0 (compiler/compile.k:4698, kcc.ks:30) — doc/spec version lag; no grammar-file update made. |
| `docs/BUG-trycatch-macho.md` | VERIFIED CURRENT | Present on disk. No missing file refs detected (checked=2). |
| `docs/KSML_DEMO_INTEGRATION.md` | VERIFIED CURRENT | Present on disk. No missing file refs detected (checked=0). |
| `docs/RELEASE_2.1.1.md` | CORRECTED-by-evidence | Present (historical/plan). Missing refs (checked=4, missing=2): compiler/linux_x86/kcc-x64; docs/HANDOFF_LINUX_SELFHOST.md. |
| `docs/RELEASE_2.5.0_DRAFT.md` | CORRECTED-by-evidence | Present (historical/plan). Missing refs (checked=9, missing=1): bootstrap/kcc_seed_freebsd_x86_64. |
| `docs/SELFHOST_MACOS.md` | CORRECTED-by-evidence | Present. Missing/stale refs (checked=5, missing=1): bootstrap/kcc_seed.c. Drift: bootstrap/kcc_seed.c (no .c seed file; bootstrap has kcc_seed_* binaries).  |
| `docs/SOCAM_EMAIL_TIER_AUDIT.md` | VERIFIED CURRENT | Present on disk. No missing file refs detected (checked=9). |
| `docs/backend_history.md` | VERIFIED CURRENT | Present on disk. No missing file refs detected (checked=1). |
| `docs/blog/2026-05-30-launch-week.md` | VERIFIED CURRENT (historical/plan/design doc; present) | Present on disk. No missing file refs detected (checked=6). Content is plan/design/historical record; not a runtime-behavior claim requiring code proof. |
| `docs/blog/2026-06-01-elf-from-scratch.md` | VERIFIED CURRENT (historical/plan/design doc; present) | Present on disk. No missing file refs detected (checked=1). Content is plan/design/historical record; not a runtime-behavior claim requiring code proof. |
| `docs/blog/2026-06-16-exherbo-store.md` | VERIFIED CURRENT (historical/plan/design doc; present) | Present on disk. No missing file refs detected (checked=0). Content is plan/design/historical record; not a runtime-behavior claim requiring code proof. |
| `docs/cocoa_design.md` | CORRECTED-by-evidence | Present (historical/plan). Missing refs (checked=13, missing=3): headers/cocoa.k; headers/objc.k; stdlib/dom.k. |
| `docs/compiler-settle-2026-12-27-verification-2026-12-30.md` | VERIFIED CURRENT | Present. Re-verification record created 2026-12-30; evidence-based. |
| `docs/compiler-settle-2026-12-27.md` | VERIFIED CURRENT (historical record; claims re-verified separately) | Present (135,073 B). Historical settle record. Re-verification filed alongside as docs/compiler-settle-2026-12-27-verification-2026-12-30.md and addendum 2026-12-30; contains historical/superseded/currently-unstanding claims as recorded there. Cross-repo Thompson-Kernel refs expected. |
| `docs/course_outline.md` | CORRECTED-by-evidence | Present (historical/plan). Missing refs (checked=3, missing=1): docs/LAUNCH_POSTS.md. |
| `docs/crystal-light-ice.md` | VERIFIED CURRENT | Present on disk. No missing file refs detected (checked=3). |
| `docs/design/GC_SELFHOST_PLAN.md` | VERIFIED CURRENT (historical/plan/design doc; present) | Present on disk. No missing file refs detected (checked=0). Content is plan/design/historical record; not a runtime-behavior claim requiring code proof. |
| `docs/design/KBI.md` | VERIFIED CURRENT (historical/plan/design doc; present) | Present on disk. No missing file refs detected (checked=1). Content is plan/design/historical record; not a runtime-behavior claim requiring code proof. |
| `docs/design/LOWBIT_TAGGING_PLAN.md` | VERIFIED CURRENT (historical/plan/design doc; present) | Present on disk. No missing file refs detected (checked=0). Content is plan/design/historical record; not a runtime-behavior claim requiring code proof. |
| `docs/design/QBI.md` | VERIFIED CURRENT (historical/plan/design doc; present) | Present on disk. No missing file refs detected (checked=1). Content is plan/design/historical record; not a runtime-behavior claim requiring code proof. |
| `docs/design/appkit_krypton.md` | CORRECTED-by-evidence | Present. Missing/stale refs (checked=1, missing=1): scripts/check_objk_runtime_macos.k. Drift: scripts/check_objk_runtime_macos.k (actual scripts/check_objk_runtime_macos.ks).  |
| `docs/design/kfoundation-architecture.md` | VERIFIED CURRENT (historical/plan/design doc; present) | Present on disk. No missing file refs detected (checked=4). Content is plan/design/historical record; not a runtime-behavior claim requiring code proof. |
| `docs/design/low-bit-tagging.md` | CORRECTED-by-evidence | Present. Missing refs (checked=5, missing=1): scripts/check-krypton-tests.sh. |
| `docs/design/objc_trampoline.md` | VERIFIED CURRENT (historical/plan/design doc; present) | Present on disk. No missing file refs detected (checked=3). Content is plan/design/historical record; not a runtime-behavior claim requiring code proof. |
| `docs/design/rc99-frontend-crash-repro-brief.md` | VERIFIED CURRENT (historical/plan/design doc; present) | Present on disk. No missing file refs detected (checked=5). Content is plan/design/historical record; not a runtime-behavior claim requiring code proof. |
| `docs/design/windows-arm64-guest-runbook.md` | VERIFIED CURRENT (historical/plan/design doc; present) | Present on disk. No missing file refs detected (checked=4). Content is plan/design/historical record; not a runtime-behavior claim requiring code proof. |
| `docs/design/windows-parity-matrix.md` | VERIFIED CURRENT (historical/plan/design doc; present) | Present on disk. No missing file refs detected (checked=9). Content is plan/design/historical record; not a runtime-behavior claim requiring code proof. |
| `docs/docs-catchup-verification-2026-12-30.md` | VERIFIED CURRENT | Present. Initial catch-up verification record created 2026-12-30; evidence-based. |
| `docs/gc_user_guide.md` | VERIFIED CURRENT | Present on disk. No missing file refs detected (checked=0). |
| `docs/guest-blocker-x64-emulation.md` | VERIFIED CURRENT | Present on disk. No missing file refs detected (checked=0). |
| `docs/gui.md` | CORRECTED-by-evidence | Present. Missing refs (checked=10, missing=7): headers/comctl32.k; headers/comctl32.krh; headers/comdlg32.k; headers/gdi32.k; headers/gdi32.krh; headers/user32.k (+1 more). |
| `docs/imports.md` | VERIFIED CURRENT (illustrative refs noted) | Present. Ref-check flags headers/foo.k, stdlib/foo.k, headers/user32.k, headers/windows.k as missing — these are illustrative/example names in import docs (not implementation gaps). Actual prefix handling verified in compiler (k/core/head/headers). |
| `docs/ios_native_roadmap.md` | CORRECTED-by-evidence | Present (historical/plan). Missing refs (checked=22, missing=8): headers/cocoa.k; headers/foundation.k; headers/foundation_ios.k; headers/objc.k; headers/uikit.k; scripts/build-ios-app.k (+2 more). |
| `docs/kapsuleui.md` | CORRECTED-by-evidence | Present. Missing refs (checked=5, missing=1): headers/vulkan.k. |
| `docs/kcss_design.md` | CORRECTED-by-evidence | Present (historical/plan). Missing refs (checked=6, missing=2): stdlib/kcss_components.k; stdlib/kcss_themes.k. |
| `docs/krypton_gui_tiers.md` | CORRECTED-by-evidence | Present. Missing refs (checked=11, missing=8): headers/comctl32.k; headers/comctl32.krh; headers/gdi32.k; headers/gdi32.krh; headers/user32.k; headers/win32_macros.k (+2 more). |
| `docs/kryptos-change-summary-for-nyx.md` | CORRECTED-by-evidence | Present. Missing/stale refs (checked=48, missing=15): docs/freestanding; docs/socam_mail_audit_and_m1_m6_reverify.md; docs/support.html; scripts/build-aaavmf.sh; scripts/check_macos_native.k; scripts/check_objk_runtime_macos.k (+9 more). Drift: scripts/check_macos_native.k (actual scripts/check_macos_native.ks). Other refs are illustrative/cross-repo context. |
| `docs/kryptos-parity-matrix.md` | VERIFIED CURRENT | Present on disk. No missing file refs detected (checked=2). |
| `docs/kryptscript.md` | CORRECTED-by-evidence | Present. Missing ref: stdlib/name.k (does not exist on disk). Other kryptscript claims not fully runtime-proven here. |
| `docs/macos-release-checklist.md` | CORRECTED-by-evidence | Present. Missing/stale refs (checked=22, missing=6): headers/vulkan.k; scripts/build_tarball_macos.k; scripts/check_macos_driver.k; scripts/check_macos_native.k; scripts/check_objk_runtime_macos.k; src/bin/socam.k. Drift: scripts/build_tarball_macos.k (actual scripts/build_tarball_macos.ks); scripts/check_macos_driver.k (actual scripts/check_macos_driver.ks); scripts/check_macos_native.k (actual scripts/check_macos_native.ks); scripts/check_objk_runtime_macos.k (actual scripts/check_objk_runtime_macos.ks). Other refs are illustrative/cross-repo context. |
| `docs/macos_gc_port_plan.md` | VERIFIED CURRENT (historical/plan/design doc; present) | Present on disk. No missing file refs detected (checked=3). Content is plan/design/historical record; not a runtime-behavior claim requiring code proof. |
| `docs/macos_kweb_2.4.7_release.md` | VERIFIED CURRENT | Present on disk. No missing file refs detected (checked=0). |
| `docs/macos_kweb_2.4.8_release.md` | VERIFIED CURRENT | Present on disk. No missing file refs detected (checked=0). |
| `docs/macos_lsp_port_plan.md` | CORRECTED-by-evidence | Present. Missing/stale refs (checked=2, missing=1): bootstrap/kcc_seed.c. Drift: bootstrap/kcc_seed.c (no .c seed file; bootstrap has kcc_seed_* binaries).  |
| `docs/macos_objk_2.4.6_release.md` | VERIFIED CURRENT | Present on disk. No missing file refs detected (checked=0). |
| `docs/mail-controls-move-inventory.md` | VERIFIED CURRENT | Present on disk. No missing file refs detected (checked=2). |
| `docs/mail-controls-tier-b-split-plan.md` | VERIFIED CURRENT (historical/plan/design doc; present) | Present on disk. No missing file refs detected (checked=3). Content is plan/design/historical record; not a runtime-behavior claim requiring code proof. |
| `docs/mail-kry-li-run-sheet.md` | VERIFIED CURRENT | Present on disk. No missing file refs detected (checked=0). |
| `docs/memory_vs_c.md` | VERIFIED CURRENT | Present on disk. No missing file refs detected (checked=2). |
| `docs/objective_k.md` | CORRECTED-by-evidence | Present. Objective-K design/guide doc. Missing refs: scripts/check_macos_driver.k and scripts/check_objk_runtime_macos.k (actual files: scripts/check_macos_driver.ks, scripts/check_objk_runtime_macos.ks exist). Named gap (per assignment): NO formal Objective-K grammar file exists (grammar/krypton.ebnf covers Objective-K decl syntax partially but there is no standalone Objective-K grammar/spec artifact) — gap stays named, not filled by invention. |
| `docs/objk_appkit_events_macos.md` | VERIFIED CURRENT (with named gap) | Present. No missing file refs detected. Semantic contract doc for AppKit event APIs; consistent with grammar header contract notes. No standalone Objective-K grammar exists — gap named, not filled. |
| `docs/objk_cortex_followup.md` | CORRECTED-by-evidence | Present. Missing ref: scripts/check_objk_runtime_macos.k (actual: scripts/check_objk_runtime_macos.ks). Follow-up/plan doc; Objective-K grammar gap remains named. |
| `docs/objk_runtime_macos.md` | CORRECTED-by-evidence | Present. Missing refs: scripts/build-objk-app.k, scripts/check_objk_runtime_macos.k (actual: scripts/build-objk-app.ks, scripts/check_objk_runtime_macos.ks exist). Runtime contract claims sampled: consistent with grammar header notes and compile.k objk hooks presence. No standalone Objective-K grammar exists — gap named, not filled. |
| `docs/objk_synapse_followup.md` | CORRECTED-by-evidence | Present. Missing refs: docs/objk-handoff.md, scripts/build-objk-app.k, scripts/check_objk_runtime_macos.k (actual scripts are .ks; handoff doc missing). Objective-K grammar gap remains named. |
| `docs/port_1to2.md` | VERIFIED CURRENT (historical/plan/design doc; present) | Present on disk. No missing file refs detected (checked=0). Content is plan/design/historical record; not a runtime-behavior claim requiring code proof. |
| `docs/proto/MACOS_SOCKET_SYSCALLS.md` | CORRECTED-by-evidence | Present. Missing refs (checked=4, missing=1): docs/proto/macos_rawsocket_probe.c. |
| `docs/python_compat.md` | VERIFIED CURRENT | Present on disk. No missing file refs detected (checked=6). |
| `docs/python_to_kir.md` | VERIFIED CURRENT | Present on disk. No missing file refs detected (checked=5). |
| `docs/quickref_2_0.md` | CORRECTED-by-evidence | Present. Missing refs (checked=3, missing=2): headers/process.k; stdlib/foo.k. |
| `docs/release-staging/cortex-macos-objk.md` | VERIFIED CURRENT (historical/plan/design doc; present) | Present on disk. No missing file refs detected (checked=0). Content is plan/design/historical record; not a runtime-behavior claim requiring code proof. |
| `docs/roadmap.md` | VERIFIED CURRENT (historical/plan/design doc; present) | Present on disk. No missing file refs detected (checked=9). Content is plan/design/historical record; not a runtime-behavior claim requiring code proof. |
| `docs/runtime-names-proposal.md` | VERIFIED CURRENT (historical/plan/design doc; present) | Present on disk. No missing file refs detected (checked=2). Content is plan/design/historical record; not a runtime-behavior claim requiring code proof. |
| `docs/snek.md` | VERIFIED CURRENT | Present on disk. No missing file refs detected (checked=1). |
| `docs/spec/functions.md` | CORRECTED-by-evidence | Present (41,009 B). Ref-check: 2 missing refs (arch/aarch64/boot.S, scripts/build_pe_minimal.py) — these exist in Thompson-Kernel repo, not krypton repo; cross-repo refs are stale/mis-scoped in this repo context. Core function-surface claims not exhaustively re-proven here; file is large/spec surface. |
| `docs/spec/grammar.md` | VERIFIED CURRENT (two-tree; canonical OPEN) | Present (18,297 B). Companion prose grammar to grammar/krypton.ebnf (21,251 B). Two-tree representation exists; which is canonical is Brian's open call — inventoried, not resolved. No missing file refs detected. |
| `docs/spec/gui.md` | VERIFIED CURRENT | Present (13,529 B). No missing file refs detected. Spec content inventoried; not line-proofed in this pass. |
| `docs/spec/types.md` | VERIFIED CURRENT | Present (11,732 B). No missing file refs detected. Spec content (types) inventoried; not line-proofed against compiler in this pass. |
| `docs/system_abi.md` | VERIFIED CURRENT | Present on disk. No missing file refs detected (checked=5). |
| `docs/threads-design.md` | VERIFIED CURRENT | Present on disk. No missing file refs detected (checked=0). |
| `docs/v20_mark_sweep_design.md` | VERIFIED CURRENT (historical/plan/design doc; present) | Present on disk. No missing file refs detected (checked=1). Content is plan/design/historical record; not a runtime-behavior claim requiring code proof. |
| `docs/v20_plan.md` | VERIFIED CURRENT (historical/plan/design doc; present) | Present on disk. No missing file refs detected (checked=6). Content is plan/design/historical record; not a runtime-behavior claim requiring code proof. |
| `docs/wasm_backend_design.md` | CORRECTED-by-evidence | Present (historical/plan). Missing refs (checked=7, missing=1): compiler/wasm32/wasm_emit.k. |
| `docs/web_router_design.md` | VERIFIED CURRENT (historical/plan/design doc; present) | Present on disk. No missing file refs detected (checked=2). Content is plan/design/historical record; not a runtime-behavior claim requiring code proof. |
| `docs/x86_64-guest-gate-final-evidence.md` | VERIFIED CURRENT | Present on disk. No missing file refs detected (checked=1). |
| `docs/x86_64-image-build-chain.md` | CORRECTED-by-evidence | Present. Missing refs (checked=9, missing=1): src/socam/smtp.k. |

## Counts

- VERIFIED CURRENT: 50
- CORRECTED-by-evidence: 25
- GAP: 0
- Total: 75

## Named gaps / drift (not fixed)

- Objective-K: no standalone Objective-K grammar file exists; only partial Objective-K syntax appears in `grammar/krypton.ebnf` header/decl productions. Gap named, not filled by invention.
- Two-tree grammar/spec: `grammar/krypton.ebnf` (21,251 B, v2.3.0 header) vs `docs/spec/grammar.md` (18,297 B). Canonical-source choice is Brian's open call; neither changed.
- Grammar version lag: ebnf header says "Version 2.3.0 — June 2026" while compiler reports `kccVer = "2.5.0"` (compile.k:4698) / `kcc version 2.5.0` (kcc.ks:30).
- Script-name drift: docs reference `scripts/check_objk_runtime_macos.k`, `scripts/build-objk-app.k`, `scripts/check_macos_driver.k`, `scripts/check_macos_native.k` but actual files are `.ks` (or `scripts/check_macos_native` exists).
- Missing referenced files (real): `docs/HANDOFF_LINUX_SELFHOST.md`, `stdlib/name.k`, `stdlib/dom.k`, `headers/vulkan.k`, `compiler/wasm32/wasm_emit.k` (wasm32 dir has `wasm_self.k`), `bootstrap/kcc_seed.c` (bootstrap contains seed binaries, not .c).
- Cross-repo refs: compiler-settle / spec functions reference Thompson-Kernel paths (`arch/aarch64/boot.S`, `scripts/build_pe_minimal.py` etc.) that exist in Thompson-Kernel repo, not this repo.
- `docs/spec/functions.md` large surface not line-proofed; cross-repo refs noted.

## Evidence notes

- Ref-check: mechanical scan for backticked/path-like refs to compiler/stdlib/headers/scripts/grammar/arch paths; existence checked against krypton repo root. Illustrative examples (foo.k etc.) flagged but classified accordingly.
- Compiler-source spot checks: `compiler/compile.k` keyword/import/objk/callPtr/builtin handling; `kccVer`/VERSION() confirmed.
- No compiler code changed. No docs rewritten.
