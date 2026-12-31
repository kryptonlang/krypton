# KapsuleUI — Kryptic Ice

KapsuleUI is Krypton's native UI toolkit: pure-Krypton views, geometry, and
software surfaces, plus a Vulkan present path on macOS. It lives in
`stdlib/kapsuleui/` as `#!/kapsules/kash kapsuleui/geometry`, `k:kapsuleui/view`,
`k:kapsuleui/compositor`, `k:kapsuleui/vulkan`, and
`k:kapsuleui/vulkan_bridge`. "Kryptic Ice" is the plain-API style of this
toolkit: public functions carry **no framework prefix and no platform
prefix** — no `wl…` (Wayland) and no `NS…` (AppKit) names in the KapsuleUI
API itself. Platform bindings stay inside the backend modules that need
them (for example the macOS present example's native window setup); user
code calls the plain names below.

## Plain API

Geometry (`k:kapsuleui/geometry`, already plain-named):

- Values: `point(x, y)`, `size(w, h)`, `rect(x, y, w, h)`, `color(r, g, b, a)`, `colorRGB(r, g, b)`
- Fields: `pointX/pointY`, `sizeWidth/sizeHeight/sizeArea`, `rectOriginX/rectOriginY`, `rectWidth/rectHeight`, `rectRight/rectBottom`, `colorRed/Green/Blue/Alpha`
- Ops: `rectContainsPoint/Rect`, `rectIntersects`, `rectIntersection`, `rectInset`, `rightRect`, `belowRect`, `unionRect`, `fromOriginSize`, `equalPoints`, `colorTint`, `colorMultiply`, `colorAddBlend`, `colorScreenCombine`

Views (`k:kapsuleui/view`):

- Create: `view(x, y, width, height, bg)`, `viewAtOrigin(x, y, width, height)`
- Hierarchy: `addSubview(parent, child)`, `removeFromSuperview(root, target)`, `subviewCount(v)`, `subviewAt(v, i)`, `sameView(a, b)`, `findByTag(v, tag)`
- Fields: `viewX/viewY/viewWidth/viewHeight/viewBg/viewTag`, `viewFrame(v)`, `viewFrameOriginX/Y`, `viewFrameWidth/Height`
- Mutation: `setViewFrame`, `setViewBg`, `setViewTag`, `setViewUserInteractionEnabled`, `viewUserInteractionEnabled`
- Geometry: `convertPoint(point, fromView, toView)`, `hitTest(v, point)`
- No superview back-pointer is stored (value semantics): hierarchy
  functions return the updated root, so always reassign —
  `root = addSubview(root, child)`.

Surfaces (`k:kapsuleui/compositor`):

- Create: `surface(width, height)` — an RGBA pixel buffer
- Fields: `surfaceWidth`, `surfaceHeight`, `surfaceStride`, `surfaceBuffer`
- Draw: `surfacePixel`, `surfaceSetPixel`, `surfaceClear`, `surfaceFillRect`, `surfaceStrokeRect`
- Present: `viewDisplayRect(view, surface, ax, ay)` paints a view tree into a surface

Vulkan (`k:kapsuleui/vulkan`, `k:kapsuleui/vulkan_bridge`):

- Version/exts: `vkMajor/Minor/Patch`, `vkProbe`, `vkHasExtension`, `vkStrListBlock`
- Instance/device: `vkInstanceInit`, `vkInstanceDestroy`, `vkDeviceList`, `vkDeviceProperties`, `vkDeviceName`, `vkDeviceTypeName`
- Upload: `vkFindHostCoherentType`, `vkStagingCreate`, `vkStagingDestroy`, `vkStagingUpload`
- `VK_*` constants are plain upper-case names as in the Vulkan spec.

Minimal end-to-end (`examples/kapsuleui_hello.k`):

just run {
    let root = view(0, 0, 32, 32, colorRGB(64, 64, 64))
    root = addSubview(root, view(4, 4, 24, 24, colorRGB(255, 0, 0)))
    let s = surface(32, 32)
    viewDisplayRect(root, s, 0, 0)
    print(colorRed(surfacePixel(s, 8, 8)))
}

## Naming rules for new KapsuleUI code

- New public functions use plain descriptive names (`surface`, `view`,
  `addSubview`, `vkInstanceInit`); do not add a framework prefix.
- Do not name KapsuleUI API functions with `wl…` or `NS…` prefixes. If a
  backend must call a platform API, keep that call inside the backend and
  expose the plain KapsuleUI name at the boundary.
- Module names are `kapsuleui_*`; import paths are `k:kapsuleui/<module>`.

## Kryptic Glass scheme (approved)

Semantic tokens in `stdlib/kapsuleui/geometry.k` as `glass*(dark)` where
`dark` is 1 for dark mode, 0 for light. Approved values:

| Token | Dark | Light |
|---|---|---|
| `glassWindowBg` / `iceWindowBg` | #000000 (0,0,0) | #F5F5F7 (245,245,247) |
| `glassSurface` / `iceSurface` | #0D131A (13,19,26) | #FFFFFF (255,255,255) |
| `glassRaised` / `iceRaised` | #161F29 (22,31,41) | #FFFFFF (255,255,255) |
| `glassText` / `iceText` | #E9F3FA (233,243,250) | #141417 (20,20,23) |
| `glassSecondaryText` / `iceSecondaryText` | #8DA1B2 (141,161,178) | #6E6E76 (110,110,118) |
| `glassBorder` / `iceBorder` | #1D2936 (29,41,54) | #D8D8DE (216,216,222) |
| `glassAccent` / `iceAccent` | #67E8F9 (103,232,249) | #0369A1 (3,105,161) |
| `glassAccentText` / `iceAccentText` | #FFFFFF (255,255,255) | #FFFFFF (255,255,255) |
| `glassSelection` / `iceSelection` | #103A4B (16,58,75) | #CCFBF1 (204,251,241) |

Native widgets should prefer the ObjK layer's `okSystem*` semantic colors
(system-adaptive); the `glass*` tokens are the fixed Kryptic Glass palette
for KapsuleUI surfaces drawn in pure Krypton. `ice*` names are the preferred
spelling in new code; `glass*` names remain as aliases (each `ice*` function
emits the corresponding `glass*` call).

## Variable layers (`k:kapsuleui/material`)

Shared material layer above the tokens (same plain API on every platform;
renderers map tokens to platform views):

- **Fade edges/titlebar to smoked zones:** `fadeEdgeAlpha(t, dark, reduced)`
  / `titlebarFadeAlpha(t, dark, reduced)` — clear at the edge, smoothstep
  fade to the full veil inside.
- **Zones:** `zoneBlur(zone, dark, reduced)` (edge/titlebar 0, text ½,
  control ⅓, backdrop full) and `zoneVeil(zone, dark, reduced)` (text
  smoked darker for legibility, control lighter).
- **Gradients:** `gradientVeil(t, dark, reduced)` (~35% veil at top edge →
  full veil at bottom) and `gradientBlur(t, dark, reduced)`, both on
  `smoothStep256` easing.
- **Saturation:** `saturatePercent(dark, reduced)` token (115 dark / 108
  light / 100 reduced) for backdrop filters; compositors without a
  saturation hook ignore it.
- **Cards/controls:** `cardSurface` / `controlSurface` translucent fills,
  `rimColor`, `shadowAlpha`, `focusRingColor`, `cardStackAlpha` (assertable
  composite alpha). Reduced transparency collapses every profile to fully
  opaque / zero blur / no sheen or shadow.
- Light scheme carries the same layering (blur 22, sheen 22, card alpha
  150) so light mode reads as glass, not flat.

Proof status: alpha/stack math unit tests pass
(`tests/test_kapsuleui_material.k`); ObjK-layer converters
(`okGlassColor/okGlassColorA` in `stdlib/objk.k`, `chocGlassColor*` in
`stdlib/choc_macos.k`) added with `tests/macos/test_glass_nscolor.k`.
Screenshots proof via `examples/kapsuleui_glass_demo.ks` **pending
Brian approval before baking into Socam defaults**.

**Kryptic Ice variant C** is the baked light-mode default: light frosted
header with mask-top 175, thin veil (alpha 0), sheen 90, rim 200. Dark mode
preserves the original smoked blur (veil 52 alpha, rim 175).

## Mail controls (`k:kapsuleui/mail`)

Built on the existing view hierarchy; the Kryptic Ice material is consumed
as-is and stays untouched.

- **Data interface:** `messageSource()` / `messageSourceAppend(src, m)` /
  `messageSourceCount` / `messageSourceAt`, with records from
  `message(id, sender, subject, preview, body, timestamp, folder, unread)`.
  This is the seam the Socam IMAP client feeds later; controls never touch a
  mailbox, socket, or credentials.
- **Source interface (adapter protocol):** `sourceFolders`,
  `sourceMessages`, `sourceMessageById`, `sourceMarkRead`, `sourceMove`,
  plus ordered access (`sourceCount` / `sourceAt`) and
  `sourceUnread` / `sourceUnreadInFolder` / `sourceFilter` /
  `sourceUpdateField`. The original fake inbox is the `"memory"` adapter;
  `tableMessageSource` is a second id-indexed `"table"` adapter and
  `fakeMailboxTable()` exposes the same data through it. Controls read
  sources only through this protocol.
- **Virtualized message list:** `messageList(x, y, w, h, rowHeight, src)`
  materializes only the half-open window `[first, end)` (plus optional
  overscan) via `messageListBuild`; `messageListSetScroll` /
  `messageListScrollBy`, row rects and hit testing, selection, and unread
  helpers.
- **Three-pane layout:** `threePane(totalWidth)` (folders | list | reading),
  `threePaneResizeFolder` / `threePaneResizeList` / `threePaneDrag`, pane
  rects, and splitter hit testing. Minimum widths are 140/240/320; widths
  always tile the total, and the layout degrades proportionally below the
  minimum sum.
- **Unread and badges:** `badgeText` (caps at `99+`), `badgeWidth`,
  `badgeView`, `folderListForSource`, `folderRowView`, `folderListBuild`;
  folder and row counts come from the same message source as the list.
- **Thread and grouped views:** `threadKey` (Re:/Fwd: collapsed),
  `groupMessages(src, mode)` for threads or any record field
  (`"sender"`, `"folder"`), `threadList`, group accessors
  (`groupCount`/`groupUnread`/`groupIndexes`/...), expand/collapse, and
  `messageSourceFilter` to open a thread in a message list; `groupRowView` /
  `groupListBuild` render the grouped rows, and `groupListVirtual` windows
  them with the same row math as the message list
  (`groupListFirstRow`/`groupListEndRow`, scroll clamping, overscan).
- **Rich compose and edit:** `compose()` with to/cc/bcc/subject/body,
  caret motion, insert/backspace/delete, styled spans
  (`composeSetStyle`, `composeSpanAt`), undo/redo, attachments, validation
  (`composeError` / `composeValid`), `composeToMessage` for the Drafts
  source, and `composeView`.
- **Address token field:** `contact(...)` chains, `tokenField()` with
  `tokenFieldSetInput` autocomplete (case-insensitive name or address
  prefix, capped at five), `tokenFieldAccept` / `tokenFieldCommit` /
  `tokenFieldRemove`, and `tokenFieldView`.
- **Search with filter chips:** `searchControl()`, `searchSetQuery`,
  `searchAddChip` / `searchToggleChip`, case-insensitive matching across
  sender, subject, preview and body, chip filters ANDed together,
  `searchResults` / `searchResultCount`, and `searchView`.
- **Swipe actions:** `swipeList(src, mode, rowHeight, width)` on thread rows,
  with `swipeActions` (Read / Archive / Trash), gesture state
  (`swipeBegin` / `swipeMove` / `swipeEnd` / `swipeOpen` / `swipeClose`),
  action geometry and hit testing, `swipeRowView` / `swipeListBuild`, and
  `swipePerform` wired through `messageSourceUpdateField` (unread or folder)
  before rebuilding the thread list from the source.
- **Mail app shell:** `mailApp(src, width, height)` assembles the folder list
  with badges, virtualized message list, reading pane, and swipe actions over
  any adapter; `mailAppOpenFolder`, `mailAppOpenMessage`, `mailAppMarkRead`,
  `mailAppSwipeOpen` / `mailAppSwipePerform`, and `mailAppView`. The app only
  calls the source interface, so an adapter swap needs no app changes.
- **Fake data:** `fakeMailbox()` (24 messages, five folders) and
  `fakeContacts()` for the demo and tests only.

Tests: `tests/test_kapsuleui_mail.k` covers the source interface,
virtualization window math, pane constraints, and badge counts;
`tests/test_kapsuleui_mail_slice2.k` covers threads/groups, compose/edit,
the token field, and search; `tests/test_kapsuleui_mail_swipe.k` covers the
swipe actions and their source-interface wiring;
`tests/test_kapsuleui_mail_source_interface.k` covers the adapter protocol
and swaps a second source shape behind the controls;
`tests/test_kapsuleui_mail_app.k` drives the assembled app end to end on both
adapters; `tests/test_kapsuleui_mail_group_virtual.k` covers the virtualized
grouped list.
`examples/kapsuleui_mail_demo.k` exercises all of them with fake data.

## Examples and tests

```sh
export KRYPTON_ROOT="$PWD"
KCC="$PWD/bootstrap/kcc_driver_macos_aarch64"
"$KCC" examples/kapsuleui_hello.k -o /tmp/kapsuleui_hello && /tmp/kapsuleui_hello   # kapsuleui-iso-ok
"$KCC" tests/test_kapsuleui_smoke.k -o /tmp/kapsuleui_smoke && /tmp/kapsuleui_smoke # [PASS] kapsuleui smoke
"$KCC" tests/test_kapsuleui_mail.k -o /tmp/kapsuleui_mail_test && /tmp/kapsuleui_mail_test # [PASS] kapsuleui mail
"$KCC" tests/test_kapsuleui_mail_slice2.k -o /tmp/kapsuleui_mail2_test && /tmp/kapsuleui_mail2_test # [PASS] kapsuleui mail slice 2
"$KCC" tests/test_kapsuleui_mail_swipe.k -o /tmp/kapsuleui_swipe_test && /tmp/kapsuleui_swipe_test # [PASS] kapsuleui mail swipe
"$KCC" tests/test_kapsuleui_mail_source_interface.k -o /tmp/kapsuleui_srcif_test && /tmp/kapsuleui_srcif_test # [PASS] kapsuleui mail source interface
"$KCC" tests/test_kapsuleui_mail_app.k -o /tmp/kapsuleui_app_test && /tmp/kapsuleui_app_test # [PASS] kapsuleui mail app
"$KCC" tests/test_kapsuleui_mail_group_virtual.k -o /tmp/kapsuleui_gv_test && /tmp/kapsuleui_gv_test # [PASS] kapsuleui group virtual
"$KCC" examples/kapsuleui_mail_app.k -o /tmp/kapsuleui_mail_app && /tmp/kapsuleui_mail_app # app-ok
"$KCC" examples/kapsuleui_mail_demo.k -o /tmp/kapsuleui_mail_demo && /tmp/kapsuleui_mail_demo # demo-ok
"$KCC" examples/kapsuleui_present.k -o /tmp/kapsuleui_present                      # see Known limits
```

Browser previews in `kweb/runner.js` expose the same plain names
(`view`, `addSubview`, `surface`, …) for the playground examples.

## Known limits (probed 2026-12-12, macOS arm64 2.5.0)

- Fixed by the 2026-12-12 self-host rebuild: the shipped `macho_host`
  predated the Vulkan routing in `macho_arm64_self.k`, so every `vk*` call
  failed codegen as unknown. Rebuilding frontend + backend from source
  (IR fixpoint verified) and narrowing `_isVulkan` to the exact loader
  entry-point list (`headers/vulkan.krh` names; local `vk*` helpers such
  as `vkProbe` are no longer misrouted to libvulkan) makes
  `tests/test_vulkan_probe.k` pass (loader 1.4.363, `vkCreateInstance`
  rc=0 over MoltenVK, device `Apple M4` enumerated) and
  `examples/kapsuleui_present.k` compile and present 90 frames.
- The present example needs MoltenVK + the Vulkan loader at run time
  (macOS arm64 only) and is not part of the smoke test.

Status of the surrounding trees: in-tree KapsuleUI (`stdlib/kapsuleui/*`)
remains Apache-2.0; `ecosystem/kapsuleui/` is the reserved proprietary
line (see its README). Consumer modules `k:choc_linux` and `k:socam_linux`
import the compositor as `k:kapsuleui/compositor` and use the plain
surface names.

## Mail Tor routing (SMTP over Tor, fail-closed)

Classification (this slice): **NEWLY WRITTEN** (code + evidence) / **VERIFIED CURRENT** (existing SMTP/IMAP/mail controls unchanged) / **GAP REMAINING** (Linux SMTP verification).

### What is implemented (code)
- `krypton/stdlib/kapsuleui/smtp.k`: `smtpNewTor(host, port)` sets `useTor=1`, `torHost=127.0.0.1`, `torPort=9050`. `smtpConnect()` takes a SOCKS5 path when `useTor==1` (no-auth greeting, CONNECT request with ATYP=domain). On any Tor/SOCKS failure it returns an error (`ERR: tor connect failed: ...` / `ERR: tor circuit refused: ...`) and does **not** fall back to clearnet/direct connect. Direct path remains unchanged for `smtpNew()`.
- `krypton/stdlib/kapsuleui/mail_send.k`: `mailAppSendTor(app)` performs a fail-closed preflight (connect via Tor); on failure sets `sendStatus="send-failed: tor unavailable"` and does not send; on success sends and sets `sendStatus="sent-via-tor"`.
- Runtime notes (native macOS arm64 krt path): SOCKS5 is binary; the implementation sends binary bytes in pieces (to avoid null-terminated string concat truncation) and reads SOCKS5 responses with a short drain for embedded-null binary replies. This is a runtime-compatibility adaptation; the fail-closed Tor/no-clearnet property is preserved.

### Evidence (2026-12-31, macOS arm64 native binary via kcc IR -> macho_emit.py -> clang -L/usr/local/krypton/lib -lkrt)

**Negative test (Tor down, fail-closed) — VERIFIED**
- Preconditions: no listener on 127.0.0.1:9050 (Tor stopped). Fake SMTP bound 0.0.0.0 on LAN port 53785 (192.168.1.98 reachable) but never contacted.
- Command/binary: `/tmp/tor_neg_test_bin` (source `/tmp/tor_neg_test.k`, smtpNewTor -> smtpConnect).
- Exact output:
  - `TOR_NEGATIVE connect result=ERR: tor connect failed: -1`
  - `[PASS] Tor negative: connect refused when Tor is down (fail-closed)`
  - exit 0
- Evidence file: `/tmp/tor_negative_evidence.txt`.
- Result: connect to Tor SOCKS proxy refused; no SMTP greeting, no clearnet/direct fallback.

**Positive test (Tor up, mail traverses Tor) — VERIFIED (Tor-routed path)**
- Preconditions: Tor bootstrapped 100% (SocksPort 127.0.0.1:9050). Fake SMTP listening 0.0.0.0:54185 (LAN-reachable). Tor hidden service `yjdqgtikwcsh5f5wnmfysaovo2nf5p4bzacnh37lqmhxpzftrp5xmvad.onion:25 -> 127.0.0.1:54185`.
- Command/binary: `/tmp/tor_pos_test_bin` (source `/tmp/tor_pos_test.k`, smtpNewTor(onion,25) -> smtpConnect -> QUIT).
- Exact output:
  - `TOR_POSITIVE connect result=220 smtp.fake.example.com ESMTP ready`
  - `[PASS] Tor positive: SMTP greeting received through Tor (.onion)`
  - `QUIT=221 Bye`
  - exit 0
- Evidence file: `/tmp/tor_positive_evidence_clean.txt`.
- Routing proof: client connected to local Tor SOCKS5 (127.0.0.1:9050) and requested the .onion; SMTP banner/QUIT were returned over the Tor circuit via the hidden service. No direct clearnet SMTP connect was made by the client.

**Topology note (honest)**
- Fake SMTP binds `0.0.0.0` (LAN interface) so a Tor exit connecting to 127.0.0.1 would reach its own localhost; binding to 127.0.0.1 was corrected to 0.0.0.0.
- A public Tor exit cannot reach RFC1918 LAN addresses (192.168.1.98). Therefore the positive end-to-end Tor proof used a Tor hidden service (.onion) mapped to the local fake SMTP, which exercises a real Tor SOCKS5-routed circuit without clearnet. The fail-closed property is proven by the negative test (Tor down => connect refused, no fallback).

### Compiler/runtime fixes required to run the native evidence (reported to Compiler lane)
- `macho_emit.py` (macos_arm64): fixed BUILTIN/CALL arg reorder for argc>3 (generic LIFO reversal) and fixed save/restore ordering to pop args before saving callee-saved regs (prevents x19 pop undo). Regression test: `krypton/compiler/macos_arm64/tests/test_macho_emit_argorder.py` (2 PASS). The emitter-hang during this session was traced to a local variable-name collision (`i`) introduced during the reorder patch attempt and was corrected (`_ri/_rj`); the installed emitter now matches the fixed source.
- `rt/krt.c` (macos_arm64): real struct get/set (keyed) replacing stub; negative-int IS_PTR guard (so -1 error codes are not treated as pointers in concat/add); sockRecvStr drains binary SOCKS5 replies containing embedded nulls. Rebuilt `libkrt.a`.

### GAP REMAINING (named blocker, unchanged)
- **Linux SMTP verification NOT DONE** (Brian's route decision; not a Linux env blocker to work around): no Docker/podman on this Mac, no Linux VM images, SSH to known hosts denied (publickey/password), no Linux kcc binary/cross toolchain on this Mac. Exact SSH failures remain as previously recorded. Do not retry SSH route.
- Native kcc `-o`/link driver path is not the used path here (compiler emits IR; native binary produced via IR->macho_emit.py->clang). kcc `__main__` body-drop bug observed for some import+funcdef patterns (workaround: straight-line just-run). Compiler lane owns convergence.
- Spec-only (not built): any KapsuleUI mail control surface beyond the existing mail.k/mail_send.k/smtp.k/imap.k wiring described above (e.g. full mailbox UI polish, account management UX, Linux/remote transport validation) is SPEC ONLY, not reported as built.
