# Kryptos parity matrix — macOS vs Kryptos/Linux aarch64

One shared core plus platform backends. macOS now; Kryptos/Linux aarch64
next. No forks: editor, Brain, KWeb, and `.htk` ownership lives in shared
Socam/KapsuleUI/stdlib code; only true platform seams live in backends
(`choc_macos`/`socam` on macOS, `choc_linux`/`socam_linux`/`wayland` on
Linux). Status per cell: **working** (proven by run), **stubbed**
(interface exists, backend partial), **missing** (no implementation yet).

| Feature | macOS ARM64 | Kryptos/Linux aarch64 | Next step |
|---|---|---|---|
| Editor | **working** — shared `stdlib/editor.k` (`edApplyHighlight`), used by KWeb Pro Site code + Deploy code pages; screenshot proof | **stubbed** — Brain `linux/document.k` has an arena-backed document model, but `editor.k` is Cocoa-based and does not run on the Wayland backend | Port highlight engine to backend-neutral text storage (seam S1) |
| Brain IDE in new-page template | **working** — Brain's `highlightLang` engine lives in shared `stdlib/editor.k`; KWeb Pro Site code page preloads `site.htk` highlighted | **stubbed** — Brain Linux app exists (`brain-linux.ks`, `linux/display.k`) but does not yet use shared `editor.k` | Brain adopts `k:editor` (drop inline copy); Wayland text seam (S1/S2) |
| KWeb deploy/run | **working** — CLI 2.5.0 `init/build/serve/deploy`; GUI Build/Serve/Deploy/Deploy-code verified | **missing** — no aarch64 deploy/run proof | Build CLI for aarch64; test `serve` + rsync deploy under QEMU/real Kryptos |
| `.htk` handling | **working** — parse/type-check via normal Krypton compile; `kweb build` → 60-file site; serve HTTP 200; `htEscape` safe-by-default for text, attrs auto-escaped | **missing** — no Kryptos-side `.htk` build proof | Same CLI aarch64 build; Wasm output is a later tier (see below) |
| File dialogs | **working** — `chooseFolder` (NSOpenPanel) in KWeb Pro GUI | **stubbed** — no portal/file-chooser seam in `socam_linux` yet | Seam S4: xdg-desktop-portal FileChooser backend |
| Windowing | **working** — AppKit via `choc_macos` + `socamWindowIce` (full-size content, transparent titlebar, pinned appearance) | **stubbed** — Wayland via `choc_linux` + `k:wayland` surfaces exist; glass backdrop unproven | Seam S2/S3: surface + input on Wayland; glass via blur protocol or fallback |
| Dark theme | **working** — Kryptic Ice: true black-ice dark default, locked light gray preserved, appearance pinned per window | **missing** — no appearance system on Kryptos yet | Seam S5: theme preference + `prefers-color-scheme` plumbing to backends |
| Extensions (KWeb Pro port) | **working** — manifest discovery + `ext <name>` runner (CLI + GUI), sample bundled | **stubbed** — port is platform-neutral Krypton (same folders/manifests, `find -maxdepth` discovery, `k:script`-only rule); CLI runner works wherever `kr` runs, GUI pending S1/S2 | Ship sample extension test on Kryptos aarch64 when backend lands |

## Seams (interface · macOS today · Kryptos must provide)

- **S1 — Text storage/rendering.** Interface: `edApplyHighlight(owner, editor, ext, base, dark)` over a text storage with ranged colour attributes. macOS: `NSTextView`/`NSTextStorage` via `k:cocoa` helpers in `stdlib/editor.k`. Kryptos must provide: a Wayland-native text buffer + draw surface exposing the same ranged-attribute operations (Brain `linux/document.k` arena model is the starting point).
- **S2 — Window/surface.** Interface: `socamWindowIce(win,w,h,dark,reduced)` (backdrop, veil, sheen, rim) and plain `surface/view` ops. macOS: `NSVisualEffectView` + gradient layers (`stdlib/socam/window.k`). Kryptos must provide: Wayland surface with background blur (wlr-layer-shell / blur protocol where available) plus the same alpha-composited layers in software via KapsuleUI compositor as fallback.
- **S3 — Input/events.** Interface: click/key/drag callbacks merged into the GUI event pump. macOS: AppKit event loop (`chocRun`/`chocPumpEvents`). Kryptos must provide: Wayland seat/keyboard/pointer translation into the same callback shapes (Brain `linux/display.k` is the existing starting point).
- **S4 — File dialogs.** Interface: choose-folder / open / save returning a path string. macOS: `NSOpenPanel` via okui. Kryptos must provide: xdg-desktop-portal FileChooser (or a native fallback dialog) behind the same plain names.
- **S5 — Appearance/theme.** Interface: `isDarkMode()` + per-window appearance pin. macOS: `NSAppearanceNameAqua/DarkAqua` via `socamWindowIce`. Kryptos must provide: a system theme preference (settings portal or config file) mapped to the same dark/light tokens, defaulting to dark (Kryptic Ice).
- **S6 — Clipboard.** Interface: `okSetClipboard`/`okClipboard` equivalents. macOS: `NSPasteboard` (Choc). Kryptos must provide: `wl_data_device` clipboard with the same text types.

## `.htk` → HTML/CSS/JS/Wasm (planned tier, not yet built)

Markup/structure/styles stay declarative in `.htk`; logic/state/compute
are typed Krypton lowering to Wasm behind a tiny deterministic JS/DOM
bridge. Deliverables when built: parse + type-check + DOM-binding
validation at build time; output `dist/index.html` + assets +
`dist/app.wasm` + loader; diagnostics as structured `[build]`/`[wasm]`/
`[deploy]` log lines with exact file:line:column; incremental builds;
source maps. Until then `.htk` compiles to HTML/CSS/JS strings on the
host (current working path above). No backend claims Wasm output today.
