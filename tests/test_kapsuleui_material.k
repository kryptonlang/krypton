// Unit tests for the Kryptic Glass material API (k:kapsuleui/material).
// Pure alpha/stack math — no GUI needed.
// Run: kcc tests/test_kapsuleui_material.k -o /tmp/test_mat && /tmp/test_mat

import "k:kapsuleui/geometry"
import "k:kapsuleui/material"

func check(name, cond) {
    if cond {
        print("[PASS] " + name)
    } else {
        print("[FAIL] " + name)
        exit("1")
    }
}

just run {
    // alphaOver
    check("alphaOver opaque fg", alphaOver(255, 0) == 255)
    check("alphaOver clear fg", alphaOver(0, 200) == 200)
    check("alphaOver half over half", alphaOver(128, 128) == 192)
    check("alphaOver clamps", alphaOver(999, 0) == 255 && alphaOver(0 - 5, 10) == 10)

    // stackAlpha
    check("stackAlpha empty", stackAlpha("") == 0)
    check("stackAlpha single", stackAlpha("77") == 77)
    check("stackAlpha opaque layer", stackAlpha("255,0,128") == 255)
    check("stackAlpha two halves", stackAlpha("128,128") == 192)
    check("stackAlpha three layers", stackAlpha("128,128,128") == 224)

    // backdrop + veil + sheen tokens
    check("blur dark", backdropBlurRadius(1, 0) == 24)
    check("blur light", backdropBlurRadius(0, 0) == 22)
    check("blur reduced fallback", backdropBlurRadius(1, 1) == 0 && backdropBlurRadius(0, 1) == 0)
    check("veil dark", smokedVeilAlpha(1, 0) == 52)
    check("veil light", smokedVeilAlpha(0, 0) == 30)
    check("veil reduced opaque", smokedVeilAlpha(1, 1) == 255 && smokedVeilAlpha(0, 1) == 255)
    check("sheen dark", sheenAlpha(1, 0) == 26)
    check("sheen reduced off", sheenAlpha(0, 1) == 0 && sheenAlpha(1, 1) == 0)
    check("shadow dark", shadowAlpha(1, 0) == 90)
    check("shadow reduced off", shadowAlpha(1, 1) == 0 && shadowAlpha(0, 1) == 0)

    // rim + focus
    check("rim dark ice", colorRed(rimColor(1, 0)) == 103 && colorGreen(rimColor(1, 0)) == 232 && colorBlue(rimColor(1, 0)) == 249)
    check("rim light ice", colorRed(rimColor(0, 0)) == 3 && colorGreen(rimColor(0, 0)) == 105 && colorBlue(rimColor(0, 0)) == 161)
    check("rim reduced = border token", colorRed(rimColor(1, 1)) == colorRed(glassBorder(1)) && colorBlue(rimColor(0, 1)) == colorBlue(glassBorder(0)))
    check("focus ring = accent", colorRed(focusRingColor(1, 0)) == 103 && colorRed(focusRingColor(0, 1)) == 3)

    // layered card/control fills + reduced-transparency opaque fallback
    check("card dark alpha", colorAlpha(cardSurface(1, 0)) == 176)
    check("card light alpha", colorAlpha(cardSurface(0, 0)) == 150)
    check("card reduced opaque raised", colorAlpha(cardSurface(1, 1)) == 255 && colorRed(cardSurface(1, 1)) == colorRed(glassRaised(1)))
    check("control dark alpha", colorAlpha(controlSurface(1, 0)) == 120)
    check("control reduced opaque", colorAlpha(controlSurface(0, 1)) == 255 && colorGreen(controlSurface(0, 1)) == colorGreen(glassRaised(0)))
    check("card stack dark", cardStackAlpha(1, 0) == 192)
    check("card stack reduced opaque", cardStackAlpha(1, 1) == 255 && cardStackAlpha(0, 1) == 255)

    // variable layers: smoothstep, edge/titlebar fade, zones, gradients
    check("smoothstep ends", smoothStep256(0) == 0 && smoothStep256(255) == 255)
    check("smoothstep mid", smoothStep256(128) == 128)
    check("smoothstep clamps", smoothStep256(0 - 9) == 0 && smoothStep256(999) == 255)
    check("fade edge clear at top", fadeEdgeAlpha(0, 1, 0) == 0)
    check("fade edge full inside", fadeEdgeAlpha(255, 1, 0) == 52 && fadeEdgeAlpha(255, 0, 0) == 30)
    check("fade edge reduced solid", fadeEdgeAlpha(0, 1, 1) == 255 && fadeEdgeAlpha(200, 0, 1) == 255)
    check("titlebar fade = edge fade", titlebarFadeAlpha(255, 1, 0) == fadeEdgeAlpha(255, 1, 0))
    check("zone blur edge clear", zoneBlur("edge", 1, 0) == 0 && zoneBlur("titlebar", 0, 0) == 0)
    check("zone blur text half", zoneBlur("text", 1, 0) == 12 && zoneBlur("text", 0, 0) == 11)
    check("zone blur control third", zoneBlur("control", 1, 0) == 8)
    check("zone blur backdrop full", zoneBlur("backdrop", 1, 0) == 24 && zoneBlur("other", 0, 0) == 22)
    check("zone blur reduced zero", zoneBlur("backdrop", 1, 1) == 0)
    check("zone veil text smoked", zoneVeil("text", 1, 0) == 76 && zoneVeil("text", 0, 0) == 54)
    check("zone veil control", zoneVeil("control", 1, 0) == 62)
    check("zone veil edge plain", zoneVeil("edge", 1, 0) == 52)
    check("zone veil reduced opaque", zoneVeil("text", 1, 1) == 255)
    check("gradient veil ends", gradientVeil(0, 1, 0) == 18 && gradientVeil(255, 1, 0) == 52)
    check("gradient veil light ends", gradientVeil(0, 0, 0) == 11 && gradientVeil(255, 0, 0) == 30)
    check("gradient veil reduced solid", gradientVeil(0, 1, 1) == 255)
    check("gradient blur ends", gradientBlur(0, 1, 0) == 0 && gradientBlur(255, 1, 0) == 24)
    check("gradient blur reduced zero", gradientBlur(255, 0, 1) == 0)
    check("saturate tokens", saturatePercent(1, 0) == 115 && saturatePercent(0, 0) == 108 && saturatePercent(1, 1) == 100)
    check("card stack light", cardStackAlpha(0, 0) == 162)
    check("sheen light not flat", sheenAlpha(0, 0) == 22)

    // approved scheme spot-checks still hold through the material layer
    check("scheme dark accent", colorRed(glassAccent(1)) == 103 && colorGreen(glassAccent(1)) == 232 && colorBlue(glassAccent(1)) == 249)
    check("scheme light accent", colorRed(glassAccent(0)) == 3 && colorGreen(glassAccent(0)) == 105 && colorBlue(glassAccent(0)) == 161)
    check("glass accent text white", colorRed(glassAccentText(1)) == 255 && colorGreen(glassAccentText(1)) == 255 && colorBlue(glassAccentText(0)) == 255)

    print("[PASS] kapsuleui material")
}
