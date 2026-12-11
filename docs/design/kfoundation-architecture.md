# Krypton Foundation (KFoundation) runtime architecture

Status: **locked product architecture**. Do not rename, re-split, or move UI
into the core runtime. This document is the authority for every platform.

## Product

- Product name: **Krypton Foundation**, short name **KFoundation**,
  namespace style **Krypton.Foundation**.
- One core runtime library, one name per platform convention, one API:
  - Windows: `kryptonfoundation.dll`
  - macOS / Linux: `libkryptonfoundation` (`.dylib` / `.so`)
- Naming rule: Windows elements use Windows-native file names, installer and
  registry conventions where Windows expects them, while keeping the same
  Krypton product names and APIs as macOS/Linux so code and docs stay
  portable.
- Exactly **one runtime version number**, shared by the core library and the
  optional UI libraries.

## What lives inside the core runtime

`kryptonfoundation` contains, as internal parts (not public product names):

- the **libobjk** object runtime (Objective-K object model: classes,
  methods, instances, text, protocols, observers),
- **Objective-K runtime support** (runtime glue, selectors, registration),
- **GC / memory management** (bump allocator, mark/sweep, shadow stack),
- **core classes**,
- **strings**,
- **collections**,
- **file / network basics**.

`libobjk` is an **internal part of kryptonfoundation**, not a public DLL and not a
public product name.

## What lives outside the core

Separate DLLs on top, each linking `kryptonfoundation`:

1. `smackui.dll` - SmackUI (views, geometry, compositor, Vulkan bridge).
2. `socam.dll` - Socam (application/window/event lifecycle).

Rules:

- **No UI in the core runtime DLL.**
- **Do not split the core into multiple small DLLs.**
- UI libraries depend on the core; the core never depends on UI.

## Platform status (Windows ARM64)

| Layer | Status | Evidence |
|---|---|---|
| libobjk runtime (inside kryptonfoundation) | works | `tests/test_libobjk_windows_arm64.k` runs in the Windows 11 ARM64 guest: `[PASS] Windows ARM64 libobjk runtime` (4 KiB + 1 MiB arenas, 256 MiB heap) |
| kryptonfoundation.dll packaging | next phase | needs PE export directory support (`EXPORT` IR op) |
| Objective-K Windows facade (`objkwin`) | partial | blocked on `environ` (needs GetEnvironmentVariable import) |
| SmackUI core (geometry/view/compositor) | works at runtime | `tests/test_smackui_smoke.k` all `[PASS]` on Windows ARM64 |
| SmackUI Vulkan bridge | missing | `vkEnumerateInstanceVersion` call unsupported |
| Socam | missing on Windows | `stdlib/socam` is ObjC/AppKit; compiles but cannot run without the ObjC runtime; no Win32 sibling yet |

## Migration note

The current proof binaries run the object runtime from a statically linked
executable. The next phase packages it as `kryptonfoundation.dll` and proves an
Objective-K program that loads the DLL, creates an object, uses a core
class, and exits cleanly on Windows ARM64.
