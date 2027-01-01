# bitAnd arity defect (macOS macho_host) — Compiler lane item 5

## Observed failure (macOS)
- Command: `./compiler/macos_arm64/macho_host --ir /tmp/winarm_gate_prep/test_sha256.macho.kir /tmp/winarm_gate_prep/test_sha256.macho`
- Output: `macho_arm64_self: 'bitAnd' expects 2 argument(s), got 3 in 'Ch'`
- Same for test_crypto_suite and minimal repro (`/tmp/winarm_gate_prep/repro_bitand_arity.k` importing stdlib/sha256.k and calling Ch).

## Source evidence (IR)
- `FUNC bitAnd 2` declared (IR line 4 in test_sha256.macho.kir).
- `Ch` (sha256.k) calls `bitwise.bitAnd(e, f)` (2 source args). Frontend emits module-qualified call as:
  - `LOAD bitwise; LOAD e; LOAD f; CALL bitAnd 3` (IR lines ~915/927/944/950/956 show `CALL bitAnd 3`).
- Mismatch: 3-arg call (module + 2 args) to 2-param function. macho_host rejects (correct arity check).

## Which side is wrong
- Frontend/module-call lowering emits module object as extra arg for module-qualified calls to stdlib functions whose FUNC arity excludes receiver (`FUNC bitAnd 2` vs 3-arg call). The emitter's arity check is correct.
- Windows arm64 backend did not reach this on the same IR (failed earlier on missing `bytesRaw`: `CALL to unknown function (M1): bytesRaw`) — separate defect.

## Fix direction (spec)
- In frontend module-call lowering: for a qualified call `mod.fn(a,b)` where `fn` is a plain function (not a method requiring receiver), emit `CALL fn 2` (drop module receiver) OR emit FUNC with receiver param; must be consistent with how bitwise functions are declared/imported.
- Alternatively normalize at IR emission so qualified stdlib function calls do not prepend module object when target FUNC arity is N.
- Verify: repro IR should contain `CALL bitAnd 2` (or FUNC arity 3 consistently); macho_host emits Mach-O; winarm emitter also accepts.

## Verification status
- Repro + IR evidence filed; no source fix applied in this pass (frontend compile.k is shared/dirty; change needs careful cross-backend verification).
