#!/usr/bin/env bash
# bench-kash.sh — benchmarks for implemented features only (phase 1).
# Times: (1) dot-chain filter/map/join over N records (default 200;
#   1000 records measured 720s on 2026-12-14 — quadratic blowup in the
#   interpreter string/list handling, queued for the perf phase),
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
import os
n = int(os.environ.get("KASH_BENCH_N", "200"))
recs = [{"name": f"user{i}", "active": i % 3 != 0} for i in range(n)]
open(w + "/data.json", "w").write(json.dumps(recs))
open(w + "/big.txt", "w").write("\n".join(f"line {i} needle" if i % 100 == 0 else f"line {i}" for i in range(10000)) + "\n")
PY

cat > "$WORK/bench1.ks" <<EOF
let data = $(cat "$WORK/data.json")
data.filter(&.active).map(&.name).join(",")
EOF
cat > "$WORK/bench2.ks" <<EOF
cd $WORK
cat big.txt & grep:needle & count & print
EOF
printf 'echo bench-ok\n' > "$WORK/bench3.ks"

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

echo "== KASH phase-1 benchmarks (macOS dev host, via kr) =="
timeit "dot-chain filter/map/join x${KASH_BENCH_N:-200} records" "$WORK/bench1.ks"
timeit "cat & grep:needle & count x10000 lines" "$WORK/bench2.ks"
timeit "startup: echo bench-ok" "$WORK/bench3.ks"
