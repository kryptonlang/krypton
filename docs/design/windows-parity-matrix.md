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
- Windows parity gate (host PE build, 2026-12-23, `arm64_host`): **103 of 103
  applicable built clean** (0 failed; 0 sizing/drift warnings; all 103 PE
  headers verified ARM64 `0xaa64`).
- Guest runtime verification of the 103 applicable PEs: **pending / unverified**
  (the guest VM was not used in the 2026-12-23 packets). Guest runner:
  `scripts/windows_arm64_gate.ps1` (same exclusion list, asserts 103 applicable
  PEs are present, prints `excluded-by-design` and `GATE: PASS/FAIL`).

| Area | Status | Evidence | Blocker |
|---|---|---|---|
| Compiler (backend `arm64.k`) | **works, self-hosting** | `arm64_self.exe` (backend compiled by itself) runs on Windows ARM64 and emits a PE that runs `t1_arith` (exit 42) | - |
| Compiler (frontend + driver on Windows) | **missing** | - | M4 driver wiring; `kcc` on Windows still uses the x86 backend |
| Corpus (`tests/*.k`) | **partial: 116/150** | full sweep (re-run after frontend param/capture fixes) | 21 backend IR gaps, 13 frontend platform gaps (below) |
| libobjk runtime | **works** | `tests/test_libobjk_windows_arm64.k`: `[PASS] Windows ARM64 libobjk runtime` | - |
| kryptonfoundation.dll | **works** | `kf_loader.exe` loads the DLL, calls the exported ObjK self-test, prints `PASS kryptonfoundation`, exit 0 | - |
| Objective-K (Windows facade `objkwin`) | **partial** | compiles | ObjC interop (`objc_getClass`) and platform bindings; `environ` now supported |
| SmackUI -> KapsuleUI (core) | **works at runtime** | `tests/test_kapsuleui_smoke.k` all `[PASS]` (geometry, view tree, software surface) | **0 public refs** (header renames eliminated all residual `SmackUI` names; grep confirmed 0 across .k/.krh) | - |
| KapsuleUI Vulkan bridge | **missing** | - | `vkEnumerateInstanceVersion` call unsupported; no Vulkan import table on Windows ARM64 |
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
| `vkEnumerateInstanceVersion` | KapsuleUI Vulkan bridge |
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
| Windows ARM64 | **host PE build gate 103/103 applicable clean (2026-12-23; `tests/test_*.k` = 105, 2 excluded-by-design: `test_objc_smoke`, `test_objk_full` — macOS-only Objective-C runtime/CoreFoundation; Apple-runtime interop is macOS-only per README M5); guest runtime re-verification pending** (prior guest run 2026-12-18, corpus 98: 82+1 stdin = 83 guest-run, 82 rc=0 green + readline green via pipe; settings round-trip green). 2026-12-23 host-gate closure: rc=99 frontend fixed (a5b2f8590) and backend gaps closed (d19ef323e, f443399ed, 7ac40dac4); 103/103 applicable built clean with 0 sizing/drift warnings | pass (proved: libobjk runtime `[PASS]` in guest; `test_objc_smoke`/`test_objk_full` excluded-by-design from Windows gate — macOS ObjC/CoreFoundation runtime; Windows ObjK evidence = objkwin + `test_libobjk_windows_arm64`) | missing (measured 2026-12-17: all 4 socam modules FE-red rc=99 silent; no Win32 sibling; bridge gate requires Darwin arm64; no ARM64 driver) | pass (proved 2026-12-14: core smoke 13/13 `[PASS]` in guest incl. Kryptic Ice accents; Vulkan bridge probe live - loader 1.3.301 resolved via loadLibrary/getProcAddress/callDll1, rc=0; full GPU instance/device/swapchain path beyond the probe unverified) |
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
