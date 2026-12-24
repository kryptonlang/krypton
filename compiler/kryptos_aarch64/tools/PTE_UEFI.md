# Gate 2 Slice D — page-table + UEFI types, PE/EFI entry shim

Status: **rebuilt + end-to-end verified 2026-12-24** (2.5.0 minimal tier,
aarch64 first; disk floor restored at 69 GiB). `build-kryptos.sh` rc=0;
`build_pe_wrap_e2e.sh` rc=0 (rebuilt freestanding payload wrapped as PE32+
AArch64 EFI application, `--check` OK, 1024-byte image, entry shim at RVA
0x1000); `test_pte_uefi.sh` 8/0 PASS; frontend parse of `pte.k`/`uefi.k`
rc=0 (426 / 140 IR lines).

## Krypton freestanding libraries

- `stdlib/freestanding/pte.k` — pure integer PTE builders/extractors
  (no allocation, no runtime calls, no imports). AArch64 VMSAv8-64 stage 1,
  4 KiB granule, 48-bit VA/PA. Because the native Krypton integer range is
  `<= 0x7EFFFFFF`, a 64-bit descriptor is carried as four 16-bit words
  (`w0=bits[15:0]`, `w1=bits[31:16]`, `w2=bits[47:32]`, `w3=bits[63:48]`);
  bitwise ops use `bitAnd/bitOr/shl/shr` and decimal literals only (the
  seed frontend's hex-literal parser is unreliable and `type` is reserved).
  Builders: `pteWord0(kind, attrIdx, ns, ap, sh, af, ng, oa12to15)`,
  `pteWord1/2`, `pteWord3(uxn, pxn, contig, dbm)`,
  `pteTableWord3(pxnTable, xnTable, apTable, nsTable)`,
  `pteTableWord0`, `ptePageWord0`, `pteBlockWord0`.
  Extractors: `pteTypeOf`, `pteIsFault/Block/TableOrPage/Valid`, `pteAttrIdx`,
  `pteNs`, `pteAp`, `pteSh`, `pteAf`, `pteNg`, `pteOa12to15`, `pteUxn`,
  `ptePxn`, `pteContig`, `pteDbm`, `pteTablePxn/Xn/Ap/Ns`.
- `stdlib/freestanding/uefi.k` — UEFI types the kernel entry needs as offset
  constants + pure raw-address accessors on the Slice C MMIO intrinsics:
  `EFI_TABLE_HEADER` (24 B: signature 0, revision 8, headerSize 12, crc32 16,
  reserved 20); `EFI_SYSTEM_TABLE` (120 B: hdr 0, firmwareVendor 24,
  firmwareRevision 32, consoleInHandle 40, conIn 48, consoleOutHandle 56,
  conOut 64, stderrHandle 72, stdErr 80, runtimeServices 88, bootServices 96,
  numberOfTableEntries 104, configurationTable 112);
  `EFI_MEMORY_DESCRIPTOR` (40 B: type 0, pad 4, physicalStart 8,
  virtualStart 16, numberOfPages 24, attribute 32); `EFI_MEMORY_TYPE`
  0..14; `EFI_SUCCESS = 0`.

## Host reference + tests

- `pte_aarch64.py` — 64-bit mirror of `pte.k` (`pte_page`, `pte_block`,
  `pte_table`, extractors) plus 4-level walk `walk(tables, root_pa, va)`:
  page at L3, block at L1/L2, `None` on fault, `WalkError` on reserved type 2,
  block at L3, out-of-range VA, missing table.
- `uefi_aarch64.py` — UEFI layout + pack/read helpers; PE32+ EFI application
  builder `build_pe_efi(payload, entry_offset)` and validator `check_pe_efi`.
  Layout: DOS `MZ` + `e_lfanew=0x40`; `PE\0\0`; COFF Machine `0xAA64`,
  1 section, SizeOfOptionalHeader `0xF0`, Characteristics `0x22`; PE32+
  Magic `0x20B`, AddressOfEntryPoint/BaseOfCode `0x1000`, ImageBase
  `0x400000`, SectionAlignment `0x1000`, FileAlignment `0x200`,
  SizeOfHeaders `0x200`, Subsystem `10` (EFI application),
  NumberOfRvaAndSizes `16`; one `.text` section RVA `0x1000`, raw pointer
  `0x200`, characteristics `0x60000020`; file = 0x200 header + raw data.
  24-byte EFI entry shim at RVA 0x1000 (entry point):
  `stp x29,x30,[sp,#-16]! / mov x29,sp / bl 24+entry_offset / movz x0,#0 /
  ldp x29,x30,[sp],#16 / ret` — x0 (ImageHandle) and x1 (SystemTable) pass
  through unchanged; `bl` returns EFI_SUCCESS when the payload returns.
  CLI: `--payload FILE [--entry-offset N] --out IMAGE`, `--check IMAGE`.
- `test_pte_uefi.sh` — host-side acceptance (8 checks):
  PTE builder/extractor exact values (`0x09000703`, `0x0060000009000783`,
  `0x4003`, `0xD800000000004003`, `0x40000709`, `0x80000705`), walk test
  (VA `0x09000123 -> PA 0x09000123` page L3; `0x40123456 -> 0x80123456`
  1GB block; `0x00254321 -> 0x40054321` 2MB block; unmapped → None; errors),
  UEFI layout assertions + SYSTEM_TABLE/MEMORY_DESCRIPTOR round-trip, PE/EFI
  build + independent header field checks at spec offsets + tamper rejects
  (MZ, Subsystem, Machine, SizeOfRawData), capstone shim disassembly, CLI
  build/check, frontend parse of `pte.k` / `uefi.k`.

## Deferred verification (disk floor >= 20 GiB)

1. Rebuild `elf_host_kryptos_macos` from `elf.k` (`build-kryptos.sh`).
2. `bash compiler/kryptos_aarch64/tools/build_pe_wrap_e2e.sh`: builds a
   freestanding ELF payload via `elf_host`, wraps the function code with
   `uefi_aarch64.py --payload ... --entry-offset 0`, validates with `--check`
   and field assertions (script prints `DEFERRED ...`, exit 2 while stale).
3. Compile `stdlib/freestanding/pte.k` + `uefi.k` into the kernel's
   freestanding image (codegen integration) and prove no runtime/GC symbols.
4. Regressions: `test_pte_uefi.sh`, `test_freestanding.sh`,
   `test_inline_asm.sh`, Thompson-Kernel `make verify` (44/44),
   `test-kash.sh` (20/20 incl. shadow denial), `test-threads.sh` (rc=0).
