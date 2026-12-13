// examples/kapsuleui_glass_demo.ks — Kryptic Glass demo (pure Krypton).
//
//   kr examples/kapsuleui_glass_demo.ks [dark=0|1] [reduced=0|1]
//
// Verifies the Kryptic Glass material API from k:kapsuleui/material:
//   surface/view/vk plain API names, glass* tokens, zone/variant/gradient
//   helpers, reduced-transparency fallback. Pure Krypton via k:okui widgets
//   (no Socam/AppKit runtime calls).
//
// Compile: kcc examples/kapsuleui_glass_demo.ks -o glass_demo
// Run:     ./glass_demo [dark=0|1] [reduced=0|1]

import "k:kapsuleui/geometry"
import "k:kapsuleui/material"
import "k:kapsuleui/view"
import "k:kapsuleui/compositor"
import "k:objk"
import "k:script"

func check(name, cond) {
    if cond {
        print("[PASS] " + name)
    } else {
        print("[FAIL] " + name)
        exit("1")
    }
    emit 0
}

let gdark = 1
let gred = 0
if argCount() > 0 { gdark = toInt(arg(0)) }
if argCount() > 1 { gred = toInt(arg(1)) }

just run {
    // --- material token checks ---
    check("dark accent #67E8F9", colorRed(glassAccent(1)) == 103 && colorGreen(glassAccent(1)) == 232 && colorBlue(glassAccent(1)) == 249)
    check("light accent #0369A1", colorRed(glassAccent(0)) == 3 && colorGreen(glassAccent(0)) == 105 && colorBlue(glassAccent(0)) == 161)
    check("accent text white #FFFFFF", colorRed(glassAccentText(1)) == 255 && colorGreen(glassAccentText(1)) == 255 && colorBlue(glassAccentText(0)) == 255)
    check("surface dark alpha 176", colorAlpha(cardSurface(1, 0)) == 176)
    check("surface light alpha 150", colorAlpha(cardSurface(0, 0)) == 150)
    check("control dark alpha 120", colorAlpha(controlSurface(1, 0)) == 120)
    check("control light alpha 105", colorAlpha(controlSurface(0, 0)) == 105)
    check("rim dark violet #A78BFA", colorRed(rimColor(1, 0)) == 167 && colorGreen(rimColor(1, 0)) == 139 && colorBlue(rimColor(1, 0)) == 250)
    check("rim light #7C3AED", colorRed(rimColor(0, 0)) == 124 && colorGreen(rimColor(0, 0)) == 58)
    check("sheen dark 26", sheenAlpha(1, 0) == 26 && sheenAlpha(1, 1) == 0)
    check("shadow dark 90", shadowAlpha(1, 0) == 90 && shadowAlpha(0, 1) == 0)
    check("blur dark 24", backdropBlurRadius(1, 0) == 24)
    check("blur light 22", backdropBlurRadius(0, 0) == 22)
    check("blur reduced 0", backdropBlurRadius(1, 1) == 0)
    check("veil dark 52", smokedVeilAlpha(1, 0) == 52 && smokedVeilAlpha(0, 0) == 30)
    check("card stack dark 192", cardStackAlpha(1, 0) == 192 && cardStackAlpha(0, 0) == 162)

    // --- renderer demo: Kryptic Glass card on surface ---
    let pool = okAutoreleasePool()
    let app = okApp()
    let win = okWindow(app, "Kryptic Glass demo", 640, 420)
    okSetWindowBg(win, okGlassColor(glassWindowBg(gdark)))

    let card = view(80, 90, 480, 230, glassSurface(gdark))
    let s = surface(480, 230)
    viewDisplayRect(card, s, 0, 0)

    // verify card pixel is glass surface color (not transparent black)
    let px = surfacePixel(s, 240, 115)
    check("card surface painted", colorRed(px) == colorRed(glassSurface(gdark)) && colorGreen(px) == colorGreen(glassSurface(gdark)) && colorBlue(px) == colorBlue(glassSurface(gdark)))

    okShow(win, app)
    okRun(app)
    okDrainPool(pool)
    print("[PASS] kapsuleui glass demo (dark=" + gdark + " reduced=" + gred + ")")
}
