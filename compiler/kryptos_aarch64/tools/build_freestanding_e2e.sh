#!/usr/bin/env bash
# build_freestanding_e2e.sh — Gate 2 Slice C end-to-end verification.
# DEFERRED on the disk floor: requires elf_host_kryptos_macos rebuilt from the
# Slice B/C elf.k (FREESTANDING + ASM + MMIO/barrier emission). Refuses to run
# against a stale host binary.
#
# Flow per valid freestanding fixture:
#   1. lower fixture -> FREESTANDING IR via freestanding_aarch64.py --kir
#   2. compare against the committed .kir fixture
#   3. elf_host_kryptos_macos <fixture>.kir <fixture>.elf
#   4. ELF header check (ET_EXEC, EM_AARCH64, entry 0x7F000078, PT_LOAD vaddr 0x7F000000)
#   5. payload (file offset 120) exact-word check against the reference
#      encoder: _start (4 words) + prologue (5 words) + body words + END (6 words)
#   6. freestanding proof: exactly one BL (the synthetic _start call to the
#      first function), no runtime/GC helper calls, no heap/data.
set -euo pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
R="$(cd "$DIR/../../.." && pwd)"
TOOL="$DIR/freestanding_aarch64.py"
FIX="$DIR/asm_fixtures/freestanding"
HOST="$R/compiler/kryptos_aarch64/elf_host_kryptos_macos"
ELF_K="$R/compiler/kryptos_aarch64/elf.k"

if [ ! -x "$HOST" ]; then
  echo "DEFERRED: $HOST missing; rebuild elf_host from elf.k once disk >= 20 GiB."
  exit 2
fi
if [ "$HOST" -ot "$ELF_K" ]; then
  echo "DEFERRED: $HOST is older than elf.k (Slice C freestanding/MMIO emission not built in)."
  echo "Rebuild: bash $R/compiler/kryptos_aarch64/build-kryptos.sh (disk floor >= 20 GiB)."
  exit 2
fi

TMP="$(mktemp -d "${TMPDIR:-/tmp}/krypton-fs-e2e.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

PASS=0
FAIL=0
ok()  { echo "PASS: $1"; PASS=$((PASS + 1)); }
bad() { echo "FAIL: $1" >&2; FAIL=$((FAIL + 1)); }

check_e2e() {
  local name="$1"
  local kir="$TMP/$name.kir" elf="$TMP/$name.elf"
  if ! python3 "$TOOL" "$FIX/$name.k" --kir "$kir" > /dev/null 2> "$TMP/$name.err"; then
    bad "$name lowering failed: $(cat "$TMP/$name.kir.err" 2>/dev/null || cat "$TMP/$name.err")"
    return
  fi
  if ! diff -q "$FIX/$name.kir" "$kir" > /dev/null 2>&1; then
    bad "$name generated .kir differs from committed fixture"
    return
  fi
  if ! "$HOST" "$kir" "$elf" > "$TMP/$name.host.out" 2> "$TMP/$name.host.err"; then
    bad "$name elf_host failed: $(cat "$TMP/$name.host.err")"
    return
  fi
  ok "$name elf_host compiled FREESTANDING IR -> ELF"
  if ! file "$elf" | grep -q 'ELF 64-bit LSB executable, ARM aarch64'; then
    bad "$name not an aarch64 ELF: $(file "$elf")"
    return
  fi
  ok "$name file(): aarch64 executable"
  if python3 - "$elf" "$kir" "$DIR" "$FIX/$name.k" <<'PYEOF'
import struct, sys
elf_path, kir_path, tools_dir, src_path = sys.argv[1], sys.argv[2], sys.argv[3], sys.argv[4]
sys.path.insert(0, tools_dir)
import freestanding_aarch64 as fs

d = open(elf_path, 'rb').read()
assert d[:4] == b'\x7fELF' and d[4] == 2 and d[5] == 1, 'not ELF64 LE'
e_type, e_machine = struct.unpack_from('<HH', d, 16)
assert e_type == 2, 'not ET_EXEC: %d' % e_type
assert e_machine == 0xB7, 'not aarch64: %x' % e_machine
e_entry, e_phoff = struct.unpack_from('<QQ', d, 24)
assert e_entry == 0x7F000078, 'entry 0x%x != 0x7f000078' % e_entry
assert e_phoff == 64
p_type, p_flags, p_offset, p_vaddr = struct.unpack_from('<IIQQ', d, e_phoff)
assert p_type == 1 and p_vaddr == 0x7F000000, 'PT_LOAD/vaddr bad'

funcs = fs.parse_fixture(src_path)
text = fs.kir_text(funcs)
assert text == open(kir_path).read()
assert fs.check_freestanding_ir(text)

start = [0x94000004, 0xD2800BA8, 0xD4000001, 0xD503201F]
prologue = [0xD10043FF, 0xF90003F3, 0xF90007FE, 0xD10003FF, 0x910003F3]
epilogue = [0xD2800000, 0x910003FF, 0xF94003F3, 0xF94007FE, 0x910043FF, 0xD65F03C0]
words = list(start)
for f in funcs:
    assert f['argc'] == 0, 'minimal tier: argc must be 0'
    words += prologue
    for op, args in f['ops']:
        words += fs.encode_op(op, args)
    words += epilogue
payload = d[120:]
got = list(struct.unpack('<%dI' % (len(payload) // 4), payload))
assert len(payload) == len(words) * 4, 'size %d != %d' % (len(payload), len(words) * 4)
assert got == words, 'payload mismatch:\n got %s\nwant %s' % (
    ['%08x' % w for w in got], ['%08x' % w for w in words])
bls = [w for w in got if (w & 0xFC000000) == 0x94000000]
assert bls == [0x94000004], 'unexpected BL/helper references: %s' % ['%08x' % w for w in bls]
assert len(d) == 120 + len(words) * 4, 'trailing data/helpers present: %d bytes' % len(d)
PYEOF
  then
    ok "$name ELF header + exact payload words + no runtime/GC helper references"
  else
    bad "$name ELF/payload check failed"
  fi
}

check_e2e pl011_write
check_e2e mmio_widths
check_e2e barriers

echo ""
echo "freestanding e2e tests: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
