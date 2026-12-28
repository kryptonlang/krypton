# Kryptic Ice light — procedural crystal material (proposal, for Brian's approval)

**Status:** proposal branch work only — **not shipped, not merged into main, not pushed**.
Brian's approval is the gate. The approved Kryptic Ice **light tokens are exact and
unchanged**; this adds a procedural glacier-crystal facet/light layer on top.

## A. Reference extraction (kryptoslinux.org crystal-K logo)

**Source located:** the current `https://kryptoslinux.org/` build (fetched 2026-12-24,
identical to the saved copy `~/Downloads/kryptos-linux-website.html`, sha256
`68acfe8a9e75b810d5c465ccd4642114dd033121cdf779c881620c7876e65ac6`, 167,909 bytes).
The logo is integrated three times as an identical inline data URI (`rel=icon`,
`#wallmark .wm-logo`, `.about-logo`, `alt="Kryptos Linux logo"`):

- 640×640 WebP, 14,996 bytes, sha256
  `80a4ff328db55776b83612e3397f7e95e41b5191b46ad199f6b3bdfc9dc9b672`.
- Extracted reference copied to
  `/Users/t3m3d/Documents/GitHub/crystal-light-ice-proposal/reference-crystal-k-logo.{webp,png}`.
- Note: `~/Documents/GitHub/kryptoslinux/kryptoslinux.org` is an older placeholder
  (`site.htk`/`export.htk`) without the logo; the built site is the live artifact above.

**Facet geometry (640×640 reference space, x right, y down):**

| Body | Outer polygon | Notes |
|---|---|---|
| stem | `236,182 → 289,182 → 289,386 → 236,386` | vertical pillar, 53×204 |
| upper arm | `278,257 → 360,182 → 427,182 → 321,306 → 278,307` | crosses the stem's right edge slightly; horizontal top edge |
| lower leg | `278,286 → 321,306 → 427,386 → 360,386 → 278,332` | wedge to bottom-right horizontal foot |
| bbox | `233,182,427,386` | crystal-K silhouette |

Each body has a constant-width mitered bevel hierarchy measured from the logo:
3 px outer rim (`rim`), 3 px polished bevel (`frame`), 4 px inner frame to the glass
(`glass` = 10 px), 3 px further to the engraved panel (`glyph` = 13 px). Each band is
split into two triangular facets per edge (light/dark pair); each glass panel has a
radial crystal-facet fan and the engraved alphabet-matrix rows visible in the logo.
Sparkle field: 20 deterministic glints around the silhouette (including corner glints).

**Palette sampled from the reference (sRGB):** dark teal glass ~`(12,27,35)` /
`(22,41,50)`, mid teal ~`(42,101,106)`, metal bevel ~`(81,109,104)` →
`(119,152,143)` → `(168,179,178)`, cyan glow avg `(91,156,165)` / hot
`(204,228,229)`, background `(16,24,30)` (the light render replaces the dark ground
with the approved light window surface, keeping the crystal palette).

**Light-play characteristics:** key light from upper-left `(-58,-81)`; top edge
catches 81% and left edge 58% of the key light, right/bottom are shaded; cyan rim
glow on the lit silhouette edges; white specular hairlines; teal glass gradient;
per-facet variation `((seed*13+7)%37)-18`; deterministic shimmer phase function for
animated glints; sparkles with soft bloom + 4-point star.

## B. Implementation (KapsuleUI, pure Krypton; no bitmap skin)

- `stdlib/kapsuleui/crystal.k` (new) — pure procedural material model:
  reference metadata, role palette (approved light roles read live from
  `k:kapsuleui/geometry`; glacier facet roles derived from the reference), facet
  polygons, constant-width mitered inset (`crystalInsetBy`), edge normals/key light
  (`crystalEdgeLight`), facet shader (`crystalFacetColor` for metal/metalDark/glass),
  shimmer (`crystalShimmer`), sparkle table, layer/ring contracts.
- `examples/kapsuleui_crystal_render.ks` (new) — renders the material in a Kryptic
  Ice light card: approved light backdrop/surface/border/text/accent/selection,
  header, procedural K (glow, shadow, 3 bevel bands, glass gradient + fan facets,
  engraved alphabet rows, per-edge lit ridges, rim sparkles), wordmark and approved
  token strip. Output is drawn through AppKit/Objective-K (`NSImage`/`NSBezierPath`)
  and written with `okImagePNG`; no bitmap is loaded.
- `tests/test_kapsuleui_crystal.k` (new) — 61 PASS / 0 FAIL pure static checks:
  reference metadata, exact approved light tokens (all 9 light values + dark
  invariants), palette ordering/cyan/teal, 3 bodies/vertex counts/bounds, ring
  distances, mitered inset geometry, edge-light values (81/58/-58/-81), facet
  light-play comparisons, determinism/variation, shimmer bounds/phase, sparkle
  bounds, layer roles.

**Approved light values (unchanged, `stdlib/kapsuleui/geometry.k`):**
backdrop `245,245,247`; surface `255,255,255`; raised `255,255,255`; text
`20,20,23`; secondary text `110,110,118`; border `216,216,222`; accent
`3,105,161`; accent text `255,255,255`; selection `204,251,241`.

## C/D. Render and verification

- Render: `/Users/t3m3d/Documents/GitHub/crystal-light-ice-proposal/crystal-light-ice-render.png`
  (2400×1800, 1,520,601 bytes, sha256 — see hashes.txt; produced by
  `crystal-render /Users/t3m3d/Documents/GitHub/crystal-light-ice-proposal/crystal-light-ice-render.png`).
- Reference + render approval sheet:
  `/Users/t3m3d/Documents/GitHub/crystal-light-ice-proposal/crystal-k-approval-sheet.png`
  (4720×2120, 4,722,947 bytes).
- `tests/test_kapsuleui_crystal.k`: **61 PASS / 0 FAIL** (pure static, compiled with
  `bootstrap/kcc_driver_macos_aarch64`; see `/private/.../T/opencode/test_crystal_out.log`).
- Existing KapsuleUI material/nscolor/smoke tests: **58 PASS**, **9 PASS**, **41 PASS**
  (no regressions; approved tokens unchanged).
- Static no-bitmap check: `crystal.k` contains no `data:image`, base64, image-file load
  or `NSImage initWithContentsOfFile`; the renderer reads no image input.
- Artifact hashes: `/Users/t3m3d/Documents/GitHub/crystal-light-ice-proposal/hashes.txt`.

## Next step

Brian reviews and approves the render/sheet. On approval, wire `k:kapsuleui/crystal`
light-crystal layer into the shared KapsuleUI/Socam light window path (still keeping
all approved light tokens exact) and integrate the shell-transparency work for item 3;
until then this remains an unmerged proposal branch.
