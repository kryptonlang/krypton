#!/usr/bin/env bash
# test-threads.sh — Kryptos threads Slice 1 verification.
# Builds the Kryptos host tool from elf.k, emits the Slice 1 test ELF,
# verifies structure (ELF aarch64 + disassembly), and EXECUTES it when a
# qemu-aarch64 user-mode runner is available; otherwise reports skip-exec
# with the exact reason (never claims execution that did not happen).
set -euo pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
REPO="$(cd "$DIR/../.." && pwd)"
cd "$REPO"

TMP="${TMPDIR:-/tmp}/kryptos-threads.$$"
mkdir -p "$TMP"
trap 'rm -rf "$TMP"' EXIT

echo "[threads] building Kryptos host tool from elf.k"
timeout 1200 bash "$DIR/build-kryptos.sh" 2>&1 | tail -n 3

HOST="$DIR/elf_host_kryptos_macos"
[ -x "$HOST" ] || HOST="$DIR/elf_host"

echo "[threads] emitting Slice 1 test ELF"
compiler/macos_arm64/kcc-arm64 --ir "$DIR/tests/test_threads_slice1.k" > "$TMP/slice1.kir"
"$HOST" "$TMP/slice1.kir" "$TMP/slice1.elf"
chmod +x "$TMP/slice1.elf"
file "$TMP/slice1.elf"
file "$TMP/slice1.elf" | grep -q 'ELF 64-bit.*ARM aarch64' || { echo "FAIL: not aarch64 ELF"; exit 1; }

echo "[threads] disassembly checks via Capstone (sectionless ELF payload)"
dd if="$TMP/slice1.elf" of="$TMP/payload.bin" bs=1 skip=120 2>/dev/null
if python3 -c 'import capstone' 2>/dev/null; then
  python3 "$DIR/tests/disasm_check.py" "$TMP/payload.bin" > "$TMP/slice1.dis"
  for pat in ldaxr stlxr blr; do
    c="$(grep -c " $pat " "$TMP/slice1.dis" || true)"
    echo "  $pat: $c"
    [ "$c" -ge 1 ] || { echo "FAIL: $pat not found in emitted ELF disassembly"; exit 1; }
  done
  grep -q 'mov sp, x9' "$TMP/slice1.dis" || { echo "FAIL: child sp setup (mov sp,x9) not found"; exit 1; }
  echo "  mov sp,x9 (per-thread stack): present"
  echo "[threads] PASS: atomic/thread instructions present in emitted ELF"
else
  echo "[threads] WARN: python3 capstone unavailable; disassembly check skipped"
fi

echo "[threads] emitting Slice 2 test ELF"
compiler/macos_arm64/kcc-arm64 --ir "$DIR/tests/test_threads_slice2.k" > "$TMP/slice2.kir"
"$HOST" "$TMP/slice2.kir" "$TMP/slice2.elf"
chmod +x "$TMP/slice2.elf"
file "$TMP/slice2.elf"
file "$TMP/slice2.elf" | grep -q 'ELF 64-bit.*ARM aarch64' || { echo "FAIL: slice2 not aarch64 ELF"; exit 1; }
dd if="$TMP/slice2.elf" of="$TMP/payload2.bin" bs=1 skip=120 2>/dev/null
if python3 -c 'import capstone' 2>/dev/null; then
  python3 "$DIR/tests/disasm_check.py" "$TMP/payload2.bin" > "$TMP/slice2.dis"
  for pat in ldaxr stlxr; do
    c="$(grep -c " $pat " "$TMP/slice2.dis" || true)"
    echo "  slice2 $pat: $c"
    [ "$c" -ge 3 ] || { echo "FAIL: slice2 $pat count $c < 3"; exit 1; }
  done
  c="$(grep -c ' blr ' "$TMP/slice2.dis" || true)"
  echo "  slice2 blr: $c"
  [ "$c" -ge 2 ] || { echo "FAIL: slice2 blr count $c < 2 (spawn + spawn2 trampolines)"; exit 1; }
  grep -q 'mov sp, x9' "$TMP/slice2.dis" || { echo "FAIL: slice2 mov sp,x9 not found"; exit 1; }
  grep -q 'x8, #0xd7' "$TMP/slice2.dis" || { echo "FAIL: slice2 munmap svc (215) not found"; exit 1; }
  echo "  slice2 mov sp,x9 + munmap(215): present"
  echo "[threads] PASS: Slice 2 instructions present in emitted ELF"
fi

echo "[threads] emitting Slice 3 test ELF"
compiler/macos_arm64/kcc-arm64 --ir "$DIR/tests/test_threads_slice3.k" > "$TMP/slice3.kir"
"$HOST" "$TMP/slice3.kir" "$TMP/slice3.elf"
chmod +x "$TMP/slice3.elf"
file "$TMP/slice3.elf"
file "$TMP/slice3.elf" | grep -q 'ELF 64-bit.*ARM aarch64' || { echo "FAIL: slice3 not aarch64 ELF"; exit 1; }
dd if="$TMP/slice3.elf" of="$TMP/payload3.bin" bs=1 skip=120 2>/dev/null
if python3 -c 'import capstone' 2>/dev/null; then
  python3 "$DIR/tests/disasm_check.py" "$TMP/payload3.bin" > "$TMP/slice3.dis"
  c="$(grep -c ' ldaxr ' "$TMP/slice3.dis" || true)"
  echo "  slice3 ldaxr: $c (wrapper GC lock + 3 atomic helpers)"
  [ "$c" -ge 4 ] || { echo "FAIL: slice3 ldaxr count $c < 4"; exit 1; }
  grep -q 'mov x22, x9' "$TMP/slice3.dis" || { echo "FAIL: slice3 trampoline x22 swap not found"; exit 1; }
  grep -q 'x8, #0xd7' "$TMP/slice3.dis" || { echo "FAIL: slice3 munmap svc not found"; exit 1; }
  grep -q 'mov sp, x9' "$TMP/slice3.dis" || { echo "FAIL: slice3 mov sp,x9 not found"; exit 1; }
  echo "  slice3 trampoline x22/cell swap + munmap: present"
  echo "[threads] PASS: Slice 3 instructions present in emitted ELF"
fi

echo "[threads] emitting Slice 4 (MPMC channel) test ELF"
compiler/macos_arm64/kcc-arm64 --ir "$DIR/tests/test_threads_slice4.k" > "$TMP/slice4.kir"
"$HOST" "$TMP/slice4.kir" "$TMP/slice4.elf"
chmod +x "$TMP/slice4.elf"
file "$TMP/slice4.elf"
file "$TMP/slice4.elf" | grep -q 'ELF 64-bit.*ARM aarch64' || { echo "FAIL: slice4 not aarch64 ELF"; exit 1; }
dd if="$TMP/slice4.elf" of="$TMP/payload4.bin" bs=1 skip=120 2>/dev/null
if python3 -c 'import capstone' 2>/dev/null; then
  python3 "$DIR/tests/disasm_check.py" "$TMP/payload4.bin" > "$TMP/slice4.dis"
  c="$(grep -c ' svc ' "$TMP/slice4.dis" || true)"
  echo "  slice4 svc sites: $c"
  grep -q 'x8, #0x62' "$TMP/slice4.dis" || { echo "FAIL: slice4 futex (98) not found"; exit 1; }
  grep -q 'mov sp, x9' "$TMP/slice4.dis" || { echo "FAIL: slice4 mov sp,x9 not found"; exit 1; }
  echo "  slice4 futex blocking primitives: present"
  echo "[threads] PASS: Slice 4 channel instructions present in emitted ELF"
fi

echo "[threads] emitting Slice 5 (work queue) test ELF"
compiler/macos_arm64/kcc-arm64 --ir "$DIR/tests/test_threads_slice5.k" > "$TMP/slice5.kir"
"$HOST" "$TMP/slice5.kir" "$TMP/slice5.elf"
chmod +x "$TMP/slice5.elf"
file "$TMP/slice5.elf"
file "$TMP/slice5.elf" | grep -q 'ELF 64-bit.*ARM aarch64' || { echo "FAIL: slice5 not aarch64 ELF"; exit 1; }
dd if="$TMP/slice5.elf" of="$TMP/payload5.bin" bs=1 skip=120 2>/dev/null
if python3 -c 'import capstone' 2>/dev/null; then
  python3 "$DIR/tests/disasm_check.py" "$TMP/payload5.bin" > "$TMP/slice5.dis"
  grep -q 'x8, #0x62' "$TMP/slice5.dis" || { echo "FAIL: slice5 futex (98) not found"; exit 1; }
  grep -q 'mov sp, x9' "$TMP/slice5.dis" || { echo "FAIL: slice5 mov sp,x9 not found"; exit 1; }
  grep -q 'x8, #0xd7' "$TMP/slice5.dis" || { echo "FAIL: slice5 munmap (215) not found"; exit 1; }
  echo "  slice5 futex + per-thread stacks + munmap: present"
  echo "[threads] PASS: Slice 5 work-queue instructions present in emitted ELF"
fi

echo "[threads] emitting Slice 6 (try ops + atomic completion) test ELF"
compiler/macos_arm64/kcc-arm64 --ir "$DIR/tests/test_threads_slice6.k" > "$TMP/slice6.kir"
"$HOST" "$TMP/slice6.kir" "$TMP/slice6.elf"
chmod +x "$TMP/slice6.elf"
file "$TMP/slice6.elf"
file "$TMP/slice6.elf" | grep -q 'ELF 64-bit.*ARM aarch64' || { echo "FAIL: slice6 not aarch64 ELF"; exit 1; }
dd if="$TMP/slice6.elf" of="$TMP/payload6.bin" bs=1 skip=120 2>/dev/null
if python3 -c 'import capstone' 2>/dev/null; then
  python3 "$DIR/tests/disasm_check.py" "$TMP/payload6.bin" > "$TMP/slice6.dis"
  grep -q 'x8, #0x62' "$TMP/slice6.dis" || { echo "FAIL: slice6 futex (98) not found"; exit 1; }
  c="$(grep -c ' ldaxr ' "$TMP/slice6.dis" || true)"
  echo "  slice6 ldaxr: $c (GC lock + atomics + chan locks)"
  [ "$c" -ge 7 ] || { echo "FAIL: slice6 ldaxr count $c < 7"; exit 1; }
  echo "[threads] PASS: Slice 6 try-op/atomic instructions present in emitted ELF"
fi

echo "[threads] emitting Slice 7 (join timeout) test ELF"
compiler/macos_arm64/kcc-arm64 --ir "$DIR/tests/test_threads_slice7.k" > "$TMP/slice7.kir"
"$HOST" "$TMP/slice7.kir" "$TMP/slice7.elf"
chmod +x "$TMP/slice7.elf"
file "$TMP/slice7.elf"
file "$TMP/slice7.elf" | grep -q 'ELF 64-bit.*ARM aarch64' || { echo "FAIL: slice7 not aarch64 ELF"; exit 1; }
dd if="$TMP/slice7.elf" of="$TMP/payload7.bin" bs=1 skip=120 2>/dev/null
if python3 -c 'import capstone' 2>/dev/null; then
  python3 "$DIR/tests/disasm_check.py" "$TMP/payload7.bin" > "$TMP/slice7.dis"
  grep -q 'x8, #0x62' "$TMP/slice7.dis" || { echo "FAIL: slice7 futex (98) not found"; exit 1; }
  grep -q 'udiv' "$TMP/slice7.dis" || { echo "FAIL: slice7 timespec udiv not found"; exit 1; }
  echo "  slice7 futex timed-wait + timespec setup: present"
  echo "[threads] PASS: Slice 7 timed-wait instructions present in emitted ELF"
fi

echo "[threads] emitting Slice 8 (async readable wait) test ELF"
compiler/macos_arm64/kcc-arm64 --ir "$DIR/tests/test_threads_slice8.k" > "$TMP/slice8.kir"
"$HOST" "$TMP/slice8.kir" "$TMP/slice8.elf"
chmod +x "$TMP/slice8.elf"
file "$TMP/slice8.elf"
file "$TMP/slice8.elf" | grep -q 'ELF 64-bit.*ARM aarch64' || { echo "FAIL: slice8 not aarch64 ELF"; exit 1; }
dd if="$TMP/slice8.elf" of="$TMP/payload8.bin" bs=1 skip=120 2>/dev/null
if python3 -c 'import capstone' 2>/dev/null; then
  python3 "$DIR/tests/disasm_check.py" "$TMP/payload8.bin" > "$TMP/slice8.dis"
  grep -q 'x8, #0xcf' "$TMP/slice8.dis" || { echo "FAIL: slice8 recvfrom peek (207) not found"; exit 1; }
  grep -q 'x8, #0x65' "$TMP/slice8.dis" || { echo "FAIL: slice8 nanosleep (101) not found"; exit 1; }
  echo "  slice8 recvfrom-peek + nanosleep async seam: present"
  echo "[threads] PASS: Slice 8 async-wait instructions present in emitted ELF"
fi

if command -v qemu-aarch64 >/dev/null 2>&1; then
  echo "[threads] qemu-aarch64 found — executing Slice 1 test"
  OUT="$(timeout 120 qemu-aarch64 "$TMP/slice1.elf")"
  echo "$OUT"
  echo "$OUT" | grep -qx '6765' || { echo "FAIL: fib thread result"; exit 1; }
  echo "$OUT" | grep -qx '1000' || { echo "FAIL: atomicInc lost updates (expected 1000)"; exit 1; }
  echo "$OUT" | grep -qx 'slice1-done' || { echo "FAIL: GC-pressure loop did not finish"; exit 1; }
  echo "[threads] PASS: spawn/join, atomicInc x1000 exact, GC-pressure loop ok"
  OUT2="$(timeout 120 qemu-aarch64 "$TMP/slice2.elf")"
  echo "$OUT2"
  [ "$(echo "$OUT2" | grep -c '^7$')" = "4" ] || { echo "FAIL: slice2 threadAlloc buf results"; exit 1; }
  echo "$OUT2" | grep -qx '1000' || { echo "FAIL: slice2 atomicAdd lost updates"; exit 1; }
  echo "$OUT2" | grep -qx '1' || { echo "FAIL: slice2 atomicCas exactly-one expected"; exit 1; }
  echo "[threads] PASS: Slice 2 exec (threadAlloc/atomicAdd/atomicCas) ok"
  OUT3="$(timeout 120 qemu-aarch64 "$TMP/slice3.elf")"
  echo "$OUT3"
  [ "$(echo "$OUT3" | grep -c '^7250$')" = "4" ] || { echo "FAIL: slice3 worker GC results"; exit 1; }
  echo "$OUT3" | grep -qx '1000' || { echo "FAIL: slice3 atomicAdd lost updates"; exit 1; }
  echo "$OUT3" | grep -qx 'gc-ok-250' || { echo "FAIL: slice3 main GC after joins"; exit 1; }
  echo "$OUT3" | grep -qx 'slice3-done' || { echo "FAIL: slice3 GC-pressure loop"; exit 1; }
  echo "[threads] PASS: Slice 3 exec (per-thread GC allocation) ok"
  OUT4="$(timeout 120 qemu-aarch64 "$TMP/slice4.elf")"
  echo "$OUT4"
  [ "$(echo "$OUT4" | grep -c '^250$')" = "4" ] || { echo "FAIL: slice4 producers"; exit 1; }
  echo "$OUT4" | grep -qx '1000' || { echo "FAIL: slice4 consumer total count"; exit 1; }
  echo "$OUT4" | grep -qx '1624500' || { echo "FAIL: slice4 MPMC exactly-once total"; exit 1; }
  echo "$OUT4" | grep -qx '\-1' || { echo "FAIL: slice4 close-wake recv must return -1"; exit 1; }
  echo "$OUT4" | grep -qx 'slice4-done' || { echo "FAIL: slice4 completion"; exit 1; }
  echo "[threads] PASS: Slice 4 exec (MPMC channel + close semantics) ok"
  OUT5="$(timeout 120 qemu-aarch64 "$TMP/slice5.elf")"
  echo "$OUT5"
  echo "$OUT5" | grep -qx '100' || { echo "FAIL: slice5 worker job total (exactly-once)"; exit 1; }
  echo "$OUT5" | grep -qx '300' || { echo "FAIL: slice5 atomic total (lost/dup jobs)"; exit 1; }
  echo "$OUT5" | grep -qx 'slice5-done' || { echo "FAIL: slice5 clean shutdown"; exit 1; }
  echo "[threads] PASS: Slice 5 exec (work queue exactly-once + clean shutdown) ok"
  OUT6="$(timeout 120 qemu-aarch64 "$TMP/slice6.elf")"
  echo "$OUT6"
  [ "$(echo "$OUT6" | grep -c '^100$')" = "2" ] || { echo "FAIL: slice6 producer/consumer counts"; exit 1; }
  echo "$OUT6" | grep -qx '4950' || { echo "FAIL: slice6 try-channel total (exactly-once)"; exit 1; }
  echo "$OUT6" | grep -qx '\-1' || { echo "FAIL: slice6 tryrecv empty must be -1"; exit 1; }
  echo "$OUT6" | grep -qx 'slice6-done' || { echo "FAIL: slice6 completion"; exit 1; }
  echo "[threads] PASS: Slice 6 exec (try ops + atomicSwap/Load/Store) ok"
  OUT7="$(timeout 120 qemu-aarch64 "$TMP/slice7.elf")"
  echo "$OUT7"
  echo "$OUT7" | grep -qx '\-2' || { echo "FAIL: slice7 timeout must return -2 first"; exit 1; }
  echo "$OUT7" | grep -qx '77' || { echo "FAIL: slice7 wake-before-deadline result"; exit 1; }
  echo "$OUT7" | grep -qx '\-1' || { echo "FAIL: slice7 null handle must fail closed -1"; exit 1; }
  echo "$OUT7" | grep -qx 'slice7-done' || { echo "FAIL: slice7 completion"; exit 1; }
  echo "[threads] PASS: Slice 7 exec (timed wait timeout/wait/denied) ok"
  OUT8="$(timeout 120 qemu-aarch64 "$TMP/slice8.elf")"
  echo "$OUT8"
  echo "$OUT8" | grep -qx '0' || { echo "FAIL: slice8 initial wait must time out (0)"; exit 1; }
  echo "$OUT8" | grep -qx '1' || { echo "FAIL: slice8 readable must be 1"; exit 1; }
  echo "$OUT8" | grep -qx 'hello' || { echo "FAIL: slice8 payload"; exit 1; }
  [ "$(echo "$OUT8" | grep -c '^\-1$')" = "2" ] || { echo "FAIL: slice8 invalid fd/ms must fail closed -1 twice"; exit 1; }
  echo "$OUT8" | grep -qx 'slice8-done' || { echo "FAIL: slice8 completion"; exit 1; }
  echo "[threads] PASS: Slice 8 exec (aWaitReadable semantics) ok"
else
  echo "[threads] SKIP-EXEC: no qemu-aarch64 user-mode runner on this host;"
  echo "[threads] emitted ELF not executed here. Install qemu-user aarch64"
  echo "[threads] (or run on Kryptos/Linux aarch64) and re-run this script."
fi

echo "THREADS SLICE1 CHECKS DONE"
