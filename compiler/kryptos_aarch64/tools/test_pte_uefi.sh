#!/usr/bin/env bash
# test_pte_uefi.sh — Gate 2 Slice D host-side acceptance tests.
#   * PTE builders/extractors exact bitfield values (hard-coded spec expectations)
#   * 4-level page-table walk (page / 2MB block / 1GB block / unmapped / fault / invalid)
#   * UEFI layout offsets/sizes + synthetic EFI_SYSTEM_TABLE / MEMORY_DESCRIPTOR round-trip
#   * PE32+ EFI image build + header-field verification (PE/COFF spec constants) + shim
#   * Krypton frontend syntax check of stdlib/freestanding/{pte,uefi}.k (no elf_host rebuild)
set -euo pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
R="$(cd "$DIR/../../.." && pwd)"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/krypton-pte-uefi.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

PASS=0
FAIL=0
ok()  { echo "PASS: $1"; PASS=$((PASS + 1)); }
bad() { echo "FAIL: $1" >&2; FAIL=$((FAIL + 1)); }

echo "== python reference tests (PTE / walk / UEFI / PE-EFI) =="
if python3 - "$DIR" <<'PYEOF'
import os, struct, sys
sys.path.insert(0, sys.argv[1])
import pte_aarch64 as pte
import uefi_aarch64 as uefi

# --- PTE builders: exact 64-bit values from the spec fields ---
assert pte.pte_page(0x09000000, attr_idx=0, af=1, sh=3, ap=0) == 0x09000703, hex(pte.pte_page(0x09000000, af=1, sh=3))
page_ro = pte.pte_page(0x09000000, attr_idx=0, af=1, sh=3, ap=2, pxn=1, uxn=1)
assert page_ro == 0x0060000009000783, hex(page_ro)
assert pte.pte_table(0x4000) == 0x4003, hex(pte.pte_table(0x4000))
assert pte.pte_table(0x4000, pxn_table=1, xn_table=1, ap_table=2, ns_table=1) == 0xD800000000004003
assert pte.pte_block(0x40000000, 2, attr_idx=2, af=1, sh=3) == 0x40000709, hex(pte.pte_block(0x40000000, 2, attr_idx=2, af=1, sh=3))
assert pte.pte_block(0x80000000, 1, attr_idx=1, af=1, sh=3) == 0x80000705, hex(pte.pte_block(0x80000000, 1, attr_idx=1, af=1, sh=3))
# word-level (Krypton-compatible 16-bit) mirror agrees with 64-bit composition
w0 = pte.pte_word0(pte.TYPE_TABLE, 0, 0, 2, 3, 1, 0, 0)
w3 = pte.pte_word3(1, 1, 0, 0)
assert w0 == 0x783 and w3 == 0x60
assert (w0 | (0x0900 << 16) | (w3 << 48)) == page_ro
# extractors round-trip
assert pte.pte_type(page_ro) == 3 and pte.pte_valid(page_ro)
assert pte.pte_is_table_or_page(page_ro) and not pte.pte_is_block(page_ro)
assert pte.pte_attr_idx(page_ro) == 0 and pte.pte_af(page_ro) == 1
assert pte.pte_sh(page_ro) == 3 and pte.pte_ap(page_ro) == 2
assert pte.pte_ng(page_ro) == 0 and pte.pte_ns(page_ro) == 0
assert pte.pte_uxn(page_ro) == 1 and pte.pte_pxn(page_ro) == 1
assert pte.pte_oa(page_ro) == 0x09000000
assert pte.pte_type(0) == 0 and not pte.pte_valid(0)

# --- 4-level page-table walk ---
tables = {pa: [0] * 512 for pa in (0x1000, 0x2000, 0x3000, 0x4000)}
tables[0x1000][0] = pte.pte_table(0x2000)
tables[0x2000][0] = pte.pte_table(0x3000)
tables[0x3000][0x48] = pte.pte_table(0x4000)                       # VA 0x09000000
tables[0x4000][0x0] = page_ro                                     # L3 idx: bits[20:12]
tables[0x2000][1] = pte.pte_block(0x80000000, 1, attr_idx=1, af=1, sh=3)  # 1GB block
tables[0x3000][1] = pte.pte_block(0x40000000, 2, attr_idx=2, af=1, sh=3)  # 2MB block
r = pte.walk(tables, 0x1000, 0x09000123)
assert r and r["level"] == 3 and r["kind"] == "page" and r["pa"] == 0x09000123, r
assert r["entry"] == page_ro
r = pte.walk(tables, 0x1000, 0x40123456)
assert r and r["level"] == 1 and r["kind"] == "block" and r["pa"] == 0x80123456, r
r = pte.walk(tables, 0x1000, 0x00254321)
assert r and r["level"] == 2 and r["kind"] == "block" and r["pa"] == 0x40054321, r
assert pte.walk(tables, 0x1000, 0x10000000) is None
assert pte.walk(tables, 0x1000, 0x00000000) is None
# fault descriptors are skipped/handled; reserved type 2 / block at L3 are errors
t2 = {k: list(v) for k, v in tables.items()}
t2[0x3000][5] = 2
try:
    pte.walk(t2, 0x1000, 5 << 21)
    raise AssertionError("reserved type 2 must raise")
except pte.WalkError:
    pass
t3 = {k: list(v) for k, v in tables.items()}
t3[0x4000][1] = 1  # block descriptor where only page/table is legal
try:
    pte.walk(t3, 0x1000, 0x09001000)
    raise AssertionError("block at L3 must raise")
except pte.WalkError:
    pass
try:
    pte.walk({0x1000: [0] * 512}, 0x1000, 1 << 48)
    raise AssertionError("out-of-range VA must raise")
except pte.WalkError:
    pass
t4 = {0x1000: [0] * 512}
t4[0x1000][0] = pte.pte_table(0x9000)
try:
    pte.walk(t4, 0x1000, 0x40000000)
    raise AssertionError("missing table must raise")
except pte.WalkError:
    pass

# --- UEFI layout constants against spec ---
assert uefi.EFI_TABLE_HEADER_SIZE == 24
assert (uefi.EFI_TABLE_HEADER_SIGNATURE, uefi.EFI_TABLE_HEADER_REVISION,
        uefi.EFI_TABLE_HEADER_HEADER_SIZE, uefi.EFI_TABLE_HEADER_CRC32,
        uefi.EFI_TABLE_HEADER_RESERVED) == (0, 8, 12, 16, 20)
assert uefi.EFI_SYSTEM_TABLE_SIZE == 120
assert (uefi.EFI_ST_HDR, uefi.EFI_ST_FIRMWARE_VENDOR, uefi.EFI_ST_FIRMWARE_REVISION,
        uefi.EFI_ST_CONSOLE_IN_HANDLE, uefi.EFI_ST_CON_IN, uefi.EFI_ST_CONSOLE_OUT_HANDLE,
        uefi.EFI_ST_CON_OUT, uefi.EFI_ST_STDERR_HANDLE, uefi.EFI_ST_STD_ERR,
        uefi.EFI_ST_RUNTIME_SERVICES, uefi.EFI_ST_BOOT_SERVICES,
        uefi.EFI_ST_NUMBER_OF_TABLE_ENTRIES, uefi.EFI_ST_CONFIGURATION_TABLE) == (
        0, 24, 32, 40, 48, 56, 64, 72, 80, 88, 96, 104, 112)
assert uefi.EFI_MEMORY_DESCRIPTOR_SIZE == 40
assert (uefi.EFI_MD_TYPE, uefi.EFI_MD_PAD, uefi.EFI_MD_PHYSICAL_START,
        uefi.EFI_MD_VIRTUAL_START, uefi.EFI_MD_NUMBER_OF_PAGES, uefi.EFI_MD_ATTRIBUTE) == (
        0, 4, 8, 16, 24, 32)
for i, name in enumerate([
        "EFI_RESERVED_MEMORY_TYPE", "EFI_LOADER_CODE", "EFI_LOADER_DATA",
        "EFI_BOOT_SERVICES_CODE", "EFI_BOOT_SERVICES_DATA",
        "EFI_RUNTIME_SERVICES_CODE", "EFI_RUNTIME_SERVICES_DATA",
        "EFI_CONVENTIONAL_MEMORY", "EFI_UNUSABLE_MEMORY",
        "EFI_ACPI_RECLAIM_MEMORY", "EFI_ACPI_MEMORY_NVS",
        "EFI_MEMORY_MAPPED_IO", "EFI_MEMORY_MAPPED_IO_PORT_SPACE",
        "EFI_PAL_CODE", "EFI_PERSISTENT_MEMORY"]):
    assert uefi.EFI_MEMORY_TYPES[name] == i, name
# round-trip EFI_SYSTEM_TABLE bytes
st = uefi.pack_system_table(firmware_vendor=0x1122334455667788, firmware_revision=0x10000,
                            console_in_handle=0xA0, con_in=0xA8, console_out_handle=0xB0,
                            con_out=0xB8, stderr_handle=0xC0, std_err=0xC8,
                            runtime_services=0xD0, boot_services=0xD8,
                            number_of_table_entries=3, configuration_table=0xE0)
assert len(st) == 120
assert uefi.read_u64(st, 0) == 0x5453595320494249
assert uefi.read_u32(st, 12) == 120
assert uefi.read_u64(st, 24) == 0x1122334455667788
assert uefi.read_u32(st, 32) == 0x10000
assert uefi.read_u64(st, 96) == 0xD8
assert uefi.read_u64(st, 104) == 3
assert uefi.read_u64(st, 112) == 0xE0
md = uefi.pack_memory_descriptor(7, 0x40000000, 0, 0x1000, 0xF)
assert len(md) == 40
assert uefi.read_u32(md, 0) == 7 and uefi.read_u64(md, 8) == 0x40000000
assert uefi.read_u64(md, 24) == 0x1000 and uefi.read_u64(md, 32) == 0xF

# --- PE/EFI builder + header checks ---
payload = bytes(range(16, 32)) * 2   # 32 bytes
img = uefi.build_pe_efi(payload, entry_offset=0)
assert img[0:2] == b"MZ"
assert struct.unpack_from("<I", img, 0x3C)[0] == 0x40
assert img[0x40:0x44] == b"PE\0\0"
assert struct.unpack_from("<H", img, 0x44)[0] == 0xAA64
assert struct.unpack_from("<H", img, 0x46)[0] == 1
assert struct.unpack_from("<H", img, 0x54)[0] == 0xF0
assert struct.unpack_from("<H", img, 0x56)[0] == 0x0022
assert struct.unpack_from("<H", img, 0x58)[0] == 0x20B
assert struct.unpack_from("<I", img, 0x68)[0] == 0x1000
assert struct.unpack_from("<I", img, 0x6C)[0] == 0x1000
assert struct.unpack_from("<Q", img, 0x70)[0] == 0x400000
assert struct.unpack_from("<I", img, 0x78)[0] == 0x1000
assert struct.unpack_from("<I", img, 0x7C)[0] == 0x200
assert struct.unpack_from("<I", img, 0x94)[0] == 0x200
assert struct.unpack_from("<H", img, 0x9C)[0] == 10
assert struct.unpack_from("<I", img, 0xC4)[0] == 16
assert img[0x148:0x150] == b".text\0\0\0"
assert struct.unpack_from("<I", img, 0x154)[0] == 0x1000
assert struct.unpack_from("<I", img, 0x15C)[0] == 0x200
assert struct.unpack_from("<I", img, 0x16C)[0] == 0x60000020
shim = struct.unpack_from("<6I", img, 0x200)
assert shim == (0xA9BF7BFD, 0x910003FD, 0x94000004, 0xD2800000, 0xA8C17BFD, 0xD65F03C0), ["%08x" % w for w in shim]
assert img[0x218:0x218 + len(payload)] == payload
info = uefi.check_pe_efi(img)
assert info["entry_rva"] == 0x1000 and info["entry_offset"] == 0
assert info["text_size"] == 24 + len(payload) and info["payload"] == payload
# entry_offset nonzero: BL target = 24 + 8 -> disp 24 -> imm26 6
img8 = uefi.build_pe_efi(payload, entry_offset=8)
assert struct.unpack_from("<I", img8, 0x208)[0] == 0x94000006
assert uefi.check_pe_efi(img8)["entry_offset"] == 8
# tamper tests
def expect_pe_error(data, needle):
    try:
        uefi.check_pe_efi(data)
    except uefi.PeError as e:
        assert needle in str(e), "error %r missing %r" % (str(e), needle)
        return
    raise AssertionError("expected PeError containing %r" % needle)
b = bytearray(img); b[0:2] = b"XX"; expect_pe_error(bytes(b), "MZ")
b = bytearray(img); b[0x9C:0x9E] = struct.pack("<H", 9); expect_pe_error(bytes(b), "Subsystem")
b = bytearray(img); b[0x44:0x46] = struct.pack("<H", 0xAA65); expect_pe_error(bytes(b), "Machine")
expect_pe_error(img[:-16], "SizeOfRawData")
print("python reference: OK")
PYEOF
then
  ok "PTE builders/extractors, 4-level walk, UEFI layouts, PE/EFI header build+check"
else
  bad "python reference assertions failed"
fi

echo "== shim disassembly (capstone) =="
if python3 -c 'import capstone' >/dev/null 2>&1; then
  if python3 - "$DIR" <<'PYEOF'
import sys, struct
sys.path.insert(0, sys.argv[1])
import uefi_aarch64 as uefi
import capstone
shim = uefi.build_efi_shim(0)
md = capstone.Cs(capstone.CS_ARCH_ARM64, capstone.CS_MODE_LITTLE_ENDIAN)
ins = list(md.disasm(shim, 0x1000))
mns = [i.mnemonic for i in ins]
assert mns == ["stp", "mov", "bl", "mov", "ldp", "ret"], mns
assert ins[2].op_str == "#0x1018", ins[2].op_str
print("shim disasm:", " ; ".join("%s %s" % (i.mnemonic, i.op_str) for i in ins))
PYEOF
  then
    ok "EFI entry shim disassembly: stp / mov x29,sp / bl #0x1018 / mov / ldp / ret"
  else
    bad "EFI entry shim disassembly mismatch"
  fi
else
  echo "SKIP: capstone unavailable; shim disasm check skipped"
fi

echo "== CLI build/check =="
printf 'ABCDEFGH' > "$TMP/payload.bin"
if python3 "$DIR/uefi_aarch64.py" --payload "$TMP/payload.bin" --out "$TMP/app.efi" > "$TMP/build.out" 2>&1; then
  ok "uefi_aarch64.py builds PE/EFI image ($(wc -c < "$TMP/app.efi" | tr -d ' ') bytes)"
else
  bad "uefi_aarch64.py build failed: $(cat "$TMP/build.out")"
fi
if python3 "$DIR/uefi_aarch64.py" --check "$TMP/app.efi" > "$TMP/check.out" 2>&1; then
  ok "uefi_aarch64.py --check accepts built image: $(cat "$TMP/check.out")"
else
  bad "uefi_aarch64.py --check failed: $(cat "$TMP/check.out")"
fi
printf 'XX' | dd of="$TMP/app.efi" bs=1 seek=0 conv=notrunc 2>/dev/null
rc=0
python3 "$DIR/uefi_aarch64.py" --check "$TMP/app.efi" > /dev/null 2> "$TMP/bad.err" || rc=$?
if [ "$rc" -ne 0 ] && grep -qF "uefi: error:" "$TMP/bad.err"; then
  ok "uefi_aarch64.py --check rejects tampered image: $(cat "$TMP/bad.err")"
else
  bad "tampered image check: rc=$rc $(cat "$TMP/bad.err")"
fi

echo "== Krypton frontend syntax check (no rebuild) =="
for f in stdlib/freestanding/pte.k stdlib/freestanding/uefi.k; do
  rc=0
  timeout 60 "$R/bootstrap/kcc_driver_macos_aarch64" --ir "$R/$f" > "$TMP/$(basename "$f").kir" 2> "$TMP/$(basename "$f").err" || rc=$?
  if [ "$rc" -eq 0 ]; then
    ok "$f frontend parse rc=0 ($(wc -l < "$TMP/$(basename "$f").kir" | tr -d ' ') IR lines)"
  else
    bad "$f frontend parse failed: $(cat "$TMP/$(basename "$f").err")"
  fi
done

echo "== Krypton source constant parity (stdlib/freestanding) =="
if grep -q 'let EFI_SYSTEM_TABLE_SIZE = 120' "$R/stdlib/freestanding/uefi.k" \
   && grep -q 'let EFI_ST_BOOT_SERVICES = 96' "$R/stdlib/freestanding/uefi.k" \
   && grep -q 'let EFI_ST_NUMBER_OF_TABLE_ENTRIES = 104' "$R/stdlib/freestanding/uefi.k" \
   && grep -q 'let EFI_MD_ATTRIBUTE = 32' "$R/stdlib/freestanding/uefi.k" \
   && grep -q 'let EFI_MEMORY_DESCRIPTOR_SIZE = 40' "$R/stdlib/freestanding/uefi.k" \
   && grep -q 'func pteWord0' "$R/stdlib/freestanding/pte.k" \
   && grep -q 'func pteTableWord3' "$R/stdlib/freestanding/pte.k" \
   && grep -q 'func pteIsValid' "$R/stdlib/freestanding/pte.k"; then
  ok "stdlib/freestanding/uefi.k + pte.k carry the expected offsets/builders"
else
  bad "stdlib/freestanding source parity check failed"
fi

echo ""
echo "pte/uefi tests: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
