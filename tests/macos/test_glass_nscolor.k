// Kryptic Glass Foundation-layer test: material tokens -> NSColor via
// the ObjK/Choc converters (okGlassColor / okGlassColorA).
// Run: kcc tests/macos/test_glass_nscolor.k -o /tmp/test_glass && /tmp/test_glass

import "k:okui"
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
    let pool = okAutoreleasePool()
    let accent = okGlassColor(glassAccent(1))
    check("glassColor accent is NSColor", msg_1(accent, "isKindOfClass:", cls("NSColor")) == 1)
    let veil = okGlassColorA(glassSurface(0), smokedVeilAlpha(0, 0))
    check("glassColorA veil is NSColor", msg_1(veil, "isKindOfClass:", cls("NSColor")) == 1)
    let card = okGlassColor(cardSurface(1, 0))
    check("glassColor card is NSColor", msg_1(card, "isKindOfClass:", cls("NSColor")) == 1)
    let opaque = okGlassColor(cardSurface(1, 1))
    check("glassColor reduced card is NSColor", msg_1(opaque, "isKindOfClass:", cls("NSColor")) == 1)
    check("distinct colors differ", msg_1(accent, "isEqual:", veil) == 0)
    // exact channels: token path must match numeric-literal construction
    check("accent channels exact", msg_1(accent, "isEqual:", okRGB(103, 232, 249)) == 1)
    let cardRef = msg_rgba(cls("NSColor"), "colorWithRed:green:blue:alpha:", 38, 38, 43, 176)
    check("card channels+alpha exact", msg_1(card, "isEqual:", cardRef) == 1)
    let veilRef = msg_rgba(cls("NSColor"), "colorWithRed:green:blue:alpha:", 255, 255, 255, 30)
    check("glassColorA channels+alpha exact", msg_1(veil, "isEqual:", veilRef) == 1)
    okDrainPool(pool)
    print("[PASS] glass nscolor")
}
