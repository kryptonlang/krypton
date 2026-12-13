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
    okDrainPool(pool)
    print("[PASS] glass nscolor")
}
