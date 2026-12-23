#!/usr/bin/env bash
# build_pe_wrap_e2e.sh — Gate 2 Slice D end-to-end (DEFERRED on disk floor).
# Requires elf_host_kryptos_macos rebuilt from the Slice B/C elf.k. Refuses to
# run against a stale host binary.
#
# Flow:
#   1. lower valid_currentel.k -> FREESTANDING IR, build the freestanding ELF
#   2. take the emitted function code (file offset 120+16 = after synthetic _start)
#   3. wrap it with the 24-byte EFI entry shim into a PE32+ EFI application
#   4. validate all PE/COFF header fields against spec constants + shim words
set -euo pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
R="$(cd "$DIR/../../.." && pwd)"
HOST="$R/compiler/kryptos_aarch64/elf_host_kryptos_macos"
ELF_K="$R/compiler/kryptos_aarch64/elf.k"

if [ ! -x "$HOST" ]; then
  echo "DEFERRED: $HOST missing; rebuild elf_host from elf.k once disk >= 20 GiB."
  exit 2
fi
if [ "$HOST" -ot "$ELF_K" ]; then
  echo "DEFERRED: $HOST is older than elf.k (Slice B/C freestanding emission not built in)."
  echo "Rebuild: bash $R/compiler/kryptos_aarch64/build-kryptos.sh (disk floor >= 20 GiB)."
  exit 2
fi

TMP="$(mktemp -d "${TMPDIR:-/tmp}/krypton-pe-wrap.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

python3 "$DIR/inline_asm_aarch64.py" "$DIR/asm_fixtures/valid_currentel.k" --kir "$TMP/currentel.kir" > /dev/null
"$HOST" "$TMP/currentel.kir" "$TMP/currentel.elf"
python3 - "$TMP/currentel.elf" "$TMP/payload.bin" <<'PYEOF'
import sys
d = open(sys.argv[1], 'rb').read()
assert d[:4] == b'\x7fELF', 'not an ELF'
assert len(d) == 120 + 16 + 20 + 4 + 24, 'unexpected freestanding ELF size %d' % len(d)
open(sys.argv[2], 'wb').write(d[120 + 16:])
PYEOF
python3 "$DIR/uefi_aarch64.py" --payload "$TMP/payload.bin" --entry-offset 0 --out "$TMP/kernel.efi"
python3 "$DIR/uefi_aarch64.py" --check "$TMP/kernel.efi"
python3 - "$TMP/kernel.efi" "$TMP/payload.bin" <<'PYEOF'
import struct, sys
d = open(sys.argv[1], 'rb').read()
payload = open(sys.argv[2], 'rb').read()
assert d[0:2] == b'MZ' and struct.unpack_from('<I', d, 0x3C)[0] == 0x40
assert d[0x40:0x44] == b'PE\0\0'
assert struct.unpack_from('<H', d, 0x44)[0] == 0xAA64
assert struct.unpack_from('<H', d, 0x9C)[0] == 10          # EFI application
assert struct.unpack_from('<I', d, 0x68)[0] == 0x1000      # entry RVA
shim = struct.unpack_from('<6I', d, 0x200)
assert shim == (0xA9BF7BFD, 0x910003FD, 0x94000004, 0xD2800000, 0xA8C17BFD, 0xD65F03C0)
assert d[0x218:0x218 + len(payload)] == payload
assert payload[:4] == struct.pack('<I', 0xD10043FF)       # function prologue: sub sp,sp,#16
print('PASS: PE/EFI image wraps freestanding payload (%d bytes) with entry shim at RVA 0x1000' % len(payload))
PYEOF
file "$TMP/kernel.efi"
