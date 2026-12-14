#!/usr/bin/env bash
# build-kryptos.sh — build the separate Kryptos compiler from this copy.
#
# Builds ONLY compiler/kryptos_aarch64/ artifacts. The Linux compiler
# (compiler/linux_aarch64/) is never touched.
#
# On macOS arm64 (dev host): frontend IR from elf.k -> Mach-O host tool
# (elf_host_kryptos_macos, gitignored build artifact), then proves it by
# emitting a hello-world aarch64 ELF. The prebuilt Linux-target binaries
# in this directory (elf_host, kcc-aarch64, ...) are the copied payload
# for running on Kryptos/Linux aarch64 itself.
set -euo pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd "$DIR/../.." && pwd)"
cd "$REPO"

TMP="${TMPDIR:-/tmp}/kryptos-build.$$"
mkdir -p "$TMP"
trap 'rm -rf "$TMP"' EXIT

case "$(uname -s)/$(uname -m)" in
Darwin/arm64|Darwin/aarch64)
  FE="compiler/macos_arm64/kcc-arm64"
  MACHO="bootstrap/macho_host_macos_aarch64"
  echo "[kryptos] frontend IR: elf.k"
  "$FE" --ir "$DIR/elf.k" > "$TMP/elf.kir"
  echo "[kryptos] building host tool: elf_host_kryptos_macos"
  "$MACHO" --ir "$TMP/elf.kir" "$DIR/elf_host_kryptos_macos"
  chmod +x "$DIR/elf_host_kryptos_macos"
  echo "[kryptos] emit proof: hello aarch64 ELF"
  printf 'just run { print("kryptos hello") }\n' > "$TMP/hello.k"
  "$FE" --ir "$TMP/hello.k" > "$TMP/hello.kir"
  "$DIR/elf_host_kryptos_macos" "$TMP/hello.kir" "$TMP/hello.elf"
  file "$TMP/hello.elf"
  file "$TMP/hello.elf" | grep -q 'ELF 64-bit.*ARM aarch64' \
    || { echo "kryptos build proof FAILED: not an aarch64 ELF" >&2; exit 1; }
  echo "[kryptos] OK: $DIR/elf_host_kryptos_macos built from elf.k; hello ELF valid aarch64"
  ;;
Linux/aarch64|Linux/arm64)
  # On Kryptos/Linux aarch64 the copied payload IS the compiler.
  for f in elf_host kcc-aarch64 optimize_host; do
    [ -x "$DIR/$f" ] || { echo "missing Kryptos payload: $DIR/$f" >&2; exit 1; }
  done
  echo "[kryptos] payload present on Linux aarch64; rebuilding elf_host from elf.k"
  KRYPTON_ROOT="$REPO" "$DIR/kcc-aarch64" --ir "$DIR/elf.k" > "$TMP/elf.kir"
  "$DIR/optimize_host" "$TMP/elf.kir" > "$TMP/elf_opt.kir" || cp "$TMP/elf.kir" "$TMP/elf_opt.kir"
  "$DIR/elf_host" "$TMP/elf_opt.kir" "$TMP/elf_host_new"
  chmod +x "$TMP/elf_host_new"
  echo "[kryptos] OK: rebuilt $TMP/elf_host_new from elf.k (install manually after review)"
  ;;
*)
  echo "unsupported host for kryptos build: $(uname -s)/$(uname -m)" >&2
  exit 1
  ;;
esac
