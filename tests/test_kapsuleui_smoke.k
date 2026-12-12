// Smoke test: KapsuleUI geometry + view hierarchy + software surface.
// Pure Krypton, runs on both macOS arm64 and Linux x86_64 backends.

import "k:kapsuleui/geometry"
import "k:kapsuleui/view"
import "k:kapsuleui/compositor"

func check(name, cond) {
    if cond {
        print("[PASS] " + name)
    } else {
        print("[FAIL] " + name)
        exit("1")
    }
    emit 0
}

just run {
    print("KapsuleUI smoke")

    // ── Geometry ──────────────────────────────────────────────
    let r1 = rect(10, 10, 50, 50)
    check("rect right/bottom", rectRight(r1) == 60 && rectBottom(r1) == 60)
    check("point in rect", rectContainsPoint(r1, point(25, 25)) == 1)
    check("point not in rect", rectContainsPoint(r1, point(100, 100)) == 0)
    let r2 = rect(40, 40, 50, 50)
    check("rect intersects", rectIntersects(r1, r2) == 1)
    let inter = rectIntersection(r1, r2)
    check("intersection size", rectWidth(inter) == 20 && rectHeight(inter) == 20)
    check("rect no intersect", rectIntersects(r1, rect(100, 10, 10, 10)) == 0)
    check("rect contains rect", rectContainsRect(r1, rect(20, 20, 10, 10)) == 1)
    check("rect not contains rect", rectContainsRect(r1, rect(20, 20, 100, 10)) == 0)

    // ── Color math ────────────────────────────────────────────
    let red = colorRGB(255, 0, 0)
    let blue = colorRGB(0, 0, 255)
    check("color red channel", colorRed(red) == 255)
    check("color blue channel", colorBlue(blue) == 255)
    check("color alpha", colorAlpha(red) == 255)
    let mixed = colorAddBlend(red, blue, 128)
    check("blend mid", colorRed(mixed) > 100 && colorBlue(mixed) > 100 && colorGreen(mixed) < 100)
    check("colorTint half", colorRed(colorTint(red, 128, 256)) == 127)
    check("colorTint full", colorRed(colorTint(red, 256, 256)) == 255)
    check("multiply half", colorRed(colorMultiply(red, 128, 256)) == 128)

    // ── View hierarchy ────────────────────────────────────────
    let root = view(0, 0, 200, 200, colorRGB(100, 100, 100))
    let c1 = view(10, 10, 80, 80, colorRGB(255, 0, 0))
    let c2 = view(100, 20, 60, 60, colorRGB(0, 0, 255))
    root = addSubview(root, c1)   // list (front→back): c1
    root = addSubview(root, c2)   // list (front→back): c2, c1
    check("add subviews count", subviewCount(root) == 2)
    check("head is newest (front-most)", sameView(subviewAt(root, 0), c2) == 1)
    check("tail is oldest", sameView(subviewAt(root, 1), c1) == 1)
    root = removeFromSuperview(root, c1)
    check("remove from superview count", subviewCount(root) == 1)
    check("remove from superview head", sameView(subviewAt(root, 0), c2) == 1)
    root = addSubview(root, c1)   // list: c1, c2
    check("re-add count", subviewCount(root) == 2)

    // ── Hit testing — deepest front-most wins ─────────────────
    let panel = view(50, 50, 100, 100, colorRGB(0, 200, 0))
    let btn1 = view(70, 70, 40, 40, colorRGB(255, 0, 0))
    let btn2 = view(80, 80, 20, 20, colorRGB(255, 255, 0))
    panel = addSubview(panel, btn1)   // panel: btn1
    panel = addSubview(panel, btn2)   // panel: btn2, btn1
    root = addSubview(root, panel)    // root: panel, c1, c2
    // btn1 absolute: (50+70, 50+70)-(160,160); btn2 absolute: (130,130)-(150,150)
    let hit = hitTest(root, point(135, 135))
    check("deepest front-most hit", sameView(hit, btn2) == 1)
    let hitPanel = hitTest(root, point(55, 55))
    check("panel hit", sameView(hitPanel, panel) == 1)
    check("miss hit", hitTest(root, point(-1, -1)) == "")

    // ── Coordinate conversion ─────────────────────────────────
    // btn1's origin in root space: panel.origin + btn1.origin = (120, 120)
    let rel = convertPoint(point(5, 5), btn1, root)
    check("convert point child→root", pointX(rel) == 125 && pointY(rel) == 125)
    let back = convertPoint(rel, root, btn1)
    check("convert point root→child roundtrip", pointX(back) == 5 && pointY(back) == 5)

    // ── Surface ───────────────────────────────────────────────
    let s = surface(16, 16)
    check("surface created", s != "")
    surfaceClear(s, colorRGB(0, 0, 0))
    surfaceFillRect(s, 2, 2, 10, 10, colorRGB(255, 0, 0))
    let px = surfacePixel(s, 5, 5)
    check("fill pixel", colorRed(px) == 255 && colorAlpha(px) == 255)
    check("fill outer clear", colorRed(surfacePixel(s, 0, 0)) == 0)
    surfaceStrokeRect(s, 2, 2, 10, 10, colorRGB(0, 255, 0), 1)
    check("stroke edge", colorGreen(surfacePixel(s, 2, 2)) == 255)

    // ── Display loop — full tree into a raw buffer ────────────
    let win = view(0, 0, 100, 100, colorRGB(64, 64, 64))
    let childA = view(10, 10, 30, 30, colorRGB(128, 128, 128))
    let childB = view(50, 50, 20, 20, colorRGB(255, 255, 0))
    win = addSubview(win, childA)   // front→back: childA
    win = addSubview(win, childB)   // front→back: childB, childA
    let big = surface(100, 100)
    viewDisplayRect(win, big, 0, 0)
    check("display bg", colorRed(surfacePixel(big, 90, 90)) == 64)
    check("display childA", colorRed(surfacePixel(big, 15, 15)) == 128)
    check("display childB", colorRed(surfacePixel(big, 55, 55)) == 255)
    check("display overlap order", colorGreen(surfacePixel(big, 55, 55)) == 255)

    // ── Kryptic Glass approved scheme tokens ──────────────────
    check("glass dark windowBg", colorRed(glassWindowBg(1)) == 30 && colorBlue(glassWindowBg(1)) == 34)
    check("glass light windowBg", colorRed(glassWindowBg(0)) == 245)
    check("glass dark accent", colorRed(glassAccent(1)) == 94 && colorGreen(glassAccent(1)) == 234)
    check("glass light accent", colorRed(glassAccent(0)) == 15 && colorGreen(glassAccent(0)) == 118)
    check("glass dark text", colorRed(glassText(1)) == 242)
    check("glass light selection", colorGreen(glassSelection(0)) == 251)

    print("[PASS] kapsuleui smoke")
}
