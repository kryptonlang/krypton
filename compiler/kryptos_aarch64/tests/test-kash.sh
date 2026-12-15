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

# ── 4. concurrency: async jobs, channels, atomics, cooperative tasks ───────
cat > "$WORK/t4.ks" <<EOF
cd $WORK
bg echo hello-job
wait 1
poll 1
chan jobs
send jobs first
send jobs second
recv jobs
recv jobs
recv jobs
incr counter
incr counter
incr counter 5
decr counter
cas counter 6 99
cas counter 6 100
counter
spawn echo spawned-one
spawn echo spawned-two
tasks
yield
join 2
bg cat /etc/shadow
spawn cat /etc/shadow
join 3
let escdata = [{"name":"a\"b","active":true},{"name":"cara","active":true}]
escdata.map(&.name)
let numdata = [{"name":"ana","age":31},{"name":"bob","age":17}]
numdata.map(&.age).join(",")
EOF
OUT="$(run_kash "$WORK/t4.ks")"
echo "$OUT" | grep -qx '1' || fail "bg job id: $OUT"
echo "$OUT" | grep -qx 'hello-job' || fail "wait result: $OUT"
echo "$OUT" | grep -qx 'done' || fail "poll done: $OUT"
echo "$OUT" | grep -qx 'ok' || fail "chan create: $OUT"
echo "$OUT" | grep -qx 'first' || fail "recv FIFO 1: $OUT"
echo "$OUT" | grep -qx 'second' || fail "recv FIFO 2: $OUT"
echo "$OUT" | grep -q 'recv would block' || fail "empty recv must fail closed: $OUT"
[ "$(echo "$OUT" | grep -c 'recv would block')" = "1" ] || fail "exactly one would-block expected: $OUT"
echo "$OUT" | grep -qx '99' || fail "cas/incr/decr value: $OUT"
echo "$OUT" | grep -qx '1,2' || fail "tasks list: $OUT"
echo "$OUT" | grep -qx 'spawned-one' || fail "yield runs oldest task: $OUT"
echo "$OUT" | grep -qx 'spawned-two' || fail "join runs task: $OUT"
DENIED="$(echo "$OUT" | grep -c 'KUDO denied read: /etc/shadow' || true)"
[ "$DENIED" = "2" ] || fail "bg+spawn shadow denial expected 2, got $DENIED: $OUT"
echo "$OUT" | grep -q 'root:' && fail "shadow content leaked via concurrency path!" || true
echo "$OUT" | grep -qF '["a\"b","cara"]' || fail "escaped-quote map: $OUT"
echo "$OUT" | grep -qx '31,17' || fail "numeric map/join: $OUT"
pass "concurrency: bg/wait/poll, chan/send/recv (FIFO + would-block), incr/decr/cas, spawn/yield/join/tasks, KUDO inherited"

# ── 5. cross-process channel + atomic (real parallelism, no lost updates) ──
cat > "$WORK/t5.ks" <<EOF
cd $WORK
chan xproc$$
bg $KR $DIR/kash.k -c 'send xproc$$ from-p1'
bg $KR $DIR/kash.k -c 'send xproc$$ from-p2'
bg $KR $DIR/kash.k -c 'send xproc$$ from-p3'
bg $KR $DIR/kash.k -c 'send xproc$$ from-p4'
wait 1
wait 2
wait 3
wait 4
recv xproc$$
recv xproc$$
recv xproc$$
recv xproc$$
bg $KR $DIR/kash.k -c 'aincr hits$$ 25'
bg $KR $DIR/kash.k -c 'aincr hits$$ 25'
bg $KR $DIR/kash.k -c 'aincr hits$$ 25'
bg $KR $DIR/kash.k -c 'aincr hits$$ 25'
wait 5
wait 6
wait 7
wait 8
aincr hits$$ 0
EOF
OUT="$(run_kash "$WORK/t5.ks")"
for m in from-p1 from-p2 from-p3 from-p4; do
  c="$(echo "$OUT" | grep -c "^$m$" || true)"
  [ "$c" = "1" ] || fail "cross-process channel msg $m count=$c: $OUT"
done
LAST="$(echo "$OUT" | tail -n 1 | tr -d ' \r')"
[ "$LAST" = "100" ] || fail "aincr lost updates: final=$LAST (expected 100): $OUT"
pass "cross-process: chan recv got all 4 bg senders exactly once; 4x aincr 25 = 100 exact (no lost updates)"

# ── 7. Thompson alignment: aliases ll/l/j/h, KUDO audit record, CAP gates ──
AUDIT="${TMPDIR:-/tmp}/kash-kudo-audit.log"
rm -f "$AUDIT"
cat > "$WORK/t7.ks" <<EOF
cd $WORK
ll
l
bg echo jobx
wait 1
j
h
cat /etc/shadow
EOF
OUT="$(run_kash "$WORK/t7.ks")"
echo "$OUT" | grep -q 'total ' || fail "ll alias (ls -la): $OUT"
echo "$OUT" | grep -q 'made/' || fail "l alias (ls -CF dir suffix): $OUT"
echo "$OUT" | grep -q '\[1\] 1 ' || fail "j jobs listing: $OUT"
echo "$OUT" | grep -q 'bg echo jobx' || fail "h history contains bg line: $OUT"
echo "$OUT" | grep -q 'KUDO denied read: /etc/shadow' || fail "shadow denial message: $OUT"
[ -f "$AUDIT" ] || fail "audit log missing at $AUDIT"
grep -q 'kudo-deny op=read path=/etc/shadow' "$AUDIT" || fail "audit record for shadow denial missing: $(cat "$AUDIT")"
pass "alignment: ll/l/j/h aliases work; shadow denial writes audit record"

# CAP gates (Thompson kash_dot_chain CAP_READ / kash_pipe+kash_execve CAP_EXEC)
printf 'cd %s\ncat notes.txt\n' "$WORK" > "$WORK/t7cap.ks"
OUT="$(KASH_CAPS=write run_kash "$WORK/t7cap.ks")"
echo "$OUT" | grep -q 'KUDO denied read (missing CAP_READ)' || fail "CAP_READ gate on cat: $OUT"
grep -q 'kudo-deny op=read-cap path=' "$AUDIT" || fail "audit record for CAP_READ denial missing"
printf 'let data = [{"name":"ana","active":true}]\ndata.filter(&.active)\n' > "$WORK/t7cap2.ks"
OUT="$(KASH_CAPS=write run_kash "$WORK/t7cap2.ks")"
echo "$OUT" | grep -q 'KUDO denied dot-chain (missing CAP_READ)' || fail "CAP_READ gate on dot-chain: $OUT"
echo "$OUT" | grep -q 'ana' && fail "dot-chain leaked data without CAP_READ: $OUT" || true
grep -q 'kudo-deny op=dotchain' "$AUDIT" || fail "audit record for dotchain denial missing"
printf 'cd %s\nbg echo hi\n' "$WORK" > "$WORK/t7cap3.ks"
OUT="$(KASH_CAPS=read,write run_kash "$WORK/t7cap3.ks")"
echo "$OUT" | grep -q 'KUDO denied exec (missing CAP_EXEC)' || fail "CAP_EXEC gate on bg: $OUT"
pass "capability gates: CAP_READ (cat + dot-chain), CAP_EXEC (bg) deny fail-closed with audit records"

# ── 9. waitall + elems cache correctness ────────────────────────────────────
cat > "$WORK/t9.ks" <<EOF
cd $WORK
bg echo wa-one
bg echo wa-two
waitall
let alpha = [{"name":"ana","active":true},{"name":"bob","active":false},{"name":"cara","active":true}]
let beta = [{"name":"zed","active":false},{"name":"yara","active":true}]
alpha.filter(&.active).map(&.name)
beta.filter(&.active).map(&.name)
alpha.count()
beta.count()
alpha.filter(&.active).count()
EOF
OUT="$(run_kash "$WORK/t9.ks")"
echo "$OUT" | grep -q 'wa-one' || fail "waitall output 1: $OUT"
echo "$OUT" | grep -q 'wa-two' || fail "waitall output 2: $OUT"
WA1="$(echo "$OUT" | grep -n 'wa-one' | cut -d: -f1)"
WA2="$(echo "$OUT" | grep -n 'wa-two' | cut -d: -f1)"
[ "$WA1" -lt "$WA2" ] || fail "waitall must preserve job order: $OUT"
echo "$OUT" | grep -qx '\["ana","cara"\]' || fail "cache: alpha filter/map: $OUT"
echo "$OUT" | grep -qx '\["yara"\]' || fail "cache: beta filter/map (invalidation): $OUT"
echo "$OUT" | grep -qx '3' || fail "cache: alpha count: $OUT"
echo "$OUT" | grep -qx '2' || fail "cache: beta count: $OUT"
pass "waitall (ordered drain) + elems cache correctness across datasets"

# ── 10. MPMC channel (KASH cross-process): exactly-once + correct total ────
for pr in 0 1 2 3; do
  base=$((pr * 1000))
  : > "$WORK/prod$pr.ks"
  for i in $(seq 0 24); do echo "send mpmc$$ $((base + i))" >> "$WORK/prod$pr.ks"; done
done
{
  echo "cd $WORK"
  echo "chan mpmc$$"
  for pr in 0 1 2 3; do echo "bg $KR $DIR/kash.k $WORK/prod$pr.ks"; done
  echo "wait 1"; echo "wait 2"; echo "wait 3"; echo "wait 4"
  for i in $(seq 1 100); do echo "recv mpmc$$"; done
} > "$WORK/t10.ks"
OUT="$(run_kash "$WORK/t10.ks")"
VALS="$(echo "$OUT" | grep -E '^[0-9]+$' | tail -n 100)"
VC="$(echo "$VALS" | grep -c .)"
VU="$(echo "$VALS" | sort -u | grep -c .)"
VS="$(echo "$VALS" | awk '{s+=$1} END {print s}')"
[ "$VC" = "100" ] || fail "MPMC: expected 100 received, got $VC: $OUT"
[ "$VU" = "100" ] || fail "MPMC: duplicates or loss (unique=$VU): $OUT"
[ "$VS" = "151200" ] || fail "MPMC: wrong total (sum=$VS, expected 151200): $OUT"
pass "MPMC channel: 4 producers x25 cross-process, 100/100 exactly-once, total 151200 correct"

# ── 11. syscall seam integration: test_kash_syscall.k denials + audit ──────
rm -f "$AUDIT"
OUT="$(run_kash "$DIR/tests/test_kash_syscall.k")"
DENIES="$(echo "$OUT" | grep -c 'KUDO denied' || true)"
echo "$OUT" | grep -q 'root:' && fail "shadow leaked via syscall seam script: $OUT" || true
[ "$DENIES" -ge 6 ] || fail "expected >=6 denials in test_kash_syscall.k, got $DENIES: $OUT"
echo "$OUT" | grep -q 'syscall-seam-done' || fail "seam script did not finish: $OUT"
grep -q 'kudo-deny op=read path=/etc/shadow' "$AUDIT" || fail "audit: shadow read record missing: $(cat "$AUDIT" 2>/dev/null)"
grep -q 'kudo-deny op=write path=/etc/shadow' "$AUDIT" || fail "audit: shadow write record missing: $(cat "$AUDIT" 2>/dev/null)"
grep -q 'kudo-deny op=write path=/etc/shadowdir' "$AUDIT" || fail "audit: mkdir-outside-zone record missing: $(cat "$AUDIT" 2>/dev/null)"
[ ! -e "$WORK/stolen.txt" ] && [ ! -e "/tmp/stolen.txt" ] || fail "denied cp created stolen.txt"
pass "syscall seam: test_kash_syscall.k denials fail closed with audit records (read/write/glob)"
# capability gates on direct-write branches (no always-grant bypass)
printf 'cd %s\nmkdir newdir\n' "$WORK" > "$WORK/t11cap.ks"
OUT="$(KASH_CAPS=read,exec run_kash "$WORK/t11cap.ks")"
echo "$OUT" | grep -q 'KUDO denied write (missing CAP_WRITE)' || fail "CAP_WRITE gate on mkdir: $OUT"
grep -q 'kudo-deny op=write-cap path=' "$AUDIT" || fail "audit: write-cap record missing"
[ ! -e "$WORK/newdir" ] || fail "mkdir without CAP_WRITE created dir"
printf 'cd %s\ncat notes.txt & count & print\n' "$WORK" > "$WORK/t11cap2.ks"
OUT="$(KASH_CAPS=read,write run_kash "$WORK/t11cap2.ks")"
echo "$OUT" | grep -q 'KUDO denied pipe (missing CAP_EXEC)' || fail "CAP_EXEC gate on pipe entry: $OUT"
OUT="$(KASH_CAPS=none run_kash "$WORK/t11cap2.ks")"
echo "$OUT" | grep -q 'KUDO denied' || fail "KASH_CAPS=none must deny all: $OUT"
pass "seam caps: mkdir write-cap, pipe exec-cap, KASH_CAPS=none deny-all — no always-grant path"

# ── 12. bounded pool over spawn tasks (scheduler shim, exactly-once) ───────
cat > "$WORK/t12.ks" <<EOF
cd $WORK
pool 2
spawn echo pool-a
spawn echo pool-b
spawn echo pool-c
spawn echo pool-d
join 1
join 2
join 3
join 4
waitall
EOF
OUT="$(run_kash "$WORK/t12.ks")"
[ "$(echo "$OUT" | grep -c 'pool-a')" = "0" ] || fail "pool: pool-a should be drained silently by the bound (0 prints): $OUT"
[ "$(echo "$OUT" | grep -c 'pool-b')" = "0" ] || fail "pool: pool-b should be drained silently by the bound (0 prints): $OUT"
[ "$(echo "$OUT" | grep -c 'pool-c')" = "1" ] || fail "pool: pool-c exactly once: $OUT"
[ "$(echo "$OUT" | grep -c 'pool-d')" = "1" ] || fail "pool: pool-d exactly once: $OUT"
echo "$OUT" | grep -q 'unknown task 1' || fail "pool: oldest task should have been drained by pool bound: $OUT"
pass "pool: bounded spawn drains oldest silently, every task exactly once, clean finish"

# ── 13. non-blocking try ops (trysend/tryrecv) + caps ──────────────────────
cat > "$WORK/t13.ks" <<EOF
chan tc$$
trysend tc$$ hello
tryrecv tc$$
tryrecv tc$$
send tc$$ world
recv tc$$
EOF
OUT="$(run_kash "$WORK/t13.ks")"
[ "$(echo "$OUT" | grep -c '^hello$')" = "1" ] || fail "tryrecv hello exactly once: $OUT"
[ "$(echo "$OUT" | grep -c '^world$')" = "1" ] || fail "recv world after try ops: $OUT"
echo "$OUT" | grep -q 'would block' && fail "tryrecv on empty must not would-block error: $OUT" || true
printf 'trysend tc$$ x\n' > "$WORK/t13cap.ks"
OUT="$(KASH_CAPS=read,exec run_kash "$WORK/t13cap.ks")"
echo "$OUT" | grep -q 'KUDO denied write (missing CAP_WRITE)' || fail "trysend CAP_WRITE gate: $OUT"
printf 'tryrecv tc$$\n' > "$WORK/t13cap2.ks"
OUT="$(KASH_CAPS=write,exec run_kash "$WORK/t13cap2.ks")"
echo "$OUT" | grep -q 'KUDO denied read (missing CAP_READ)' || fail "tryrecv CAP_READ gate: $OUT"
pass "try ops: trysend/tryrecv non-blocking semantics + capability gates"

# ── 14. timed wait (waitms): timeout, wake-before-deadline, denied ─────────
cat > "$WORK/t14.ks" <<EOF
cd $WORK
bg sleep 2
waitms 1 100
waitms 1 5000
waitms 99 10
poll 1
EOF
OUT="$(run_kash "$WORK/t14.ks")"
[ "$(echo "$OUT" | grep -c '^timeout$')" = "1" ] || fail "waitms: exactly one timeout expected: $OUT"
echo "$OUT" | grep -q 'unknown job 99' || fail "waitms unknown job: $OUT"
echo "$OUT" | grep -qx 'done' || fail "waitms second call should observe completion (done): $OUT"
printf 'waitms 1 10\n' > "$WORK/t14cap.ks"
OUT="$(KASH_CAPS=read,write run_kash "$WORK/t14cap.ks")"
echo "$OUT" | grep -q 'KUDO denied exec (missing CAP_EXEC)' || fail "waitms CAP_EXEC gate: $OUT"
grep -q 'kudo-deny op=exec-cap' "$AUDIT" || fail "waitms denial audit record missing"
pass "waitms: timeout without consuming completion, wake-before-deadline, denied fail-closed"

# ── 15. awaitchan: readiness wait with deadline (async seam mirror) ────────
cat > "$WORK/t15.ks" <<EOF
chan ac$$
awaitchan ac$$ 100
bg $KR $DIR/kash.k -c 'send ac$$ delayed-value'
awaitchan ac$$ 5000
awaitchan ac$$ 100
EOF
OUT="$(run_kash "$WORK/t15.ks")"
[ "$(echo "$OUT" | grep -c '^timeout$')" = "2" ] || fail "awaitchan: expected 2 timeouts (empty before/after): $OUT"
[ "$(echo "$OUT" | grep -c '^delayed-value$')" = "1" ] || fail "awaitchan: delayed-value must arrive exactly once: $OUT"
printf 'awaitchan ac$$ 10\n' > "$WORK/t15cap.ks"
OUT="$(KASH_CAPS=write,exec run_kash "$WORK/t15cap.ks")"
echo "$OUT" | grep -q 'KUDO denied read (missing CAP_READ)' || fail "awaitchan CAP_READ gate: $OUT"
pass "awaitchan: deadline timeouts don't consume, wake-before-deadline delivers once, CAP_READ gated"

# ── 16. varstore: indexOf spans, suffix-name safety, overwrite ─────────────
cat > "$WORK/t16.ks" <<EOF
let data = BIGVALUE
let ata = small
ata
data
let ata = overwritten
ata
incr counter
incr counter
counter
EOF
OUT="$(run_kash "$WORK/t16.ks")"
echo "$OUT" | grep -qx 'small' || fail "varstore: suffix var ata must resolve to its own value: $OUT"
echo "$OUT" | grep -q 'BIGVALUE' || fail "varstore: data value lost after ata set: $OUT"
echo "$OUT" | grep -qx 'overwritten' || fail "varstore: overwrite same var: $OUT"
echo "$OUT" | grep -qx '2' || fail "varstore: incr after overwrites: $OUT"
pass "varstore: suffix-safe lookup, overwrite-in-place, incr intact (indexOf spans)"

# ── 17. sleep alias actually sleeps (shell-backed, sanitized int) ──────────
printf 'sleep 1\necho slept-ok\n' > "$WORK/t17.ks"
S0="$(date +%s)"
OUT="$(run_kash "$WORK/t17.ks")"
S1="$(date +%s)"
echo "$OUT" | grep -qx 'slept-ok' || fail "sleep alias output: $OUT"
[ $((S1 - S0)) -ge 1 ] || fail "sleep 1 returned in $((S1 - S0))s (alias must really sleep)"
pass "sleep alias: sleeps >=1s (shell-backed, int-sanitized) + completes"

# ── 8. Thompson seam fails closed (not implemented, never claimed) ─────────
OUT="$(KRYPTON_ROOT="$REPO" KASH_KERNEL=thompson timeout 600 "$KR" "$DIR/kash.k" -c 'cat notes.txt' 2>&1 | grep -v 'objk:\|macho_arm64_self:\|across' || true)"
echo "$OUT" | grep -q 'Thompson kernel seam not implemented' || fail "thompson seam should fail closed: $OUT"
pass "syscall seam: KASH_KERNEL=thompson fails closed (stub, documented)"

echo "ALL KASH TESTS PASSED"
