# Low-Bit Tagging: the permanent integer/pointer representation

Status: **Scheme A implemented in `compiler/windows_arm64/arm64.k`** (proven
in-guest); pending retrofit in the other native backends.
Supersedes: the "smart int" range-tagging convention (`value >= VADDR_BASE`
means pointer, `VADDR_BASE = 0x7F000000`) and the earlier pointer-tagged
Scheme B draft (`value & 1` means pointer).

## Why

Range tagging couples the language to a link address, caps integers at 31
bits (`0x7EFFFFFF`), silently misreads large literals as pointers
(`tests/test_bytes.k` SIGSEGV on `0x80000000`), and costs a 64-bit compare
against a materialized constant on every pointer check. It can never be
made correct for the full integer range.

Low-bit tagging removes the bug class entirely and is cheaper:

| | range tagging | low-bit tagging |
|---|---|---|
| discriminator | `cmp reg, 0x7F000000` (10 bytes) | `tst reg, #1` (4 bytes) |
| int add/sub | direct | direct minus 1 |
| int mul | direct | untag, mul, tag |
| int range | 31 bits | 62 bits + sign |
| address-range assumptions | yes, per platform | none |

## Representation (Scheme A)

One 64-bit word. Bit 0 is the tag:

- **Integer** (bit 0 = 1): tagged value `(v << 1) | 1`. Range
  `-2^62 .. 2^62-1`.
- **Pointer** (bit 0 = 0): the raw, **even** address (no tag bits set).

Every real address is at least 2-byte aligned, so bit 0 of a pointer is
always 0. The discriminator is `tst reg, #1`: Z=1 means pointer, Z=0 means
integer.

```
tagInt(v)   = (v << 1) | 1
untagInt(t) = t >> 1              (arithmetic shift)
isPtr(t)    = (t & 1) == 0
ptr(t)      = t                   (already raw)
```

## Invariants

1. Every value that crosses a function boundary, is stored in memory, or is
   returned to Krypton code is tagged. There is one ABI, no dual mode.
2. Raw untagged values exist only inside the emitted sequence for a single
   operation, or inside a helper whose documented ABI says so.
3. Every value pointer is **even**. This is a layout requirement, not just a
   runtime one:
   - `.rdata` string literals and field-name strings are padded to an even
     span (`spanEven` in the Windows ARM64 backend), because packed literals
     otherwise land on odd RVAs and read as tagged integers.
   - The allocator returns 16-byte-aligned buffers.
   - `argv` strings and arrays come from the allocator.
   - Function pointers (4-byte aligned text) are even.
4. Kernel and C boundaries untag on the way in and tag on the way out:
   syscall numbers and arguments are untagged immediately before `syscall`;
   results (including negative errno) are tagged immediately after.
5. The process entry leaves `argc`/`argv` raw. Value-producing surface
   builtins tag: `argCount` returns a tagged integer; `arg(i)` returns a raw
   (even) string pointer, which is already a valid value.
6. Helper ABI boundaries are explicit: e.g. `kr_atoi`/`sAtoi` returns a raw
   integer (it untags tagged integers and parses numeric strings),
   `kr_str_int`/`sStrInt` takes a tagged integer and returns a raw string
   pointer.

## Operation table (AArch64 shown; x86-64 equivalents)

Let `t = 2a+1`, `u = 2b+1`.

| Op | Sequence | Notes |
|---|---|---|
| add | `sub t, t, #1; add t, t, u` (or `add; sub #1`) | `(2a+1)+(2b+1)-1 = 2(a+b)+1` |
| sub | `sub t, t, u; add t, #1` | `(2a+1)-(2b+1)+1 = 2(a-b)+1` |
| neg | `neg t; add t, #2` | `-(2a+1)+2 = 2(-a)+1` |
| inc / dec | `add #2` / `sub #2` | tag delta is 2 per unit |
| mul | untag both, `mul`, `lsl #1`, `orr #1` (or `mul 2a,2b` then `lsl`) | `(2a)(2b) = 4ab` |
| div, mod | untag both, `sdiv`/`msub`, tag result | check zero and `INT64_MIN / -1` |
| cmp, lt/gt/lte/gte | `cmp t, u` direct | shift is monotonic; signed order preserved |
| eq, neq | `cmp t, u` direct for ints | mixed int/string needs numeric coercion |
| and, or | direct | `(2a+1) & (2b+1) = 2(a&b)+1`; OR likewise odd |
| xor | direct, then `orr #1` | `(2a+1) ^ (2b+1) = 2(a^b)` (even) |
| not | `mvn t; add t, #1` | `~(2a+1)+1 = 2(~a)+1` |
| shl, shr, sar | untag value and count, shift, tag | |
| small const | `tagInt(k)` at codegen | `2k+1` |
| literal | full i62 range accepted | the `0x7EFFFFFF` cap is deleted |
| len/ptr of string | `tst #1` first; pointer used raw | Z=1 selects the pointer path |
| boolean result | internal 0/1 raw, then `lsl #1; orr #1` when it becomes a value | comparisons tag their result |
| `__main__` return | untag at the `RETURN`/`END` site | costs 12 bytes per main return |

## Implementation notes (Windows ARM64)

- Encoders: `e_tst1`, `e_orrImm1`, `e_asrImm1`, `e_lsl1`.
- `e_cset(rd, cc)` takes the raw CSINC condition: `cc=1` yields EQ, `cc=0`
  yields NE. The old `emitEq` passed `0` (NE) and was fixed.
- Helpers rewritten for Scheme A: `emitStrInt`, `emitAtoi`, `emitIsnum`,
  `emitEq`, `emitCmp`, `emitPlus`, `emitConcat`, `emitIsTruthy`,
  `emitFLoad1/2`, `emitFFormat`, `emitKpDisp`.
- `emitCmp`'s string byte loop keeps the difference in a scratch register
  (`x10`) and returns it in `x0`; the original code wrote the difference over
  the string base pointer and faulted on the next `ldrb`.
- The Windows command-line parser now flushes the final token at end of line;
  previously only tokens followed by a space or quote were converted, so
  `arg(argc-1)` was always zero.
- Proven in the Windows 11 ARM64 guest: `tests/t1_arith` … `t20_readfile`
  plus a 19-case diagnostic suite (integer and string EQ/NEQ/LT/GT,
  concatenation lengths, mixed numeric strings, argv/argc).

## Migration order

1. Windows ARM64 backend (landed with M05; proofs above).
2. `compiler/linux_x86/elf.k` (reference backend).
3. `compiler/linux_aarch64/elf.k`.
4. `compiler/freebsd_x86/elf.k`.
5. Remaining native backends.
6. Delete range-tagging helpers and `VADDR_BASE` entirely.

Each backend flips only after the full suite passes on its host. A temporary
`KCC_TAG=lowbit` switch may gate phase 0 in one backend, but no dual mode
ships.

## Test gates

- `tests/test_bytes.k` (the `0x80000000` literal) passes.
- New arithmetic edge suite: i62 max/min, overflow wrap, negative div/mod,
  shift boundaries.
- Pointer-heavy suites: string ops, heap alloc, Objective-K runtime.
- Odd-address regression test: packed literals must never read as integers.
- ABI probe binary per host.
- `scripts/check-krypton-tests.sh` (roadmap M03) must be green at every
  phase.

## Acceptance

- No `VADDR_BASE` references remain in the tree.
- Every integer literal in the i62 range compiles and round-trips.
- All host suites green.
- Benchmarks show no regression, and pointer tests get smaller.
