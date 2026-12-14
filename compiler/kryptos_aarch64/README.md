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
- `bench/bench-kash.sh`: dot-chain ×200/×1000 before/after (see table
  above), pipe ×10000, startup, parallel-vs-sequential sleep.

## Concurrency & performance (phase 2)

### Performance fix: dot-chain quadratic (fixed)

Root cause: `applyMethod` re-scanned the element list from the start for
every element (`kWordAt2`), making filter/map/join O(n²) in characters
visited. Fixed with single-pass cursor iteration (`elemsReset`/
`elemsNext`) plus fast top-level field extraction in `elemField` (full
`jpParse` kept as fallback for nested values). Before/after, warm cache,
same script (filter+map+join):

| Records | Before | After | Speedup |
|---|---|---|---|
| 200 | 6.19 s | 0.27–0.31 s | ~20× |
| 1000 | 720.77 s | 5.45–6.32 s | ~115× |

Syntax unchanged: dot linking, `&` pipe, sh aliases verified by tests.

### Audit: what exists vs what was missing

- **Threads — MISSING (design only).** `docs/threads-design.md` (main
  repo): full primitive not built; unsafe today because the GC bump
  allocator is one global cell and roots scan only the main thread's
  frame chain. No `threadSpawn`/pthread in stdlib (ObjK `okK*ThreadTag`
  is bookkeeping, not spawning).
- **Async — EXISTED at host layer.** `k:script` `scAsyncStart/Done/
  Result/Wait`: process jobs in temp dirs ("the supported async style
  for scripts"). KASH did not expose it.
- **Channels — MISSING.** No FIFO/mailbox primitive in `k:script`.
- **Atomics — MISSING.** No atomic/cas primitive in `k:script`.

### Implemented in KASH this phase

- `bg <shell-cmd>` → job id; `wait <id>` → output; `poll <id>` →
  `running|done`. Real parallelism via `scAsync*` process jobs.
  KUDO lexical fail-closed scan runs before launch (denied paths
  anywhere in the command text abort it).
- `chan <name>`, `send <name> <msg>` (prints new depth, cap 1024),
  `recv <name>` (FIFO; empty → would-block error, rc=1, fail-closed).
- `incr/decr <var> [n]`, `cas <var> <expected> <new>` → `1|0`.
  Cooperative atomicity: each op is one indivisible interpreter step
  (no yield point inside). On a threaded Kryptos backend these map to
  real atomics on the same var cells.
- `spawn <cmd>` → task id; `yield` runs the oldest queued task;
  `join <id>` runs it now; `tasks` lists queued ids. Cooperative
  tasks behind a thread-shaped API; spawned commands inherit the same
  KUDO checks (proven: `spawn cat /etc/shadow` + `join` denied).

All proven by `tests/test-kash.sh` §4; parallel timing in
`bench/bench-kash.sh` (4× `bg sleep 1` + waits vs 4× sequential sleep).

## Queued next

- **OS threads:** needs the runtime work in `docs/threads-design.md`
  Slice 1 (`threadSpawn`/`threadJoin` builtins, per-thread GC roots,
  trampoline) in the Kryptos backend, then map `spawn/join` onto it.
  Channels/atomics above are the API they will back.
- Python-like/JS-like layers behind the seams above; Thompson backend
  behind `sysKernelOk`; ELF execution proof on Kryptos aarch64.
