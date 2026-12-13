# Windows ARM64 parity matrix

Measured against the macOS-native pipeline. Runtime entries were actually run
in the Windows 11 ARM64 guest; compile-only entries are marked as such.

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
| `objc_getClass` | macOS-only |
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
- 2-arg closure calls leak stack slots (value-correct, pointer drift).

## LSP impact list

- `lsp/kls.k` imports `head:windows`; a Windows ARM64 `kls.exe` is gated by the
  same backend gaps (closures, sockets, exec, exceptions, environ).
- KapsuleUI rename: LSP docs/completions referencing SmackUI need the alias
  transition.
- Entry naming: LSP entry detection should accept `excite`, `main`, and
  `just run`.
- New builtins (`environ`, `buf*` family) belong in completion/builtin tables.
