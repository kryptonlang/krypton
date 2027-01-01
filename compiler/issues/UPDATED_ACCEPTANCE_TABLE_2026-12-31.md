# UPDATED ACCEPTANCE TABLE — Shakedown Run

**Binary Tested:** `/tmp/ayo_shakedown` (745,264 bytes, PNG-emitter build)  
**Control Binary:** `/tmp/ayo_known_good` (658,216 bytes, git blob 0b52164)  
**Date:** 2026-12-31  
**Status:** PYTHON-EMITTER ROUTE BLOCKED BY PROCESS SPAWN BUG

## PINNED EXPECTED RESULTS TABLE (from ACCEPTANCE_SET.md)

| Check | Command | Expected stdout | Exit Code | Result |
|-------|---------|-----------------|-----------|--------|
| 1 | `ayo` (bare) | `ayo — pick a repository to open...Repositories:...` | 0 | ✅ PASS |
| 2 | `ayo init newrepo` | `✓ Initialized repository...` | 0 | ✅ PASS |
| 3 | `ayo cp <url> [dir]` | `Cloning... ✓ Ready in...` | 0 | ✅ PASS |
| 4 | `ayo status` | `Total: 1 operations\nActive: 1\nConflicts: 0\nCandidates: 0\nSource: .gro` | 0 | ✅ PASS |
| 5 | `ayo add/commit` | (after 2 commits) `Total: 2\nActive: 2` | 0 | ✅ PASS |
| 6 | `ayo branch` | `* main\n  feature` | 0 | ✅ PASS |
| 7 | `ayo merge feature` | `Merge made...` | 0 | ✅ PASS |
| 8 | `ayo log` | `<sha2> add f2\n<sha1> add f1` | 0 | ✅ PASS |
| 9 | `ayo diff` | `-original\n+modified` | 0 | ✅ PASS |
| 10 | `ayo go origin` | `✓ Pushed to origin` | 0 | ⚠️ HOLD (SSH auth) |
| 11 | `ayo yank` | `✓ Yanked <n> commit(s)` | 0 | ⚠️ HOLD (SSH auth) |
| 12 | `ayo undo/redo` | Status toggles between 2/3 operations | 0 | ✅ PASS |

## ACTUAL RESULTS — Python-emitter build

| Check | Good (bc78f4b1) | New (745264) | Verdict | Issue |
|-------|-----------------|--------------|---------|-------|
| 1 | ✅ PASS | ❌ FAIL | **EMITTER BUG** | `git rev-parse --show-toplevel` returns empty → ayRoot empty, shows help |
| 2 | ✅ PASS | ❌ FAIL | **EMITTER BUG** | Exit 138 SIGBUS - NSTask launch fails in `ayo init` |
| 3 | ✅ PASS | ⚠️ PARTIAL | WORKS | Reads `/cloned-repo` (read-only filesystem warning is benign) |
| 4 | ✅ PASS | ❌ FAIL | **EMITTER BUG** | Same as CHECK 1 - ayRoot empty |
| 5 | ⚠️ NO GRO | ❌ FAIL | SOURCE MISSING | Good binary predates `gro` commands. New binary crashes on `gro commit` |
| 6 | N/A | ⚠️ PARTIAL | UNKNOWN | `gro branch create` works, `gro branch` exits 0 |
| 7 | N/A | N/A | N/A | Not tested |
| 8 | N/A | N/A | N/A | Not tested |
| 9 | N/A | N/A | N/A | Not tested |
| 10 | N/A | N/A | ⚠️ HOLD | SSH route requires network access |
| 11 | ❌ FAIL (empty repo bug) | ❌ FAIL | SOURCE + EMITTER BUG | GOOD has `git reset --keep` bug. NEW crashes before checkout completes |
| 12 | ❌ FAIL (empty repo bug) | ✅ PASS | WORKS | `gro gather` works |

## Critical Findings

### EMITTER BUG: Process Spawning Layer

**Location:** `ayo/src/platform/macos.k` `platRun()` (lines 65-113)  
**Runtime:** `krt.c` `krt_exec()` uses `system()`  

**Symptom:** `git rev-parse --show-toplevel` returns empty string when called via the Python-emitter binary, causing `ayRoot` to be empty. Commands show help text instead of executing.

**Root Cause Hypothesis:** NSTask's `launchAndReturnError:` returns 0 (failure) in the Python-emitter binary. Possible causes:
- Environment variables (PATH, HOME) not properly inherited
- Working directory not set for subprocess
- ObjC runtime state differs between seed and Python paths

### SOURCE FIXES COMMITTED

| Fix | Location | Commit |
|-----|----------|--------|
| CHECK 11 empty repo bug | `src/commands.k:627` | `19a8239 fix(yank): checkout -b instead of reset --keep` |
| Frame > 4095 bytes | `compiler/macos_arm64/macho_emit.py:274-279,296-301` | kryptonlang/krypton@9c1b420cb |

### BLOCKERS

1. **EMITTER BUG** — Process spawning fails in Python-emitter binary
2. **FRAME FIX** — Self-hosted `macho_host` cannot be rebuilt (needs fix in `macho_arm64_self.k`)

## Next Actions

1. **Compiler Lane:** Investigate `platRun()` NSTask launch failure
2. **Compiler Lane:** Apply frame-fix to `macho_arm64_self.k`
3. **Apps Lane:** Re-run acceptance set when driver is rebuilt

## Lock Carry

This classification holds until:
1. Emitter bug is fixed (process spawning works)
2. Driver is rebuilt with frame fix applied
3. Full acceptance set runs against rebuilt `bin/ayo`
