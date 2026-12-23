#!/usr/bin/env bash
# test_freestanding.sh — Gate 2 Slice C host-side acceptance tests.
# Freestanding MMIO (8/16/32/64) + barrier intrinsics: exact words pinned,
# capstone round-trip disassembly, FREESTANDING IR lowering shape, and the
# "no runtime/GC symbols referenced" IR proof. Invalid fixtures fail with
# named errors and no output artifact.
set -euo pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TOOL="$DIR/freestanding_aarch64.py"
FIX="$DIR/asm_fixtures/freestanding"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/krypton-freestanding.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

PASS=0
FAIL=0
ok()  { echo "PASS: $1"; PASS=$((PASS + 1)); }
bad() { echo "FAIL: $1" >&2; FAIL=$((FAIL + 1)); }

words_of_out() {
  python3 - "$1" <<'PYEOF'
import re, sys
words = []
for line in open(sys.argv[1]):
    m = re.match(r'^[0-9a-f]{4}: ([0-9a-f]{8})$', line.strip())
    if m:
        words.append(m.group(1))
print(' '.join(words))
PYEOF
}

disasm_of_bin() {
  python3 - "$1" <<'PYEOF'
import sys
import capstone
md = capstone.Cs(capstone.CS_ARCH_ARM64, capstone.CS_MODE_LITTLE_ENDIAN)
d = open(sys.argv[1], 'rb').read()
for i in md.disasm(d, 0):
    print(i.mnemonic + ((' ' + i.op_str) if i.op_str else ''))
PYEOF
}

check_valid() {
  local name="$1" expected="$2" disasm_expected="$3"
  local out="$TMP/$name.bin"
  if ! python3 "$TOOL" "$FIX/$name.k" --out "$out" > "$TMP/$name.out" 2> "$TMP/$name.err"; then
    bad "$name expected to compile, got: $(cat "$TMP/$name.err")"
    return
  fi
  ok "$name lowers (rc=0)"
  local got
  got="$(words_of_out "$TMP/$name.out")"
  if [ "$got" = "$expected" ]; then
    ok "$name exact encodings: $got"
  else
    bad "$name encodings: expected [$expected] got [$got]"
  fi
  if python3 -c 'import capstone' >/dev/null 2>&1; then
    local got_dis
    got_dis="$(disasm_of_bin "$out" | tr -d '\r')"
    if [ "$got_dis" = "$disasm_expected" ]; then
      ok "$name capstone disassembly matches expected instruction pattern"
    else
      bad "$name capstone disassembly mismatch: got [$got_dis]"
    fi
  else
    echo "SKIP: capstone unavailable; disasm check for $name skipped"
  fi
}

check_invalid() {
  local name="$1" needle="$2"
  local out="$TMP/$name.bin"
  rm -f "$out"
  local rc=0
  python3 "$TOOL" "$FIX/$name.k" --out "$out" > "$TMP/$name.out" 2> "$TMP/$name.err" || rc=$?
  if [ "$rc" -eq 0 ]; then bad "$name must fail, got rc=0"; else ok "$name fails (rc=$rc)"; fi
  if grep -qF -- "$needle" "$TMP/$name.err"; then
    ok "$name named diagnostic: $(cat "$TMP/$name.err")"
  else
    bad "$name diagnostic missing '$needle': $(cat "$TMP/$name.err")"
  fi
  if [ -e "$out" ]; then bad "$name produced an output binary"; else ok "$name produced no output binary"; fi
}

check_kir() {
  local name="$1"
  local out="$TMP/$name.generated.kir"
  if ! python3 "$TOOL" "$FIX/$name.k" --kir "$out" > "$TMP/$name.kir.out" 2> "$TMP/$name.kir.err"; then
    bad "$name --kir failed: $(cat "$TMP/$name.kir.err")"
    return
  fi
  if diff -q "$FIX/$name.kir" "$out" > /dev/null 2>&1; then
    ok "$name --kir matches committed FREESTANDING IR fixture"
  else
    bad "$name --kir differs from committed $name.kir"
  fi
  if python3 - "$out" "$DIR" <<'PYEOF'
import sys
sys.path.insert(0, sys.argv[2])
import freestanding_aarch64 as fs
text = open(sys.argv[1]).read()
lines = text.splitlines()
assert lines[0] == "FREESTANDING", lines[0]
ops = [l.split()[0] for l in lines if l.strip()]
assert all(o in fs.FREESTANDING_ALLOWED for o in ops), ops
assert fs.check_freestanding_ir(text) is True
assert not any(l.startswith("CALL ") for l in lines)
assert not any("gc" in o.lower() or o.startswith("kr_") for o in ops), ops
PYEOF
  then
    ok "$name IR references no runtime/GC ops (allowlist only)"
  else
    bad "$name IR runtime/GC check failed"
  fi
}

echo "== valid freestanding fixtures =="
check_valid pl011_write \
  "d2a12009 d280090a b900012a d2a12009 d2800d2a b900012a d5033f9f d5033fdf" \
  "mov x9, #0x9000000
mov x10, #0x48
str w10, [x9]
mov x9, #0x9000000
mov x10, #0x69
str w10, [x9]
dsb sy
isb"

check_valid mmio_widths \
  "d2820009 39400120 d2820009 79400120 d2820009 b9400120 d2820009 f9400120 d2820009 d280022a 3900012a d2820009 d284466a 7900012a d2820009 d28cceea f2a88aaa b900012a d2820009 d28acf0a f2a2468a f900012a" \
  "mov x9, #0x1000
ldrb w0, [x9]
mov x9, #0x1000
ldrh w0, [x9]
mov x9, #0x1000
ldr w0, [x9]
mov x9, #0x1000
ldr x0, [x9]
mov x9, #0x1000
mov x10, #0x11
strb w10, [x9]
mov x9, #0x1000
mov x10, #0x2233
strh w10, [x9]
mov x9, #0x1000
mov x10, #0x6677
movk x10, #0x4455, lsl #16
str w10, [x9]
mov x9, #0x1000
mov x10, #0x5678
movk x10, #0x1234, lsl #16
str x10, [x9]"

check_valid barriers \
  "d5033f9f d5033b9f d5033a9f d5033bbf d50339bf d5033fdf d503207f" \
  "dsb sy
dsb ish
dsb ishst
dmb ish
dmb ishld
isb
wfi"

echo "== freestanding IR lowering =="
check_kir pl011_write
check_kir mmio_widths
check_kir barriers

echo "== invalid fixtures =="
check_invalid invalid_unknown_intrinsic "freestanding: unknown intrinsic 'mmioStore7'"
check_invalid invalid_bad_barrier_option "freestanding: unknown barrier option 'bogus'"
check_invalid invalid_store_range "freestanding: immediate 300 out of range for 8-bit store value"

echo "== extra (scratch) checks =="
cat > "$TMP/scratch_addr.k" <<'EOF'
func f() {
    mmioLoad32(0x80000000)
}
EOF
rc=0
python3 "$TOOL" "$TMP/scratch_addr.k" --out "$TMP/scratch_addr.bin" > /dev/null 2> "$TMP/scratch_addr.err" || rc=$?
if [ "$rc" -ne 0 ] && grep -qF "immediate 2147483648 out of range for address" "$TMP/scratch_addr.err" && [ ! -e "$TMP/scratch_addr.bin" ]; then
  ok "out-of-tier address 0x80000000 fails with named range error, no artifact"
else
  bad "address range check: rc=$rc $(cat "$TMP/scratch_addr.err")"
fi

if python3 - "$DIR" <<'PYEOF'
import sys
sys.path.insert(0, sys.argv[1])
import freestanding_aarch64 as fs
# Every lowered op encodes to 1-3 words; verify the full width matrix exists.
for w in (8, 16, 32, 64):
    assert ("MMIOLD%d" % w) in fs.FREESTANDING_ALLOWED
    assert ("MMIOST%d" % w) in fs.FREESTANDING_ALLOWED
assert len(fs.encode_op("MMIOLD8", [0x1000])) == 2
assert len(fs.encode_op("MMIOST64", [0x1000, 0x12345678])) == 4
assert fs.encode_op("DSB", ["sy"]) == [0xD5033F9F]
assert fs.encode_op("DMB", ["ish"]) == [0xD5033BBF]
assert fs.encode_op("ISB", []) == [0xD5033FDF]
assert fs.encode_op("WFI", []) == [0xD503207F]
PYEOF
then
  ok "width matrix + barrier option encodings consistent"
else
  bad "width matrix check failed"
fi

if grep -q 'MMIOST8' "$DIR/../elf.k" && grep -q 'fsOpEmit' "$DIR/../elf.k" && grep -q 'FREESTANDING mode' "$DIR/../elf.k"; then
  ok "elf.k carries Slice C freestanding emission wiring (MMIOST8/fsOpEmit/FREESTANDING guard)"
else
  bad "elf.k Slice C wiring missing"
fi

echo ""
echo "freestanding tests: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
