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

**- **Kryptos desktop Phase0 protocol inventory.** Wayland-based desktop
  runtime for Krypton. Core protocols (wl_display, wl_compositor,
  wl_keyboard, wl_pointer, wl_seat, wl_shm, wl_touch, wl_data_device,
  wl_data_offer, wl_registry, wl_surface, wl_buffer) implemented in
  `stdlib/wayland.k` (53 func defs, little-endian wire protocol). XDG
  protocols (`xdg_wm_base`, `xdg_surface`, `xdg_toplevel`) active via
  `socam_linux/app.k` and `choc_linux.k`; `xdg_popup`, `xdg_shell` need
  full implementation. Unstable extensions (`zwp_text_input_v3` in
  comments only, `layer_shell`, `linux_dmabuf`, `linux_buffer`,
  `wp_relative_pointer`) not implemented. Idle inhibition and screencopy
  protocols absent. Gaps documented in `docs/design/windows-parity-matrix.md`.

- **Kryptos Dropdown/Layout Parity Spec (light audit, no heavy builds).**
  okUI core (`stdlib/okui_core.k`): 12 funcs (popup, combo, spinner,
  progress, slider, field, button, checkbox, label, choice/choiceIndex,
  add/choose helpers) — frontend present, backend emitters missing across
  all 3 backends (windows/ macOS/ X11); non-editable popup behavior
  (click-to-open, arrow-key nav) not implemented. Keyboard/focus/a11y:
  `choc_macos.k` has editable flag (`setEditable: 0/1`), bezeled flag,
  scroller; `gui.k` has tab management; no focus ring/tab-order/a11y in
  any backend; Wayland key conversion in `choc_linux.k`. Conditional
  controls: no visible/enable/disable in FE/BE. Layout hierarchy/resize:
  `objk_layout.k` has 17 primitives (okRect, okInset, okMove, okResize,
  okTop/B/Left/Right, okBelow/Above/RightOf/LeftOf, okFrameR/
  okButtonR/okCheckboxR/okFieldR/okLabelR/okTextViewR/okProgressR/
  okSpinnerR); `gui.k` has layout stacks (Phase D) and RECT layout
  (4-pixel margins); no layout pass computing child positions from parent
  rect; no per-child resize propagation; `okResize(r,w,h)` emit exists
  but no layout pass. Gaps documented in `docs/design/windows-parity-matrix.md`.

- **Runtime naming aliases.** `krypton.foundation` / `Krypton.Foundation` /
  `kryptonfoundation.dll` / `libkryptonfoundation` (`.dylib` / `.so`),
  one runtime version number, ARM64 + x64; namespace `Krypton.Foundation`
  used by all public APIs. `SmackUI` is a transitional alias; zero public
  refs remain after the header-rename passes (windows/process/winsock
  `.krh` renamed: `type`→`valType`, `process`→`jobObj`, `module`→`dllName`);
  `socam.dll`: macOS ObjC/AppKit only, no Win32 sibling yet.
  `kapsuleui.dll` uses the Kryptic Glass plain API; same UI code on all
  platforms; no UI in the core DLL; one runtime version number, ARM64 + x64.
  `/kapsules/kash` + `#!/kapsules/kash` shebang + `/kapsules/kst`
  shebang (KASH stewardship). `.kapsule` / `.kapp` spec: design-level
  framework-level IR module `@k:kapsule`, sealed-at-creation metadata,
  entry-thunk at `gcRva`; no committed bundles yet in 2.5.0.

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
