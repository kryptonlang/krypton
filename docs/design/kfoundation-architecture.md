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
- Architectures: **ARM64 and x64** on every platform. The installer selects
  the build matching the host architecture; there is one API and one
  version number across both.
- **Entry naming.** `excite` is the primary program entry function; `main`
  is a permanent alias, and `just run` remains grandfathered. Backends,
  tooling, and documentation accept all three.

- **Runtime naming aliases.** `krypton.foundation` / `Krypton.Foundation` / `
  - Windows: `kryptonfoundation.dll`
  - macOS/Linux: `libkryptonfoundation` (`.dylib` / `.so`)
  - Namespace `Krypton.Foundation` used by all public APIs.
  - Alias `Kryptic Glass` denotes the plain-API UI style (KapsuleUI).
  - `SmackUI` is a transitional alias; zero public refs remain after the
    header-rename passes; grep confirmed 0 occurrences across `.k`/`.krh`.
  - Separate `socam.dll`: macOS ObjC/AppKit only; no Win32 sibling yet.
  - `kapsuleui.dll` uses the Kryptic Glass plain API; same UI code on all
    platforms; no UI in the core DLL; one runtime version number, ARM64 + x64.
  - `/kapsules/kash` + `#!/kapsules/kash` shebang + `/kapsules/kst` +
    `#!/kapsules/kst` shebang (KASH stewardship).
  - `.kapsule` / `.kapp` spec: framework-level bundle format; currently a
    design-level specification (no .kapsule/ .kapp files committed yet);
    bundle root `@k:kapsule` IR module namespace, sealed-at-creation
    metadata, runtime entry-point thunk at `gcRva`.
- Exactly **one runtime version number**, shared by the core library and the
  optional UI libraries.
- **KASH stewardship.** KASH (Krypton Atomic Shell) is a Krypton Foundation
  shell product built on this runtime: a sealed, install-first kapsule at
  `/kapsules/kash` (shebang `#!/kapsules/kash`), with the kst runner at
  `/kapsules/kst` (shebang `#!/kapsules/kst`). KASH becomes the Kryptos
  system shell very soon. Naming rules: `KASH` all-caps in prose,
  lowercase `kash`/`kst` only in paths; kapsule names are lowercase and
  live under `/kapsules/<lowercase-name>`, sealed before first run.
  KASH is hidden and unlisted until Brian approves release; it must not
  be presented as a shipped Foundation service before then.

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

1. `kapsuleui.dll` - KapsuleUI (views, geometry, compositor, Vulkan bridge).
2. `socam.dll` - Socam (application/window/event lifecycle).

KapsuleUI uses the **Kryptic Glass** plain API: the same UI code runs on
every platform. The former product name is a transitional alias for
`KapsuleUI` / `kapsuleui`; it is retired once public references reach zero.

Rules:

- **No UI in the core runtime DLL.**
- **Do not split the core into multiple small DLLs.**
- UI libraries depend on the core; the core never depends on UI.

## Platform status (Windows ARM64)

| Layer | Status | Evidence |
|---|---|---|
| libobjk runtime (inside kryptonfoundation) | works | `tests/test_libobjk_windows_arm64.k` runs in the Windows 11 ARM64 guest: `[PASS] Windows ARM64 libobjk runtime` (4 KiB + 1 MiB arenas, 256 MiB heap) |
| kryptonfoundation.dll packaging | works | PE export directory + DLL mode; `kf_loader.exe` loads the DLL, calls the exported ObjK self-test, prints `PASS kryptonfoundation`, exit 0 |
| Objective-K Windows facade (`objkwin`) | partial | `environ` now supported; remaining gaps are ObjC interop and platform bindings |
| KapsuleUI core (geometry/view/compositor) | works at runtime | `tests/test_kapsuleui_smoke.k` all `[PASS]` on Windows ARM64 |
| KapsuleUI Vulkan bridge | missing | `vkEnumerateInstanceVersion` call unsupported |
| Socam | missing on Windows | `stdlib/socam` is ObjC/AppKit; compiles but cannot run without the ObjC runtime; no Win32 sibling yet |

## Migration note

The current proof binaries run the object runtime from a statically linked
executable. The next phase packages it as `kryptonfoundation.dll` and proves an
Objective-K program that loads the DLL, creates an object, uses a core
class, and exits cleanly on Windows ARM64.
