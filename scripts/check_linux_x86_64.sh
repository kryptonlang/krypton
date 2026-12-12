#!/usr/bin/env bash
# Validate the native Linux x86-64 compiler payload from clean prefixes.
#
# Mirrors check_linux_aarch64.sh. The Linux x86 frontend emits arch-agnostic
# IR and the host kernel arch wins over HOSTTYPE in k:arch, so probes force
# the x86-64 backend with --x64. On an aarch64 builder, run under qemu-user
# with binfmt_misc registered (or prefix every command with qemu-x86_64).
set -euo pipefail

ROOT="${1:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
cd "$ROOT"

need_exec() {
    [ -x "$1" ] || { echo "missing executable: $1" >&2; exit 1; }
}

need_exec bootstrap/kcc_seed_linux_x86_64
need_exec compiler/linux_x86/kcc-x64
need_exec compiler/linux_x86/elf_host
need_exec compiler/linux_x86/optimize_host
need_exec bootstrap/kcc_driver_linux_x86_64

if command -v file >/dev/null 2>&1; then
    file bootstrap/kcc_seed_linux_x86_64 \
         compiler/linux_x86/kcc-x64 \
         compiler/linux_x86/elf_host \
         compiler/linux_x86/optimize_host \
         bootstrap/kcc_driver_linux_x86_64
fi

seed_ver="$(KRYPTON_ROOT="$ROOT" compiler/linux_x86/kcc-x64 --version 2>&1 | sed -E 's/^kcc version //')"
driver_ver="$(KRYPTON_ROOT="$ROOT" bootstrap/kcc_driver_linux_x86_64 --version 2>&1 | sed -E 's/^kcc version //')"
[[ "$seed_ver" == "$driver_ver" ]] || { echo "version mismatch: $seed_ver != $driver_ver" >&2; exit 1; }
echo "driver/frontend version: $driver_ver"

tmpdir="$(mktemp -d)"
trap 'rm -rf "$tmpdir"' EXIT

printf 'just run { print("x86_64 ok") }\n' > "$tmpdir/hello.k"
KRYPTON_ROOT="$ROOT" bootstrap/kcc_driver_linux_x86_64 \
    --x64 "$tmpdir/hello.k" -o "$tmpdir/hello"
"$tmpdir/hello" | grep -q '^x86_64 ok$'

KRYPTON_ROOT="$ROOT" compiler/linux_x86/kcc-x64 --ir "$tmpdir/hello.k" > "$tmpdir/hello.kir"
KRYPTON_ROOT="$ROOT" compiler/linux_x86/optimize_host "$tmpdir/hello.kir" > "$tmpdir/hello_opt.kir"
KRYPTON_ROOT="$ROOT" compiler/linux_x86/elf_host "$tmpdir/hello_opt.kir" "$tmpdir/hello_opt"
chmod +x "$tmpdir/hello_opt"
"$tmpdir/hello_opt" | grep -q '^x86_64 ok$'

KRYPTON_ROOT="$ROOT" compiler/linux_x86/kcc-x64 --ir tests/test_try_catch.k > "$tmpdir/try.kir"
compiler/linux_x86/elf_host "$tmpdir/try.kir" "$tmpdir/try"
chmod +x "$tmpdir/try"
"$tmpdir/try" | grep -q '^try/catch tests done$'

printf 'just run { print("line=[" + readLine() + "]") }\n' > "$tmpdir/readline.k"
KRYPTON_ROOT="$ROOT" compiler/linux_x86/kcc-x64 --ir "$tmpdir/readline.k" > "$tmpdir/readline.kir"
compiler/linux_x86/elf_host "$tmpdir/readline.kir" "$tmpdir/readline"
chmod +x "$tmpdir/readline"
printf 'native input\n' | "$tmpdir/readline" | grep -q '^line=\[native input\]$'

printf 'FUNC __main__ 0\nPUSH "unhandled"\nTHROW\nEND\n' > "$tmpdir/unhandled.kir"
compiler/linux_x86/elf_host "$tmpdir/unhandled.kir" "$tmpdir/unhandled"
chmod +x "$tmpdir/unhandled"
set +e
"$tmpdir/unhandled" >/dev/null 2>&1
unhandled_rc=$?
set -e
[[ "$unhandled_rc" -eq 1 ]] || { echo "unhandled throw exited $unhandled_rc, expected 1" >&2; exit 1; }

printf 'FUNC __main__ 0\nPUSH 7\nRETURN\nEND\n' > "$tmpdir/status.kir"
compiler/linux_x86/elf_host "$tmpdir/status.kir" "$tmpdir/status"
chmod +x "$tmpdir/status"
set +e
"$tmpdir/status"
status_rc=$?
set -e
[[ "$status_rc" -eq 7 ]] || { echo "main returned $status_rc, expected 7" >&2; exit 1; }

printf 'FUNC library 0\nPUSH 1\nRETURN\nEND\n' > "$tmpdir/library.kir"
compiler/linux_x86/elf_host "$tmpdir/library.kir" "$tmpdir/library"
chmod +x "$tmpdir/library"
"$tmpdir/library"
echo "native driver, optimizer, exception, input, and exit-status pipelines ok"
echo "Linux x86_64 payload is present."
