// Copyright 2026 The Krypton Authors.
// Licensed under the Apache License, Version 2.0 (see LICENSE).
// stdlib/kapsuleui/material.k — Kryptic Glass material API (pure Krypton).
//
// Shared material tokens + alpha math for KapsuleUI/Socam surfaces.
// Plain names only: no framework prefix, no wl/NS prefixes. Token colours
// come from k:kapsuleui/geometry (the approved Kryptic Glass scheme);
// this module adds the layered-material behaviour on top: backdrop blur
// radius, smoked veil, sheen/highlight, rim, shadow, focus ring, and
// layered card/control fills, each with a reduced-transparency opaque
// fallback. Consumers (Socam backdrop, app themes) map these tokens to
// platform views; this module stays renderer-agnostic and unit-testable.

module kapsuleui_material

import "k:kapsuleui/geometry"

// ── alpha math ( alphas are 0..255 integers ) ─────────────────────────

func _matClamp255(a) {
    if toInt(a) < 0 { emit 0 }
    if toInt(a) > 255 { emit 255 }
    emit toInt(a)
}

// Effective alpha of fg composited over bg (standard source-over).
func alphaOver(fgAlpha, bgAlpha) {
    let fg = _matClamp255(fgAlpha)
    let bg = _matClamp255(bgAlpha)
    emit fg + (bg * (255 - fg) + 127) / 255
}

// Combined alpha of a stack of translucent layers, given as a comma list
// of 0..255 alphas (bottom-to-top order does not matter for the result).
func stackAlpha(alphasCsv) {
    if alphasCsv == "" { emit 0 }
    let remain = 255
    let n = count(alphasCsv)
    let i = 0
    while i < n {
        let a = _matClamp255(split(alphasCsv, i))
        remain = (remain * (255 - a) + 127) / 255
        i += 1
    }
    emit 255 - remain
}

// ── material tokens ────────────────────────────────────────────────────
// dark: 1 = dark scheme, 0 = light. reduced: 1 = reduced transparency
// (accessibility) → fully opaque fallbacks, no blur, no sheen/shadow.

func backdropBlurRadius(dark, reduced) {
    if toInt(reduced) == 1 { emit 0 }
    if toInt(dark) == 1 { emit 24 }
    emit 22
}

func smokedVeilAlpha(dark, reduced) {
    if toInt(reduced) == 1 { emit 255 }
    if toInt(dark) == 1 { emit 52 }
    emit 30
}

func sheenAlpha(dark, reduced) {
    if toInt(reduced) == 1 { emit 0 }
    if toInt(dark) == 1 { emit 26 }
    emit 22
}

func rimColor(dark, reduced) {
    if toInt(reduced) == 1 { emit glassBorder(dark) }
    if toInt(dark) == 1 { emit colorRGB(167, 139, 250) }
    emit colorRGB(124, 58, 237)
}

func shadowAlpha(dark, reduced) {
    if toInt(reduced) == 1 { emit 0 }
    if toInt(dark) == 1 { emit 90 }
    emit 60
}

func focusRingColor(dark, reduced) {
    emit glassAccent(dark)
}

// Layered card fill: translucent glassSurface over the backdrop normally,
// opaque raised surface under reduced transparency.
func cardSurface(dark, reduced) {
    let t = glassSurface(dark)
    if toInt(reduced) == 1 { emit glassRaised(dark) }
    if toInt(dark) == 1 { emit colorRed(t) + "," + colorGreen(t) + "," + colorBlue(t) + ",176" }
    emit colorRed(t) + "," + colorGreen(t) + "," + colorBlue(t) + ",150"
}

// Interactive control fill: lighter glass than cards.
func controlSurface(dark, reduced) {
    let t = glassSurface(dark)
    if toInt(reduced) == 1 { emit glassRaised(dark) }
    if toInt(dark) == 1 { emit colorRed(t) + "," + colorGreen(t) + "," + colorBlue(t) + ",120" }
    emit colorRed(t) + "," + colorGreen(t) + "," + colorBlue(t) + ",105"
}

// Effective card alpha once the card stack (backdrop veil + card fill)
// is composited — the number renderers can assert against screenshots.
func cardStackAlpha(dark, reduced) {
    emit stackAlpha("" + smokedVeilAlpha(dark, reduced) + "," + colorAlpha(cardSurface(dark, reduced)))
}

// ── variable layers: fade edges/titlebar, zones, gradients ────────────
// t is a 0..255 position across a surface (0 = top/leading edge,
// 255 = bottom/trailing edge). Reduced transparency collapses every
// profile to fully opaque (alpha) / no blur, per accessibility fallback.

// Smoothstep easing on a 0..255 position, returned scaled 0..255.
func smoothStep256(t) {
    let x = _matClamp255(t)
    emit (x * x * (765 - 2 * x) + 32512) / 65025
}

// Clear at the very edge (t=0, e.g. window top/titlebar) fading to the
// full smoked veil inside (t>=128). Reduced: solid everywhere.
func fadeEdgeAlpha(t, dark, reduced) {
    if toInt(reduced) == 1 { emit 255 }
    let v = smokedVeilAlpha(dark, 0)
    emit (v * smoothStep256(t) + 127) / 255
}

// Titlebar zone fade-out alias semantics: clear titlebar (t=0) to veil.
func titlebarFadeAlpha(t, dark, reduced) {
    emit fadeEdgeAlpha(t, dark, reduced)
}

// Per-zone blur radius. Zones: "edge"/"titlebar" stay clear (0 = sharp,
// no blur cost at the perimeter), "text" half, "control" third,
// anything else (backdrop) gets the full material blur.
func zoneBlur(zone, dark, reduced) {
    if toInt(reduced) == 1 { emit 0 }
    let full = backdropBlurRadius(dark, 0)
    if zone == "edge" { emit 0 }
    if zone == "titlebar" { emit 0 }
    if zone == "text" { emit (full + 1) / 2 }
    if zone == "control" { emit full / 3 }
    emit full
}

// Per-zone veil alpha. Text zones smoke a little more for legibility,
// controls a little less; edges/titlebar use the plain veil.
func zoneVeil(zone, dark, reduced) {
    if toInt(reduced) == 1 { emit 255 }
    let v = smokedVeilAlpha(dark, 0)
    if zone == "text" { emit _matClamp255(v + 24) }
    if zone == "control" { emit _matClamp255(v + 10) }
    emit v
}

// Vertical gradient veil: ~35% of full veil at the top edge rising
// smoothly to the full veil at the bottom. Reduced: solid.
func gradientVeil(t, dark, reduced) {
    if toInt(reduced) == 1 { emit 255 }
    let v = smokedVeilAlpha(dark, 0)
    let s = smoothStep256(t)
    emit (v * (22950 + 165 * s) + 32512) / 65025
}

// Vertical gradient blur radius following the same smoothstep profile.
func gradientBlur(t, dark, reduced) {
    if toInt(reduced) == 1 { emit 0 }
    let r = backdropBlurRadius(dark, 0)
    emit (r * smoothStep256(t) + 127) / 255
}

// Saturation boost token (percent) for backdrop filters/compositors:
// glass reads richer than flat fills. Reduced: neutral 100.
func saturatePercent(dark, reduced) {
    if toInt(reduced) == 1 { emit 100 }
    if toInt(dark) == 1 { emit 115 }
    emit 108
}
