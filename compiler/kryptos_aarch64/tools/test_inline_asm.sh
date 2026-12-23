#!/usr/bin/env bash
# test_inline_asm.sh — Gate 2 Slice B host-side acceptance tests.
# Valid fixtures: compile (validate+encode) with the compiler-owned
# inline-asm tool, exact aarch64 encodings pinned as hex, and a capstone
# round-trip disassembly check of the emitted bytes.
# Invalid fixtures: compile fails with a named error and no output binary.
set -euo pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TOOL="$DIR/inline_asm_aarch64.py"
FIX="$DIR/asm_fixtures"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/krypton-inline-asm.XXXXXX")"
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

words_of_bin() {
  python3 - "$1" <<'PYEOF'
import struct, sys
d = open(sys.argv[1], 'rb').read()
print(' '.join('%08x' % struct.unpack_from('<I', d, i)[0] for i in range(0, len(d), 4)))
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
  ok "$name compiles (rc=0)"
  local got
  got="$(words_of_out "$TMP/$name.out")"
  if [ "$got" = "$expected" ]; then
    ok "$name encoding words: $got"
  else
    bad "$name encoding words: expected [$expected] got [$got]"
  fi
  local bin_hex
  bin_hex="$(words_of_bin "$out")"
  if [ "$bin_hex" = "$expected" ]; then
    ok "$name raw little-endian bytes match ($(wc -c < "$out" | tr -d ' ') bytes)"
  else
    bad "$name raw bytes mismatch: got [$bin_hex]"
  fi
  if python3 -c 'import capstone' >/dev/null 2>&1; then
    local got_dis
    got_dis="$(disasm_of_bin "$out" | tr -d '\r')"
    if [ "$got_dis" = "$disasm_expected" ]; then
      ok "$name capstone disassembly matches expected sequence"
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
  if [ "$rc" -eq 0 ]; then
    bad "$name must fail compilation, got rc=0"
  else
    ok "$name fails compilation (rc=$rc)"
  fi
  if grep -qF -- "$needle" "$TMP/$name.err"; then
    ok "$name named diagnostic: $(cat "$TMP/$name.err")"
  else
    bad "$name diagnostic missing '$needle': $(cat "$TMP/$name.err")"
  fi
  if [ -e "$out" ]; then
    bad "$name produced an output binary despite compile error"
  else
    ok "$name produced no output binary"
  fi
}

echo "== valid fixtures =="
check_valid valid_currentel "d5384240" "mrs x0, currentel"
check_valid valid_context_switch \
  "a9bf53f3 a9bf5bf5 a9bf63f7 a9bf6bf9 a9bf73fb a9bf7bfd a8c17bfd a8c173fb a8c16bf9 a8c163f7 a8c15bf5 a8c153f3 d65f03c0" \
  "stp x19, x20, [sp, #-0x10]!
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
check_valid valid_msr_barrier \
  "d5184201 d50342df d5033b9f d50339bf d5033fdf d4000001 d2800020 d503207f d69f03e0" \
  "msr spsel, x1
msr daifset, #2
dsb ish
dmb ishld
isb
svc #0
mov x0, #1
wfi
eret"

echo "== --kir lowering (FREESTANDING IR for elf.k) =="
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
  if python3 - "$out" <<'PYEOF'
import re, sys
lines = open(sys.argv[1]).read().splitlines()
assert lines[0] == "FREESTANDING", lines[0]
assert re.match(r"^FUNC [A-Za-z_][A-Za-z0-9_]* \d+$", lines[1]), lines[1]
assert lines[2].startswith("ASM "), lines[2]
for w in lines[2].split()[1:]:
    assert re.match(r"^[0-9a-f]{8}$", w), w
assert lines[3] == "END", lines[3]
PYEOF
  then
    ok "$name --kir IR shape valid (FREESTANDING/FUNC/ASM 8-hex/END)"
  else
    bad "$name --kir IR shape invalid"
  fi
}
check_kir valid_currentel
check_kir valid_context_switch
check_kir valid_msr_barrier

rc=0
python3 "$TOOL" "$FIX/invalid_unknown_instruction.k" --kir "$TMP/bad.kir" > /dev/null 2> "$TMP/badkir.err" || rc=$?
if [ "$rc" -ne 0 ] && grep -qF "unknown instruction 'frobnicate'" "$TMP/badkir.err" && [ ! -e "$TMP/bad.kir" ]; then
  ok "invalid fixture --kir fails with named error and no .kir artifact"
else
  bad "invalid fixture --kir behavior: rc=$rc $(cat "$TMP/badkir.err")"
fi

echo "== invalid fixtures =="
check_invalid invalid_bad_register "bad register 'x99'"
check_invalid invalid_unknown_instruction "unknown instruction 'frobnicate'"
check_invalid invalid_bad_binding_unbound "binding mismatch: placeholder '{result}' has no binding"
check_invalid invalid_bad_binding_type "binding mismatch: operand 'result' is an 'in' binding"
check_invalid invalid_bad_binding_count "binding count mismatch: 'stp' expects 2 register operands, got 1"
check_invalid invalid_unused_binding "binding mismatch: binding 'value' is never referenced"

echo "== extra diagnostics (scratch fixtures) =="
cat > "$TMP/scratch_unknown_sysreg.k" <<'EOF'
func f() {
    asm {
        out r = x0
        "mrs {r}, notareg"
    }
}
EOF
rc=0
python3 "$TOOL" "$TMP/scratch_unknown_sysreg.k" --out "$TMP/scratch1.bin" > /dev/null 2> "$TMP/scratch1.err" || rc=$?
if [ "$rc" -ne 0 ] && grep -qF "unknown system register 'notareg'" "$TMP/scratch1.err" && [ ! -e "$TMP/scratch1.bin" ]; then
  ok "unknown system register diagnostic ($(cat "$TMP/scratch1.err"))"
else
  bad "unknown system register diagnostic: rc=$rc $(cat "$TMP/scratch1.err")"
fi

cat > "$TMP/scratch_wfe_wfi.k" <<'EOF'
func f() {
    asm {
        "wfe"
        "wfi"
    }
}
EOF
if python3 "$TOOL" "$TMP/scratch_wfe_wfi.k" --out "$TMP/scratch2.bin" > "$TMP/scratch2.out" 2> "$TMP/scratch2.err"; then
  got="$(words_of_out "$TMP/scratch2.out")"
  if [ "$got" = "d503205f d503207f" ]; then
    ok "wfe/wfi encodings: d503205f d503207f"
  else
    bad "wfe/wfi encodings: got [$got]"
  fi
else
  bad "wfe/wfi fixture failed: $(cat "$TMP/scratch2.err")"
fi

echo "== slice A encoder constant check (source-level) =="
if python3 - "$DIR" <<'PYEOF'
import sys
sys.path.insert(0, sys.argv[1])
import asm_link_aarch64 as a
assert a.YIELD == 0xD503203F, hex(a.YIELD)
assert a.WFE == 0xD503205F, hex(a.WFE)
assert a.WFI == 0xD503207F, hex(a.WFI)
PYEOF
then
  ok "asm_link_aarch64.py wfe/wfi/yield constants fixed (wfe=0xd503205f, wfi=0xd503207f)"
else
  bad "asm_link_aarch64.py wfe/wfi constants"
fi

echo ""
echo "inline-asm tests: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
