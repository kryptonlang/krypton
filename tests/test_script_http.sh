#!/usr/bin/env bash
# test_script_http.sh — Phase 2/3 live HTTP checks for k:script + examples.
#
# Localhost only, no external network: a throwaway Python server serves
# GET /hello.txt, GET /json, POST /echo on 127.0.0.1:18765; the Krypton
# http_server.ks example serves on 127.0.0.1:18766. Both are killed on exit.
#
# Usage: tests/test_script_http.sh     (from anywhere; resolves repo root)
# KRYPTON_ROOT is pinned to this checkout so `k:` imports resolve here.

set -u
ROOT="$(cd -P "$(dirname "$0")/.." && pwd)"
KR="$ROOT/kr"
export KRYPTON_ROOT="$ROOT"
export PATH="$ROOT:$PATH"
TMPD="$(mktemp -d "${TMPDIR:-/tmp}/ks_http_test_XXXXXX")"
PIDS=""
FAIL=0
ok()   { printf '[PASS] %s\n' "$1"; }
bad()  { printf '[FAIL] %s\n' "$1"; FAIL=1; }
cleanup() {
    for p in $PIDS; do kill "$p" 2>/dev/null; wait "$p" 2>/dev/null; done
    rm -rf "$TMPD"
}
trap cleanup EXIT

cat > "$TMPD/server.py" <<'PY'
import json
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

class H(BaseHTTPRequestHandler):
    def _send(self, code, body, ct="text/plain"):
        b = body.encode() if isinstance(body, str) else body
        self.send_response(code)
        self.send_header("Content-Type", ct)
        self.send_header("Content-Length", str(len(b)))
        self.end_headers()
        self.wfile.write(b)
    def do_GET(self):
        if self.path == "/hello.txt":
            self._send(200, "hello-http\n")
        elif self.path == "/json":
            self._send(200, json.dumps({"ok": True, "n": 42}), "application/json")
        else:
            self._send(404, "nope\n")
    def do_POST(self):
        n = int(self.headers.get("Content-Length", "0"))
        body = self.rfile.read(n).decode()
        if self.path == "/echo":
            self._send(200, body, self.headers.get("Content-Type", "text/plain"))
        else:
            self._send(404, "nope\n")
    def log_message(self, *a):
        pass

ThreadingHTTPServer(("127.0.0.1", 18765), H).serve_forever()
PY

python3 "$TMPD/server.py" >/dev/null 2>&1 &
PYSRV=$!
PIDS="$PIDS $PYSRV"
for i in $(seq 1 30); do
    curl -s --max-time 2 http://127.0.0.1:18765/hello.txt >/dev/null 2>&1 && break
    sleep 0.5
done

section() { printf '\n== %s\n' "$1"; }

section "Phase 2 client example against local server (twice: compile + cache)"
out1=$(timeout 300 "$KR" "$ROOT/examples/kryptscript/phase2_network.ks" http://127.0.0.1:18765 2>/dev/null); rc1=$?
out2=$(timeout 300 "$KR" "$ROOT/examples/kryptscript/phase2_network.ks" http://127.0.0.1:18765 2>/dev/null); rc2=$?
printf '%s\n' "$out1"
if [ "$rc1" -eq 0 ] && [ "$rc2" -eq 0 ] \
   && printf '%s' "$out1" | grep -q 'get=hello-http' \
   && printf '%s' "$out1" | grep -q 'status=200' \
   && printf '%s' "$out1" | grep -q 'status404=404' \
   && printf '%s' "$out1" | grep -q 'post echo={"a":1}' \
   && printf '%s' "$out1" | grep -q 'json ok=true n=42' \
   && printf '%s' "$out1" | grep -q 'phase2-ok'; then
    ok phase2-client
else
    bad "phase2-client (rc=$rc1/$rc2)"
fi

section "Phase 3 Krypton HTTP server example (shebang)"
timeout 60 "$ROOT/examples/kryptscript/http_server.ks" 18766 >"$TMPD/srv.out" 2>"$TMPD/srv.err" &
SRVPID=$!
PIDS="$PIDS $SRVPID"
body=""
for i in $(seq 1 40); do
    body=$(curl -s --max-time 2 'http://127.0.0.1:18766/x?y=hello%20world' 2>/dev/null) && [ -n "$body" ] && break
    sleep 0.5
done
jbody=$(curl -s --max-time 2 'http://127.0.0.1:18766/json' 2>/dev/null)
ebody=$(curl -s --max-time 2 -X POST --data-binary 'echo-me' 'http://127.0.0.1:18766/echo' 2>/dev/null)
printf 'text=%s json=%s post=%s\n' "$body" "$jbody" "$ebody"
if [ "$body" = "method=GET path=/x q=hello world" ] && [ "$jbody" = '{"ok":true}' ] && [ "$ebody" = "echo-me" ]; then
    ok http-server
else
    bad http-server
    grep -v '^macho' "$TMPD/srv.err" 2>/dev/null | head -5
fi
kill "$SRVPID" 2>/dev/null; wait "$SRVPID" 2>/dev/null

section "result"
if [ "$FAIL" -eq 0 ]; then echo "script-http-ok"; else echo "script-http-FAILED"; fi
exit "$FAIL"
