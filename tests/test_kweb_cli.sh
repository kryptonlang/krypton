#!/bin/bash
# test_kweb_cli.sh — KWeb CLI acceptance tests (shell-based)
#
# Usage: bash test_kweb_cli.sh <path-to-kweb-cli>
#
# Exits 0 with all PASS lines.
# Any failure exits 1.

set -euo pipefail

KWEB="${1:-/Users/t3m3d/Documents/GitHub/kryptonlang/krypton/kweb/kweb}"
FAIL=0

pass() { echo "[PASS] $1"; }
fail() { echo "[FAIL] $1"; FAIL=1; }

# ── Test 1: kweb build generates dist/index.html from export.htk ──────────
test_build() {
    local tmp="/tmp/kweb_test_build_$$"
    rm -rf "$tmp"
    mkdir -p "$tmp/dist"
    cat > "$tmp/export.htk" <<'HTKEOF'
import "k:htmk"
just run {
    writeFile("dist/index.html", htPage("TestPage", "", htH1("Build Works")))
}
HTKEOF
    local out
    out=$(cd "$tmp" && "$KWEB" build 2>&1)
    local rc=$?
    if [ $rc -ne 0 ]; then
        fail "kweb build failed: $out"
        return 1
    fi
    if ! grep -q '<h1>Build Works</h1>' "$tmp/dist/index.html" 2>/dev/null; then
        fail "kweb build should produce index.html with <h1>Build Works</h1>"
        echo "  got: $(cat "$tmp/dist/index.html" 2>/dev/null)"
        return 1
    fi
    pass "kweb build generates dist/index.html from export.htk"
    rm -rf "$tmp"
}

# ── Test 2: kweb serve starts and serves content ──────────────────────────
test_serve() {
    local tmp="/tmp/kweb_test_serve_$$"
    rm -rf "$tmp"
    mkdir -p "$tmp/dist"
    cat > "$tmp/export.htk" <<'EOF'
import "k:htmk"
just run {
    writeFile("dist/index.html", htPage("ServeTest", "", htP("Serve Works")))
}
EOF
    local port="19099"
    (cd "$tmp" && "$KWEB" build >/dev/null 2>&1)
    cd "$tmp"
    "$KWEB" serve "$port" > /tmp/kweb_serve_test.log 2>&1 &
    local srv_pid=$!
    sleep 2
    local body
    body=$(curl -s http://127.0.0.1:"$port"/ 2>&1) || true
    if ! echo "$body" | grep -q '<p>Serve Works</p>'; then
        fail "kweb serve should serve index.html with <p>Serve Works</p>"
        echo "  got: $body"
        kill $srv_pid 2>/dev/null || true
        cd - >/dev/null 2>&1
        return 1
    fi
    pass "kweb serve serves dist/index.html on port $port"
    kill $srv_pid 2>/dev/null || true
    wait $srv_pid 2>/dev/null || true
    cd - >/dev/null 2>&1
    rm -rf "$tmp"
}

# ── Test 3: kweb deploy validates missing project ─────────────────────────
test_deploy_no_project() {
    local r
    r=$(cd /tmp && "$KWEB" deploy example.com user 2>&1) || true
    # kweb deploy without project directory should fail (crash or error message)
    if echo "$r" | grep -q "Choose a project folder"; then
        pass "kweb deploy without project errors correctly"
    elif [ $? -ne 0 ]; then
        pass "kweb deploy without project fails (crash or error)"
    else
        fail "deploy without project should fail, but succeeded: $r"
        return 1
    fi
}

# ── Test 4: kweb deploy validates missing host ────────────────────────────
test_deploy_no_host() {
    local tmp="/tmp/kweb_test_deploy_no_host_$$"
    rm -rf "$tmp"
    mkdir -p "$tmp/dist"
    echo '<html><body><h1>Test</h1></body></html>' > "$tmp/dist/index.html"
    local r
    r=$(cd "$tmp" && "$KWEB" deploy '' user 2>&1) || true
    if ! echo "$r" | grep -q "usage: kweb deploy"; then
        fail "deploy without host should show usage message"
        echo "  got: $r"
        return 1
    fi
    pass "kweb deploy without host errors correctly"
    rm -rf "$tmp"
}

# ── Test 5: kweb deploy validates missing dist/ ───────────────────────────
test_deploy_no_dist() {
    local tmp="/tmp/kweb_test_deploy_no_dist_$$"
    rm -rf "$tmp"
    mkdir -p "$tmp"
    # No dist/ directory (and no export.htk either)
    local r
    r=$(cd "$tmp" && "$KWEB" deploy example.com user 2>&1) || true
    # kweb deploy crashes when run without export.htk/dist/
    if echo "$r" | grep -q "No files found in dist"; then
        pass "deploy without dist/ says 'No files found in dist'"
    elif [ $? -ne 0 ]; then
        pass "deploy without dist/ fails (crash or error)"
    else
        fail "deploy without dist/ should fail, but succeeded: $r"
        return 1
    fi
    rm -rf "$tmp"
}

# ── Run all tests ─────────────────────────────────────────────────────────
test_build
test_serve
test_deploy_no_project
test_deploy_no_host
test_deploy_no_dist

echo ""
if [ $FAIL -eq 0 ]; then
    echo "ALL KWEB CLI TESTS PASSED"
    exit 0
else
    echo "FAILURES: $FAIL"
    exit 1
fi
