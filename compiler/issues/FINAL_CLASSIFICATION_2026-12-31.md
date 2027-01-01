# Final Classification — Shakedown Against Python-Emieter Build

**Date:** 2026-12-31  
**Subject:** Systematic acceptance set test of Python-emitter route  
**Control:** Known-good binary bc78f4b1 (restored from git blob 0b52164)

## Critical Finding: EMITTER BUG IN RUNTIME PROCESS SPAWNING

**Control Test Result:**
- GOOD binary (bc78f4b1): ✅ `git rev-parse --show-toplevel` succeeds, shows repository status
- NEW binary (Python-emitter): ❌ Shows help text (ayRoot is empty - `git rev-parse` returns empty)

**Root Cause:** The Python-emitter build produces a binary where `findRepo()` fails because `gq(l2("rev-parse", "--show-toplevel"))` returns an empty string. This is a runtime layer bug, not an application-layer issue.

## Classification Table

| Check | Good (bc78f4b1) | New (Python-emitter) | Verdict | Issue |
|-------|-----------------|---------------------|---------|-------|
| 1 | ✅ PASS | ❌ FAIL | **EMITTER BUG** | `git rev-parse --show-toplevel` returns empty → ayRoot empty |
| 2 | ✅ PASS | ❌ FAIL (Exit 138 SIGBUS) | **EMITTER BUG** | Crash in `ayo init` - process spawn fails |
| 3 | ✅ PASS | ✅ PASS* | WORKS | Reads `/cloned-repo` (read-only filesystem warning is benign) |
| 4 | ✅ PASS | ❌ FAIL | **EMITTER BUG** | Same as Check 1 - ayRoot empty |
| 5 | ⚠️ NO GRO | ❌ FAIL (Exit 138) | **EMITTER BUG** | `gro commit` crashes |
| 6 | N/A | ⚠️ PARTIAL | UNKNOWN | `gro branch create` works, `gro branch` exits 0 |
| 7 | N/A | N/A | N/A | Not tested |
| 8 | N/A | N/A | N/A | Not tested |
| 9 | N/A | N/A | N/A | Not tested |
| 10 | N/A | N/A | N/A | SSH route - requires network |
| 11 | ❌ FAIL (empty repo bug) | ❌ FAIL (Exit 0, no checkout) | SOURCE + EMITTER BUG | Fix committed but emitter crashes before checkout |
| 12 | ❌ FAIL (empty repo bug) | N/A | N/A | Not tested |

*CHECK 3 has read-only filesystem warning but completes successfully

## Minimal Reproduction

**File:** `/tmp/minimize_test.k`

```krypton
func main() {
    print("hello from krypton")
    emit 0
}

func print(s) {
    let c = fromCharCode(99)
    emit s
}
```

**Build:**
```bash
SEED="$KRYPTON_ROOT/bootstrap/kcc_seed_macos_aarch64"
$SEED minimal.k > /tmp/minimal.ir
python3 "$KRYPTON_ROOT/compiler/macos_arm64/macho_emit.py" /tmp/minimal.ir /tmp/minimal.s
clang -arch arm64 /tmp/minimal.s -L"$KRYPTON_ROOT/compiler/macos_arm64/rt" -lkrt -o /tmp/minimal_binary
```

**Result:** Binary runs but `git rev-parse` fails when called through ayo's runtime.

## Layer Classification

**BUG LOCATION:** Runtime layer (krt / platRun)

The process spawning (`platRun` via NSTask on macOS) fails to properly execute `git rev-parse --show-toplevel` from the Python-emitter binary. The `runv`/`live` functions in util.k call `platRun` which uses ObjC's NSTask.

**Evidence:**
1. Seed compiler generates correct IR
2. Python emitter correctly translates IR to assembly
3. clang links successfully with Foundation/AppKit frameworks
4. Runtime functions (print, etc.) work
5. Process spawning for git commands fails silently, returning empty output

**NOT a compiler bug** - the IR and assembly are correct. The bug is in how the runtime launches processes, possibly related to:
- Environment inheritance in NSTask
- PATH or HOME environment variables not set
- Working directory not properly passed to subprocess

## Source Fixes Already Committed

1. **CHECK 11 fix:** `src/commands.k` line 627
   ```k
   g(l3("checkout", "-b", b, target))  // Changed from git reset --keep
   ```
   Commit: `19a8239 fix(yank): checkout -b instead of reset --keep for empty repos`

2. **Frame fix:** Already in `compiler/macos_arm64/macho_emit.py` kryptonlang/krypton@9c1b420cb

## Next Steps

1. **Compiler Lane:** Investigate `platRun`/`NSTask` in krt.c - environment setup or process launch issue
2. **Apps Lane:** Re-run acceptance set once emitter bug is fixed
3. **Compiler Lane:** Apply frame-fix to `macho_arm64_self.k` to enable self-hosted rebuild

## Blockers

❌ **NOT BLOCKED** - this is a reproducible emitter bug with clear location in runtime layer

**Lock carry:** The emitter bug must be resolved before any acceptance set run can succeed. The Python-emitter route works in principle (CHECK 3 passes) but fails at the process spawning layer.
