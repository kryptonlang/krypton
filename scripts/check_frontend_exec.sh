#!/usr/bin/env bash
# Regression: the repo macOS frontend must execute from its repo path.
# A frontend binary carrying com.apple.macl is SIGKILLed at exec (instant
# death, ~2MB RSS, no output) even though its bytes are valid and the same
# file runs from other directories. Fix: sudo xattr -d com.apple.macl on
# compiler/macos_arm64/kcc-arm64 and bootstrap/kcc_seed_macos_aarch64.
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BIN="$ROOT/compiler/macos_arm64/kcc-arm64"
OUT="$("$BIN" --version 2>&1)"
RC=$?
echo "$OUT"
if [ $RC -ne 0 ] || ! printf '%s' "$OUT" | grep -q "kcc version"; then
  echo "FAIL: frontend --version rc=$RC" >&2
  xattr -l "$BIN" 2>/dev/null | sed 's/^/  xattr: /' >&2
  exit 1
fi
echo "PASS: frontend exec ok"
