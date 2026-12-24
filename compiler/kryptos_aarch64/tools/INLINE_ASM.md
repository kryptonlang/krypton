# Gate 2 Slice B — bounded inline `asm` (freestanding subset)

Status: **rebuilt + end-to-end verified 2026-12-24** (2.5.0 minimal tier,
aarch64 first; disk floor restored at 69 GiB). `build-kryptos.sh` rc=0;
`build_inline_asm_e2e.sh` 9/9 PASS (valid_currentel / valid_context_switch /
valid_msr_barrier: ELF header + exact ASM words + capstone disassembly);
`test_inline_asm.sh` 40/0 PASS.
elf.k converts each 8-hex IR token to its internal `"xHH"` x4 byte encoding
(12 chars/word, uppercase; `writeBytes` decodes only `xHH` triples) — fixed
during the rebuild pass.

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

## elf.k freestanding wiring (Slice B follow-through, source-only)

`inline_asm_aarch64.py <fixture.k> --kir <out.kir>` lowers validated blocks to
the `FREESTANDING` IR consumed by `compiler/kryptos_aarch64/elf.k`:

```
FREESTANDING
FUNC read_currentel 0
ASM 404238d5
END
```

- `ASM` tokens are the little-endian byte order of each 32-bit aarch64 word
  (8 hex chars; `d5384240` encodes as `404238d5`).
- `elf.k` sees `FREESTANDING` at IR line 0 and calls `emitFreestanding(ir, out)`:
  synthetic `_start` at HDR=120 (`bl firstFunc; movz x8,#93; svc #0; nop`,
  START=16) + each function's `(5+argc)`-instruction prologue, verbatim `ASM`
  words, `RETURN`/`END` epilogue (20/24 bytes), optional `CALL` (`bl`).
  No runtime, no GC, no helper slots, no data; unsupported opcodes fail closed
  with `elf: error: freestanding: unsupported IR opcode '<op>'`.
- `elf.k` rejects `ASM` lines on the normal runtime path:
  `elf: error: ASM opcode requires FREESTANDING mode (inline asm is freestanding-only)`.
- Malformed words fail closed:
  `elf: error: bad ASM word '<w>' (expected 8 hex chars)`.
- Committed IR fixtures: `asm_fixtures/valid_currentel.kir`,
  `valid_context_switch.kir`, `valid_msr_barrier.kir`.

## Deferred until the disk floor is restored (≥ 20 GiB)

1. Rebuild `elf_host_kryptos_macos` from the edited `elf.k`
   (`bash compiler/kryptos_aarch64/build-kryptos.sh`; the Linux compiler stays
   untouched).
2. Run `bash compiler/kryptos_aarch64/tools/build_inline_asm_e2e.sh` — it
   refuses to run against a stale `elf_host` (prints `DEFERRED: ...`, exit 2)
   and then validates: `--kir` matches committed `.kir`, `elf_host` compiles
   each `FREESTANDING` fixture, ELF header checks (`ET_EXEC`, `EM_AARCH64`,
   entry `0x7F000078`), exact ASM words at the freestanding offset
   `120 + 16 + (5+argc)*4`, payload size, and capstone round-trip disassembly.
3. Wire the kcc frontend (`compiler/compile.k`) to parse `asm { ... }` and call
   the `inline_asm_aarch64` validation/lowering (requires kcc rebuild).
4. Re-run: `test_inline_asm.sh` (host, 33+ checks), Thompson-Kernel
   `make verify` (44/44), `test-kash.sh` (20/20, incl. shadow denial),
   `test-threads.sh` (rc=0), and rebuild the Slice A kernel ELF with the
   corrected `wfe`/`wfi` encodings.
