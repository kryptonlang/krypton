#!/usr/bin/env bash
# kr_smoke.sh — smoke matrix for the kr script runner + k:script stdlib.
#
# Exercises: --version, top-level script, shebang execution, -c, stdin,
# exit-code propagation, --clear-cache + cache reuse, KR_NO_CACHE,
# accumulating REPL, and the k:script exercise (tests/test_script_k.k).
# macOS-specific paths covered: shasum fallback when sha256sum is absent
# from PATH, BSD mktemp/readlink behaviour.
#
# Usage:  tests/kr_smoke.sh           (from anywhere; resolves repo root)
# Exit:   0 = all sections passed, 1 = at least one failure.
# Note: sections print the driver banner ("macho_arm64_self: wrote ..." /
# "elf_host: wrote ...") on stderr — that is kcc progress output, not a
# failure. Compiles take a few seconds each on first run (cached after).

set -u
ROOT="$(cd -P "$(dirname "$0")/.." && pwd)"
KR="$ROOT/kr"
TMPD="$(mktemp -d "${TMPDIR:-/tmp}/kr_smoke_XXXXXX")"
trap 'rm -rf "$TMPD"' EXIT
FAIL=0

section() { printf '\n== %s\n' "$1"; }
ok()      { printf '[PASS] %s\n' "$1"; }
bad()     { printf '[FAIL] %s\n' "$1"; FAIL=1; }

export PATH="$ROOT:$PATH"

section "--version"
if "$KR" --version 2>/dev/null | grep -q "cache:"; then ok version; else bad version; fi

section "--help / -h"
out=$(timeout 60 "$KR" --help 2>/dev/null); rc=$?
if [ "$rc" -eq 0 ] && printf '%s' "$out" | grep -q "KryptScript runner"; then ok help; else bad "help (rc=$rc)"; fi
out=$(timeout 60 "$KR" -h 2>/dev/null); rc=$?
if [ "$rc" -eq 0 ] && printf '%s' "$out" | grep -q "Usage:"; then ok "-h"; else bad "-h (rc=$rc)"; fi

section "top-level script + args"
printf 'print("hi " + arg(0))\n' > "$TMPD/t1.ks"
out=$(timeout 300 "$KR" "$TMPD/t1.ks" world 2>/dev/null); rc=$?
if [ "$rc" -eq 0 ] && [ "$out" = "hi world" ]; then ok top-level; else bad "top-level (rc=$rc out=$out)"; fi

section "shebang execution"
printf '#!/usr/bin/env kr\nprint("shebang " + arg(0))\n' > "$TMPD/t2.ks"
chmod +x "$TMPD/t2.ks"
out=$(timeout 300 "$TMPD/t2.ks" fromshebang 2>/dev/null); rc=$?
if [ "$rc" -eq 0 ] && [ "$out" = "shebang fromshebang" ]; then ok shebang; else bad "shebang (rc=$rc out=$out)"; fi

section "-c one-liner"
out=$(timeout 300 "$KR" -c 'print("hi " + arg(0))' world 2>/dev/null); rc=$?
if [ "$rc" -eq 0 ] && [ "$out" = "hi world" ]; then ok "-c"; else bad "-c (rc=$rc out=$out)"; fi

section "stdin script"
out=$(printf 'print("from stdin " + arg(0))\n' | timeout 300 "$KR" - sourced 2>/dev/null); rc=$?
if [ "$rc" -eq 0 ] && [ "$out" = "from stdin sourced" ]; then ok stdin; else bad "stdin (rc=$rc out=$out)"; fi

section "exit code propagation"
printf 'exit(3)\n' > "$TMPD/t3.ks"
timeout 300 "$KR" "$TMPD/t3.ks" >/dev/null 2>&1; rc=$?
if [ "$rc" -eq 3 ]; then ok exit-code; else bad "exit-code (rc=$rc)"; fi

section "cache: clear + reuse + KR_NO_CACHE"
"$KR" --clear-cache >/dev/null 2>&1
timeout 300 "$KR" "$TMPD/t1.ks" world >/dev/null 2>&1; rc1=$?
timeout 300 "$KR" "$TMPD/t1.ks" world >/dev/null 2>&1; rc2=$?
KR_NO_CACHE=1 timeout 300 "$KR" "$TMPD/t1.ks" world >/dev/null 2>&1; rc3=$?
if [ "$rc1" -eq 0 ] && [ "$rc2" -eq 0 ] && [ "$rc3" -eq 0 ]; then ok cache; else bad "cache (rc=$rc1/$rc2/$rc3)"; fi

section "REPL (accumulating state)"
out=$(printf 'let x = 41\nprint(x + 1)\n:q\n' | timeout 300 "$KR" 2>/dev/null); rc=$?
case "$out" in *42*) ok repl ;; *) bad "repl (rc=$rc out=$out)" ;; esac

section "cache hash fallback (shasum when sha256sum absent from PATH)"
if command -v shasum >/dev/null 2>&1 && [ -x /bin/bash ]; then
    # Restricted PATH hides /sbin/sha256sum (macOS) / coreutils sha256sum
    # may still be found via /usr/bin on some Linux images — treat
    # "unknown" as pass when sha256sum remains visible.
    if env -i PATH=/usr/bin:/bin HOME="$HOME" TMPDIR="${TMPDIR:-/tmp}" "$KR" --version >/dev/null 2>&1 \
       && ! env -i PATH=/usr/bin:/bin sh -c 'command -v sha256sum' >/dev/null 2>&1; then
        out=$(env -i PATH=/usr/bin:/bin HOME="$HOME" TMPDIR="${TMPDIR:-/tmp}" timeout 300 "$KR" "$TMPD/t1.ks" world 2>/dev/null); rc=$?
        if [ "$rc" -eq 0 ] && [ "$out" = "hi world" ]; then ok shasum-fallback; else bad "shasum-fallback (rc=$rc out=$out)"; fi
    else
        printf '[SKIP] sha256sum still on restricted PATH (fallback not exercised)\n'
    fi
else
    printf '[SKIP] shasum not available\n'
fi

section "k:script exercise (tests/test_script_k.k)"
out=$(timeout 600 "$KR" "$ROOT/tests/test_script_k.k" --force --mode=fast alpha 2>/dev/null); rc=$?
printf '%s\n' "$out" | tail -3
if [ "$rc" -eq 0 ] && printf '%s' "$out" | grep -q "script-mac-ok"; then ok script-k; else bad "script-k (rc=$rc)"; fi

section "result"
if [ "$FAIL" -eq 0 ]; then echo "kr-smoke-ok"; else echo "kr-smoke-FAILED"; fi
exit "$FAIL"
