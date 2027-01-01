# bytesRaw — Windows ARM64 backend implementation spec (Compiler lane item 5)

## Defect (observed)
- Failing command (PE emit, Windows arm64 backend):
  - `./compiler/macos_arm64/kcc-arm64 --ir tests/test_sha256.k > /tmp/winarm_gate_prep/test_sha256.kir` (IR emits OK, 25939 B)
  - `/tmp/winarm_gate_prep/arm64_host /tmp/winarm_gate_prep/test_sha256.kir /tmp/winarm_gate_prep/test_sha256.exe`
  - Output: `windows_arm64: CALL to unknown function (M1): bytesRaw` (no PE emitted)
- Same failure for `tests/test_crypto_suite.k` (IR 61733 B) -> `windows_arm64: CALL to unknown function (M1): bytesRaw`.
- Parity: macOS macho_host does not reach bytesRaw on these tests; it fails earlier with `macho_arm64_self: 'bitAnd' expects 2 argument(s), got 3 in 'Ch'` (separate defect). Linux aarch64/elf backend has no `bytesRaw` builtin string either (rg shows no matches in compiler/).

## What bytesRaw is (source of truth)
- Defined in `stdlib/bytes.k:29-31`:
  ```krypton
  // Raw data pointer (skip the 32-byte Bytes header to the data buffer).
  func bytesRaw(b)      { emit ptrAdd(b, 32) }
  ```
- Semantics: return pointer to the bytes payload = argument + 32 (skip Bytes header). Pure pointer arithmetic, no allocation, no side effects.
- Used by stdlib/bytes.k (getByte/setByte/copy/slice/fill/word accessors) and stdlib/process_win.k. The sha256/crypto tests reach it via bytes/sha256 stdlib code.

## Why IR is missing FUNC bytesRaw
- `tests/test_sha256.k` imports `k:sha256`; `stdlib/sha256.k` imports `k:bitwise` but NOT `k:bytes` (and does not define bytesRaw). sha256.k calls bytesRaw (lines 234-237, 415) so the frontend emits CALL bytesRaw but no FUNC bytesRaw body in IR (confirmed: `grep "^FUNC bytesRaw" test_sha256.kir` => none; CALLs present at 1653,1659,1667,1675,2390).
- This is an IR completeness/import issue (frontend/module graph) surfaced by the windows arm64 M1 unknown-function check. macOS emitter would also fail on it if it reached the call.

## macOS backend implementation of the same surface
- No `bytesRaw` builtin in `compiler/macos_arm64/macho_arm64_self.k` (rg: no matches). No `bytesRaw` builtin in `compiler/linux_aarch64/elf.k`.
- Therefore bytesRaw is NOT a backend builtin on macOS/Linux; it is expected to be a normal IR function (from stdlib/bytes.k). The correct fix is to ensure FUNC bytesRaw is emitted into IR (frontend/import resolution) OR to provide a builtin lowering. Because other backends don't have a builtin, the frontend/import fix is the parity-correct fix.

## Recommended implementation (parity-correct)
1. **Frontend/import (preferred, matches mac/linux):** ensure `stdlib/sha256.k` (and any module calling bytesRaw) imports `k:bytes` or that bytesRaw is emitted when referenced. Minimal source fix: add `import "k:bytes"` to `stdlib/sha256.k` (it uses bytesRaw/bytesGet/bufGetByte on bytesRaw). Verify emitted IR then contains `FUNC bytesRaw`.
2. **Backend builtin (only if frontend fix not chosen):** add a Windows arm64 lowering equivalent to `ptrAdd(b, 32)`:
   - sizing: add `if startsWith(bop, "bytesRaw ") { emit "24" }` (load arg, add 32, push) in the size pass (near other builtin sizings around line ~850 in compiler/windows_arm64/arm64.k).
   - emit: add `if startsWith(b, "bytesRaw ") { ... }` in the emit pass (near line ~3630) emitting: pop arg into x0, `ADD x0, x0, #32`, push x0 (tag-preserving as ptrAdd does; follow existing ptrAdd lowering pattern).
   - BUT confirm ptrAdd semantics/tagging in this backend before copying (bytes are tagged pointers in the GC model; ptrAdd may be identity/tag-sensitive). Prefer fixing the IR/import so all backends behave the same.

## Exact insertion points (if backend builtin chosen)
- `compiler/windows_arm64/arm64.k` size pass: around line 852 next to `range`/`bufGetQword` builtins: `if startsWith(bop, "bytesRaw ") { emit "24" }` (verify instruction count matches ptrAdd lowering).
- `compiler/windows_arm64/arm64.k` emit pass: around line 3631 next to `range`/`bufGetQword`: handle `bytesRaw ` by lowering to arg + 32 (mirror ptrAdd).
- Reference ptrAdd lowering in same file for exact instruction sequence.

## Verification
- Re-emit IR for test_sha256/test_crypto_suite; confirm `FUNC bytesRaw` present OR backend builtin resolves call.
- `arm64_host <test>.kir <test>.exe` must succeed (no "unknown function (M1): bytesRaw").
- Cross-check macOS/linux backends: no regression (no new builtin added there; IR fix is shared).
