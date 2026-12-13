# Threads primitive — design and smallest safe slice

Status: design + smallest safe slice specification. The full primitive
(shared mutable state, channels, work queue) is **not** built yet; see
"Slice" for what is safe to build first and why the rest is unsafe today.

## Why threads are unsafe on the current runtime

- The GC bump allocator state (bump pointer, alloc log, free list) lives
  in one global cell (`g_TEXT_VMSIZE+0x8000` area). Two threads allocating
  concurrently race on the bump pointer and can hand out overlapping blocks.
- Roots are scanned from the main thread's frame chain. A thread started
  from libc (`pthread_create`) has no Krypton frame chain for the collector
  to walk, so objects referenced only from that thread can be collected
  while still live.
- Krypton function entry assumes the process-wide globals set up by
  `__main__` (GC cells, string/foreign tables). A raw pthread start routine
  must re-establish per-thread equivalents before calling any Krypton code
  that allocates.

## Slice 1 (safe, buildable now): spawn + join for allocation-free work

Builtins (backend, macOS arm64 first):

- `threadSpawn(fnPtr, argBuf)` — `argBuf` is an 8-byte scratch buffer:
  `[0]=fnPtr, [8]=resultCell`. Calls libc `pthread_create` with a backend
  trampoline as the start routine; returns the `pthread_t` handle value.
- `threadJoin(thread)` — libc `pthread_join(thread, NULL)`; returns 1.

Trampoline (emitted once in the runtime helper region, like `__f_load1`):

```
x19 = argBuf
x0 = [x19]        ; fnPtr
x1 = [x19+8]      ; result cell (caller-allocated 8-byte buf)
blr x0            ; Krypton ABI: args x0.., result x0
store x0 -> [x1]
ret
```

Caller contract for the slice (documented restrictions, enforced by
convention in v1):

- The spawned function must not allocate (no string building, no bufNew,
  no foreign calls that allocate Krypton values) and must not touch shared
  mutable globals. Pure computation over integer arguments, result written
  through the result cell, is the safe subset.
- The spawner `pthread_join`s before doing further allocation, so at most
  one Krypton thread allocates at a time (the main thread is blocked in
  join; the child does not allocate). This sidesteps the bump-allocator race
  and the missing GC root chain for the slice.
- Scripting surface (`k:script`): `scThreadSpawn(name)`-style helpers are
  deferred until the slice proves out; process-based `scAsync*` jobs remain
  the supported async style meanwhile.

Acceptance for the slice: a test program spawns a named zero-allocation
function (e.g. iterative fib), joins it, and reads the exact result from
the cell, run repeatedly (100 spawns) without crash; native gate stays
79/0/13.

## Later slices (not safe yet)

1. **Per-thread GC roots + bump cell**: allocate a per-thread GC cell block
   at spawn, swap the bump-cell pointer in the trampoline, restore on exit;
   teach the collector to walk each live thread's frame chain (needs a
   thread registry + safepoints at allocation).
2. **Channels**: bounded MPMC queue of Krypton values with proper rooting
   (values in flight must be GC roots).
3. **Work queue / scheduler**: a Krypton-written dispatcher over a pool of
   slice-1 threads once (1) lands.

## Alternatives considered

- Cooperative green threads: impossible without stack switching in the
  backend; the emitter has no coroutine primitives.
- Process-per-task (current `scAsync*`): safe today, higher spawn cost,
  no shared memory. Remains the recommended style until slice 1 lands.
