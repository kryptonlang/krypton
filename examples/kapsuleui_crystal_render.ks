// examples/kapsuleui_crystal_render.ks — Kryptic Ice light crystal material proof
//
// Renders the procedural crystal material from k:kapsuleui/crystal into a
// Kryptic Ice light context (approved light tokens kept exact) and writes a
// PNG via AppKit. Every facet, bevel triangle, engraved glyph and sparkle is
// generated in code from the crystal.k geometry/light model; no bitmap asset
// is read or embedded.
//
// Compile: kcc examples/kapsuleui_crystal_render.ks -o /tmp/crystal_render
// Run:     /tmp/crystal_render /path/to/crystal-light-ice-render.png

import "k:objk"
import "k:kapsuleui/geometry"
import "k:kapsuleui/material"
import "k:kapsuleui/crystal"

let CW = 1200
let CH = 900
let KCX = 600
let KCY = 432
let KSCALE = 240
let REF_CX = 332
let REF_CY = 284

func nsCol(c, alpha) {
    let a = toInt(alpha)
    if a < 0 { a = colorAlpha(c) }
    emit okRGBA(colorRed(c), colorGreen(c), colorBlue(c), a)
}

func tx(x) { emit KCX + ((toInt(x) - REF_CX) * KSCALE) / 100 }
func ty(y) { emit (CH - KCY) - ((toInt(y) - REF_CY) * KSCALE) / 100 }

func toCanvasPts(pts) {
    let n = crystalPointCount(pts)
    let sb = sbNew()
    let i = 0
    while i < n {
        if i > 0 { sb = sbAppend(sb, ",") }
        sb = sbAppend(sb, tx(crystalPointX(pts, i)) + "," + ty(crystalPointY(pts, i)))
        i = i + 1
    }
    emit sbToString(sb)
}

func polyPath(pts) {
    let p = okPath()
    let n = crystalPointCount(pts)
    let i = 0
    while i < n {
        let x = toInt(split(pts, i * 2))
        let y = toInt(split(pts, i * 2 + 1))
        if i == 0 { okPathMove(p, x, y) } else { okPathLine(p, x, y) }
        i = i + 1
    }
    msg(p, "closePath")
    emit p
}

func fillPoly(pts, c, alpha) {
    let p = polyPath(pts)
    okColorSet(nsCol(c, alpha))
    okPathFill(p)
    emit 1
}

func strokePoly(pts, c, alpha, width) {
    let p = polyPath(pts)
    okColorSet(nsCol(c, alpha))
    okPathWidth(p, width)
    okPathStroke(p)
    emit 1
}

func strokeLine(ax, ay, bx, by, c, alpha, width) {
    let p = okPath()
    okPathMove(p, ax, ay)
    okPathLine(p, bx, by)
    okColorSet(nsCol(c, alpha))
    okPathWidth(p, width)
    okPathStroke(p)
    emit 1
}

func fillTri(ax, ay, bx, by, cx, cy, c, alpha) {
    let p = okPath()
    okPathMove(p, ax, ay)
    okPathLine(p, bx, by)
    okPathLine(p, cx, cy)
    msg(p, "closePath")
    okColorSet(nsCol(c, alpha))
    okPathFill(p)
    emit 1
}

func fillGradPoly(pts, c1, c2, angle) {
    let p = polyPath(pts)
    let g = okGradient(nsCol(c1, 255), nsCol(c2, 255))
    okGradientPath(g, p, angle)
    emit 1
}

func fillGradRound(x, yTop, w, h, radius, c1, c2, angle) {
    let p = okRoundedPath(x, CH - toInt(yTop) - toInt(h), w, h, radius, radius)
    let g = okGradient(nsCol(c1, 255), nsCol(c2, 255))
    okGradientPath(g, p, angle)
    emit 1
}

func strokeRound(x, yTop, w, h, radius, c, alpha, width) {
    let p = okRoundedPath(x, CH - toInt(yTop) - toInt(h), w, h, radius, radius)
    okColorSet(nsCol(c, alpha))
    okPathWidth(p, width)
    okPathStroke(p)
    emit 1
}

func fillOval(cx, cyBottom, rx, ry, c, alpha) {
    let p = okRoundedPath(cx - rx, cyBottom - ry, rx * 2, ry * 2, rx, ry)
    okColorSet(nsCol(c, alpha))
    okPathFill(p)
    emit 1
}

func fillTopRect(x, yTop, w, h, c, alpha) {
    okColorSet(nsCol(c, alpha))
    okFillRect(x, CH - yTop - h, w, h)
    emit 1
}

func fillTopRound(x, yTop, w, h, radius, c, alpha) {
    let p = okRoundedPath(x, CH - toInt(yTop) - toInt(h), w, h, radius, radius)
    okColorSet(nsCol(c, alpha))
    okPathFill(p)
    emit 1
}

func textAt(str, x, yTop, w, h, attrs) {
    okDrawText(str, x, CH - toInt(yTop) - toInt(h), w, h, attrs)
    emit 1
}

// ── facet geometry rendering ──────────────────────────────────────────────

func canvasX(pts, i) { emit toInt(split(pts, toInt(i) * 2)) }
func canvasY(pts, i) { emit toInt(split(pts, toInt(i) * 2 + 1)) }

func glowShape(cpts) {
    let ice = crystalPalette("ice")
    let hot = crystalPalette("iceHot")
    strokePoly(cpts, ice, 8, 40)
    strokePoly(cpts, ice, 14, 26)
    strokePoly(cpts, ice, 22, 14)
    strokePoly(cpts, hot, 30, 6)
    emit 1
}

func shadowShape(cpts) {
    let n = crystalPointCount(cpts)
    let sb = sbNew()
    let i = 0
    while i < n {
        if i > 0 { sb = sbAppend(sb, ",") }
        sb = sbAppend(sb, (canvasX(cpts, i) + 5) + "," + (canvasY(cpts, i) - 10))
        i = i + 1
    }
    fillPoly(sbToString(sb), colorRGB(60, 70, 74), 22)
    emit 1
}

// Fill the bevel band between two nested rings with split triangular facets.
func strokeRingEdges(refRing, cRing, litColor, dimColor, litAlpha, dimAlpha, litW, dimW) {
    let n = crystalPointCount(refRing)
    let i = 0
    while i < n {
        let j = (i + 1) % n
        let lit = crystalEdgeLight(crystalPointX(refRing, i), crystalPointY(refRing, i),
            crystalPointX(refRing, j), crystalPointY(refRing, j))
        let ax = canvasX(cRing, i)
        let ay = canvasY(cRing, i)
        let bx = canvasX(cRing, j)
        let by = canvasY(cRing, j)
        if lit > 15 {
            strokeLine(ax, ay, bx, by, dimColor, dimAlpha, dimW)
            strokeLine(ax, ay, bx, by, litColor, litAlpha, litW)
        } else {
            strokeLine(ax, ay, bx, by, dimColor, dimAlpha, dimW)
        }
        i = i + 1
    }
    emit 1
}

func drawBevelBand(refPts, cOuter, cInner, style, seedBase) {
    let n = crystalPointCount(refPts)
    let i = 0
    while i < n {
        let j = (i + 1) % n
        let lit = crystalEdgeLight(crystalPointX(refPts, i), crystalPointY(refPts, i),
            crystalPointX(refPts, j), crystalPointY(refPts, j))
        let c1 = crystalFacetColor(style, lit, toInt(seedBase) + i * 2)
        let c2 = crystalFacetColor(style, lit - 24, toInt(seedBase) + i * 2 + 1)
        let ox = canvasX(cOuter, i)
        let oy = canvasY(cOuter, i)
        let ojx = canvasX(cOuter, j)
        let ojy = canvasY(cOuter, j)
        let ijx = canvasX(cInner, j)
        let ijy = canvasY(cInner, j)
        let iix = canvasX(cInner, i)
        let iiy = canvasY(cInner, i)
        fillTri(ox, oy, ojx, ojy, ijx, ijy, c1, 255)
        fillTri(ox, oy, ijx, ijy, iix, iiy, c2, 255)
        i = i + 1
    }
    emit 1
}

func rowSpan(cpts, y) {
    let n = crystalPointCount(cpts)
    let minx = 99999
    let maxx = 0 - 99999
    let i = 0
    while i < n {
        let j = (i + 1) % n
        let x1 = canvasX(cpts, i)
        let y1 = canvasY(cpts, i)
        let x2 = canvasX(cpts, j)
        let y2 = canvasY(cpts, j)
        let crosses = 0
        if (y1 <= y && y2 > y) || (y2 <= y && y1 > y) { crosses = 1 }
        if crosses == 1 && y2 != y1 {
            let x = x1 + ((x2 - x1) * (y - y1)) / (y2 - y1)
            if x < minx { minx = x }
            if x > maxx { maxx = x }
        }
        i = i + 1
    }
    emit minx + "," + maxx
}

func drawGlyphs(cpts) {
    let n = crystalPointCount(cpts)
    let miny = 99999
    let maxy = 0 - 99999
    let i = 0
    while i < n {
        let y = canvasY(cpts, i)
        if y < miny { miny = y }
        if y > maxy { maxy = y }
        i = i + 1
    }
    let letters = "ABCDEFGHIJKLMNOPQRSTUVWXYZ"
    let attrs = okTextAttrs(okMonoFont(11), nsCol(crystalPalette("glyph"), 235))
    let hiAttrs = okTextAttrs(okMonoFont(11), nsCol(crystalPalette("glyphLight"), 90))
    let rowH = 14
    let cellW = 15
    let gap = 5
    let yTop = maxy - 10
    let yFloor = miny + 10
    let row = 0
    while yTop - rowH > yFloor {
        let yb = yTop - rowH
        let mid = yb + rowH / 2
        let span = rowSpan(cpts, mid)
        let xmin = toInt(split(span, 0))
        let xmax = toInt(split(span, 1))
        let start = xmin + 6
        let cols = (xmax - start - 5) / cellW
        let col = 0
        while col < cols {
            let idx = (row * 7 + col * 3) % 26
            let ch = substring(letters, idx, idx + 1)
            let x = start + col * cellW
            okDrawText(ch, x, yb + 1, cellW, rowH + 2, hiAttrs)
            okDrawText(ch, x, yb, cellW, rowH + 2, attrs)
            col = col + 1
        }
        row = row + 1
        yTop = yTop - rowH
    }
    emit 1
}

func drawCrystalShape(i) {
    let refPts = crystalShapePoints(i)
    let refR1 = crystalInsetBy(refPts, crystalRingInset("rim"))
    let refR2 = crystalInsetBy(refPts, crystalRingInset("frame"))
    let refR3 = crystalInsetBy(refPts, crystalRingInset("glass"))
    let refRg = crystalInsetBy(refPts, crystalRingInset("glyph"))
    let cP0 = toCanvasPts(refPts)
    let cR1 = toCanvasPts(refR1)
    let cR2 = toCanvasPts(refR2)
    let cR3 = toCanvasPts(refR3)
    let cRg = toCanvasPts(refRg)

    // halo and contact shadow behind the crystal shape
    glowShape(cP0)
    shadowShape(cP0)

    // outer metal rim -> bevel -> inner frame -> deep glass
    fillPoly(cP0, crystalPalette("bevelMid"), 255)
    drawBevelBand(refPts, cP0, cR1, "metal", i * 11)
    fillPoly(cR1, crystalFacetColor("metal", -15, i * 5), 255)
    drawBevelBand(refPts, cR1, cR2, "metalDark", i * 11 + 5)
    fillPoly(cR2, crystalPalette("bevelShadow"), 255)
    drawBevelBand(refPts, cR2, cR3, "metalDark", i * 11 + 9)

    // glass panel: dark teal crystal gradient then radial facet fan
    fillGradPoly(cR3, crystalMix(crystalPalette("glassLight"), crystalPalette("glassMid"), 35),
        crystalMix(crystalPalette("glassDeep"), crystalPalette("glassMid"), 30), 115)
    let n = crystalPointCount(cR3)
    let cx = (canvasX(cR3, 0) + canvasX(cR3, 1) + canvasX(cR3, 2)) / 3
    let cy = (canvasY(cR3, 0) + canvasY(cR3, 1) + canvasY(cR3, 2)) / 3
    let f = 0
    while f < n {
        let j = (f + 1) % n
        let lit = crystalEdgeLight(crystalPointX(refR3, f), crystalPointY(refR3, f),
            crystalPointX(refR3, j), crystalPointY(refR3, j))
        let fc = crystalFacetColor("glass", lit, i * 13 + f * 3)
        fillTri(canvasX(cR3, f), canvasY(cR3, f), canvasX(cR3, j), canvasY(cR3, j), cx, cy, fc, 125)
        f = f + 1
    }
    // engraved glass rim and inner ridge lines (drawn per-edge with the
    // directional light so the bevels catch highlights like cut facets)
    strokeRingEdges(refR3, cR3, crystalPalette("iceHot"), crystalPalette("bevelShadow"), 175, 225, 2, 2)
    strokeRingEdges(refR2, cR2, crystalPalette("bevelLight"), crystalPalette("bevelShadow"), 180, 190, 2, 1)
    strokeRingEdges(refR1, cR1, crystalPalette("bevelLight"), crystalPalette("bevelShadow"), 170, 160, 1, 1)

    // outer silhouette: lit edges get icy glow + white specular rim
    let e = 0
    while e < n {
        let j = (e + 1) % n
        let lit = crystalEdgeLight(crystalPointX(refPts, e), crystalPointY(refPts, e),
            crystalPointX(refPts, j), crystalPointY(refPts, j))
        let ax = canvasX(cP0, e)
        let ay = canvasY(cP0, e)
        let bx = canvasX(cP0, j)
        let by = canvasY(cP0, j)
        if lit > 8 {
            strokeLine(ax, ay, bx, by, crystalPalette("ice"), 24, 14)
            strokeLine(ax, ay, bx, by, crystalPalette("ice"), 58, 6)
            strokeLine(ax, ay, bx, by, crystalPalette("iceHot"), 210, 3)
            strokeLine(ax, ay, bx, by, crystalPalette("specular"), 235, 1)
        } else {
            strokeLine(ax, ay, bx, by, crystalPalette("bevelShadow"), 230, 3)
            strokeLine(ax, ay, bx, by, crystalPalette("bevelLight"), 110, 1)
        }
        e = e + 1
    }
    drawGlyphs(cRg)
    emit 1
}

// ── sparkle field ────────────────────────────────────────────────────────

func drawSparkle(x, y, size, phase) {
    let s = (toInt(size) * KSCALE) / 210
    let hot = crystalPalette("sparkle")
    let ice = crystalPalette("iceHot")
    let shimmer = 88 + crystalShimmer(phase, x + y) / 2
    // soft bloom
    fillOval(x, y, s * 2 + 2, s * 2 + 2, ice, 7)
    fillOval(x, y, s + 1, s + 1, hot, 16)
    // four-point star: vertical and horizontal thin diamonds
    let p = okPath()
    okPathMove(p, x, y + s * 2)
    okPathLine(p, x + (s / 4) + 1, y)
    okPathLine(p, x, y - s * 2)
    okPathLine(p, x - (s / 4) - 1, y)
    msg(p, "closePath")
    okColorSet(nsCol(hot, 220))
    okPathFill(p)
    let q = okPath()
    okPathMove(q, x + s * 2, y)
    okPathLine(q, x, y + (s / 4) + 1)
    okPathLine(q, x - s * 2, y)
    okPathLine(q, x, y - (s / 4) - 1)
    msg(q, "closePath")
    okColorSet(nsCol(ice, 195))
    okPathFill(q)
    fillOval(x, y, 1, 1, crystalPalette("specular"), 245)
    emit shimmer
}

func drawSparkles() {
    let n = crystalSparkleCount()
    let i = 0
    while i < n {
        let p = crystalSparklePoint(i)
        let rx = toInt(split(p, 0))
        let ry = toInt(split(p, 1))
        let sz = toInt(split(p, 2))
        drawSparkle(tx(rx), ty(ry), sz + 1, i)
        i = i + 1
    }
    emit 1
}

// ── Kryptic Ice light surface context ────────────────────────────────────

func drawHeader(titleFont, titleAttrs, smallAttrs, tinyAttrs, accentAttrs, secondaryAttrs) {
    let accent = crystalPalette("accent")
    let text = crystalPalette("text")
    let secondary = crystalPalette("secondary")
    let border = crystalPalette("border")
    // eyebrow
    textAt("KRYPTIC ICE  /  LIGHT CRYSTAL  /  MATERIAL STUDY", 96, 82, 620, 18, smallAttrs)
    // title
    textAt("Kryptic Ice in crystal", 94, 102, 680, 44, titleAttrs)
    // subtitle
    textAt("Procedural glacier-crystal facets and light play layered over the approved Kryptic Ice light base.", 96, 146, 760, 20, secondaryAttrs)
    // approval pill
    fillTopRound(962, 86, 150, 30, 15, crystalPalette("surface"), 255)
    strokeRound(962, 86, 150, 30, 15, accent, 190, 1.2)
    textAt("FOR APPROVAL", 990, 92, 120, 18, accentAttrs)
    fillOval(978, CH - 101, 3, 3, accent, 220)
    emit 1
}

func drawPaletteStrip(monoAttrs, tinyAttrs) {
    let roles = "backdrop,surface,border,text,accent,selection"
    let labels = "#F5F5F7 WINDOW,#FFFFFF SURFACE,#D8D8DE BORDER,#141417 TEXT,#0369A1 ACCENT,#CCFBF1 SELECTION"
    let i = 0
    let x = 104
    let yTop = 806
    while i < 6 {
        let role = split(roles, i)
        let label = split(labels, i)
        let c = crystalPalette(role)
        fillTopRound(x, yTop, 16, 16, 5, c, 255)
        strokeRound(x, yTop, 16, 16, 5, crystalPalette("border"), 230, 1)
        textAt(label, x + 22, yTop + 1, 150, 16, monoAttrs)
        x = x + 174
        i = i + 1
    }
    emit 1
}

func render(outPath) {
    let pool = okAutoreleasePool()
    let W = CW
    let H = CH
    let img = msg_d2(msg(cls("NSImage"), "alloc"), "initWithSize:", W, H)
    if img == 0 { print("[FAIL] NSImage allocation")  exit("1") }
    okImageBegin(img)
    okGraphicsSave()

    let backdrop = crystalPalette("backdrop")
    let surface = crystalPalette("surface")
    let border = crystalPalette("border")
    let text = crystalPalette("text")
    let secondary = crystalPalette("secondary")
    let accent = crystalPalette("accent")
    let selection = crystalPalette("selection")
    let ice = crystalPalette("ice")

    // window ground: exact approved light backdrop + subtle ice light wash
    okColorSet(nsCol(backdrop, 255))
    okFillRect(0, 0, W, H)
    // soft pale ice aura behind the hero shape
    fillOval(KCX, CH - 432, 345, 285, selection, 55)
    fillOval(KCX, CH - 432, 260, 214, ice, 16)
    // faint glass facets in the corners (procedural, no bitmap)
    fillPoly("0,760,360,900,0,900", crystalMix(surface, selection, 55), 75)
    fillPoly("900,900,1200,900,1200,700", crystalMix(surface, selection, 40), 70)
    fillPoly("0,0,0,190,280,0", crystalMix(surface, selection, 45), 60)
    fillPoly("1200,0,920,0,1200,230", crystalMix(surface, selection, 35), 55)

    // main light glass card — approved surface/border, subtle silver gradient
    fillTopRound(44, 42, 1112, 816, 34, colorRGB(219, 223, 228), 90)
    fillGradRound(52, 46, 1096, 808, 34, surface, crystalMix(surface, backdrop, 60), 90)
    strokeRound(52, 46, 1096, 808, 34, border, 235, 1.4)
    strokeRound(53, 47, 1094, 806, 33, surface, 160, 1.0)

    let smallAttrs = okTextAttrs(okMonoFont(11), nsCol(accent, 255))
    let titleAttrs = okTextAttrs(msg_d1(cls("NSFont"), "boldSystemFontOfSize:", 29), nsCol(text, 255))
    let secondaryAttrs = okTextAttrs(msg_d1(cls("NSFont"), "systemFontOfSize:", 13), nsCol(secondary, 255))
    let tinyAttrs = okTextAttrs(okMonoFont(9), nsCol(secondary, 255))
    let accentAttrs = okTextAttrs(okMonoFont(10), nsCol(accent, 255))
    let monoAttrs = okTextAttrs(okMonoFont(9), nsCol(secondary, 255))
    drawHeader(0, titleAttrs, smallAttrs, tinyAttrs, accentAttrs, secondaryAttrs)

    // crystal shapes: stem, upper arm, lower leg
    let i = 0
    while i < crystalShapeCount() {
        drawCrystalShape(i)
        i = i + 1
    }
    drawSparkles()

    // wordmark under the crystal, inspired by the reference lockup
    let wmAttrs = okTextAttrs(msg_d1(cls("NSFont"), "boldSystemFontOfSize:", 30), nsCol(text, 255))
    let subAttrs = okTextAttrs(okMonoFont(12), nsCol(accent, 255))
    textAt("KRYPTIC ICE", 504, 690, 230, 38, wmAttrs)
    textAt("L I G H T   C R Y S T A L", 490, 732, 260, 20, subAttrs)

    // approved light token strip (values read directly from geometry.k)
    textAt("APPROVED LIGHT TOKENS  —  UNCHANGED", 104, 786, 420, 16, monoAttrs)
    drawPaletteStrip(monoAttrs, tinyAttrs)

    okGraphicsRestore()
    okImageEnd(img)
    let wrote = okImagePNG(img, outPath)
    okDrainPool(pool)
    emit wrote
}

just run {
    let out = "/tmp/crystal-light-ice-render.png"
    if argCount() > 0 { out = arg(0) }
    let ok = render(out)
    if ok != 1 { print("[FAIL] crystal render PNG write: " + out) exit("1") }
    print("[PASS] crystal light-ice render written: " + out)
}
