# KapsuleUI — Kryptic Glass

KapsuleUI is Krypton's native UI toolkit: pure-Krypton views, geometry, and
software surfaces, plus a Vulkan present path on macOS. It lives in
`stdlib/kapsuleui/` as `k:kapsuleui/geometry`, `k:kapsuleui/view`,
`k:kapsuleui/compositor`, `k:kapsuleui/vulkan`, and
`k:kapsuleui/vulkan_bridge`. "Kryptic Glass" is the plain-API style of this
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

```krypton
import "k:kapsuleui/geometry"
import "k:kapsuleui/view"
import "k:kapsuleui/compositor"

just run {
    let root = view(0, 0, 32, 32, colorRGB(64, 64, 64))
    root = addSubview(root, view(4, 4, 24, 24, colorRGB(255, 0, 0)))
    let s = surface(32, 32)
    viewDisplayRect(root, s, 0, 0)
    print(colorRed(surfacePixel(s, 8, 8)))
}
```

## Naming rules for new KapsuleUI code

- New public functions use plain descriptive names (`surface`, `view`,
  `addSubview`, `vkInstanceInit`); do not add a framework prefix.
- Do not name KapsuleUI API functions with `wl…` or `NS…` prefixes. If a
  backend must call a platform API, keep that call inside the backend and
  expose the plain KapsuleUI name at the boundary.
- Module names are `kapsuleui_*`; import paths are `k:kapsuleui/<module>`.

## Examples and tests

```sh
export KRYPTON_ROOT="$PWD"
KCC="$PWD/bootstrap/kcc_driver_macos_aarch64"
"$KCC" examples/kapsuleui_hello.k -o /tmp/kapsuleui_hello && /tmp/kapsuleui_hello   # kapsuleui-iso-ok
"$KCC" tests/test_kapsuleui_smoke.k -o /tmp/kapsuleui_smoke && /tmp/kapsuleui_smoke # [PASS] kapsuleui smoke
"$KCC" examples/kapsuleui_present.k -o /tmp/kapsuleui_present                      # see Known limits
```

Browser previews in `kweb/runner.js` expose the same plain names
(`view`, `addSubview`, `surface`, …) for the playground examples.

## Known limits (probed 2026-12-12, macOS arm64 2.5.0-alpha)

- `vkProbe` calls `vkEnumerateInstanceVersion`, which this backend does
  not support: `examples/kapsuleui_present.k` and `tests/test_vulkan_probe.k`
  currently fail native codegen with
  `unknown function 'vkEnumerateInstanceVersion'`. The renamed
  `vk*` calls themselves resolve; the missing piece is that one loader
  entry point, tracked in `docs/design/kfoundation-architecture.md`.
- The present example additionally needs MoltenVK + the Vulkan loader at
  run time (macOS arm64 only) and is not part of the smoke test.

Status of the surrounding trees: in-tree KapsuleUI (`stdlib/kapsuleui/*`)
remains Apache-2.0; `ecosystem/kapsuleui/` is the reserved proprietary
line (see its README). Consumer modules `k:choc_linux` and `k:socam_linux`
import the compositor as `k:kapsuleui/compositor` and use the plain
surface names.
