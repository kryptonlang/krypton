# Kryptos compiler (separate tree)

The **Kryptos aarch64 Linux** compiler, copied from
`compiler/linux_aarch64/` and developed separately. **The Linux compiler
is never modified by Kryptos work** — divergences land only here.

- `elf.k` — Kryptos ELF backend (header renamed; logic initially identical
  to the Linux copy). Reads Krypton IR, writes a static syscall-only
  aarch64 ELF. Built by `build-kryptos.sh`.
- `elf_host`, `elf_host_x86`, `kcc-aarch64`, `optimize_host` — copied
  prebuilt payloads (byte-identical to the Linux tree at copy time) for
  running on Kryptos/Linux aarch64 itself.
- `kash.k` — **KASH**, the terminal interpreter (phase 1, below).
- `build-kryptos.sh` — builds the host tool from `elf.k` (macOS arm64 dev
  host) and proves it by emitting a hello aarch64 ELF; on Linux aarch64 it
  rebuilds `elf_host` from `elf.k` with the payload frontend.
- `tests/test-kash.sh`, `bench/bench-kash.sh` — acceptance tests + benchmarks.

## Scripts are interpreted, not compiled

KryptScript/KASH typed in the terminal runs **interpreted**, like normal
scripts. Nothing in `kash.k` produces a binary for the script being run.

Concise syntax (phase 1, implemented + tested):

```
data.filter(&.active).map(&.name)   dot linking; &.field shorthand
echo hello & upper & print          & is the pipe
ls / cd / pwd / cat / echo          sh/POSIX-style aliases (+ env, export,
                                    mkdir, cp, mv, rm, touch, which,
                                    whoami, date, head, tail, wc, sleep)
```

Methods on lists: `filter(&.f)`, `filter(&.f==v)`, `filter(&.f!=v)`,
`map(&.f)`, `count()`, `join(sep)`, `head(n)`, `tail(n)`, `first()`, `last()`.
Pipe stages: `print`, `upper`, `lower`, `trim`, `count`, `grep:<pat>`,
`head:<n>`, `tail:<n>`.

## Kernel tie-in & syscall seam

Close to the kernel/syscalls first; higher layers later behind clean seams.

| Seam | Linux (today) | Thompson (later) |
|---|---|---|
| `sysRead(p)` / `sysWrite(p,t)` | host file API after KUDO check | kernel syscall, same signature |
| `sysExec(cmd)` | host shell | `execve` syscall family |
| `KASH_KERNEL` | `linux` (default) | `thompson` — stubbed, **fails closed** until it exists |

No Thompson implementation exists or is claimed. Python-like /
JavaScript-like layers are **not** built in this phase (seams only).

## KUDO sandbox (default-deny, from the start)

- `/etc/shadow` and `/etc/gshadow` (any normalization, incl. `../../`)
  are denied for reads **and** writes, apps and scripts alike — fail closed.
- `/.ssh/id_*` reads denied.
- Writes allowed only inside the session directory (`cd` target) or
  `$TMPDIR`; everything else denied by default.

Proven by `tests/test-kash.sh` §3 (3 denied reads, 1 denied write, no
`root:` leak, no file written).

## Verification (this phase)

- `build-kryptos.sh` on macOS arm64: `elf.k` → IR (27,391 lines; identical
  to Linux `elf.k` IR except the source-path comment) → Mach-O host tool →
  emits valid `ELF 64-bit ARM aarch64` hello. Running the ELF needs a
  Linux-aarch64 host or `qemu-aarch64` (not installed here — next step).
- `tests/test-kash.sh`: dot chain, `&` pipe, aliases, KUDO denial, Thompson
  fail-closed — all pass.
- `bench/bench-kash.sh`: timings for dot-chain (default ×200), pipe
  ×10000, startup. Measured 2026-12-14: dot-chain ×1000 took 720s —
  quadratic blowup in interpreter list/string handling; fixing this is
  first work in the queued concurrency/performance phase. Pipe ×10000
  and startup are fast (sub-second, warm cache).

## Queued next (same plan, not this phase)

Concurrency/performance: threads, async, channels, atomics + benchmarks —
after this low-level phase stabilizes. Then Python-like/JS-like layers
behind the seams above, and the Thompson backend behind `sysKernelOk`.
