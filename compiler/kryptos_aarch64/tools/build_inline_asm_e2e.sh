#!/usr/bin/env bash
# build_inline_asm_e2e.sh — Gate 2 Slice B end-to-end verification.
# DEFERRED on the disk floor: requires elf_host_kryptos_macos rebuilt from the
# Slice B elf.k (FREESTANDING + ASM emission). Refuses to run against a stale
# host binary.
#
# Flow per valid fixture:
#   1. lower valid_*.k -> FREESTANDING IR via inline_asm_aarch64.py --kir
#   2. compare against the committed valid_*.kir fixture
#   3. elf_host_kryptos_macos <fixture>.kir <fixture>.elf
#   4. ELF header check (aarch64 static executable, entry 0x7F000078)
#   5. fnmatch/file check and exact ASM word + capstone disassembly check
#      at the freestanding layout: HDR=120, _start START=16, prologue
#      (5 + argc) instructions, ASM words, END epilogue (24 bytes).
set -euo pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
R="$(cd "$DIR/../../.." && pwd)"
TOOL="$DIR/inline_asm_aarch64.py"
FIX="$DIR/asm_fixtures"
HOST="$R/compiler/kryptos_aarch64/elf_host_kryptos_macos"
ELF_K="$R/compiler/kryptos_aarch64/elf.k"

if [ ! -x "$HOST" ]; then
  echo "DEFERRED: $HOST missing; rebuild elf_host from elf.k once disk >= 20 GiB."
  exit 2
fi
if [ "$HOST" -ot "$ELF_K" ]; then
  echo "DEFERRED: $HOST is older than elf.k (Slice B freestanding/ASM emission not built in)."
  echo "Rebuild: bash $R/compiler/kryptos_aarch64/build-kryptos.sh (disk floor >= 20 GiB)."
  exit 2
fi

TMP="$(mktemp -d "${TMPDIR:-/tmp}/krypton-inline-e2e.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

PASS=0
FAIL=0
ok()  { echo "PASS: $1"; PASS=$((PASS + 1)); }
bad() { echo "FAIL: $1" >&2; FAIL=$((FAIL + 1)); }

check_e2e() {
  local name="$1" expected_dis="$2"
  local kir="$TMP/$name.kir" elf="$TMP/$name.elf"
  if ! python3 "$TOOL" "$FIX/$name.k" --kir "$kir" > /dev/null 2> "$TMP/$name.err"; then
    bad "$name lowering failed: $(cat "$TMP/$name.err")"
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
  if python3 - "$elf" "$kir" "$expected_dis" <<'PYEOF'
import struct, sys
elf_path, kir_path, expected_dis = sys.argv[1], sys.argv[2], sys.argv[3]
d = open(elf_path, 'rb').read()
assert d[:4] == b'\x7fELF' and d[4] == 2 and d[5] == 1, 'not ELF64 LE'
e_type, e_machine = struct.unpack_from('<HH', d, 16)
assert e_type == 2, 'not ET_EXEC: %d' % e_type
assert e_machine == 0xB7, 'not aarch64: %x' % e_machine
e_entry, e_phoff = struct.unpack_from('<QQ', d, 24)
assert e_entry == 0x7F000078, 'entry 0x%x != 0x7f000078' % e_entry
p_type, p_flags, p_offset, p_vaddr = struct.unpack_from('<IIQQ', d, e_phoff)
assert p_type == 1 and p_vaddr == 0x7F000000, 'PT_LOAD/vaddr bad'
lines = open(kir_path).read().splitlines()
assert lines[0] == 'FREESTANDING'
_, _, argc_s = lines[1].split()
argc = int(argc_s)
word_hex = lines[2].split()[1:]
asm_words = [struct.unpack('<I', bytes.fromhex(w))[0] for w in word_hex]
payload = d[120:]
assert payload[:4] == struct.pack('<I', 0x94000004), 'synthetic _start bl firstFunc bad: %s' % payload[:4].hex()
asm_off = 16 + (5 + argc) * 4
got = [struct.unpack_from('<I', payload, asm_off + i * 4)[0] for i in range(len(asm_words))]
assert got == asm_words, 'ASM words mismatch: got %s want %s' % (['%08x' % w for w in got], ['%08x' % w for w in asm_words])
expected_total = 120 + 16 + (5 + argc) * 4 + len(asm_words) * 4 + 24
assert len(d) == expected_total, 'size %d != %d' % (len(d), expected_total)
try:
    import capstone
except ImportError:
    print('SKIP: capstone unavailable for disasm assert')
    sys.exit(0)
md = capstone.Cs(capstone.CS_ARCH_ARM64, capstone.CS_MODE_LITTLE_ENDIAN)
seg = payload[asm_off:asm_off + len(asm_words) * 4]
dis = '\n'.join(i.mnemonic + ((' ' + i.op_str) if i.op_str else '') for i in md.disasm(seg, 0))
assert dis == expected_dis, 'disasm mismatch:\n%s\n---want---\n%s' % (dis, expected_dis)
PYEOF
  then
    ok "$name ELF header + ASM words + disassembly match"
  else
    bad "$name ELF/payload check failed"
  fi
}

check_e2e valid_currentel "mrs x0, currentel"
check_e2e valid_context_switch "stp x19, x20, [sp, #-0x10]!
stp x21, x22, [sp, #-0x10]!
stp x23, x24, [sp, #-0x10]!
stp x25, x26, [sp, #-0x10]!
stp x27, x28, [sp, #-0x10]!
stp x29, x30, [sp, #-0x10]!
ldp x29, x30, [sp], #0x10
ldp x27, x28, [sp], #0x10
ldp x25, x26, [sp], #0x10
ldp x23, x24, [sp], #0x10
ldp x21, x22, [sp], #0x10
ldp x19, x20, [sp], #0x10
ret"
check_e2e valid_msr_barrier "msr spsel, x1
msr daifset, #2
dsb ish
dmb ishld
isb
svc #0
mov x0, #1
wfi
eret"

echo ""
echo "inline-asm e2e tests: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
