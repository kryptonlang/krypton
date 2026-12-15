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
- `spawn <shell-cmd>` → task id; `yield` waits the oldest task;
  `join <id>` waits it now; `tasks` lists queued ids. Real parallel
  execution via the same launch path as `bg` (KUDO scan included:
  `spawn cat /etc/shadow` denied at spawn). Spawn tasks are shell
  commands, so the same script runs on the macOS dev host and on
  Kryptos (where compiled programs use backend `threadSpawn` below).
- `aincr <name> [n]` — cross-process atomic counter: read-modify-write
  under an atomic mkdir lock in `$TMPDIR`. Channels are file-backed
  (one dir per channel in `$TMPDIR`, same lock), so `send`/`recv` work
  across concurrent KASH processes, not just within one session.

All proven by `tests/test-kash.sh` §4; parallel timing in
`bench/bench-kash.sh` (4× `bg sleep 1` + waits vs 4× sequential sleep).

### OS threads Slice 1 (Kryptos backend, `elf.k`)

Implemented in the emitted ELF runtime (slots 89–91), per
`docs/threads-design.md` Slice 1 adapted to the syscall-only backend:

- `threadSpawn(funcptr(f), arg)` — `mmap` 512 KiB control block
  (tid word / result cell / fn / arg / per-thread opstackTop / stackTop /
  done flag), `clone` with
  `CLONE_VM|FS|FILES|SIGHAND|THREAD|SYSVSEM|CHILD_CLEARTID`; child sets
  its own `sp` (`add sp,x9,#0` — `ldr`/`orr` to reg 31 is `xzr`) and
  `x20` (per-thread operand-stack region = per-thread frame roots),
  pushes the arg, `blr`s the function, stores the result, sets the done
  flag, `futex` wakes, exits its thread. Returns the control-block
  handle (0 on failure).
- `threadJoin(handle)` — waits on the done flag (futex on the tid word),
  returns the worker result from the result cell.
- `atomicInc(ptr)` — `ldaxr`/`stlxr` loop, returns the new value.

Contract (enforced by convention, per the design doc): spawned
functions must not allocate and must not touch shared mutable globals
except raw cells passed as their argument; the spawner joins before
further allocation. Verification: `tests/test-threads.sh` builds the
host tool, emits `tests/test_threads_slice1.k` (fib via thread =
6765; 4 threads × 250 `atomicInc` = exactly 1000; 100 spawn/join cycles
with allocation between = GC-pressure loop), and checks the emitted
ELF by Capstone disassembly (`ldaxr`/`stlxr`/`blr`/`mov sp,x9`
present). **Execution is not yet proven on this host** — no
`qemu-aarch64` user-mode runner exists here; the script runs the test
automatically when one is present and says SKIP-EXEC otherwise.

### Slice 2 (this phase)

- `atomicAdd(ptr, delta)` and `atomicCas(ptr, expected, new)` — `ldaxr`/
  `stlxr` loops beside `atomicInc` (slots 92–93).
- Explicit control blocks for allocation-capable workers (slots 94–97):
  `threadCtrlAlloc()` (8 MiB block: ctrl fields + per-thread raw heap
  arena), `threadSpawn2(fn, arg, ctrl)`, `threadArg(ctrl)`,
  `threadAlloc(ctrl, size)` (16-byte bump allocation inside the arena,
  bounds-checked, touches no GC globals). Layout unified: done flag at
  +72, total size at +80; Slice-1 `threadSpawn` remains compatible.
- `threadJoin` now `munmap`s the control block after reading the result
  (no per-thread leak).
- Verified by `tests/test-threads.sh` on `tests/test_threads_slice2.k`:
  Capstone disassembly of the emitted ELF confirms 3× `ldaxr`/`stlxr`,
  2× `blr` trampolines, `mov sp,x9`, `munmap` (215) in join. Execution
  still pending a Linux-aarch64/qemu-aarch64 runner (none on this host;
  script asserts 6765 / 7×4 / 1000 / exactly-one-CAS when available).

### Thompson alignment + KUDO audit (this phase)

`kash.k` aligned with Thompson-Kernel `kernel-lang/kash.k` (spec skeleton):
aliases `ll`/`l`/`h`/`j`/`gc` (`kash_expand_alias`), `CAP_READ` gate per
dot-chain step (`kash_dot_chain`), `CAP_EXEC` gate on pipe/exec paths
(`kash_pipe`/`kash_execve`) — caps are session strings in `KASH_CAPS`
(default `read,write,exec`). Every KUDO denial in the syscall seam
(`sysRead`/`sysWrite`/`sysExec`/`bgLaunch`) now appends an audit record
to `$TMPDIR/kash-kudo-audit.log` (`<epoch> kudo-deny op=… path=… caps=…`)
and fails closed. Proven by `tests/test-kash.sh` §7 (aliases, shadow
audit record, CAP_READ/CAP_EXEC denials with records). Note the Thompson
skeleton itself is written in a different dialect (single quotes,
`return`, `loop{}`) that the current frontend does not accept — drift
reported to the kernel side; only the Kryptos copy was changed here.

### Slice 3 (this phase): per-thread GC roots + thread-safe bump cell

- **Thread registry** (reserved data block, 16 control slots + GC lock):
  `threadSpawn`/`threadSpawn2` register the control block on success;
  `threadJoin` unregisters before `munmap`. Main-thread-side only, so
  registration needs no locking.
- **Per-thread GC cell:** `threadCtrlAlloc` copies the main GC cell
  (160 bytes at GB+0, layout decoded from the GC blob: heap bounds
  +0x40/+0x48/+0x50, stack bound +0x60, heap_top +0x78, opstack bound
  +0x90) into `ctrl+96` and repoints the bounds at the thread’s own
  heap/stack/opstack regions. The trampoline swaps `x22` to the
  per-thread heap base and `gc_base_slot` to the thread cell (only when
  a heap arena exists); `threadJoin` restores the main cell pointer.
- **Thread-safe allocation:** the `emitAlloc` wrapper now derives the
  calling thread’s cell from `x22` by scanning the registry, takes a
  global GC lock (`ldaxr`/`stlxr` spinlock in the registry block) around
  the GC blob call, and sets `gc_base_slot` while holding it — so
  concurrent GC-managed allocation from workers is serialized with the
  correct per-thread cell, heap bounds, and bump pointer. Collector
  root scans use the per-thread cell bounds, so worker roots are the
  worker’s own stack/opstack ranges.
- Workers may now allocate GC-managed values (strings, builders, lists)
  safely. Remaining contract notes: do not call the `gcShadow*` builtins
  from workers (they address the main cell directly), and v1
  `threadSpawn` blocks (no heap arena) stay allocation-free as before.
- Verified by `tests/test-threads.sh` on `tests/test_threads_slice3.k`
  (workers grow StringBuilders via the GC allocator): Capstone
  disassembly confirms wrapper lock+derive (4× `ldaxr`), trampoline
  `x22`/cell swap, join restore+munmap. Execution on Linux
  aarch64/qemu-aarch64 remains unproven (no runner on this host; the
  script asserts 7250×4 / 1000 / gc-ok-250 / slice3-done when one exists).

### Slice 4 (this phase): bounded MPMC channel on real threads

- `chanNew(cap)` / `chanSend(chan, val)` / `chanRecv(chan)` /
  `chanClose(chan)` in the emitted runtime (slots 98–101). One mmap’d
  control block: lock, closed flag, count, head, tail, capacity, ring
  slots. Send/recv are **blocking with futex sleep (no busy-wait)**:
  waiters release the lock and `futex(WAIT)` on the count word;
  producers/consumers broadcast-wake on every state change and on close.
- **Close semantic:** `chanClose` sets the closed flag under lock and
  wakes everyone. Blocked receivers drain remaining items, then return
  `-1` (forever, also for later recvs); blocked/later senders return `0`.
  Null channel: send/close return 0, recv returns -1. Close is
  idempotent. Capacity validated 1..1024 at `chanNew`.
- Acceptance (scripted, SKIP-EXEC without a runner):
  `tests/test_threads_slice4.k` — 4 producers × 250 messages into a
  capacity-16 channel, 2 consumers drain after close; asserts every
  message exactly once (atomic total 1624500, counts 250×4 + 1000) and
  close-wake (`chanRecv` on a closed empty channel returns -1).
  Disassembly-verified here (futex sites, lock loops).
- KASH-level MPMC (executable on this host): `tests/test-kash.sh` §10 —
  4 cross-process producers × 25 sends, main receives 100/100 exactly
  once, total 151200 correct. Benchmarks (`bench/bench-kash.sh`):
  in-session cooperative file-channel 1000 send + 1000 recv = 65.14s
  (~32 ms/op, shell-process-bound); cross-process 4×250 + 1000 recv =
  58.70s. ELF futex-channel throughput is measured when a runner exists
  (asserts already in `test-threads.sh`).

### Syscall-seam integration (this phase)

Every file/process-touching path in `kash.k` now consults real capability
checks — no always-grant bypass remains: `sysRead`/`sysWrite`/`sysExec`,
dot-chain steps, pipe entry, `bgLaunch`, and the direct branches
(`mkdir`/`touch`/`cp`/`mv`/`rm`/`export`, `chan`/`send`/`recv`, `aincr`)
all gate on `CAP_READ`/`CAP_WRITE`/`CAP_EXEC` and write audit records on
denial. Caps resolve launcher-style (matching the kernel-side `ctx`
model): `$KASH_CAPS` if set (`none` denies everything), else policy file
`~/.config/kash/caps` if present, else the ambient terminal grant.
`tests/test_kash_syscall.k` exercises the seam end-to-end (shadow
read/write/cp/mkdir-outside-zone/bg denials); `tests/test-kash.sh` §11
asserts fail-closed behavior plus the exact audit records.

### Slice 5 (this phase): work queue + scheduler over the thread pool

- Runtime (`elf.k` slots 102–105): `wqNew(workers, cap)` allocates the
  queue block (Slice-4 channel layout + worker handle array);
  `wqStart(wq, workerFn)` spawns the bounded pool via
  `threadCtrlAlloc`/`threadSpawn2` (workers are ordinary threads running
  a user loop: `job=chanRecv(wq)`, break on `-1`, `callPtr(job, arg)`);
  `wqSubmit(wq, jobFn)` is a blocking send; `wqClose(wq)` closes the
  queue (drain-then-wake), joins every worker, and returns the sum of
  worker results. Exactly-once comes from the channel lock; shutdown is
  clean by construction (close drains queued jobs before signalling
  `-1`, idle workers wake immediately, no lost or duplicated jobs).
- Acceptance: `tests/test_threads_slice5.k` (3 workers, 100 jobs,
  atomic total 300, worker-count sum 100) — disassembly-verified here,
  execution scripted SKIP-EXEC (no runner on this host).
- KASH mapping (same script shape on both hosts): `spawn` tasks are
  bounded by `pool <n>` (oldest task drains silently when full — the
  scheduler shim over OS jobs until the Kryptos-compiled interpreter
  maps `spawn` directly onto `threadSpawn2`); `waitall` is the drain.
  Bench: pool-of-2 over 4×`sleep 1` = 2.23s (two waves) vs sequential
  4.25s vs unbounded parallel 1.17s.

### Slice 6 (this phase): non-blocking try ops + atomic completion

Audit after Slice 5 (exact): blocking-only channels (`emitChanSend:566`,
`emitChanRecv:598`); atomics partial (`Inc/Add/Cas` only); no
`chanTrySend`/`chanTryRecv`/`atomicSwap`/`atomicLoad`/`atomicStore`
(0 hits); no `threadJoinTimeout`, epoll, or clone3 (still queued);
KASH `spawn` process-backed (compiled-interpreter mapping queued).

Implemented:
- `chanTrySend(chan, val)` → 1 stored / 0 full-or-closed, never blocks;
  `chanTryRecv(chan)` → value or -1 when empty, never blocks. Same ring
  + lock as Slice 4; the runtime itself never busy-waits (a user-level
  retry loop over `chanTrySend` is how producers poll — see test).
- `atomicSwap(ptr, new)` → old value (`ldaxr`/`stlxr` loop);
  `atomicLoad(ptr)` (load + acquire `dmb`); `atomicStore(ptr, val)`
  (store + release `dmb`, returns val). Atomics coverage in `elf.k` is
  now Inc/Add/Cas/Swap/Load/Store.
- KASH mirrors: `trysend`/`tryrecv` commands with the same capability
  gates (CAP_WRITE/CAP_READ) and audit records; `tryrecv` on empty is
  silent-empty rc=0 (vs blocking `recv` would-block error).
- Acceptance: `tests/test_threads_slice6.k` (try full/empty semantics,
  swap/load/store, threaded trySend producer + blocking consumer,
  total 4950) — disassembly-verified (10× `ldaxr`), execution
  SKIP-EXEC without a runner. KASH §13 proves try semantics + caps.
  Bench: KASH try ops 82.37s vs blocking baseline 76.47s per 1000 pairs
  (same run; cost is per-op file-lock overhead, not blocking) — ELF
  futex try-op throughput awaits a runner.

Still queued: `threadJoinTimeout` (futex timed wait), async I/O
(epoll-class), clone3/TLS, OS threads inside the KASH process
(compiled-interpreter mapping), ELF execution on a runner.

### Slice 7 (this phase): futex timed wait (`threadJoinTimeout`)

- `threadJoinTimeout(handle, ms)` behind the same seam as Slice 1–6
  joins: futex timed wait on the tid word with an ms→timespec conversion
  (`udiv`/`msub`), done-flag recheck per wake cycle. Returns the worker
  result promptly on wake-before-deadline; returns **-2 on timeout
  without consuming a wake** (the worker keeps running and the same
  handle joins successfully afterwards — timeout is a per-wait
  inactivity window, re-armed after spurious/`EAGAIN` wakes); returns
  **-1 fail-closed** for a null handle or negative timeout. `ms==0` is a
  poll. On success it performs the same restore/unregister/munmap as
  `threadJoin`; on timeout it touches nothing.
- KASH mirror: `waitms <job> <ms>` polls a bg job in 50ms slices to a
  deadline, prints job output on completion or `timeout` (rc=0) at the
  deadline (job keeps running); CAP_EXEC-gated + audited like `bg`.
- Acceptance: `tests/test_threads_slice7.k` (1ms timeout → -2, then
  60s join returns 77, null handle → -1) — disassembly-verified
  (futex + timespec setup), execution SKIP-EXEC without a runner.
  KASH §14 proves timeout/wake/denied on real jobs; bench: waitms
  timeout returns in 0.22s vs 2.15s blocking wait for the same job.

Still queued: async I/O (epoll-class seam), clone3/TLS, OS threads
inside the KASH process, ELF execution on a runner.

### Slice 8 (this phase): async I/O seam (`aWaitReadable` + `awaitchan`)

Epoll syscall numbers could not be verified on this host (no asm headers,
no in-repo precedent), so the async seam is built only on primitives
already proven in this backend and keeps the same API shape epoll will
slot into later:

- `aWaitReadable(fd, timeoutMs)` (slot 112): readiness wait via
  `recvfrom(fd, buf, 1, MSG_PEEK|MSG_DONTWAIT=66)` peeks with 1 ms
  `nanosleep` between peeks. Returns **1 readable**, **2 hangup/EOF**
  (peek returns 0), **0 timeout** (deadline, nothing consumed), **−1
  fail-closed** (fd<0 or negative timeout). `EAGAIN`/`EINTR` retry;
  other errors fail closed. When the kernel side confirms its
  `epoll_create1/ctl/wait` numbers, they replace the peek loop behind
  this exact API (noted in `KERNEL-HANDOFF.md` follow-up needed).
- KASH mirror `awaitchan <name> <ms>`: polls `tryrecv` every 50 ms to
  the deadline; prints the message on arrival or `timeout` (nothing
  consumed); CAP_READ-gated + audited.
- Acceptance: `tests/test_threads_slice8.k` (loopback TCP pair:
  timeout→0 before send, readable→1 after, payload intact, invalid
  fd/ms → −1) — disassembly-verified (recvfrom 207 + nanosleep 101
  present), execution SKIP-EXEC without a runner. KASH §15 proves
  awaitchan semantics deterministically; bench: awaitchan wakes at
  ~1.2s on a 1s-delayed send (deadline 5s) vs 2.11s blocking wait.

Still queued: epoll proper (needs verified numbers from kernel side),
clone3/TLS, OS threads inside the KASH process, ELF execution.

### Performance: indexOf variable store (this phase)

`varGet`/`varHas`/`varSet` used to scan the whole RS-separated variable
store character-by-character on every lookup (twice per expression via
`varHas`+`varGet`), costing ~3.8s per access against a 37KB data var.
They now locate records via host-speed `indexOf` spans (`varSpan`:
record-start guarded so suffix names like `ata` vs `data` stay distinct;
`varSet` splices in place). Measured (warm, same scripts): 10×
`data.count()` 38.26s → 0.66s; bench dot-chain ×1000 3.23s → 1.44s,
×200 0.16s → 0.11s. Semantics unchanged (proven by §16 varstore tests:
suffix safety, overwrite, incr).

Still queued: epoll numbers verification (kernel side), clone3/TLS,
OS threads inside the KASH process, ELF execution on a runner.

### Performance: one-shot channel operations (this phase)

File-backed channel ops (`send`/`recv`/`trysend`/`tryrecv`/`aincr`)
previously took ~6 shell forks per operation (lock acquire/release via
separate calls, `ls|grep -c` counts, `cat`, `rm`…). They now run as one
locked shell invocation per op (`shellOnce`: mkdir-lock, seq/count
files maintained under the lock, glob+`read` builtins for the recv
path, one retry loop on lock contention). Dead lock helpers removed.
Measured (warm, same bench scripts): in-session 1000 send+1000 recv
71.67s → 41.54s; cross-process 4×250+1000 recv 72.11s → 31.16s; try ops
72.16s → 39.69s. Semantics unchanged (cap gates, would-block vs silent
try-empty, FULL sentinel, aincr totals all regression-proven).

### Performance: streaming dot-chain + working `sleep` (this phase)

- `applyMethod` no longer materializes an RS-joined elements string per
  method: it streams elements directly from the JSON array text
  (`arrReset`/`arrNext` with depth/quote tracking), so a chain pass is
  one scan with no intermediate string building. Bench (warm):
  ×200 0.11s → 0.08s; ×1000 1.44s → 0.70s (720.77s originally).
  Honest scaling note: at N=10000 the per-character interpreter cost
  (~90µs/char-index under load) still dominates — streaming removes the
  quadratic copying, not the per-char floor.
- `sleep` alias now really sleeps: it delegates to shell `/bin/sleep`
  with an int-sanitized argument (`toInt`), because the runtime’s
  `scSleepMs` timer scale is unreliable on this host (sleep 1 returned
  in ~0s; now measured ≥1s by §17).

## Kernel handoff

`KERNEL-HANDOFF.md` (this directory; copy submitted to Thompson-Kernel as
`docs/KRYPTOS-COMPILER-HANDOFF.md`) specifies the exact Thompson
Kernel/KUDO interfaces the compiler runtime and KASH need: syscall ABI
(numbers/semantics from `elf.k`), the thread control-block/clone/futex
protocol, KUDO capability checks (fail-closed, `/etc/shadow` hard-deny),
and the KASH seam mapping. Kernel/IAAS acceptance tests are listed there.

### Dot-chain cache + waitall (this phase)

- `applyMethod` no longer rescans the element list to count it:
  `jsonElems` counts elements while building (`ELEMS_N`), and element
  lists are cached (`CACHE_SRC`/`CACHE_ELEMS`) so repeated operations on
  the same list in a session skip re-splitting. Bench (warm, same script,
  filter/map/join): ×200 0.16s → 0.14s; ×1000 3.23s → 2.78s. (The big
  720s → ~3s win was the earlier cursor fix; this slice removes the
  remaining per-method count rescans.)
- `waitall` drains all `bg` jobs in id order and prints their outputs.

Queued concurrency items (exact, not claimed done):

1. OS threads inside the KASH process (today `spawn`/`bg` are OS
   processes; in-process threads need the Kryptos-compiled interpreter
   using backend `threadSpawn2` — macOS dev host runs KASH via `kr`).
2. Compiler Slice 3: per-thread GC roots + thread-safe bump cell
   (lifts the allocation-free worker contract in `elf.k`).
3. Bounded MPMC channels of Krypton values in the compiled runtime
   (values in flight as GC roots); KASH file channels stay the
   scripting-level mechanism until then.
4. Work queue/scheduler over a thread pool.
5. Execute Slice 1/2 ELF tests on Linux aarch64 / qemu-aarch64
   (no runner on the dev host; `tests/test-threads.sh` asserts
   automatically when one appears).

## Queued next

- **Execute Slice 1:** run `tests/test-threads.sh` on Kryptos/Linux
  aarch64 (or with qemu-aarch64) to prove 6765 / 1000 / slice1-done by
  execution; then lift the allocation-free contract via per-thread GC
  roots + thread-safe bump cell (design doc later slices).
- Map compiled-program `threadSpawn` semantics onto KASH `spawn`
  tasks (same script API, threaded backend) once execution is proven.
- Python-like/JS-like layers behind the seams above; Thompson backend
  behind `sysKernelOk`; ELF execution proof on Kryptos aarch64.
