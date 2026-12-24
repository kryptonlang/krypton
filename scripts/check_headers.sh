#!/usr/bin/env bash
# Verify every header in headers/ parses cleanly by `import`-ing it
# into a tiny test program. We just emit IR — we don't try to execute
# (most headers reference Windows-only / Linux-only / external libs).
cd "$(dirname "$0")/.."
export KRYPTON_ROOT="${KRYPTON_ROOT:-$PWD}"
FE="${KRYPTON_FRONTEND:-}"
if [ -z "$FE" ]; then
    case "$(uname -s)" in
        Darwin) FE="compiler/macos_arm64/kcc-arm64" ;;
        Linux)
            for cand in compiler/kryptos_aarch64/kcc-aarch64 compiler/linux_aarch64/kcc-aarch64 compiler/linux_x86/kcc-x64; do
                if [ -x "$cand" ]; then FE="$cand"; break; fi
            done ;;
    esac
fi
if [ -z "$FE" ] || [ ! -x "$FE" ]; then
    echo "check_headers: no frontend binary found (set KRYPTON_FRONTEND)" >&2
    exit 2
fi
PASS=0; FAIL=0; FAILED=""
TMP=$(mktemp -d)
trap "rm -rf $TMP" EXIT
for f in headers/*.krh; do
    n=$(basename "$f")
    src="$TMP/${n%.krh}_smoke.k"
    cat > "$src" <<EOF
import "headers/$n"

just run {
    kp("ok")
}
EOF
    if timeout 20 "$FE" --ir "$src" >/dev/null 2>&1; then
        PASS=$((PASS+1))
    else
        FAIL=$((FAIL+1))
        FAILED="$FAILED $n"
    fi
done
echo "PASS=$PASS FAIL=$FAIL"
echo "FAILED=$FAILED"
if [ "$FAIL" -gt 0 ]; then exit 1; fi
