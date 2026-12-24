# Gate 2 Slice C — freestanding MMIO + barrier intrinsics

Status: **rebuilt + end-to-end verified 2026-12-24** (2.5.0 minimal tier,
aarch64 first; disk floor restored at 69 GiB). `build-kryptos.sh` rc=0;
`build_freestanding_e2e.sh` 9/9 PASS (pl011_write / mmio_widths / barriers:
ELF header + exact payload words vs reference encoder + exactly one BL, no
runtime/GC helper references, no trailing data); `test_freestanding.sh`
27/0 PASS. Fixed during the rebuild pass: ldrb/ldrh/ldr-w register fields
(`wordHL(hi, rn*32+rt)`) and `"xHH"` byte accounting (`len/3`).

## Intrinsics

| Krypton call | Width | Emitted pattern (address in x9, value in x10) |
|---|---|---|
| `mmioLoad8(addr)` | 8 | `movz/movk x9, addr`; `ldrb w0, [x9]` |
| `mmioLoad16(addr)` | 16 | `movz/movk x9, addr`; `ldrh w0, [x9]` |
| `mmioLoad32(addr)` | 32 | `movz/movk x9, addr`; `ldr w0, [x9]` |
| `mmioLoad64(addr)` | 64 | `movz/movk x9, addr`; `ldr x0, [x9]` |
| `mmioStore8(addr, val)` | 8 | `movz/movk x9, addr`; `movz/movk x10, val`; `strb w10, [x9]` |
| `mmioStore16(addr, val)` | 16 | ... `strh w10, [x9]` |
| `mmioStore32(addr, val)` | 32 | ... `str w10, [x9]` |
| `mmioStore64(addr, val)` | 64 | ... `str x10, [x9]` |
| `dsb("opt")` | — | `dsb <opt>` |
| `dmb("opt")` | — | `dmb <opt>` |
| `isb()` | — | `isb` |
| `wfi()` | — | `wfi` |

Barrier options: `sy ish ishst ishld nsh nshst nshld osh oshst oshld ld st`
(CRm 15/11/10/9/7/6/5/3/2/1/13/14).

Immediate materialisation: `movz` with the lowest non-zero 16-bit chunk and
`movk` for each remaining non-zero chunk (1-2 instructions for the minimal-tier
range `0..0x7EFFFFFF`, below the self-host int/pointer tag threshold
`0x7F000000`). Store values additionally enforce the width range
(8-bit `0..255`, 16-bit `0..65535`, 32/64-bit `0..0x7EFFFFFF`).

## Fixture grammar

```
func pl011_puts() {
    mmioStore32(0x09000000, 0x48)
    mmioStore32(0x09000000, 0x69)
    dsb("sy")
    isb()
}
```

`let NAME = mmioLoadN(addr)` is accepted (the value is returned in x0).

## FREESTANDING IR lowering (`--kir`)

`freestanding_aarch64.py <fixture.k> --kir out.kir` validates and lowers to the
IR consumed by `elf.k` `emitFreestanding` (same FREESTANDING mode as Slice B):

```
FREESTANDING
FUNC pl011_puts 0
MMIOST32 150994944 72
MMIOST32 150994944 105
DSB sy
ISB
END
```

Operands are decimal. `elf.k` emits, per op: `MMIOLD*` = `fsMatImm(9, addr)` +
`fsLdrb/fsLdrh/fsLdrw/fsLdrx(0, 9)`; `MMIOST*` = `fsMatImm(9, addr)` +
`fsMatImm(10, val)` + `fsStrb/fsStrh/fsStrw/fsStrx(10, 9)`; `DSB`/`DMB` =
`wordHL(54531, base + opt*256)` with 0x309F/0x30BF bases; `ISB` = 0xD5033FDF;
`WFI` = 0xD503207F. Outside FREESTANDING mode `elf.k` fails closed:
`elf: error: op '<MMIO*|ASM|DSB|DMB|ISB|WFI>' requires FREESTANDING mode`.
Out-of-range immediates in IR also fail closed:
`elf: error: freestanding: immediate out of range for <address|8/16/32/64-bit store value>`.

## Named diagnostics (exit 2, no artifact)

- `freestanding: unknown intrinsic '<name>'`
- `freestanding: unknown barrier option '<opt>'`
- `freestanding: immediate <v> out of range for <what>`
- `freestanding: malformed line '<line>'`

## Files

- `freestanding_aarch64.py` — fixture parser, validator, encoder, `--out`
  (raw words) and `--kir` (FREESTANDING IR) modes.
- `asm_fixtures/freestanding/*.k` / `valid_*.kir` — pl011_write, mmio_widths,
  barriers + invalid_unknown_intrinsic, invalid_bad_barrier_option,
  invalid_store_range.
- `test_freestanding.sh` — host-side acceptance: pinned words, capstone
  round-trip disassembly, IR shape + "no runtime/GC ops" allowlist proof,
  named diagnostics, no artifact on error.
- `build_freestanding_e2e.sh` — deferred: refuses to run against a stale
  `elf_host_kryptos_macos` (`DEFERRED ...`, exit 2), then checks the rebuilt
  ELF header, exact payload words vs the reference encoder, exactly one BL
  (synthetic `_start`), no runtime/GC helper references, no trailing data.
- `elf.k` — `fsArg1/fsArg2/fsMatImm/fsMatBytes/fsLdr*/fsStr*/fsBarrierOpt/
  fsCheckAddr/fsCheckVal/fsOpSize/fsOpEmit` + `emitFreestanding` wiring.

## Deferred verification (disk floor ≥ 20 GiB)

1. Rebuild `elf_host_kryptos_macos` from `elf.k` (`build-kryptos.sh`).
2. `bash compiler/kryptos_aarch64/tools/build_freestanding_e2e.sh`.
3. Re-run host tests: `test_freestanding.sh`, `test_inline_asm.sh`.
4. Regressions: Thompson-Kernel `make verify` (44/44), `test-kash.sh` (20/20,
   incl. shadow denial), `test-threads.sh` (rc=0).
