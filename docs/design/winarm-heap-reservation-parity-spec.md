# Windows ARM64 heap-reservation parity — defect spec/fix (Compiler lane item 5)

## Defect
PE `.data` virtual reservation is 256MB on Windows ARM64 but 1.75GB on macOS arm64.
Platform difference = defect (parity mandate).

## Source evidence (exact)
- Windows emitter: `compiler/windows_arm64/arm64.k:2729`
  - `let DATA_VSIZE = 268435456`
  - used as PE `.data` section virtual size and sizeOfImage input: passed to `emitPE1(...)` as `dataVsize` (arm64.k:4001-4002), stored as section vsize (`w32le(dataVsize)` at ~2652) and `sizeImage = dataVa + roundUpN(dataVsize, 4096)` (arm64.k:2619).
- macOS emitter: `compiler/macos_arm64/macho_arm64_self.k:560`
  - `func DATA_VMSIZE()        { emit 0x70000000 }  // 1.75 GB virtual heap...`
- README contract: `compiler/windows_arm64/README.md` states "Heap reservation: comparably large VA arena (Mach-O reserves 1.75 GB in zero-fill `__DATA`; ELF uses BSS). On Windows ARM64 use a VirtualAlloc reservation with commit-on-bump..."
- Runtime evidence (raw PE dump, 2026-12-31): `test_import.exe` and `test_kapsuleui_crystal.exe` both show `SEC[4] .data vsize=0x10000000 ... rawsz=0x200` (256MB). macOS crystal Mach-O shows `__DATA vmsize 0x00000000700000000` (1.75GB).

## Correct value
`0x70000000` (1,879,048,192 bytes, 1.75 GB) to match macOS `DATA_VMSIZE()` and README.

## What breaks at wrong value
256MB is smaller than the macOS 1.75GB arena: heap-heavy/long-running programs hit bump/arena exhaustion earlier on Windows than on macOS (deterministic OOM / allocation failure divergence). Same Krypton program = different memory ceiling by platform.

## Fix (one-line, applied)
`compiler/windows_arm64/arm64.k:2729`:
```diff
-    let DATA_VSIZE = 268435456
+    let DATA_VSIZE = 1879048192  // 0x70000000, 1.75 GB — parity with macho_arm64_self.k DATA_VMSIZE()
```

## Verification route (no guest)
1. Build emitter host from modified source (IR emit OK: `compiler/macos_arm64/kcc-arm64 --ir compiler/windows_arm64/arm64.k` -> 381011 B IR).
2. `arm64_host_heapfix <test>.kir <test>.exe` then raw-dump `.data` vsize; expect `vsize=0x70000000` (was `0x10000000`).
3. Guest runtime not required for the field check.

## Verification blocker (this pass)
Emitter rebuild from IR blocked by local macho_host segfault on this large IR (both original and modified): `./compiler/macos_arm64/macho_host --ir /tmp/winarm_gate_prep/arm64_orig.kir /tmp/winarm_gate_prep/arm64_host_orig` exit 139 (no output). `bootstrap/macho_host_macos_aarch64` same behavior. `kcc-native` build path returned `kcc: native codegen failed` (no detail). IR emission itself succeeds (rc=0). The source fix is correct by inspection/tracing; PE-field verification completes when emitter rebuild route is available (or driver re-run lands).
