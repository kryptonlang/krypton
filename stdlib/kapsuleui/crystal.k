// Copyright 2026 The Krypton Authors.
// Licensed under the Apache License, Version 2.0 (see LICENSE).
// stdlib/kapsuleui/crystal.k — Kryptic Ice light crystal material (pure Krypton).
//
// Procedural glacier-crystal facet material derived from the Kryptos Linux
// crystal-K logo embedded in the kryptoslinux.org site build:
//   640x640 WebP, sha256 80a4ff328db55776b83612e3397f7e95e41b5191b46ad199f6b3bdfc9dc9b672
//   (site pages: icon, #wallmark .wm-logo, .about-logo — alt="Kryptos Linux logo").
//
// Nothing here loads a bitmap or modifies the locked Kryptic Ice light tokens
// in k:kapsuleui/geometry. Approved light-ice base colours are read through
// glass*()/ice*() exactly as approved; this module contributes the procedural
// facet geometry, reference-derived glacier palette, bevel-light model and
// sparkle field layered over that base.
//
// Reference coordinate space is the 640x640 logo image: x right, y down.
// Geometry is flat comma-separated coordinates (x1,y1,x2,y2,...); all public
// helpers are deterministic pure functions so renderers and static tests can
// share the same facet/light-play model.

module kapsuleui_crystal

import "k:kapsuleui/geometry"
import "k:kapsuleui/material"

func _cMin(a, b) { if toInt(a) < toInt(b) { emit toInt(a) }  emit toInt(b) }
func _cMax(a, b) { if toInt(a) > toInt(b) { emit toInt(a) }  emit toInt(b) }
func _cAbs(a) { if toInt(a) < 0 { emit 0 - toInt(a) }  emit toInt(a) }
func _cClamp(v, lo, hi) {
    let x = toInt(v)
    if x < toInt(lo) { emit toInt(lo) }
    if x > toInt(hi) { emit toInt(hi) }
    emit x
}

// ── reference provenance ────────────────────────────────────────────────

func crystalReferenceName() { emit "kryptoslinux.org crystal-K logo" }
func crystalReferenceSha256() { emit "80a4ff328db55776b83612e3397f7e95e41b5191b46ad199f6b3bdfc9dc9b672" }
func crystalReferenceSize() { emit 640 }
func crystalReferenceBBox() { emit "233,182,427,386" }

// ── palette ─────────────────────────────────────────────────────────────
// Glacier colours sampled from the reference logo:
//   deep-teal glass ~ (12,27,35), mid teal ~ (42,101,106),
//   metal bevels ~ (81,109,104)/(119,152,143)/(168,179,178),
//   ice cyan ~ (91,156,165), hot specular ~ (204,228,229).
// Approved light chrome tokens are returned verbatim from geometry.k under
// the light-ice context roles (backdrop/surface/border/text/accent/...).

func crystalPalette(role) {
    if role == "backdrop" { emit glassWindowBg(0) }       // #F5F5F7 locked
    if role == "surface" { emit glassSurface(0) }         // #FFFFFF locked
    if role == "raised" { emit glassRaised(0) }           // #FFFFFF locked
    if role == "border" { emit glassBorder(0) }           // #D8D8DE locked
    if role == "text" { emit glassText(0) }               // #141417 locked
    if role == "secondary" { emit glassSecondaryText(0) } // #6E6E76 locked
    if role == "accent" { emit glassAccent(0) }           // #0369A1 locked
    if role == "accentText" { emit glassAccentText(0) }   // #FFFFFF locked
    if role == "selection" { emit glassSelection(0) }     // #CCFBF1 locked
    if role == "glassDeep" { emit colorRGB(18, 56, 66) }
    if role == "glassMid" { emit colorRGB(42, 104, 110) }
    if role == "glassLight" { emit colorRGB(104, 166, 164) }
    if role == "bevelShadow" { emit colorRGB(32, 54, 56) }
    if role == "bevelDark" { emit colorRGB(91, 104, 88) }
    if role == "bevelMid" { emit colorRGB(150, 163, 145) }
    if role == "bevelLight" { emit colorRGB(226, 232, 216) }
    if role == "specular" { emit colorRGB(247, 255, 255) }
    if role == "ice" { emit colorRGB(0, 166, 199) }
    if role == "iceHot" { emit colorRGB(146, 239, 250) }
    if role == "sparkle" { emit colorRGB(230, 252, 253) }
    if role == "glyph" { emit colorRGB(7, 31, 39) }
    if role == "glyphLight" { emit colorRGB(125, 171, 174) }
    emit colorRGB(0, 0, 0)
}

func crystalMix(c1, c2, t) {
    let a = _cClamp(t, 0, 100)
    let b = 100 - a
    let r = (colorRed(c1) * b + colorRed(c2) * a + 50) / 100
    let g = (colorGreen(c1) * b + colorGreen(c2) * a + 50) / 100
    let bl = (colorBlue(c1) * b + colorBlue(c2) * a + 50) / 100
    emit colorRGB(r, g, bl)
}

// ── facet geometry (640x640 reference space) ────────────────────────────

func crystalShapeCount() { emit 3 }
func crystalShapeName(i) {
    if toInt(i) == 0 { emit "stem" }
    if toInt(i) == 1 { emit "arm" }
    emit "leg"
}
func crystalShapePoints(i) {
    if toInt(i) == 0 { emit "236,182,289,182,289,386,236,386" }
    if toInt(i) == 1 { emit "278,257,360,182,427,182,321,306,278,307" }
    emit "278,286,321,306,427,386,360,386,278,332"
}

func crystalPointCount(points) { emit count(points) / 2 }
func crystalPointX(points, i) { emit toInt(split(points, toInt(i) * 2)) }
func crystalPointY(points, i) { emit toInt(split(points, toInt(i) * 2 + 1)) }

func crystalCentroid(points) {
    let n = crystalPointCount(points)
    if n <= 0 { emit "0,0" }
    let sx = 0
    let sy = 0
    let i = 0
    while i < n {
        sx = sx + crystalPointX(points, i)
        sy = sy + crystalPointY(points, i)
        i = i + 1
    }
    emit (sx / n) + "," + (sy / n)
}

// Scale every vertex toward the polygon centroid by per100 percent. Nested
// rings produce the reference logo's stepped bevel -> inner frame -> glass
// panel hierarchy without any stored bitmap or fixed path data.
func crystalInsetPoints(points, per100) {
    let n = crystalPointCount(points)
    if n <= 0 { emit "" }
    let c = crystalCentroid(points)
    let cx = toInt(split(c, 0))
    let cy = toInt(split(c, 1))
    let sc = toInt(per100)
    let sb = sbNew()
    let i = 0
    while i < n {
        if i > 0 { sb = sbAppend(sb, ",") }
        let x = crystalPointX(points, i)
        let y = crystalPointY(points, i)
        let nx = cx + ((x - cx) * sc) / 100
        let ny = cy + ((y - cy) * sc) / 100
        sb = sbAppend(sb, nx + "," + ny)
        i = i + 1
    }
    emit sbToString(sb)
}

// Outward unit-ish normal of edge i (normalised so max component is 100).
// Clockwise screen-space winding (x right, y down): outward = (dy, -dx).
func crystalEdgeNormal(points, i) {
    let n = crystalPointCount(points)
    let j = (toInt(i) + 1) % n
    let dx = crystalPointX(points, j) - crystalPointX(points, i)
    let dy = crystalPointY(points, j) - crystalPointY(points, i)
    let den = _cMax(_cAbs(dx), _cAbs(dy))
    if den == 0 { emit "0,0" }
    emit (dy * 100 / den) + "," + ((0 - dx) * 100 / den)
}

// Constant-width polygon inset (mitered) in reference pixels. Unlike scaling
// toward the centroid this keeps rectangular stems rectangular and gives the
// reference logo's thin double-frame bevel hierarchy around large glass panels.
func crystalInsetBy(points, dist) {
    let n = crystalPointCount(points)
    let d = toInt(dist)
    if n < 3 || d == 0 { emit points }
    let sb = sbNew()
    let i = 0
    while i < n {
        let prev = (i + n - 1) % n
        let a = crystalEdgeNormal(points, prev)
        let b = crystalEdgeNormal(points, i)
        let ax = toInt(split(a, 0))
        let ay = toInt(split(a, 1))
        let bx = toInt(split(b, 0))
        let by = toInt(split(b, 1))
        let mx = ax + bx
        let my = ay + by
        let dot = ax * bx + ay * by
        let denom = 10000 + dot
        let x = crystalPointX(points, i)
        let y = crystalPointY(points, i)
        if i > 0 { sb = sbAppend(sb, ",") }
        sb = sbAppend(sb, (x - (d * mx * 100) / denom) + "," + (y - (d * my * 100) / denom))
        i = i + 1
    }
    emit sbToString(sb)
}

// Ring distances in reference pixels from the outer silhouette:
// 2px outer rim, 2px polished bevel, 3px inner frame -> 7px glass edge.
func crystalRingInset(ring) {
    if ring == "rim" { emit 3 }
    if ring == "frame" { emit 6 }
    if ring == "glass" { emit 10 }
    if ring == "glyph" { emit 13 }
    emit ring
}

// ── facet light model ───────────────────────────────────────────────────
// Directional key light from the upper-left (reference highlights the top and
// left bevel ridges, with cyan rim light on the opposite edges).
// Edge normals use the clockwise screen-space polygon winding (x right, y down).

func crystalLightX() { emit 0 - 58 }
func crystalLightY() { emit 0 - 81 }

func crystalEdgeLight(ax, ay, bx, by) {
    let nx = toInt(by) - toInt(ay)
    let ny = toInt(ax) - toInt(bx)
    let den = _cMax(_cAbs(nx), _cAbs(ny))
    if den == 0 { emit 0 }
    let dot = nx * crystalLightX() + ny * crystalLightY()
    // unit edge normal . unit light direction, scaled 100 (light vector is ~100 long)
    emit _cClamp(dot / den, 0 - 100, 100)
}

func crystalShimmer(phase, seed) {
    let v = (toInt(phase) * 17 + toInt(seed) * 29) % 41
    emit v - 20
}

// Procedural facet shader: turn a facet style, edge light (-100..100) and
// seed into a rock-faced crystal tone. Styles: "metal", "metalDark", "glass".
func crystalFacetColor(style, lit, seed) {
    let l = toInt(lit)
    let vary = ((toInt(seed) * 13 + 7) % 37) - 18
    if style == "metal" {
        if l >= 0 {
            emit crystalMix(crystalPalette("bevelDark"), crystalPalette("bevelLight"),
                _cClamp(26 + (l * 68) / 100 + vary, 0, 100))
        }
        emit crystalMix(crystalPalette("bevelDark"), crystalPalette("bevelShadow"),
            _cClamp(32 + ((0 - l) * 46) / 100 + vary, 0, 100))
    }
    if style == "metalDark" {
        if l >= 0 {
            emit crystalMix(crystalPalette("bevelShadow"), crystalPalette("bevelMid"),
                _cClamp(18 + (l * 60) / 100 + vary, 0, 100))
        }
        emit crystalMix(crystalPalette("bevelShadow"), crystalPalette("glassDeep"),
            _cClamp(26 + ((0 - l) * 56) / 100 + vary, 0, 100))
    }
    if style == "glass" {
        if l >= 0 {
            emit crystalMix(crystalPalette("glassMid"), crystalPalette("glassLight"),
                _cClamp(12 + (l * 62) / 100 + vary, 0, 100))
        }
        emit crystalMix(crystalPalette("glassMid"), crystalPalette("glassDeep"),
            _cClamp(30 + ((0 - l) * 56) / 100 + vary, 0, 100))
    }
    emit crystalPalette("glassDeep")
}

// Reference sparkle field: x,y,size in 640-space, deterministic positions
// around the facet edges. Size 1..9 maps to ray length/glow in renderers.
func crystalSparkleCount() { emit 20 }
func crystalSparklePoint(i) {
    let ix = toInt(i)
    if ix == 0 { emit "216,207,5" }
    if ix == 1 { emit "224,290,7" }
    if ix == 2 { emit "205,320,4" }
    if ix == 3 { emit "211,353,5" }
    if ix == 4 { emit "224,190,4" }
    if ix == 5 { emit "326,185,3" }
    if ix == 6 { emit "462,226,5" }
    if ix == 7 { emit "452,184,8" }
    if ix == 8 { emit "459,208,4" }
    if ix == 9 { emit "453,258,6" }
    if ix == 10 { emit "445,334,4" }
    if ix == 11 { emit "436,365,5" }
    if ix == 12 { emit "401,392,3" }
    if ix == 13 { emit "318,351,4" }
    if ix == 14 { emit "236,182,6" }
    if ix == 15 { emit "289,182,4" }
    if ix == 16 { emit "427,182,7" }
    if ix == 17 { emit "321,306,3" }
    if ix == 18 { emit "360,386,4" }
    if ix == 19 { emit "427,386,5" }
    emit "325,182,3"
}

// Layer roles used by the KapsuleUI renderer for the nested rings.
// Returns the palette roles at a ring for static contract checks/tests.
func crystalLayerRole(ring, part) {
    if ring == "rim" {
        if part == "edgeLight" { emit "specular" }
        emit "bevelLight"
    }
    if ring == "frame" {
        if part == "edgeLight" { emit "iceHot" }
        emit "bevelMid"
    }
    if ring == "glass" {
        if part == "edgeLight" { emit "ice" }
        emit "glassMid"
    }
    emit "glassDeep"
}
