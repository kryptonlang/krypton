#!/usr/bin/env bash
# build_tarball_linux.sh — build a self-contained Linux release tarball.
#
# Output: releases/krypton-<version>-linux-<arch>.tar.gz
# Extract + run ./install.sh to put `kcc` on PATH. Prebuilt binaries, no
# clone, no rebuild, no C compiler. Version is read from `kcc --version`.
set -euo pipefail
cd "$(dirname "$0")/.."

ARCH="${KRYPTON_ARCH:-$(uname -m)}"
[[ "$ARCH" == "amd64" ]] && ARCH=x86_64
[[ "$ARCH" == "x86_64" || "$ARCH" == "aarch64" ]] || {
  echo "build_tarball_linux: unsupported target architecture '$ARCH'" >&2
  exit 1
}
# Cross-arch builds (e.g. staging the x86_64 tarball on an aarch64 builder)
# run the target binaries under qemu user-mode. Same-arch builds run native.
HOST_ARCH="$(uname -m)"
[[ "$HOST_ARCH" == "amd64" ]] && HOST_ARCH=x86_64
EMU_CMD=()
if [[ "$ARCH" != "$HOST_ARCH" ]]; then
  EMU="qemu-${ARCH}"
  command -v "$EMU" >/dev/null 2>&1 || {
    echo "build_tarball_linux: need $EMU to build $ARCH on $HOST_ARCH" >&2
    exit 1
  }
  EMU_CMD=("$EMU")
fi
DRIVER="bootstrap/kcc_driver_linux_${ARCH}"
[[ -x "$DRIVER" ]] || { echo "build_tarball_linux: missing $DRIVER (run build.sh)"; exit 1; }

VERSION=$(KRYPTON_ROOT="$PWD" "${EMU_CMD[@]}" "./$DRIVER" --version 2>&1 | sed -E 's/^kcc version //;s/[[:space:]].*$//')
[[ -n "$VERSION" ]] || { echo "build_tarball_linux: could not detect version"; exit 1; }
if [[ "$ARCH" == "aarch64" ]]; then
  FE="compiler/linux_aarch64/kcc-aarch64"
else
  FE="compiler/linux_x86/kcc-x64"
fi
FE_VERSION=$(KRYPTON_ROOT="$PWD" "${EMU_CMD[@]}" "$FE" --version 2>&1 | sed -E 's/^kcc version //;s/[[:space:]].*$//')
[[ "$FE_VERSION" == "$VERSION" ]] || {
  echo "build_tarball_linux: driver/frontend version mismatch ($VERSION != $FE_VERSION)" >&2
  exit 1
}

NAME="krypton-${VERSION}-linux-${ARCH}"
STAGE=$(mktemp -d); ROOT="$STAGE/$NAME"
trap 'rm -rf "$STAGE"' EXIT
mkdir -p "$ROOT"

echo "staging payload for $NAME ..."
# Driver + FE/backend seeds (the runtime toolchain)
install -D -m0755 "$DRIVER"                          "$ROOT/$DRIVER"
install -D -m0755 "bootstrap/kcc_seed_linux_${ARCH}" "$ROOT/bootstrap/kcc_seed_linux_${ARCH}"
[[ -f bootstrap/elf_host_linux_${ARCH} ]] && install -D -m0755 "bootstrap/elf_host_linux_${ARCH}" "$ROOT/bootstrap/elf_host_linux_${ARCH}"
[[ -f bootstrap/optimize_host_linux_${ARCH} ]] && install -D -m0755 "bootstrap/optimize_host_linux_${ARCH}" "$ROOT/bootstrap/optimize_host_linux_${ARCH}"
# x86 backend + FE (driver resolves root via compiler/linux_x86/kcc-x64)
install -D -m0755 compiler/linux_x86/kcc-x64   "$ROOT/compiler/linux_x86/kcc-x64"
install -D -m0755 compiler/linux_x86/elf_host  "$ROOT/compiler/linux_x86/elf_host"
install -D -m0755 compiler/linux_x86/optimize_host "$ROOT/compiler/linux_x86/optimize_host"
install -D -m0644 compiler/linux_x86/elf.k     "$ROOT/compiler/linux_x86/elf.k"
# Keep the prebuilt hosts newer than their sources. `install` stamps the
# source copy after the host, which otherwise makes the driver self-host a
# fresh host on the first compile after every clean install (minutes of work
# and a needless dependency on the seed path).
touch "$ROOT/compiler/linux_x86/elf_host" "$ROOT/compiler/linux_x86/optimize_host"
# aarch64 frontend + backend, and the x86-hosted cross emitter so
# `kcc --aarch64` works out of the box from either tarball.
if [[ -d compiler/linux_aarch64 ]]; then
  install -D -m0755 compiler/linux_aarch64/kcc-aarch64   "$ROOT/compiler/linux_aarch64/kcc-aarch64"
  install -D -m0755 compiler/linux_aarch64/elf_host      "$ROOT/compiler/linux_aarch64/elf_host"
  install -D -m0755 compiler/linux_aarch64/elf_host_x86  "$ROOT/compiler/linux_aarch64/elf_host_x86"
  install -D -m0755 compiler/linux_aarch64/optimize_host "$ROOT/compiler/linux_aarch64/optimize_host"
  install -D -m0644 compiler/linux_aarch64/elf.k         "$ROOT/compiler/linux_aarch64/elf.k"
  touch "$ROOT/compiler/linux_aarch64/elf_host" "$ROOT/compiler/linux_aarch64/optimize_host"
fi
# Compiler sources
install -D -m0644 compiler/compile.k  "$ROOT/compiler/compile.k"
[[ -f compiler/optimize.k ]] && install -D -m0644 compiler/optimize.k "$ROOT/compiler/optimize.k"
# kweb — Krypton Web Framework CLI. Build a native Linux ELF from kweb/kweb.htk
# with the just-staged toolchain (no C compiler). k:htmk/k:server/k:fs compile
# in; stdlib + headers are bundled below for any runtime import.
if [[ -f kweb/kweb.htk ]]; then
  echo "building kweb (kweb/kweb.htk -> native ELF) ..."
  if [[ "$ARCH" == "aarch64" ]]; then
    KWEB_KCC="compiler/linux_aarch64/kcc-aarch64"
    KWEB_ELF="compiler/linux_aarch64/elf_host"
  else
    KWEB_KCC="compiler/linux_x86/kcc-x64"
    KWEB_ELF="compiler/linux_x86/elf_host"
  fi
  mkdir -p "$ROOT/web"
  KWIR=$(mktemp /tmp/_kweb_XXXXXX.ir)
  if KRYPTON_ROOT="$PWD" "${EMU_CMD[@]}" "$KWEB_KCC" --ir kweb/kweb.htk > "$KWIR" 2>/dev/null \
     && [[ -s "$KWIR" ]] \
     && "${EMU_CMD[@]}" "$KWEB_ELF" "$KWIR" "$ROOT/web/kweb" 2>/dev/null; then
    chmod 0755 "$ROOT/web/kweb"
    install -D -m0644 kweb/kweb.htk "$ROOT/web/kweb.htk"
    echo "  bundled web/kweb ($(wc -c < "$ROOT/web/kweb") bytes)"
  else
    echo "build_tarball_linux: WARNING — kweb build failed, shipping without kweb" >&2
  fi
  rm -f "$KWIR"
fi
# Runtime support trees the FE/programs need
cp -R stdlib  "$ROOT/stdlib"
cp -R headers "$ROOT/headers"
[[ -d examples ]] && cp -R examples "$ROOT/examples"
[[ -f LICENSE ]] && cp LICENSE "$ROOT/LICENSE"
find "$ROOT" -type f -name '*.k' -exec chmod 0644 {} \;

# Self-contained installer (symlink only — binaries are prebuilt)
cat > "$ROOT/install.sh" <<'INST'
#!/usr/bin/env bash
# Krypton Linux installer — symlinks kcc into PATH. No build, no C.
set -euo pipefail
PREFIX="${1:-/usr/local/krypton}"
# Default BINDIR follows the prefix when a custom prefix is given, so
# `./install.sh /opt/krypton` stays self-contained instead of writing
# /usr/local/bin (which needs root and leaks beyond the prefix).
if [[ $# -gt 0 ]]; then
  BIN="${BINDIR:-$PREFIX/bin}"
else
  BIN="${BINDIR:-/usr/local/bin}"
fi
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ARCH="${KRYPTON_ARCH:-$(uname -m)}"
[[ "$ARCH" == "amd64" ]] && ARCH=x86_64
[[ "$ARCH" == "x86_64" || "$ARCH" == "aarch64" ]] || {
  echo "install.sh: unsupported target architecture '$ARCH'" >&2
  exit 1
}
SUDO=""; [[ -w "$(dirname "$PREFIX")" && -w "$(dirname "$BIN")" ]] || SUDO="sudo"
echo "installing Krypton to $PREFIX ..."
$SUDO rm -rf "$PREFIX"; $SUDO mkdir -p "$PREFIX"; $SUDO cp -R "$HERE"/. "$PREFIX"/
# Keep prebuilt backend hosts newer than their sources so the first compile
# after install does not self-host a rebuild (cp -R restamps mtimes).
$SUDO touch "$PREFIX/compiler/linux_x86/elf_host" "$PREFIX/compiler/linux_x86/optimize_host" 2>/dev/null || true
if [[ -d "$PREFIX/compiler/linux_aarch64" ]]; then
  $SUDO touch "$PREFIX/compiler/linux_aarch64/elf_host" "$PREFIX/compiler/linux_aarch64/optimize_host" 2>/dev/null || true
fi
$SUDO mkdir -p "$BIN"
$SUDO ln -sf "$PREFIX/bootstrap/kcc_driver_linux_${ARCH}" "$BIN/kcc"
# kweb (Krypton Web Framework) — native ELF, wrapped so KRYPTON_ROOT resolves
# stdlib/headers (kweb build shells out to kcc).
if [[ -f "$PREFIX/web/kweb" ]]; then
  $SUDO tee "$BIN/kweb" >/dev/null <<KWEB
#!/usr/bin/env bash
export KRYPTON_ROOT="$PREFIX"
exec "$PREFIX/web/kweb" "\$@"
KWEB
  $SUDO chmod 0755 "$BIN/kweb"
fi
echo "done. 'kcc --version':"; KRYPTON_ROOT="$PREFIX" "$BIN/kcc" --version
INST
chmod 0755 "$ROOT/install.sh"

cat > "$ROOT/README.txt" <<RME
Krypton ${VERSION} — Linux ${ARCH}
Install:  ./install.sh                (kcc -> /usr/local/bin)
          ./install.sh /opt/krypton   (self-contained: kcc -> /opt/krypton/bin)
Use:      kcc hello.k -o hello && ./hello
          kcc --aarch64 hello.k -o hello   (native on aarch64, cross from x86-64)
          kcc --version
          kweb init mysite                 (Krypton Web Framework CLI)
No C compiler, no clone needed — prebuilt static binaries.
RME

# Make every prebuilt binary NEWER than the .k sources so the driver never
# triggers its (slow) elf_host self-host rebuild on first run after extract.
find "$ROOT" -type f \( -name elf_host -o -name "kcc-*" -o -name "kcc_*" -o -name "optimize_host*" \) -exec touch {} +
sleep 1; find "$ROOT" -type f \( -name elf_host -o -name "kcc-*" -o -name "kcc_*" -o -name "optimize_host*" \) -exec touch {} +

OUT="releases/${NAME}.tar.gz"
mkdir -p releases
tar -czf "$OUT" -C "$STAGE" "$NAME"
sha256sum "$OUT" > "$OUT.sha256"
echo "wrote $OUT ($(du -h "$OUT" | cut -f1))"
echo "wrote $OUT.sha256"
