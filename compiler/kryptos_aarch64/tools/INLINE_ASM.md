# Gate 2 Slice B — bounded inline `asm` (freestanding subset)

Status: **source implementation only** (2.5.0 minimal tier, aarch64 first).
Full build verification is deferred until free disk returns to the 20 GiB
floor; the `kcc`/`elf.k` freestanding emission hook that consumes the words
produced here lands with that build pass.

## Syntax

One or more `asm { ... }` blocks in a Krypton source file:

```
func read_currentel() -> int {
    asm {
        out result = x0
        "mrs {result}, currentel"
    }
}
```

Inside the block:

- `in NAME = REG` — named input binding (register read by the block).
- `out NAME = REG` — named output binding (register written by the block).
- `clobber REG[, REG...]` — clobbered registers (no placeholder).
- `"..."` — one aarch64 instruction in the bounded subset; `{NAME}`
  placeholders resolve to the bound register of an `in`/`out` binding.
- `label:` (inside quotes) — block-local branch label.

Binding rules enforced at compile time:

- Every `{NAME}` must name a declared `in`/`out` binding (clobbers are not
  placeholders).
- Every declared `in`/`out` binding must be referenced by at least one
  instruction.
- `mrs` destination must be an `out` binding; `msr <sysreg>, <reg>` source
  must be an `in` binding.

## Instruction subset (aarch64, minimal tier)

| Form | Encodings covered |
|---|---|
| `mrs Xt, <sysreg>` | `currentel daif spsel sp_el0 elr_el1 spsr_el1 esr_el1 far_el1 vbar_el1 tpidr_el1 mpidr_el1 midr_el1 cntvct_el0` |
| `msr <sysreg>, Xt` | same system-register table |
| `msr <pstate>, #imm` | `daifset daifclr spsel` (imm 0..15) |
| `svc [#imm16]` | `svc #0` default |
| `eret`, `ret`, `wfi`, `wfe`, `yield`, `nop`, `sev`, `sevl` | fixed words |
| `dsb <opt>`, `dmb <opt>`, `isb` | opts: `sy ish ishst ishld nsh nshst nshld osh oshst oshld ld st` |
| `stp Xa, Xb, [Xn, #imm]!` | pre-index, imm multiple of 8 in [-512, 504] |
| `ldp Xa, Xb, [Xn], #imm` | post-index |
| `mov Xd, Xm` / `mov Xd, #imm` | imm 0..65535 |
| `add`/`sub Xd, Xn, #imm` | imm 0..4095 |
| `cmp Xn, Xm` / `cmp Xn, #imm` | imm 0..4095 |
| `b <label>`, `b.<cond> <label>`, `bl <label>` | block-local labels |
| `blr Xn`, `br Xn`, `cbz Xt, <label>`, `cbnz Xt, <label>` | block-local labels |

## Named compile errors (exit code 2, no output artifact)

- `bad register '<tok>'`
- `unknown instruction '<op>'`
- `binding mismatch: <detail>` — unbound placeholder, duplicate binding,
  unused binding, clobber used as placeholder, wrong binding direction
- `binding count mismatch: <detail>` — wrong operand/register count
- `unknown system register '<name>'`

## Tool and fixtures

- `inline_asm_aarch64.py <fixture.k> [--out FILE]` — extracts `asm` blocks,
  validates bindings and instructions, encodes each instruction, prints
  `offset: word` lines, and writes little-endian words to `--out` only on
  success.
- `asm_fixtures/valid_*.k` — CurrentEL read, context-switch save/restore,
  msr + barriers + svc + wfi + eret.
- `asm_fixtures/invalid_*.k` — bad register, unknown instruction, unbound
  binding, binding direction mismatch, binding count mismatch, unused
  binding.
- `test_inline_asm.sh` — host-side acceptance test: pinned encodings, raw
  byte comparison, capstone round-trip disassembly, named diagnostics, and
  "no output binary on compile error". Run with:
  `bash compiler/kryptos_aarch64/tools/test_inline_asm.sh`

## Encoder correction (found while writing Slice B tests)

`asm_link_aarch64.py` (Slice A) had `WFE = 0xD503203F` (`yield`) and
`wfi = 0xD503205F` (`wfe`). Corrected:
`yield = 0xD503203F`, `wfe = 0xD503205F`, `wfi = 0xD503207F`,
`sev = 0xD503209F`. Verified against capstone in `test_inline_asm.sh`.

## Deferred until the disk floor is restored (≥ 20 GiB)

1. Rebuild `kcc`/`elf_host` and wire `asm { ... }` blocks through the
   freestanding `elf.k` emission path (call `inline_asm_aarch64` validation
   from the compiler pipeline, emit the encoded words in `.text`).
2. Compile the valid fixtures end-to-end through `kcc --ir` + `elf_host`,
   disassemble the resulting ELF and confirm the emitted words.
3. Re-run: Thompson-Kernel `make verify` (44/44), `test-kash.sh` (20/20,
   incl. shadow denial), `test-threads.sh` (rc=0).
