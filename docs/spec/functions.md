# Krypton Built-in Functions Reference

**Version 2.2** — Reference for built-in functions.

## Objective-K macOS Addendum

### AppKit Events: Library APIs

In the development checkout, `k:okui`/`k:objk` expose `okDataSource`, `okReload`,
`okMultiSelect`, the `okSelection*` index-set helpers, `okSelect` /
`okSelectExtend` / `okSelectRow` / `okSelectAll` / `okSelectNone`, `okScrollTo`,
`okOnKeyDown`, `okKeyCode` / `okKeyModifiers` / `okKeyText`, and
`okFieldOnChange`. They are macOS library functions, not compiler builtins or
portable support promises. Imported ordinary functions use existing grammar.

Keyboard handlers take `(table,event)` and return nonzero to consume the event;
zero preserves native behavior. Field handlers take `(field)` with ignored
return. Pointer 0 detaches either handler. Selection values are native index
sets, not text lists; snapshots/builders are autoreleased. A foreign field
delegate is preserved, not overwritten. All operations require the main thread.
See [complete signatures and ownership](../objk_appkit_events_macos.md),
[examples](../../examples/objk/README.md), and
[tutorial](../../tutorial/macos/README.md). Published 2.4.8 is unchanged.

Additional checkout-only helpers: `okColumn`, `okColWidth`, `okRowHeight`,
`okOnClick`/`okOnDoubleClick` (handlers take one table argument), `okImageView`,
`okImageFromFile`, `okMenuCheck`, `okMenuEnabled`, `okFrameSave`, `okFrameRestore`.
Menu enabling takes over validation for the entire menu. Frame persistence needs
a display and is not a close/reopen hook. See the API guide before mixing actions
or retaining native objects; none of these calls extend the language grammar.

Lifecycle registrations: `okWindowShouldClose(win,fnPtr)` and
`okWindowOnClose(win,fnPtr)` take `(win)` handlers; the first returns integer 1
to permit user close and 0 to veto, the latter ignores its result.
`okAppOnOpenFile(app,fnPtr)` takes `(app,pathText)` and returns integer 1 if handled.
`okAppOnReopen(app,fnPtr)` takes `(app,hasVisibleWindows)` and returns integer 1
to permit native default handling. Pointer 0 detaches one hook; the final paired
detach releases the proxy. Foreign delegates are refused. No automatic bundle
document declarations, window recreation, or Quit notification is supplied.

### K-Owned Runtime APIs

The experimental K-owned API is a library, not a collection of compiler
builtins. Import `k:objk_runtime_macos`; see the
[API contract](../../spec.md#public-api) and [usage guide](../objk_runtime_macos.md).
It provides classes/inheritance, 0..2-user-argument message dispatch, integer
fields, owned/weak references, cleanup, and storage reuse without ID reuse.

Native macOS arm64 `callPtr(pointer, ...)` accepts 0..8 Krypton arguments,
preserves boxed values/returns, and traps on null. It does not validate the
target signature or implement a general foreign ABI. `funcptr(name)` supplies
the native callback address. Object methods take `(runtime, self, ...)`;
cleanup takes `(runtime, self)` and its return value is ignored.

`okKObjectMethod(runtime, klass, name, arity, pointer, firstClass, secondClass,
resultClass)` checks object-class constraints at dispatch. Signature 0 leaves
that position unconstrained. Constrained values accept subclasses, reject null,
and remain borrowed. Explicit typed-parent overrides must match; legacy overrides
inherit constraints. See [typed contract](../../spec.md#object-typed-methods).

Prefer `okKTypedMethod` for new runtime contracts. Constraints may be
`okKTypeInteger()`, `okKTypeText()`, a class handle, a sealed protocol handle,
or 0 for unconstrained. Arguments check before callback execution; results check
afterward. Calls remain borrowed and raw `callPtr` bypasses these checks.

K-owned protocols use `okKProtocol`, `doKRequireMethod`, `doKRegisterProtocol`,
`doKConform`, and `okKConforms`. Required methods and exact signatures are checked
on class sealing, including inherited adoption against subclass overrides.
See [protocol contract](../../spec.md#protocols). These APIs do not call libobjc.

Arena text is reference-counted through `okKRetainText`, `doKReleaseText`, and
`okKTextRefCount`. `doKText` gives a field one owned text reference; replacement
and object teardown release it. These are library APIs, not builtins.

Historical pipeline tags below are not evidence of current cross-platform
support. This addendum is verified only on macOS arm64 and does not reintroduce
the removed C-emitter workflow.

All values in Krypton are strings by default. Functions that operate on numbers
parse their arguments and return numeric strings. Lists are comma-separated
strings (`"a,b,c"`). Maps are interleaved key-value lists
(`"name,Alice,age,30"`). For raw-byte / struct-field fast paths see
[**Typed Pointers**](types.md#typed-pointers).

## Pipeline support legend

Some functions exist in every pipeline; others are only available via the
C-emitter path (`kcc.sh --c`) or are still being rolled into the browser/Node
WASM backend. Each entry carries a tag:

- **(native)** — works in `kcc.sh --native` on Linux ELF *and* in the C path.
  The Windows PE backend (`x64.k`) and macOS arm64 Mach-O backend
  (`macho_arm64_self.k`) carry most of these too; if a function works on
  Linux native it generally works everywhere unless noted.
- **(C path)** — only resolves through the C-emitter pipeline; calling it
  from `--native` will produce an `UNSUPPORTED` marker and crash at runtime.
- **(wasm)** — also supported by the `compiler/wasm32/wasm_self.k` emitter
  used for the browser playground and `tests/wasm` regression. As of 2.2 the
  WASM target covers I/O via `kp`, the canvas surface
  (`canvas_clear` / `canvas_circle` / `canvas_line` / `canvas_set_fill` /
  `canvas_set_stroke` / `canvas_width` / `canvas_height`), `random_int`,
  `time_ms`, the string core (`len`, `substring`, `s[i]`, `startsWith`,
  `toInt`, `count`, `split`, `lineCount`, `getLine`, `isTruthy`),
  StringBuilder (`sbNew` / `sbAppend` / `sbToString`), `arg` / `argCount`
  (stubbed to "no args"), and the GC shadow-stack ops emitted by every
  function entry.

When in doubt, run `kcc.sh --native --ir foo.k` and look for `UNSUPPORTED`
lines, or `bash tests/wasm/RUN.sh` for the WASM scorecard.

---

## I/O

### print(s) / kp(s) — (native)
Prints `s` followed by a newline to stdout. `kp` is a short alias.

### printErr(s) — (native)
Prints `s` followed by a newline to stderr.

### readFile(path) — (native)
Reads a file's contents. Returns `""` if the file does not exist.

### writeFile(path, data) — (native)
Writes `data` to a file. Returns `"1"` on success, `"0"` on failure.

### arg(n) — (native)
Returns command-line argument `n` (0-based, skipping the program name).

### argCount() — (native)
Returns the number of command-line arguments.

### exit(code) — (native)
Exits the program with the given exit code. Does not return.

### readLine(prompt) — (native)
Prints `prompt` then reads a line from stdin (no trailing newline).

### scan(prompt) — (stdlib)
Human-facing input helper. Prints `prompt` when non-empty, then reads one line from stdin.

### get() — (stdlib contract)
Human-facing single-key input. Native backends should read one key with no Enter and no echo. The current stdlib fallback reads a line and returns its first character.

### getEcho() — (stdlib contract)
Single-key input with echo. Native backends should echo the key as it is read. The current stdlib fallback shares `get()`.

### input() — (stdlib)
Reads a line from stdin with no prompt. Python-facing code lowers to the same scan path.

### deleteFile(path) — (C path)
Removes a file. Returns `"1"` on success.

### shellRun(cmd) — (native)
Runs `cmd` via the system shell and returns its exit code as text (`"0"`
means success). The child inherits stdout and stderr; neither is captured.
Use `exec(cmd)` to capture stdout instead. Both take shell command strings,
not argument arrays; quote untrusted arguments before constructing a command.

### environ(name) — (C path)
Returns the value of an environment variable, or `""` if not set.

---

## Strings

### len(s) — (native)
Returns the byte length of `s`. Smart-int aware: `len(0)` → `"1"`.

### substring(s, start, end) — (native)
Returns the substring from `start` to `end` (exclusive).

### s[i] — (native)
Indexing returns the single-byte character at position `i`.

### startsWith(s, prefix) — (native)
Returns `"1"` if `s` starts with `prefix`.

### endsWith(s, suffix) — (native)
Returns `"1"` if `s` ends with `suffix`.

### contains(s, sub) — (native)
Returns `"1"` if `s` contains `sub`.

### indexOf(s, sub) — (native)
Position of `sub` in `s`, or `"-1"` if not found.

### replace(s, old, new) — (native)
Replaces every occurrence of `old` with `new`.

### trim(s) — (native)
Strips leading and trailing whitespace.

### toUpper(s) / toLower(s) — (native)
Case conversion.

### reverse(s) — (native)
Byte-reverses a string.

### repeat(s, n) — (native)
Returns `s` repeated `n` times.

### charCode(s) — (native)
Returns the numeric code of the first byte of `s`.

### fromCharCode(n) — (native)
Returns a one-character string with code `n`.

### isDigit(s) — (native)
`"1"` if the first byte is a digit (`0`..`9`).

### isAlpha(s) — (native)
`"1"` if the first byte is a letter.

### lstrip(s) / rstrip(s) — (C path)
Strip only leading or only trailing whitespace.

### center(s, width, pad) — (C path)
Centers `s` within `width`, padding with `pad`.

### padLeft(s, width, pad) / padRight(s, width, pad) — (macOS native 2.4.9)
Left- or right-pad to a byte width. Exactly three arguments are required. Empty
padding leaves the input unchanged; over-width input is not truncated. Partial
pad text fills the final bytes. Declared module/user functions take precedence.

### splitBy(s, delim) — (C path)
Splits `s` on a multi-char `delim`; returns a comma-separated list.

### format(fmt, arg) — (C path)
Replaces the first `{}` in `fmt` with `arg`. Use backtick interpolation
(`` `Hello {name}` ``) instead — that's a language feature and works everywhere.

### eqIgnoreCase(a, b) — (C path)
Case-insensitive string equality.

### words(s) / lines(s) — (C path)
Split on whitespace / newlines into a comma-separated list.

### sprintf(fmt, ...) — (C path)
C-style formatted print to a string.

---

## Numbers

### toInt(s) / parseInt(s) — (native)
Parse a string to an integer string. Smart-int aware.

### abs(n) — (native)
Absolute value.

### pow(base, exp) — (native)
Integer power.

### range(start, end) — (native)
Comma-separated list of integers `[start, end)`.

### min(a, b) / max(a, b) — (C path)
Smaller / larger of two numeric strings.

### sqrt(n) — (C path)
Integer square root.

### sign(n) — (C path)
Returns `"-1"`, `"0"`, or `"1"`.

### clamp(val, lo, hi) — (C path)
Clamp `val` to `[lo, hi]`.

### hex(n) / bin(n) — (C path)
Hex / binary string representation.

### floor(n) / ceil(n) / round(n) — (C path)
For Krypton's integer-only number model these are identity functions on integer
strings; included for compatibility.

### random(n) — (C path)
Random integer in `[0, n)`.

### timestamp() — (C path)
Current Unix timestamp as a string.

### Bit ops: bitAnd / bitOr / bitXor / bitNot / bitShl / bitShr — (C path)
Bitwise operations on numeric strings.

### 64-bit ops: add64 / sub-via-add64 / mul64 / div64 / mod64 — (C path)
64-bit arithmetic helpers, used by code generators that need to sidestep the
1 GiB smart-int boundary.

### Floats: toFloat, fadd, fsub, fmul, fdiv, fformat, feq, flt, fgt, ffloor, fceil, fround, fsqrt — (C path)
Float/double helpers. Krypton's runtime model is still string-based; these
parse, compute, and re-format.

---

## Lists

Lists are comma-separated strings: `"a,b,c"`.

### split(lst, i) — (native)
Returns the item at index `i`.

### length(lst) / count(lst) — (native)
Returns the number of items.

### range(start, end) — (native)
See "Numbers".

### first(lst) / last(lst) / head(lst, n) / tail(lst, n) — (C path)
First/last item, first-`n` items, last-`n` items.

### append(lst, item) — (C path)
Append `item` to the end.

### slice(lst, start, end) — (C path)
Items from `start` to `end` (exclusive).

### removeAt(lst, i) / replaceAt(lst, i, val) / remove(lst, item) — (C path)
Index-based / value-based removal and replacement.

### sort(lst) — (C path)
Numeric-aware sort.

### unique(lst) — (C path)
Drops duplicates, preserving first-occurrence order.

### fill(n, val) — (C path)
List of `n` copies of `val`.

### zip(a, b) — (C path)
Element-by-element interleave.

### listIndexOf(lst, item) — (C path)
Position of `item`, or `"-1"`.

### every(lst, val) / some(lst, val) — (C path)
All-equal / any-equal predicates.

### countOf(lst, item) — (C path)
Number of occurrences.

### sumList(lst) / minList(lst) / maxList(lst) — (C path)
Numeric reductions.

### listMap(lst, prefix, suffix) / listFilter(lst, val) — (C path)
Wrap each item in `prefix`/`suffix` / keep items matching `val` (or `!val`).

---

## Maps

Maps are interleaved key-value comma-separated strings: `"name,Alice,age,30"`.

### mapGet(map, key) / mapSet(map, key, val) / mapDel(map, key) — (C path)
Map operations.

### keys(map) / values(map) / hasKey(map, key) — (C path)
Inspection.

---

## Structs

Static structs declared with `struct Name { let field; ... }` use a fast
slot-array representation in the C path and a linked-list of bindings in the
native pipeline. Both expose the same API.

### structNew() — (native)
Creates a new empty dynamic struct.

### setField(obj, name, val) — (native)
Sets a field. **Returns the updated struct** — assign back: `obj = setField(obj, ...)`.
The C runtime mutates in place, but the native runtime is functional, so always
re-assign for portability.

### getField(obj, name) — (native)
Returns the field value, or `""` if not set.

### hasField(obj, name) — (native)
`"1"` if the field exists.

### structFields(obj) — (native)
Comma-separated list of field names.

---

## Line Operations

### getLine(s, i) — (native, wasm)
Returns the `i`-th newline-separated line. Index is 0-based.

### lineCount(s) — (native, wasm)
Number of newline-separated lines. Counts `'\n'` bytes, then adds 1 iff
the string is non-empty AND doesn't end in `'\n'`, so `lineCount("a\nb\n")`
returns `2`, not `3`. `lineCount("")` returns `0`.

The WASM backend implements both at function indices 20 (`$lineCount`)
and 21 (`$getLine`) in every emitted module — they are
newline-separator counterparts to the existing `$count` / `$split`
helpers.

---

## Pairs

Pairs are encoded as `"value,position"` strings, used pervasively by parser
helpers in the compiler.

### pairVal(p) / pairPos(p) / pairNew(val, pos) — (stdlib)
Defined in `stdlib/pair.k`. Until native module imports are wired, inline these
in programs that target the native pipeline (see `tests/test_pair_ops.k`).

---

## StringBuilder

Efficient string assembly without repeated concatenation.

### sbNew() — (native)
Creates a new StringBuilder.

### sbAppend(sb, s) — (native)
Appends `s`. Auto-stringifies a small-int second argument. Returns the handle.

### sbToString(sb) — (native)
Returns the accumulated string.

---

## Environment (Low-level)

A linked-list of `{name, value, prev}` bindings used internally by the
interpreter and as the storage backend for dynamic structs in the native runtime.

### envNew() — (native)
Empty environment (`null` sentinel).

### envSet(env, key, val) — (native)
Adds a binding; returns the new environment head.

### envGet(env, key) — (native)
Looks up `key`; returns `""` if not found.

---

## Result helpers

Used by the IR / interpreter for parser-style return values.

### makeResult(tag, val, env, pos) — (C path)
### getResultTag(r) / getResultVal(r) / getResultEnv(r) / getResultPos(r) — (C path)
Pack/unpack helpers.

---

## Type and Conversion

### toStr(s) — (native)
Identity. All values are already strings.

### isTruthy(s) — (native)
`"1"` if `s` is truthy by Krypton's rules (not `""`, `"0"`, or `"false"`).

### type(s) — (C path)
Returns `"number"` if `s` parses as a number, else `"string"`.

### assert(cond, msg) — (C path)
If `cond` is falsy, prints `msg` to stderr and exits with code 1.

### throw(msg) — (native via `throw` keyword)
Throws an exception. Use the keyword form `throw "message"`; the function form
exists only in the C path.

---

## Compiler-internal (advanced)

Used by code generators / AOT build steps. Almost all are C-path only because
they touch raw pointers and would need explicit wiring through the native
pipeline to be safe.

- `tokenize(s)`, `tokAt(toks, i)`, `tokVal(t)`, `tokType(t)` — Krypton tokenizer.
- `bufNew(n)`, `bufSetByte`, `bufSetDword`, `bufSetDwordAt`, `bufGetWord`,
  `bufGetDword`, `bufGetDwordAt`, `bufGetQword`, `bufGetQwordAt`, `bufStr` —
  byte-buffer manipulation for hand-emitting machine code.
- `writeBytes(path, hex)` — writes a binary file from a hex-encoded string.
- `funcptr(name)` — returns a Krypton-compiled function as a raw `char*`
  function pointer for callbacks.
- `callPtr(fp, ...)` — invokes a function pointer.
- `ptrDeref(p)` / `ptrIndex(p, i)` — raw memory access.
- `structAddr(obj)` / `toHandle(p)` / `handleInt(h)` / `handleGet(h)` /
  `handleOut(h)` / `handleValid(h)` — handle / pointer interop helpers.
- `sizeOf(typeName)` — C-type size lookup.
- `exec(cmd)` — run a shell command and return stdout verbatim, including
  trailing newlines. Does not return the exit code or capture stderr.

---

## Garbage collection (added 1.7.5+)

The Windows native runtime exposes allocation tracking and a soft
limit on the bump arena. Linux ELF and macOS arm64 backends do not yet
have these — they're scheduled to catch up before final 2.0.

### gcAllocated() — (native, Windows; 1.7.5+)
Total bytes allocated by `__rt_alloc` since process start (lifetime
cumulative). Returns int-string. Useful for diagnosing per-scope
allocation cost: read before and after a chunk of work, subtract.

### gcLimit() — (native, Windows; 1.7.5+)
Current soft allocation cap (int-string). `"0"` means unlimited.

### gcSetLimit(n) — (native, Windows; 1.7.5+)
Set the soft cap. If `gcAllocated()` ever exceeds `n`, the next
`__rt_alloc` call abort the process cleanly with `ExitProcess(99)`.
Use to bound pathological allocation patterns (the `kcc.exe` 50 GB
blowup that motivated this would have aborted at, say, `gcSetLimit(1<<30)`).

### gcCollect() — (native, Windows; 1.7.5+)
Placeholder. Returns `"0"`. Real mark-sweep semantics ship in 2.0.

### gcReset() — (native, Windows; 1.7.6 internal+)
Recycles the arena: zeros `slab_off` (so the next allocation starts at
the slab's beginning), zeros `alloc_total`, and frees every slab in
the chain except the first via `HeapFree`. Use at scope boundaries
where you know everything allocated since process start (or since the
last reset) is no longer needed. Returns `"0"`.

### gcCheckpoint() — (native, Windows; 1.7.8 internal+)
Returns an opaque token capturing the current arena state (`slab_curr`
+ `slab_off`). Pair with `gcRestore(token)` for scope-bound bulk free
without disturbing pre-checkpoint allocations.

### gcRestore(token) — (native, Windows; 1.7.8 internal+)
Rewind the arena to the state captured by `gcCheckpoint()`. Walks the
slab chain from `saved_slab_curr->next`, frees each subsequent slab
via `HeapFree`, restores `slab_curr`/`slab_off`. **The token is
single-use** — its memory falls in the rewound range and gets
overwritten by the next allocation. Take a fresh `gcCheckpoint()` for
each scope; never reuse a token across loop iterations.

Idiomatic per-iteration cleanup:
```krypton
while running == 1 {
    let ck = gcCheckpoint()
    doScopedWork()
    gcRestore(ck)
}
```

### gcSlabCount() — (native, Windows; 1.8.0 internal+)
Number of 64 MB slabs in the chain. Returns int-string. `"1"` when
only the first slab is allocated, `"2"`+ once multi-slab kicks in.
`"0"` if no allocation has ever happened.

### gcSlabBytes() — (native, Windows; 1.8.0 internal+)
Bytes used in the current (last) slab — the bump offset `slab_off`
including the 8-byte next-pointer header. Together with
`gcSlabCount()` you can estimate total current usage:

```krypton
let estCurrent = (toInt(gcSlabCount()) - 1) * 67108864 + toInt(gcSlabBytes())
```

### `pure_` function name prefix — (native, Windows; 1.7.9 internal+)
Functions whose name starts with `pure_` get auto-wrapped by the
compiler with `gcCheckpoint()` at entry and `gcRestore()` at exit.
Per-call slab allocations are reclaimed automatically. Caveat: the
wrap appends BEFORE the implicit RETURN, so `pure_` functions must
be **procedural** — no explicit `emit` / `return` of allocated values.

## 2.0 additions

### `gcMark()` — (native, Windows; 2.0)
Walks the shadow stack as roots and marks every reachable allocation
by setting bit 0 of the allocation's size+flags qword (`header[8]`).
Returns the count of newly-marked allocations as a string.

Pure visualization on its own — pair with `gcSweep()` to actually
free unmarked memory. Most users call `gcCollect()` instead, which
does both in sequence.

### `gcSweep()` — (native, Windows; 2.0)
Walks `gcAllocsHead`, rebuilds the chain keeping only marked
allocations (clears the mark bit on survivors), and pushes unmarked
allocations onto the global freelist (`gcGlobals[72]`). Returns the
count of swept allocations.

### `gcCollect()` — (native, Windows; 2.0)
Mark + sweep in one call. Returns the sweep count. Replaces the
1.x no-op stub. Call between events / requests / loop ticks in
long-running programs to keep memory bounded.

### `gcFreelistCount()` — (native, Windows; 2.0)
Returns the count of allocations on the freelist (waiting for reuse).
After a `gcCollect()`, this number indicates how much memory is
available for reuse on the next `__rt_alloc` call.

### `rdtsc()` — (native, Windows; 2.0-alpha)
Reads the x86 time-stamp counter (RDTSC instruction). Returns the
64-bit cycle count as a string. Use for high-resolution benchmarks.

### `pause()` / `mfence()` / `lfence()` / `sfence()` — (native, Windows; 2.0)
Single-instruction asm primitives. `pause()` is a spin-loop hint
(low-power, SMT-friendly). The fences are memory barriers
(`mfence` = full, `lfence` = load, `sfence` = store).

### `mmapFile(path)` / `mmapPtr(m)` / `mmapOk(m)` / `mmapClose(m)` — (Krypton, `k:mmap`; 2.0)
Win32 `CreateFileMappingA` + `MapViewOfFile` wrappers. `mmapFile`
returns a Krypton env with `ptr`, `h`, `hMap` keys. `mmapPtr` extracts
the raw `*u8` mmap pointer (use `bufGetByte(p, i)` to read individual
bytes with no copy into the GC heap). Always pair with `mmapClose`.

### Lambdas + closures — (native; 2.0)

`func(...) { ... }` (or `fn(...) { ... }`) in expression position is a
first-class value: it can be stored in a local, passed as an argument,
returned from a function, and called via `f(args)`. A capture-free
lambda emits as a plain function pointer; one that references free
variables emits as a snapshot-capturing closure (see
[Types → Closures](types.md#closures)).

The `stdlib/fp.k` module provides `map`, `filter`, `reduce`, `each`,
`find`, `any`, `all`, `zip`, `enumerate`, `take`, `drop`, `count`,
`range`, and `join` over comma-separated lists.

### `bufNew(n)` / `bufGetByte(b,i)` / `bufSetByte(b,i,v)` / `bufGetWordAt(b,off)` / `bufGetDwordAt(b,off)` / `bufGetQwordAt(b,off)` (+ Set/BE variants) — (native; 2.0)

Raw-byte buffer primitives used by the typed-pointer codegen. You can
call them directly, but most code goes through the typed-pointer sugar
(`let p: *u32 = buf; p[i]` lowers to `bufGetDwordAt(buf, i*4)`).

### BSD sockets — (native, macOS arm64; 2.2-unreleased)

Direct BSD-socket syscalls, **no libc / no clang**. Emitted by
`compiler/macos_arm64/macho_arm64_self.k` as inline `svc` instructions.
Used by `stdlib/server_native.k` to ship a complete HTTP server with
zero `cfunc` blocks on macOS.

| Builtin | Purpose |
|---|---|
| `sockMake()` | Creates an AF_INET / SOCK_STREAM socket. Returns fd ≥ 0 on success, –1 on failure. |
| `sockBind(fd, hi, lo)` | Binds `fd` to a port. Port is split into two 16-bit halves (`hi` × 65536 + `lo`) for the smart-int range. |
| `sockListen(fd, backlog)` | Marks `fd` passive with the given listen backlog. |
| `sockAccept(fd)` | Blocks until a client connects. Returns the new client fd (≥ 0) or –1. |
| `sockRecv(fd, buf, len)` | Reads up to `len` bytes into a `*u8` buffer. Returns byte count. |
| `sockRecvStr(fd)` | Reads until the kernel returns 0 (EOF or short read) and returns the whole payload as a Krypton string. Convenience for HTTP-style request reads. |
| `sockSend(fd, buf, len)` | Writes `len` bytes from `buf`. Returns the byte count actually written. |
| `sockClose(fd)` | Closes a socket. Returns the underlying `close(2)` return value. |

A higher-level pure-Krypton HTTP server wrapping all of these lives in
`stdlib/server_native.k` — see the [HTTP server](#http-server) section
below.

### HTTP server — `k:server_native` — (native, macOS arm64; 2.2-unreleased)

`import "k:server_native"` gives you a complete server in pure Krypton
on top of the BSD-socket builtins. State is **threaded explicitly**
(the caller holds the listening fd + per-request string) because Krypton
imports today export functions only — module-level `let` state does NOT
survive the import boundary.

| Function | Returns | Purpose |
|---|---|---|
| `serverListen(port)` | fd ≥ 0 or –1 | Bind + listen on the given port (string). |
| `serverAccept(sock)` | client fd or –1 | Block until a client connects. |
| `serverRead(client)` | request string | Read the raw HTTP request via `sockRecvStr`. |
| `serverSend(client, response)` | bytes written | Write a fully-formatted response back. |
| `serverClose(fd)` | `""` | Close listener or client socket. |
| `reqMethod(req)` / `reqPath(req)` / `reqQuery(req)` / `reqBody(req)` / `reqHeaders(req)` / `reqHeader(req, name)` | string | Parse the request, no state. |
| `queryValue(req, key)` / `formValue(req, key)` | string | URL-decoded query / form param lookup. |
| `htmlResponse(html)` / `jsonResponse(json)` / `textResponse(text)` | response string | Build a 200 OK response with the right Content-Type. |
| `notFound(message)` / `redirect(url)` | response string | 404 + 302 builders. |
| `serveHtml(client, html)` / `serveJson(client, json)` / `serveText(client, text)` / `serve404(client, msg)` | nothing | Shortcut: build + send in one call. |

`stdlib/server.k` (legacy `cfunc`-backed) still exists for the Windows /
`--gcc` C path — `import "k:server"` there. New macOS code should use
`k:server_native`.

### Windows DLL stdlib catalog — (Krypton, native PE; pending x64_host regen)

These modules wrap Windows DLLs that are IAT-registered in
`compiler/windows_x86/x64.k` but whose **runtime resolution waits on a
fresh `x64_host_windows_x86_64.exe`** -- the source-level wiring shipped
2026-06-13 but the prebuilt host binary in the tree still predates them.
See `docs/backend_history.md#Windows ws2_32 IAT notes` for the regen plan. Until that
regen lands, programs that import these modules will compile but the
new IAT slots stay zero at load time and the calls segfault on first
invocation. Listed here for record so the surface is documented before
the regen.

| Import | DLL | Highlights |
|---|---|---|
| `k:winsock` | `ws2_32.dll` | `wsInit`, `sockMakeWin`, `sockBindWin`, `sockListenWin`, `sockAcceptWin`, `sockRecvStrWin`, `sockSendWin`, `sockCloseWin` |
| `k:shell` | `shell32.dll` | `shellOpen(path)`, `shellOpenUrl(url)`, `shellRevealInExplorer(path)`, `shellPrint(path)`, `shellPickFolder(title)`, `shellKnownFolder(kind)` |
| `k:proc_ex` | `psapi.dll` | `listProcesses()`, `processBaseName(pid)`, `processImagePath(pid)`, `processWorkingSetKb(pid)` |
| `k:iphlp` | `iphlpapi.dll` | `adapterNames()`, `adapterIPv4s()`, `ping(ipv4, timeoutMs)` |
| `k:crypto` | `bcrypt.dll` | `sha256Hex(s)`, `sha256Bytes(s)`, `hmacSha256Hex(key, msg)`, `randInt(upper)`, `randBytes(n)` |

Function names are designed to be cross-platform: the same calls land
on macOS via Objective-K bindings (NSWorkspace for `shellOpen`, libproc
for `proc_ex`, SystemConfiguration for `iphlp`, CommonCrypto for
`crypto`). Cross-platform Krypton programs can import the same `k:*`
name on either platform once the macOS surface ships.

## Notes

- Numeric `+` semantics: when both operands are numeric strings, `+` performs
  integer addition — even via the toStr-via-concat idiom (`"" + 5 + "x"` is
  `5 + "x"` → `"5x"`, not `"5x"`). To force string concat of digit-only tokens,
  use `sbAppend`.
- The native runtime's smart-int convention reserves values ≥ `0x40000000`
  (1 GiB) for string pointers; integers at or above that boundary will be
  misinterpreted as pointers and likely crash. Use `add64` / `mul64` etc. when
  you need more headroom.
- Krypton 2.0 marshals int args + int returns automatically at ~30 known
  Win32 call sites (Sleep, GetTickCount, GetCurrentProcessId, CreateFileA,
  RegOpenKeyExA, etc.). User code can call them directly without cfunc
  wrappers — see `examples/win32_direct.k` and `examples/win32_registry.k`.

---

## Thompson Kernel Boot.S — aarch64 Assembly Functions

**Source:** `KryForge/Kryptos/Thompson-Kernel/arch/aarch64/boot.S` (649 lines)
**Pipeline:** assembled with `clang -target aarch64-linux-gnu`, linked to PE/COFF by
`scripts/build_pe_minimal.py`, ImageBase=0x40000000, EntryRVA=0x00010000.
**UART:** PL011 at MMIO 0x09000000, 115200 baud, 8N1, FIFO enabled.
**Calling convention:** functions preserve x29/x30 (frame pointer + LR) via stp/ldp;
functions called from `krypton_entry` additionally save LR in x19 and restore
before `ret`. All functions clobber x0–x18 as scratch unless noted.

### _start — Kernel entry point (boot.S line 25)

**Inputs:** none (x0 not used)
**Outputs:** none — never returns (enters heartbeat loop)
**Side effects:**
1. Sets `sp` to `__stack_top` via ADRP/ADD (symbol-based PE relocation)
2. Clears frame pointer (`mov fp, xzr`)
3. Initializes PL011 UART at 0x09000000: disables (UART_CR=0), sets IBRD=13/FBRD=1
   (115200 baud at 24MHz), LCR_H=0x07 (FIFO, 8N1), enables UARTEN+TXE+RXE (0x301)
4. Prints `uart_msg` ("Thompson Kernel v0.1 - Phase 0 boot"), `msg_full`
   ("[Kernel] Full symbolic kernel active"), `msg_phase0`
   ("[Phase 0] BSS zeroed, UART initialized, entering Krypton entry") via uart_puts
5. Zero-initializes `.bss` from `__bss_start` to `__stack_top` (8-byte stores)
6. Calls `krypton_entry`
7. On return (never), enters `hang` heartbeat: prints `msg_tick` ("[Kernel] Alive tick")
   with ~1M-iteration delay between ticks, repeats forever

### uart_putc — Write single character to UART (boot.S line 105)

**Inputs:** x0 = character to write (low byte)
**Outputs:** none
**Clobbers:** x5, x6 (scratch, not preserved)
**Side effects:**
1. Computes UART base 0x09000000 in x5, UART_FR address (base+0x18) in x6
2. Spins on UART_FR TXFF bit (bit 5) until transmit FIFO not full
3. Writes character to UART_DR (base+0x00)
**Called by:** uart_puts, uart_print_hex64, uart_print_hex32, uart_print_newline
**Does not preserve:** any registers except those not touched

### uart_puts — Write null-terminated string to UART (boot.S line 119)

**Inputs:** x0 = pointer to null-terminated string
**Outputs:** none
**Preserves:** x29, x30 (LR) via stp/ldp frame
**Clobbers:** x1, x4, x5, x6
**Side effects:** reads bytes from string pointer, writes each via uart_putc until NUL
**Called by:** _start, krypton_entry, init_cpu, init_memory, init_interrupts,
init_timer, kudo_init, sched_init, kheap_init, ipc_init, kash_main, fs_init

### uart_print_hex64 — Print 64-bit value as 16 hex chars (boot.S line 137)

**Inputs:** x0 = 64-bit value to print
**Outputs:** none
**Preserves:** x29, x30 (LR) via stp/ldp frame
**Clobbers:** x1-x7
**Side effects:** extracts nibbles MSB-first (shift 60 down to 0 by 4s), maps 0-9 to
'0'-'9' (+48), 10-15 to 'A'-'F' (+55), writes each via uart_putc. Prints exactly 16
chars, no terminator.
**Called by:** init_interrupts

### uart_print_hex32 — Print 32-bit value as 8 hex chars (boot.S line 168)

**Inputs:** x0 = 32-bit value to print (lower 32 bits)
**Outputs:** none
**Preserves:** x29, x30 (LR) via stp/ldp frame
**Clobbers:** x1-x7
**Side effects:** extracts nibbles MSB-first (shift 28 down to 0 by 4s), maps digits,
writes each via uart_putc. Prints exactly 8 chars, no terminator.
**Called by:** kudo_init, sched_init, kheap_init, ipc_init, kash_main

### uart_print_newline — Print CRLF to UART (boot.S line 198)

**Inputs:** none
**Outputs:** none
**Preserves:** x29, x30 (LR) via stp/ldp frame
**Side effects:** writes CR (0x0D) then LF (0x0A) via uart_putc
**Called by:** init_cpu, init_memory, init_interrupts, init_timer, kudo_init,
sched_init, kheap_init, ipc_init, kash_main

### uart_getc — Read single character from UART (boot.S line 211)

**Inputs:** none
**Outputs:** x0 = character read (masked to 8 bits via `and w0, w0, #0xFF`)
**Preserves:** x29, x30 (LR) via stp/ldp frame
**Clobbers:** x5, x6
**Side effects:**
1. Computes UART base 0x09000000 in x5, UART_FR address (base+0x18) in x6
2. Spins on UART_FR RXFE bit (bit 4) until receive FIFO not empty
3. Reads UART_DR (base+0x00), masks to 8 bits, returns in x0
**CONFLICT:** boot.S comment states "x0 = character read (0xFF = none, but we wait
until data available)". The code never returns 0xFF/"none" — it blocks in
`uart_getc_wait` until RXFE is clear (data available), then returns the character.
**Not called by:** any function in boot.S (declared .global but unused in current
build)

### krypton_entry — Krypton entry point / Phase 0 orchestrator (boot.S line 232)

**Inputs:** x0 = boot info (0 = legacy boot, unused)
**Outputs:** none — never returns (enters heartbeat loop)
**Preserves:** x29, x30 (LR) via stp/ldp frame
**Side effects:** calls the following Phase 0 functions in order, printing a status
string after each via uart_puts:
1. `init_cpu` → prints msg_init_cpu ("[Phase 0] init_cpu() complete")
2. `init_memory` → prints msg_init_memory ("[Phase 0] init_memory() complete")
3. `init_interrupts` → prints msg_init_interrupts ("[Phase 0] init_interrupts() complete")
4. `init_timer` → prints msg_init_timer ("[Phase 0] init_timer() complete")
5. `sched_init` → prints msg_sched_init ("[Phase 0] sched_init() complete")
6. `kheap_init` → prints msg_kheap_init ("[Phase 0] kheap_init() complete")
7. `ipc_init` → prints msg_ipc_init ("[Phase 0] ipc_init() complete")
8. `kudo_init` → prints msg_kudo_init ("[Phase 0] kudo_init() complete")
9. `kash_main` → prints msg_kash_start ("[Phase 0] kash_main() started")
10. `fs_init` → prints msg_fs_init ("[Phase 0] fs_init() complete")
11. Prints msg_phase0_done ("[Phase 0] Krypton entry complete, entering heartbeat")
12. Enters `krypton_hang` heartbeat: prints msg_tick with delay loop, forever
**Verified by:** build/proof/STAGE_CURRENT_BOOT_VERDICT.md (QEMU + EDK II AAVMF boot,
all stage lines byte-identical across x2 boots)

### init_cpu — CPU feature initialization (boot.S line 319)

**Inputs:** none
**Outputs:** none
**Preserves:** x29, x30 via x19 (LR save/restore pattern)
**Side effects:** prints `msg_cpu_label` + `msg_cpu_val` ("  MIDR_EL1 = 0x410FD030
(Cortex-A53)") and `msg_mpidr_label` + `msg_mpidr_val` ("  MPIDR_EL1 =
0x0000000000000000 (cluster 0, cpu 0)") via uart_puts/uart_print_newline
**NOTE:** uses hardcoded string values — does not read MIDR_EL1 or MPIDR_EL1 system
registers despite comment claiming "Prints CPU info without system register reads"
(which is accurate: no registers are read)

### init_memory — Memory manager initialization (boot.S line 347)

**Inputs:** none
**Outputs:** none
**Preserves:** x29, x30 via x19 (LR save/restore pattern)
**Side effects:** prints `msg_bss_label` + `msg_bss_val` ("  __bss_start =
0x00040012000") and `msg_stack_label` + `msg_stack_val` ("  __stack_top =
0x00040014000") via uart_puts/uart_print_newline
**NOTE:** uses hardcoded string values — does not compute actual BSS bounds

### init_interrupts — Interrupt controller initialization (boot.S line 375)

**Inputs:** none
**Outputs:** none
**Preserves:** x29, x30 via x19 (LR save/restore pattern)
**Side effects:** prints `msg_gic_label`, reads `ICC_PMR_EL1` via `mrs x0, icc_pmr_el1`,
prints value via uart_print_hex64, prints newline
**CONFLICT:** boot.S comment states "Reads GICD_CTLR and ICC_PMR_EL1". The code only
reads ICC_PMR_EL1 — GICD_CTLR (at 0x08080000 per comment) is never accessed.

### init_timer — System timer initialization (boot.S line 396)

**Inputs:** none
**Outputs:** none
**Preserves:** x29, x30 via x19 (LR save/restore pattern)
**Side effects:** prints `msg_timer_label` + `msg_timer_val` ("  CNTPCT_EL0 =
0x0000000012345678") via uart_puts/uart_print_newline
**NOTE:** uses hardcoded string value — does not read CNTPCT_EL0 system register

### kudo_init — KUDO capability broker initialization (boot.S line 414)

**Inputs:** none
**Outputs:** none
**Preserves:** x29, x30 via x19 (LR save/restore pattern)
**Side effects:** prints `msg_kudo_label` ("  KUDO magic = "), prints 0xAB via
uart_print_hex32, prints newline
**CONFLICT:** docs/KASH-KUDO-HANDOFF.md describes kudo_check_cap(), kudo_grant_cap(),
kudo_audit() as implemented KUDO capability operations. boot.S's kudo_init prints only
a magic marker (0xAB) — no capability checking, granting, or auditing logic exists in
this function. KASH-KUDO-HANDOFF.md describes a kernel-lang/kudo.k implementation
that does not match the boot.S assembly implementation.

### sched_init — Process scheduler initialization (boot.S line 430)

**Inputs:** none
**Outputs:** none
**Preserves:** x29, x30 via x19 (LR save/restore pattern)
**Side effects:** prints `msg_sched_label` + `msg_sched_procs` via uart_puts, prints
`max_procs = 0x40` (64) via uart_print_hex32, prints `next_pid = 0x1` (1) via
uart_print_hex32, prints newline
**Verified output:** STAGE_CURRENT_BOOT_VERDICT.md shows `max_procs = 00000040` (64)
and `next_pid = 00000001` (1) — matches code

### kheap_init — Static heap allocator initialization (boot.S line 451)

**Inputs:** none
**Outputs:** none
**Preserves:** x29, x30 via x19 (LR save/restore pattern)
**Side effects:** prints `msg_kheap_label` + `msg_kheap_pages` via uart_puts, prints
`pages = 0x64` (100 decimal) via uart_print_hex32, prints `page_size = 0x1000`
(4096) via uart_print_hex32, prints newline
**CONFLICT:** boot.S comment states "// 256 pages = 0x100" next to `movz x0, #100`.
`#100` is decimal 100 (0x64), not 0x100 (256). STAGE_CURRENT_BOOT_VERDICT.md confirms
actual output `pages = 00000064` (100 pages). Comment and code disagree: comment
claims 256 pages (0x100), code loads 100 decimal (0x64).

### ipc_init — Inter-process communication initialization (boot.S line 472)

**Inputs:** none
**Outputs:** none
**Preserves:** x29, x30 via x19 (LR save/restore pattern)
**Side effects:** prints `msg_ipc_label` via uart_puts, prints `max_channels = 0x0A`
(10 decimal) via uart_print_hex32, prints newline
**CONFLICT:** boot.S comment states "// max_channels = 16" next to `movz x0, #10`.
`#10` is decimal 10 (0x0A), not 16 (0x10). STAGE_CURRENT_BOOT_VERDICT.md confirms
actual output `max_channels = 0000000A` (10 channels). Comment and code disagree:
comment claims 16 channels, code loads 10 decimal.

### kash_main — Krypton shell entry (boot.S line 491)

**Inputs:** none
**Outputs:** none
**Preserves:** x29, x30 via x19 (LR save/restore pattern)
**Side effects:** prints `msg_kash_banner` ("kash v0.1 - Thompson Kernel Shell"),
`msg_kash_prompt` ("kash> "), `msg_kash_cmd_echo` ("help\r\n"), `uart_print_newline`,
`msg_kash_ok` ("kash: command executed")
**NOTE:** boot.S comment states "serial input via uart_getc causes QEMU stdio
chardev instability; command echo is simulated to demonstrate interactive command
processing." The `help` command echo and response are hardcoded strings, not read
from the UART. uart_getc is defined but never called by kash_main.
**Verified output:** STAGE_CURRENT_BOOT_VERDICT.md shows banner, prompt, and
"kash: command executed" — matches hardcoded simulation

### fs_init — Filesystem/KAPFS initialization behind KUDO gating (boot.S line 520)

**Inputs:** none
**Outputs:** none
**Preserves:** x29, x30 via x19 (LR save/restore pattern)
**Side effects:** prints `msg_fs_label` ("  KAPFS mounted on /kapsules"), then lists
3 capsules via uart_puts: `msg_kap_kash` ("  capsule: kash.kmod"),
`msg_kap_fs` ("  capsule: fs.kmod"), `msg_kap_sched` ("  capsule: sched.kmod")
**Verified output:** STAGE_CURRENT_BOOT_VERDICT.md shows KAPFS mount + 3 capsules —
matches code
