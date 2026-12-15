#!/usr/bin/env bash
# bench-kash.sh — benchmarks for implemented features only (phase 1).
# Times: (1) dot-chain filter/map/join at 200 and 1000 records,
#   (2) cat & grep: pipe over 10000 lines, (3) startup echo,
#   (4) parallel 4x bg sleep 1 + waits vs sequential bg+wait x4.
#   History (2026-12-14, warm cache): dot-chain 200 = 6.19s before the
#   cursor fix, 1000 = 720.77s before; after = see run output.
# (2) cat & grep: pipe over 10000 lines, (3) interpreter startup echo.
set -euo pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
REPO="$(cd "$DIR/../.." && pwd)"
KR="$REPO/kr"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/kash-bench.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT

python3 - "$WORK" <<'PY'
import json, sys
w = sys.argv[1]
recs1000 = [{"name": f"user{i}", "active": i % 3 != 0} for i in range(1000)]
open(w + "/data1000.json", "w").write(json.dumps(recs1000))
open(w + "/data200.json", "w").write(json.dumps(recs1000[:200]))
open(w + "/big.txt", "w").write("\n".join(f"line {i} needle" if i % 100 == 0 else f"line {i}" for i in range(10000)) + "\n")
PY

cat > "$WORK/bench1_200.ks" <<EOF
let data = $(cat "$WORK/data200.json")
data.filter(&.active).map(&.name).join(",")
EOF
cat > "$WORK/bench1_1000.ks" <<EOF
let data = $(cat "$WORK/data1000.json")
data.filter(&.active).map(&.name).join(",")
EOF
cat > "$WORK/bench2.ks" <<EOF
cd $WORK
cat big.txt & grep:needle & count & print
EOF
printf 'echo bench-ok\n' > "$WORK/bench3.ks"
cat > "$WORK/bench4.ks" <<EOF
cd $WORK
bg sleep 1
bg sleep 1
bg sleep 1
bg sleep 1
wait 1
wait 2
wait 3
wait 4
echo parallel-done
EOF
# Sequential baseline uses shell sleep (the KASH sleep alias delegates to
# scSleepMs, whose timer scale is unreliable on this dev host — noted,
# not hidden; shell sleep keeps the comparison honest).
cat > "$WORK/bench5.ks" <<EOF
cd $WORK
bg sleep 1
wait 1
bg sleep 1
wait 2
bg sleep 1
wait 3
bg sleep 1
wait 4
echo sequential-done
EOF

timeit() {
  # $1 label, $2 script
  python3 - "$REPO" "$DIR" "$1" "$2" <<'PY'
import subprocess, sys, time, os
repo, kdir, label, script = sys.argv[1:5]
env = dict(os.environ, KRYPTON_ROOT=repo)
t0 = time.time()
r = subprocess.run([repo + "/kr", kdir + "/kash.k", script], capture_output=True, text=True, env=env, timeout=900)
dt = time.time() - t0
out = [l for l in r.stdout.splitlines() if "objk" not in l and "macho" not in l]
print(f"{label}: {dt:.2f}s rc={r.returncode} out_lines={len(out)} head={out[:1]}")
PY
}

# Channel benches: (6) in-session cooperative chan, 1000 send + 1000 recv;
# (7) cross-process MPMC: 4 bg producers x 250 sends, main recvs 1000.
{
  echo "chan benchchan"
  for i in $(seq 1 1000); do echo "send benchchan $i"; done
  for i in $(seq 1 1000); do echo "recv benchchan"; done
} > "$WORK/bench6.ks"
for pr in 0 1 2 3; do
  : > "$WORK/cprod$pr.ks"
  for i in $(seq 1 250); do echo "send benchchan $((pr * 250 + i))" >> "$WORK/cprod$pr.ks"; done
done
{
  echo "cd $WORK"
  echo "chan benchchan"
  for pr in 0 1 2 3; do echo "bg $KR $DIR/kash.k $WORK/cprod$pr.ks"; done
  echo "wait 1"; echo "wait 2"; echo "wait 3"; echo "wait 4"
  for i in $(seq 1 1000); do echo "recv benchchan"; done
} > "$WORK/bench7.ks"

cat > "$WORK/bench8.ks" <<EOF
cd $WORK
pool 2
spawn sleep 1
spawn sleep 1
spawn sleep 1
spawn sleep 1
join 1
join 2
join 3
join 4
echo pool-done
EOF

{
  echo "chan benchtry"
  for i in $(seq 1 1000); do echo "trysend benchtry $i"; done
  for i in $(seq 1 1000); do echo "tryrecv benchtry"; done
} > "$WORK/bench9.ks"

printf 'bg sleep 2\nwaitms 1 100\necho after-timeout\n' > "$WORK/bench10.ks"
printf 'bg sleep 2\nwait 1\necho after-wait\n' > "$WORK/bench11.ks"

cat > "$WORK/bench12.ks" <<EOF
chan benchawait
bg sleep 1 && $KR $DIR/kash.k -c 'send benchawait delayed'
awaitchan benchawait 5000
EOF

echo "== KASH benchmarks (macOS dev host, via kr) =="
timeit "warmup: echo bench-ok (untimed compile-cache fill)" "$WORK/bench3.ks"
timeit "dot-chain filter/map/join x200 records" "$WORK/bench1_200.ks"
timeit "dot-chain filter/map/join x1000 records" "$WORK/bench1_1000.ks"
timeit "cat & grep:needle & count x10000 lines" "$WORK/bench2.ks"
timeit "startup: echo bench-ok" "$WORK/bench3.ks"
timeit "parallel: 4x bg sleep 1 + waits" "$WORK/bench4.ks"
timeit "sequential: 4x (bg sleep 1 + wait)" "$WORK/bench5.ks"
timeit "chan in-session: 1000 send + 1000 recv (cooperative baseline)" "$WORK/bench6.ks"
timeit "chan cross-process MPMC: 4x250 send + 1000 recv" "$WORK/bench7.ks"
timeit "pool2: 4x spawn sleep 1 + joins (bounded scheduler)" "$WORK/bench8.ks"
timeit "chan try ops in-session: 1000 trysend + 1000 tryrecv" "$WORK/bench9.ks"
timeit "waitms timeout: bg sleep 2 + waitms 100 (returns ~0.1s)" "$WORK/bench10.ks"
timeit "awaitchan wake: bg delayed send + awaitchan 5000 (returns ~1s)" "$WORK/bench12.ks"
timeit "blocking wait baseline: bg sleep 2 + wait (returns ~2s)" "$WORK/bench11.ks"
