# Windows ARM64 backend — `compiler/windows_arm64/`

Native Windows ARM64 (PE/COFF, Machine `0xAA64`) codegen for Krypton,
parallel to `compiler/windows_x86/x64.k` (x86_64) and
`compiler/linux_aarch64/elf.k` (AArch64 ELF).

## Naming

- Core runtime: **Krypton Foundation** (short **KFoundation**, namespace
  style `Krypton.Foundation`): `kryptonfoundation.dll` on Windows,
  `libkryptonfoundation` on macOS/Linux.
- Shell: **KASH** (Krypton Atomic Shell), a sealed, install-first kapsule at
  `/kapsules/kash` (shebang `#!/kapsules/kash`); the `kst` runner is at
  `/kapsules/kst` (shebang `#!/kapsules/kst`).
- Entry naming: `excite` is the primary entry function; `main` is a
  permanent alias and `just run` is grandfathered.
- Windows elements use Windows-native file names and conventions while
  keeping the same Krypton product names and APIs as macOS/Linux.

## Architecture (chosen)

Fork-and-retarget, following the proven cross-emitter pattern of
`linux_aarch64/elf.k` ("built by the host seed, runs on the build host,
emits target binaries"):

- **PE container**: ported from `windows_x86/x64.k` (headers, sections,
  import/export directories, `krypton_rt.dll` wiring) with Machine=ARM64.
- **A64 codegen**: ported from `linux_aarch64/elf.k` (instruction
  encoders, x19 locals base / x20 operand stack frame model, BL helpers),
  retargeted from Linux ELF to Windows ARM64 ABI + PE imports
  (BL-to-thunk stubs, ADRP/ADD PC-relative data access, DIR64 relocs for
  absolute pointers in data).

## Memory management + GC parity (required, matches Linux/macOS)

Windows ARM64 must implement the **same** allocator/GC semantics as
`linux_aarch64/elf.k` and `macos_arm64/macho_arm64_self.k` (stage 6) —
not a Windows-specific scheme. Backend-internal slot offsets may differ;
observable semantics must not:

- **Block layout:** 16-byte header `[next:8][size_flags:8]`, payload at
  `hdr+16`; `size_flags` = 8-aligned size with mark in bit 63. User sizes
  round up to 8 bytes (payloads stay 16-byte aligned).
- **Allocation:** bump arena + singly-linked alloc list (`gcAllocsHead`
  via header `next`). `__rt_alloc` first tries the freelist (first-fit,
  `size_flags >= request`, no splitting), else bumps.
- **Collection:** conservative mark–sweep, triggered from the allocator
  when `allocs_since >= collect_threshold` (`gcSetThreshold` sets it;
  `0` = disabled; counter resets on collect; `gcLiveCount` = live total
  after sweep). Roots: stack `[sp, stack_base)`, globals region, shadow
  stack (`gcShadowPush/Pop/Count`), and the operand-stack region.
  Sweep: unmarked blocks go to the freelist, marked blocks have the mark
  bit cleared. **Never moved** — no compaction; pointers cached in
  registers/locals stay valid.
- **Stack safety:** alloc call sites must spill/save every live register
  around `rt_alloc` (ELF `kr_alloc` wrapper pattern: save x1–x30 except
  result/bump; Mach-O trampolines save x4/x29/x30 with a restricted
  clobber set) so no live pointer exists only in a register during
  collection. One bump-caching scheme only (ELF-style register bump
  preferred; if Mach-O-style cached bump is used, flush/reload around
  every foreign call is mandatory).
- **Raw allocator separate:** `rawAlloc`/`rawRealloc` use their own bump
  cursor + freelist and are never GC-scanned, moved, or collected.
- **Heap reservation:** comparably large VA arena (Mach-O reserves
  1.75 GB in zero-fill `__DATA`; ELF uses BSS). On Windows ARM64 use a
  `VirtualAlloc` reservation with commit-on-bump (or an equivalent
  large `.data` reservation) — exhaustion must trap/fail loudly
  (Mach-O `brk #99` on soft limit), never wrap.
- **Public surface unchanged:** `gcSetThreshold`, `gcLiveCount`,
  `gcShadowPush/Pop/Count`, `rawAlloc`, `rawRealloc` keep frontend
  names and semantics on Windows ARM64.

## Milestones

- [x] **M0 — PE skeleton:** `arm64.k` cross-emitter built by the macOS
  seed emits a valid PE32+ ARM64 console image whose entry calls
  `ExitProcess(42)` through a kernel32 import thunk (`adrp/ldr/br`).
  **Execution proven** on Windows 11 ARM64 (Parallels guest): process
  exits 42. Loader requirements learned the hard way (all in `arm64.k`):
  - `SizeOfCode >= SizeOfHeaders`, else exception-table init fails
    with `STATUS_INVALID_IMAGE_FORMAT` (0xC000007B).
  - LoadConfig directory required; its `Size` field must equal the
    directory size (`LdrpGetLoadConfig`-style equality check).
  - Security-cookie placeholder on disk MUST equal the MSVC default
    `0x00002B992DDFA232` — the cookie initializer compares against it
    and fails process init (0xC000007B) otherwise. Cookie lives in a
    writable section; loader randomizes it in place.
  - Absolute VAs stored in LoadConfig (cookie, GuardCF check/dispatch)
    need DIR64 relocations (loader rebases under DYNAMIC_BASE).
  - `NX_COMPAT` + `DYNAMIC_BASE` + relocation directory required;
    ARM64 `.pdata` records are 8 bytes `{Begin, UnwindInfo}`.
  - Import ILT/IAT arrays must be null-terminated — the loader walks
    thunks until a zero entry; unterminated arrays read descriptor
    bytes as thunks and fault during resolution.
  - Nonzero PE checksum required by the ARM64 loader.
- [x] **M1 — IR lowering subset:** integers, locals/globals, functions,
  strings, calls to runtime imports (kernel32) — hello-world via the
  real IR pipeline (`arm64_host in.kir out.exe`), proven in-guest
  (`tests/t1_arith` … `t6_print`: exit codes 42/42/10/42/41, print
  outputs `hello windows arm64`). Frame model identical to `elf.k`
  (x19 locals, x20 op-stack, GB globals at `GB+216`); absolute
  addresses become ADRP+ADD. Unsupported ops fail loudly at sizing.
- [ ] **M2 — IR lowering parity** with `elf.k` (boxed f64, structs,
  arrays/slices, buffers, closures, exceptions, sockets/PTYs as needed).
  *Progress:* GC allocator blob + `kr_alloc` wrapper, `kr_str_int`,
  `kr_atoi`, `kr_isnum`, `kr_plus`, `kr_eq`, `kr_cmp`, `kr_concat`,
  `kr_isTruthy`, numeric coerce for SUB/MUL/DIV/MOD/bitwise, and
  `bufNew`/`bufSetQwordAt`/`bufGetQwordAt` are ported and proven
  (`tests/t7_alloc`, `t8_plus`, `t9_eq`, `t10_cmp`). Stub initializes
  GB heap slots and fills the GC blob's `gc_base_slot` at runtime
  (ASLR); `.text` is writable in IR mode for that one store. Remaining:
  boxed f64 + float BUILTINs, SETFIELD/GETFIELD/INDEX, TRY/THROW,
  string BUILTINs (len/trim/substr/...), shadow-stack BUILTINs.
  *Scheme A low-bit tagging* (`docs/design/low-bit-tagging.md`) is
  implemented in this backend: int = `(v<<1)|1`, pointer = raw even
  address, discriminator `tst #1`. `.rdata` literals are padded to even
  spans (`spanEven`). Full acceptance suite `t1`–`t20` passes in-guest
  (exit codes 42/42/10/42/41/42/42/7/1/1/2/42/15/42/42/42/5/0/42/42 with
  correct prints), plus a 19-case diagnostic suite for EQ/NEQ/LT/GT,
  string compare, concat length, and mixed numeric strings. The
  Windows command-line parser flushes the final argv token (single-arg
  `arg(0)` used to be NULL and crash).
  *ObjK:* the headless libobjk runtime runs on Windows ARM64
  (`tests/test_libobjk_windows_arm64.k`: 256 MB heap arena, 1 MB ObjK
  arena, class registration, instance liveness). Supporting builtins
  `bufSetByte`/`bufGetByte`/`callPtr` are implemented; the GC blob no
  longer contains the Linux `brk` syscall (heap exhaustion traps).
  *DLL + exports:* `EXPORT` directives emit a PE export directory;
  `.dll` output selects DLL mode (IMAGE_FILE_DLL, DllMain at the end of
  `.text`, ABI wrappers per export that switch to this image's runtime
  state and return the value in x0). `LoadLibraryA`/`GetProcAddress`
  imports and `loadLibrary`/`getProcAddress`/`callDll0` builtins let a
  Krypton loader exercise it: `tests/dll/kf_loader.k` loads
  `kryptonfoundation.dll`, calls the exported ObjK self-test, and prints
  `PASS kryptonfoundation` in-guest.
- [ ] **M3 — `krypton_rt.dll` ARM64:** export directory; bootstrap-mode
  raw runtime block ported from `x64.k` to AArch64, then the
  Krypton-written runtime (`runtime/krypton_rt.k`).
- [ ] **M4 — driver wiring + self-hosting:** `kcc --target windows-arm64`
  selects this emitter; build ARM64 seed/driver/`kr.exe`
  (`tools/kr/run.k`) and run the Windows test suite natively in-guest.
- [ ] **M5 — Objective-K on Windows ARM:** frontend feature is
  target-agnostic; libobjk runtime is portable Krypton. Apple-runtime
  interop (`k:objc`, AppKit) stays macOS-only; headless ObjK first.

## Usage (M0)

    # on macOS or Linux build host:
    kcc compiler/windows_arm64/arm64.k -o arm64_host
    ./arm64_host hello.kir hello_arm64.exe   # arg0=IR (ignored at M0), arg1=out
    # or: ./arm64_host hello_arm64.exe
