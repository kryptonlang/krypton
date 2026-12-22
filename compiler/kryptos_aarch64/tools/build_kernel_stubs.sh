#!/usr/bin/env bash
# build_kernel_stubs.sh — Gate 2 Slice A build driver.
# Assembles and links the Thompson Kernel aarch64 assembly stubs with the
# kernel's Krypton IR using only this compiler lane's own encoder/linker.
# No Clang, llc, GNU as, or ld is on PATH during the build.
set -euo pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
R="$(cd "$DIR/../../.." && pwd)"
K="/Users/t3m3d/Documents/GitHub/kryptonbytes/Thompson-Kernel"
OUT="${1:-$K/build/kernel.aarch64.elf}"
LOG="${2:-$R/compiler/kryptos_aarch64/tools/kernel_stubs_build.log}"
mkdir -p "$(dirname "$OUT")" "$(dirname "$LOG")"

RLIB="$(mktemp -d "${TMPDIR:-/tmp}/krypton-stubs-path.XXXXXX")"
trap 'rm -rf "$RLIB"' EXIT

ln -sf "$(command -v python3)" "$RLIB/python3"
ln -sf "$R/bootstrap/kcc_driver_macos_aarch64" "$RLIB/kcc_driver_macos_aarch64"
ln -sf "$R/compiler/kryptos_aarch64/elf_host_kryptos_macos" "$RLIB/elf_host_kryptos_macos"
ln -sf "$R/compiler/macos_arm64/kcc-arm64" "$RLIB/kcc-arm64"
ln -sf /bin/sh "$RLIB/sh"
ln -sf /usr/bin/env "$RLIB/env"
ln -sf /usr/bin/uname "$RLIB/uname"
ln -sf /usr/bin/mktemp "$RLIB/mktemp"
ln -sf /bin/mv "$RLIB/mv"
ln -sf /bin/rm "$RLIB/rm"

{
  echo "=== Gate 2 Slice A: PATH-restricted compiler-owned stub build ==="
  echo "PATH=$RLIB"
  echo "allowed tools: $(ls "$RLIB" | tr '\n' ' ')"
  echo "forbidden clang/llc/as/ld present: $(for x in clang llc as ld; do [ -e "$RLIB/$x" ] && echo -n "$x "; done; echo none)"
} > "$LOG"

env -i PATH="$RLIB" HOME="$HOME" TMPDIR="${TMPDIR:-/tmp}" KRYPTON_ROOT="$R" \
  "$RLIB/python3" "$DIR/asm_link_aarch64.py" "$DIR/kernel_stubs_manifest.json" "$OUT" "$LOG" >> "$LOG" 2>&1

echo "=== ELF check ===" >> "$LOG"
file "$OUT" >> "$LOG" 2>&1
echo "=== symbol/section check ===" >> "$LOG"
"$RLIB/python3" - "$OUT" >> "$LOG" 2>&1 <<'PYEOF'
import struct, sys
d = open(sys.argv[1], 'rb').read()
assert d[:4] == b'\x7fELF' and d[4] == 2 and d[5] == 1, 'not little-endian ELF64'
e_machine, = struct.unpack_from('<H', d, 18)
assert e_machine == 0xB7, 'not aarch64 (e_machine=%x)' % e_machine
e_type, = struct.unpack_from('<H', d, 16)
assert e_type == 2, 'not static executable ELF'
e_shoff, = struct.unpack_from('<Q', d, 40)
e_shnum, e_shstrndx = struct.unpack_from('<HH', d, 60)
def sh(i):
    return struct.unpack_from('<IIQQQQIIQQ', d, e_shoff + i*64)
strtab_sh = sh(e_shstrndx)
shstr = d[strtab_sh[4]:strtab_sh[4]+strtab_sh[5]]
secs = {}
for i in range(e_shnum):
    s = sh(i)
    nm = shstr[s[0]:shstr.find(b'\0', s[0])].decode()
    secs[nm] = s
    print('  section %-12s addr=0x%x size=%d' % (nm, s[3], s[5]))
_, sym_sh = [(i, sh(i)) for i in range(e_shnum) if sh(i)[1] == 2][0]
str_sh = sh(sym_sh[6])
strs = d[str_sh[4]:str_sh[4]+str_sh[5]]
syms = {}
for off in range(0, sym_sh[5], 24):
    st_name, st_info, st_other, st_shndx, st_value, st_size = struct.unpack_from('<IBBHQQ', d, sym_sh[4]+off)
    nm = strs[st_name:strs.find(b'\0', st_name)].decode()
    if nm:
        syms[nm] = st_value
for n in ('_start','context_switch','yield','isr_handler','isr_dispatch','krypton_entry','__bss_start','__stack_top','__bss_end'):
    assert n in syms, 'missing symbol %s' % n
    print('  symbol  %-16s = 0x%x' % (n, syms[n]))
assert syms['_start'] == 0x80000, '_start not at expected 0x80000'
for s in ('.text.start','.text','.data','.bss'):
    assert s in secs, 'missing section %s' % s
print('  SYMBOL/SECTION CHECK: PASS')
PYEOF

cat "$LOG"
