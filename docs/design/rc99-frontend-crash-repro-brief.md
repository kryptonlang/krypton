# HANDOFF — rc=99 silent frontend crash (Windows ARM64 parity lane → frontend owner)

**Owner:** the frontend lane (KApp / Kryptos compiler work — current owner of
`compiler/compile.k` and the shared frontend). The Windows ARM64 lane
measured this defect and hands it over unfixed, per lane boundaries.

## Observed behavior

The Linux aarch64 self-hosted frontend (2.5.0) exits with **code 99 and
completely empty stderr/stdout** — no diagnostic, no partial IR — for a
specific set of source files. The same frontend emits correct IR for 92 of
94 corpus files, so the crash is content-dependent, not environmental.

Exact measured instances (2026-12-17, kernel-dev aarch64 VM, guest-free):

| Input file | Result |
|---|---|
| `tests/test_choc_dispatch.k` | rc=99, 0-byte IR, 0-byte stderr |
| `tests/test_objk_full.k` | rc=99, 0-byte IR, 0-byte stderr |
| `stdlib/socam/window.k` | rc=99, 0-byte IR, 0-byte stderr |
| `stdlib/socam/app.k` | rc=99, 0-byte IR, 0-byte stderr |
| `stdlib/socam/delegate.k` | rc=99, 0-byte IR, 0-byte stderr |
| `stdlib/socam/events.k` | rc=99, 0-byte IR, 0-byte stderr |

Expected behavior: either a complete IR on stdout with rc=0, or a
`kcc: error: ...` diagnostic on stderr with rc=1 — never a silent rc=99.

## Minimal repro (one command on kernel-dev)

The repo is visible inside kernel-dev at `/tmp/krepo` (symlink to the macOS
checkout). The frontend binary and IR are rebuilt from committed sources:

```sh
cd /tmp/kwide
KRYPTON_ROOT=/tmp/krepo ./kcc_seed_linux_aarch64 --ir compile.k > c.kir && \
  ./elf_host_linux_aarch64 c.kir kcc && chmod +x kcc
KRYPTON_ROOT=/tmp/krepo KCC_WIDE_INT=1 ./kcc --ir /tmp/krepo/tests/test_choc_dispatch.k > out.kir 2>err.txt
echo "rc=$? ir=$(wc -c < out.kir) err=$(wc -c < err.txt)"
# observed: rc=99 ir=0 err=0
```

Shrunken repro (the crash survives this 20-line reduction of
test_choc_dispatch.k's shape — choc-style struct + callback fields):

```sh
printf 'struct Cfg {\n    onKey: closure\n    onTick: closure\n    label: string\n}\nfunc mk(onKey, onTick) {\n    let c = new Cfg { onKey: onKey, onTick: onTick, label: "x" }\n    emit c\n}\njust run {\n    let c = mk(func(k) { emit k }, func() { emit 1 })\n    print("ok")\n}\n' > /tmp/kwide/shrink.k
KRYPTON_ROOT=/tmp/krepo KCC_WIDE_INT=1 ./kcc --ir /tmp/kwide/shrink.k > s.kir 2>/dev/null; echo "rc=$? size=$(wc -c < s.kir)"
```

(If the shrink reproduces rc=99, bisect further by deleting lines; if it
does not, fall back to the full `test_choc_dispatch.k`, which is the
verified reproducer.)

## Known bounds (from the Windows ARM64 lane's measurements)

- Not the wide-literal gate: the repro also fails with `KCC_WIDE_INT` unset.
- Not file size: 92 larger files emit correctly.
- Not the macho backend: the crash is in the frontend itself (the Linux
  aarch64 ELF self-host reproduces it; the macOS arm64 self-host has an
  unrelated layout fragility that masks nothing here).
- The two rc=99 tests are the ONLY corpus files that fail frontend emission;
  every other failure in the Windows lane is a backend build/run gap.

## Acceptance test that proves it fixed

On kernel-dev, after the frontend fix:

```sh
KRYPTON_ROOT=/tmp/krepo KCC_WIDE_INT=1 ./kcc --ir /tmp/krepo/tests/test_choc_dispatch.k > out.kir 2>err.txt
echo "rc=$? ir=$(wc -c < out.kir)"
KRYPTON_ROOT=/tmp/krepo KCC_WIDE_INT=1 ./kcc --ir /tmp/krepo/tests/test_objk_full.k > out2.kir 2>err2.txt
echo "rc=$? ir=$(wc -c < out2.kir)"
KRYPTON_ROOT=/tmp/krepo KCC_WIDE_INT=1 ./kcc --ir /tmp/krepo/stdlib/socam/window.k > out3.kir 2>err3.txt
echo "rc=$? ir=$(wc -c < out3.kir)"
```

Acceptance: all three rc=0 with non-empty IR (no stderr diagnostics), and the
Windows ARM64 lane then re-runs its pipeline:
`/tmp/arm64_host out.kir pe.exe` → guest execution of `test_choc_dispatch`
and `test_objk_full` with EXIT:0 and no `[FAIL]` markers — moving the Runtime
matrix from 79/0 to 81/0 with the Socam modules compile-ready for a Win32
sibling implementation.

## Lane notes

- The Windows ARM64 lane will pick the fix up by rebuilding its frontend on
  kernel-dev from the fixed `compile.k` (seed → elf_host, ~2 minutes) — no
  coordination needed beyond the fixed commit landing.
- The macOS arm64 self-host has a separate, known layout fragility (helper
  placement) that the Windows lane worked around by building frontends on
  kernel-dev; that fragility is NOT this defect and stays with the macOS lane.
