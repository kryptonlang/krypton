# Kernel handoff — Thompson Kernel / IAAS ← Kryptos compiler + KASH

**From:** Kryptos compiler (`compiler/kryptos_aarch64/`, `elf.k` backend +
`kash.k` interpreter)  
**To:** Thompson Kernel + IAAS teams  
**Status:** interfaces the compiler runtime and scripting need from the
kernel. Linux aarch64 is the reference implementation today; Thompson must
provide the same semantics behind the same syscall numbers (or the mapping
in §5). Nothing here requires ISO/VM work.

The emitted programs are **static, syscall-only ELF aarch64** (no libc).
Every kernel interaction goes through `svc #0` with the syscall number in
`x8` and arguments in `x0..x5` (asm-generic numbers below).

## 1. Syscall ABI the compiler runtime relies on

Numbers are aarch64 asm-generic. “Used by” = helper in `elf.k` that emits it.

| Nr | Name | Args (x0..) | Emitted-runtime use |
|---|---|---|---|
| 56 | openat | dirfd, pathname, flags, mode | `readFile`/`writeFile` helpers |
| 57 | close | fd | everywhere |
| 63 | read | fd, buf, count | file/stdin/`readLine`, shell capture |
| 64 | write | fd, buf, count | print/printErr/file write |
| 80 | fstat | fd, statbuf | file size for `readFile` |
| 93 | exit | code | process exit; **thread exit** (see §2) |
| 98 | futex | uaddr, op, val, timeout | thread join/wake: `FUTEX_WAIT=0`, `FUTEX_WAKE=1` |
| 215 | munmap | addr, len | `threadJoin` frees the control block after join |
| 220 | clone | flags, stack, ptid, tls, ctid | process fork (`flags=17` SIGCHLD, for shell helpers) and threads (`flags=0x250F00`, §2) |
| 221 | execve | path, argv, envp | `/bin/sh -c` for `shellRun`/`exec` helpers |
| 222 | mmap | addr, len, prot, flags, fd, offset | heap (via BSS today), thread control blocks/stacks/arenas: `PROT_READ\|PROT_WRITE=3`, `MAP_PRIVATE\|MAP_ANONYMOUS=0x22`, fd=-1 |
| 260 | wait4 | pid, status, options, rusage | shell helper child reaping |
| 59 | pipe2 | fds, flags | shell capture pipes |
| 24 | dup3 | oldfd, newfd, flags | shell capture dup to stdout |
| 29 | ioctl | fd, request, arg | PTY helpers (winsize, packet mode, ptmx unlock) |
| 279 | memfd_create | name, flags | memfd helper |
| 198/200/201/202/203/207 | socket/bind/listen/accept/connect/recvfrom | as asm-generic | socket helpers (`211`/`212` also appear: getsockname/setsockopt range — verify against final unistd) |
| 101/113/129 | nanosleep/clock_gettime/kill (verify) | — | `sleep`/`timestamp` helpers and job control; numbers as emitted in `elf.k` today |

Semantics that must match exactly:

- Error return: negative errno in `x0` (`-4095..-1`); negative fd/pointer
  checks in the runtime rely on signed comparison.
- `clone` child continues with `x0=0`, parent gets child tid; child `sp`
  is the supplied stack. With `CLONE_CHILD_CLEARTID`, the kernel writes the
  child tid to `*ctid` at creation and clears it (with wakeup) at thread
  exit. `exit(93)` in a thread terminates only that thread.
- `futex(WAIT)` must return `-EAGAIN` immediately if `*uaddr != val`
  (the join loop in §2 relies on this to re-check the done flag).
- `mmap` anonymous zero-filled; `munmap` of the full mapping after join.
- `execve` envp is **system environment captured at process start**
  (runtime stores `envp` from the initial stack). No libc involved.
- PTY helpers use `clone` + `execve` with a new session; kernel must allow
  the same sequence or provide the PTY ioctls listed above.

## 2. Thread ABI (Slice 1 + 2, implemented in `elf.k`)

Control block (one `mmap` per thread, offsets in bytes):

| Off | Field | Notes |
|---|---|---|
| +0 | tid word | `ctid` for clone; futex word. Kernel writes tid, clears on exit. |
| +8 | result cell | worker return value (8-byte) |
| +16 | fnPtr | worker entry (absolute vaddr in `0x7F000000` load image) |
| +24 | arg | single worker argument (Krypton operand-stack convention) |
| +32 | opstackTop | per-thread operand stack top (64 KiB region grows down from here) |
| +40 | stackTop | per-thread `sp` region |
| +48 | heapBase | thread-local raw arena base (Slice 2 spawns) |
| +56 | heapEnd | arena end (bounds check in `threadAlloc`) |
| +64 | heapPtr | arena bump cursor |
| +72 | done flag | set before futex wake; join keys on this, not the tid word |
| +80 | total size | for `munmap` in join (512 KiB Slice-1 blocks, 8 MiB Slice-2) |

Spawn variants:

- `threadSpawn(fn, arg)` — runtime `mmap`s a 512 KiB block itself.
- `threadCtrlAlloc()` + `threadSpawn2(fn, arg, ctrl)` — caller-owned 8 MiB
  block; worker uses `threadArg(ctrl)` and `threadAlloc(ctrl, size)`
  (16-byte-aligned bump allocation inside the arena; returns 0 when
  exhausted; touches **no** GC globals).
- `threadJoin(handle)` — futex-waits until done flag, returns result cell,
  then `munmap`s the block.
- Atomics: `atomicInc(ptr)`, `atomicAdd(ptr, delta)`, `atomicCas(ptr,
  expected, new)` — `ldaxr`/`stlxr` loops in the runtime. Kernel must
  provide load-acquire/store-release exclusive semantics on normal memory
  (mmap'd arena) exactly as on Linux.

Why the done flag at +72 exists (do not “simplify” away): the parent
learns the tid from `clone`’s return, but if the child exits first the
kernel has already cleared `*ctid`; a later parent store could resurrect a
stale tid and hang a tid-only join. Join therefore keys on the done flag
and uses futex only to sleep.

Contract the **kernel does not need to enforce** (compiler-side, Slice 1/2):
spawned functions must not allocate GC-managed values or touch shared
mutable globals except raw cells passed as arguments targeted by
`atomic*`. Per-thread GC roots + thread-safe bump cell are a later slice
(design: `docs/threads-design.md` in the krypton repo).

Not used today: `CLONE_SETTLS` (no TLS; `errno`-equivalent state would be
shared — if the kernel later wants per-thread TLS it must expose the
`clone` tls argument semantics above; the runtime passes `tls=0`).

## 3. KUDO interface needed from the kernel

KUDO is the capability/sandbox layer. Today KASH enforces it in userspace
for interpreted scripts (`kash.k`: `kudoDenied`, `kudoWriteOk`,
`bgLaunch` lexical scan). **Compiled programs have no userspace check** —
for them the kernel is the only enforcement point. The kernel must provide:

1. **Per-process capability set**, assigned at exec/spawn from policy
   (per-app bundle declaration and/or system policy file). Default-deny:
   a process with no grant gets `-EPERM` for every gated operation below.
2. **Gated operations** (check at syscall entry, fail `-EPERM`, fail-closed
   on any internal error):
   - path reads/writes (`openat`): normalized absolute path checked
     against policy (resolves `..`/symlinks kernel-side; userspace
     normalization in KASH is only a first line).
   - **hard deny list (no grant can override):** `/etc/shadow`,
     `/etc/gshadow`, `~/.ssh/id_*` private keys.
   - write confinement: writes only under the session/app directory or
     the process tmpdir (matches KASH `kudoWriteOk` zones).
   - `clone` thread flag (process fork vs thread creation),
     `execve` (which images may run), socket `connect`/`listen`/`bind`,
     PTY `ioctl`s, `ptrace`-class ioctls.
3. **Policy surface IAAS/kernel must agree with compiler+scripting:**
   capability names, where grants live (app bundle `KUDO` keys vs system
   policy), and how a script (`kash.k` today) declares the ambient grant
   it runs under. Until the kernel side exists, KASH keeps its userspace
   checks and `KASH_KERNEL=thompson` fail-closes (stub, by design).
4. **Accounting (nice-to-have, not blocking):** a kernel counter or
   log line per denied operation so denials are auditable.

Acceptance tests for the kernel side (same shape as `kash.k` §3 tests):
opening `/etc/shadow` and `/etc/../etc/shadow` returns `-EPERM` for a
compiled test program and for a KASH script; a write outside the session
dir returns `-EPERM`; a granted path succeeds.

## 4. Scripting seam mapping (KASH → kernel)

| KASH API (`kash.k`) | Linux today | Thompson must provide |
|---|---|---|
| `sysRead(p)` / `sysWrite(p,t)` | host file API after KUDO check | §1 `openat/read/write` + §3 checks |
| `sysExec(cmd)` | host shell | `clone+execve` of `/bin/sh` (or a native shell service) |
| `bgLaunch`/`wait`/`poll` (`scAsync*`) | process jobs in tmpdirs | process spawn + completion query (§1 `clone/wait4`) |
| `chan`/`send`/`recv` | files + mkdir lock in `$TMPDIR` | filesystem + atomic `mkdir` semantics |
| `aincr` | locked file counter | same; or native atomic cell service later |
| `spawn`/`yield`/`join` (KASH) | OS job per task | §2 threads (same script API, threaded backend) |
| `sysKernelOk()` | `KASH_KERNEL=linux` | `thompson`: currently fail-closed stub until this handoff lands |

## 5. Deliverables / acceptance for kernel + IAAS

1. Syscall table §1 with identical numbers and error semantics;
   `clone+futex` thread protocol §2 bit-exact (flags `0x250F00`,
   clear-tid + wake, done-flag join).
2. Run `compiler/kryptos_aarch64/tests/test_threads_slice1.k` and
   `test_threads_slice2.k` (build via that tree’s `build-kryptos.sh` +
   frontend IR): expected stdout `6765`, `1000` (atomic increments,
   no lost updates), `1` (exactly one CAS winner), `7`×4 (per-thread
   `threadAlloc` buffers intact), `slice1-done`.
3. KUDO §3 tests: shadow/gshadow/key reads `-EPERM` (absolute and
   `..`-normalized), out-of-zone write `-EPERM`, in-zone read/write OK.
4. `mmap`/`munmap` lifecycle: 100 spawn/join cycles (in the test
   programs) without leak or crash.
5. No ISO/VM deliverable in this handoff (Brian owns ISO); a bare-metal
   or existing-boot-path runner is enough.

## 6. Non-goals / later

- Per-thread GC roots and a thread-safe bump allocator (compiler slice;
  kernel only needs §2 to stay stable).
- Python-like/JS-like scripting layers (compiler-side, behind the §4 seam).
- `clone3`, `CLONE_SETTLS`, io_uring: not used by the runtime today.
