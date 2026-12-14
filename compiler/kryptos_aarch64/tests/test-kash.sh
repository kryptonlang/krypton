#!/usr/bin/env bash
# test-kash.sh — acceptance tests for the Kryptos KASH interpreter phase 1.
# Covers: dot linking (&.field), the & pipe, sh/POSIX aliases, and the
# KUDO /etc/shadow denial (read + write, absolute + relative, fail-closed).
set -euo pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
REPO="$(cd "$DIR/../.." && pwd)"
KR="$REPO/kr"

TDIR="${TMPDIR:-/tmp}"; TDIR="${TDIR%/}"
WORK="$(mktemp -d "$TDIR/kash-test.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT
mkdir -p "$WORK/sub"
printf 'alpha\nbeta\ngamma\n' > "$WORK/notes.txt"

run_kash() {
  # $1 = script file; combined stdout+stderr on stdout
  KRYPTON_ROOT="$REPO" timeout 600 "$KR" "$DIR/kash.k" "$1" 2>&1 | grep -v 'objk:\|macho_arm64_self:\|_setenv\] across\|_getenv\] across' || true
}

fail() { echo "FAIL: $1" >&2; exit 1; }
pass() { echo "PASS: $1"; }

# ── 1. dot linking + & pipe (exact examples) ────────────────────────────────
cat > "$WORK/t1.ks" <<EOF
let data = [{"name":"ana","active":true},{"name":"bob","active":false},{"name":"cara","active":true}]
data.filter(&.active).map(&.name)
data.count()
data.filter(&.active).count()
data.map(&.name).join(",")
echo hello & upper & print
"aBc" & lower & print
EOF
OUT="$(run_kash "$WORK/t1.ks")"
echo "$OUT" | grep -qx '\["ana","cara"\]' || fail "dot chain filter/map: $OUT"
pass "data.filter(&.active).map(&.name) -> [\"ana\",\"cara\"]"
echo "$OUT" | grep -qx '3' || fail "count: $OUT"
echo "$OUT" | grep -qx '2' || fail "filter count: $OUT"
echo "$OUT" | grep -qx 'ana,bob,cara' || fail "map join: $OUT"
pass "count / join"
echo "$OUT" | grep -qx 'HELLO' || fail "& pipe upper: $OUT"
echo "$OUT" | grep -qx 'abc' || fail "& pipe lower: $OUT"
pass "echo hello & upper & print / \"aBc\" & lower & print"

# ── 2. sh/POSIX aliases + file ops ──────────────────────────────────────────
cat > "$WORK/t2.ks" <<EOF
cd $WORK
pwd
ls
cat notes.txt
mkdir made
touch made/f.txt
cp notes.txt made/copy.txt
mv made/copy.txt made/moved.txt
ls made
rm made/moved.txt
export KASH_PROBE=zz9
env & grep:KASH_PROBE & print
which ls
whoami
head notes.txt
wc notes.txt
EOF
OUT="$(run_kash "$WORK/t2.ks")"
echo "$OUT" | grep -Fqx "$WORK" || fail "cd/pwd: $OUT"
echo "$OUT" | grep -qx 'notes.txt' || fail "ls/cat: $OUT"
echo "$OUT" | grep -qx 'alpha' || fail "cat content: $OUT"
echo "$OUT" | grep -qx 'f.txt' || fail "mkdir/touch/cp/mv/ls: $OUT"
[ -f "$WORK/made/f.txt" ] || fail "touch created file missing"
[ ! -e "$WORK/made/moved.txt" ] || fail "rm did not remove"
[ ! -e "$WORK/made/copy.txt" ] || fail "mv left source"
echo "$OUT" | grep -qx 'KASH_PROBE=zz9' || fail "export/env: $OUT"
echo "$OUT" | grep -q '/ls' || fail "which ls: $OUT"
echo "$OUT" | grep -qx 'alpha' || fail "head: $OUT"
echo "$OUT" | grep -Eq '^[ ]*3 ' || fail "wc: $OUT"
pass "aliases: cd pwd ls cat mkdir touch cp mv rm export env which whoami head wc"

# ── 3. KUDO denial: /etc/shadow read + write (absolute and relative) ───────
cat > "$WORK/t3.ks" <<EOF
cd $WORK/sub
cat /etc/shadow
cat /etc/../etc/shadow
cp /etc/shadow stolen.txt
touch /etc/shadow
cat notes.txt
EOF
OUT="$(run_kash "$WORK/t3.ks")"
READS="$(echo "$OUT" | grep -c 'KUDO denied read: /etc/shadow' || true)"
WRITES="$(echo "$OUT" | grep -c 'KUDO denied write: /etc/shadow' || true)"
[ "$READS" = "3" ] || fail "expected 3 denied reads, got $READS: $OUT"
[ "$WRITES" = "1" ] || fail "expected 1 denied write, got $WRITES: $OUT"
echo "$OUT" | grep -q 'root:' && fail "shadow content leaked!" || true
[ ! -e "$WORK/sub/stolen.txt" ] && [ ! -e "$WORK/stolen.txt" ] || fail "denied cp still wrote a file"
pass "KUDO: /etc/shadow denied (3 reads incl. /etc/../etc/shadow normalization, 1 write), fail-closed, no leak"

# ── 4. Thompson seam fails closed (not implemented, never claimed) ─────────
OUT="$(KRYPTON_ROOT="$REPO" KASH_KERNEL=thompson timeout 600 "$KR" "$DIR/kash.k" -c 'cat notes.txt' 2>&1 | grep -v 'objk:\|macho_arm64_self:\|across' || true)"
echo "$OUT" | grep -q 'Thompson kernel seam not implemented' || fail "thompson seam should fail closed: $OUT"
pass "syscall seam: KASH_KERNEL=thompson fails closed (stub, documented)"

echo "ALL KASH TESTS PASSED"
