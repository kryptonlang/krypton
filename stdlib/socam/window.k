// stdlib/socam/window.k — Window management for Socam (macOS, pure Krypton).
//
// Provides an idiomatic SwiftUI-style Window struct over NSWindow via the
// same struct/handler pattern as choc_linux's window API. No FFI beyond
// the existing choc_macos primitives.
module socam_window

import "k:objc"
import "k:objk"
import "k:choc_macos"
import "k:kapsuleui/geometry"

// Create an NSWindow with the given content rect and default style.
// x,y,w,h are integers (CGFloat on arm64 — both are 64-bit).
// styleMask defaults to titled|closable|miniaturizable|resizable = 15.
func socamWindowCreate(x, y, w, h, title) {
    let mask = 15
    let raw = msg(cls("NSWindow"), "alloc")
    let win = msg_rect(raw, "initWithContentRect:styleMask:backing:defer:",
        toInt(x), toInt(y), toInt(w), toInt(h), mask, 2, 0)
    if title != "" { msg_1(win, "setTitle:", nsString(title)) }
    emit win
}
// Show the window and bring it to the front with the given application.
func socamWindowShow(win, app) { chocShow(win, app) }
// Attach a Metal layer to the window's content view at the given size.
func socamWindowAttachMetalLayer(win, w, h) {
    let cv = msg(win, "contentView")
    if cv == 0 { emit 0 }
    let layer = msg(msg(cls("CAMetalLayer"), "alloc"), "init")
    msg_d2(layer, "setDrawableSize:", toInt(w), toInt(h))
    msg_1(cv, "setWantsLayer:", 1)
    msg_1(cv, "setLayer:", layer)
    emit layer
}
// Get the content view for further layout work.
func socamWindowContentView(win) { emit msg(win, "contentView") }

// Set the title bar to transparent (modern macOS look).
func socamWindowTransparentTitlebar(win) { emit chocTransparentTitlebar(win) }

// Kryptic Glass backdrop (macOS): a behind-window visual-effect view under
// a thin smoked veil and a diagonal sheen, added before any controls so
// they draw above it. Material is semantic UnderWindowBackground (21),
// emphasized — the strongest blur, so the backdrop reads as glass over
// busy backgrounds instead of flat. The veil stays thin (dark 52/255,
// light 30/255): material tint plus veil plus card fills stack, so each
// layer stays translucent; cards carry the readability. A violet-cyan rim
// on the content layer closes the surface. dark: 1 = dark, 0 = light.
// w/h are the window content size. Returns "1" on success, "0" otherwise.
func socamWindowGlass(win, w, h, dark) { emit socamWindowGlassV(win, w, h, dark, 0) }

// Variant 0 = A (control), 1 = B (vibrant sidebar), 2 = C (frosted header).
// Variants differ only in light mode; dark composition is identical.
func socamWindowGlassV(win, w, h, dark, variant) {
    let v = toInt(variant)
    let matLight = 21
    if v == 1 { matLight = 7 }
    if v == 2 { matLight = 10 }
    let veilLightA = 18
    if v == 1 { veilLightA = 8 }
    if v == 2 { veilLightA = 0 }
    let maskTopA = 135
    if v == 1 { maskTopA = 110 }
    if v == 2 { maskTopA = 175 }
    let sheenLightA = 120
    if v == 1 { sheenLightA = 170 }
    if v == 2 { sheenLightA = 90 }
    let rimLightA = 140
    if v == 1 { rimLightA = 185 }
    if v == 2 { rimLightA = 200 }
    // Continuous sheet: extend the content view under the titlebar
    // (NSWindowStyleMaskFullSizeContentView = 32768) and make the titlebar
    // transparent, so the glass covers traffic lights/title area too with
    // no seam. System still draws traffic lights and supports titlebar
    // drag/fullscreen; apps with an NSToolbar keep working (toolbar moves
    // into the glass area). Idempotent if the bit is already set.
    let mask = toInt(msg(win, "styleMask"))
    let hasFull = (mask / 32768) - (mask / 65536) * 2
    if hasFull == 0 { msg_1(win, "setStyleMask:", mask + 32768) }
    msg_1(win, "setTitlebarAppearsTransparent:", 1)
    let cv = socamWindowContentView(win)
    if cv == 0 { emit "0" }
    // Frames carry the titlebar allowance (52pt); autoresizing stretches
    // them to the exact content bounds from there.
    let hh = toInt(h) + 52
    let vib = msg_frame(msg(cls("NSVisualEffectView"), "alloc"), "initWithFrame:", 0, 0, toInt(w), hh)
    if vib == 0 { emit "0" }
    let mat = 21
    if toInt(dark) != 1 { mat = matLight }
    msg_1(vib, "setMaterial:", mat)
    msg_1(vib, "setBlendingMode:", 0)
    msg_1(vib, "setState:", 1)
    msg_1(vib, "setEmphasized:", 1)
    msg_1(vib, "setAutoresizingMask:", 18)
    msg_1(cv, "addSubview:", vib)
    // Light mode only: fade the backdrop itself clearer toward the top
    // (gradient mask: ~53% visible at the top edge → full at the bottom),
    // so busy backgrounds show through the upper sheet instead of the
    // pale material washing flat. Dark mode keeps the full backdrop.
    if toInt(dark) != 1 {
        msg_1(vib, "setWantsLayer:", 1)
        let mask = msg(msg(cls("CAGradientLayer"), "alloc"), "init")
        msg_frame(mask, "setFrame:", 0, 0, toInt(w), hh)
        let mTop = msg(msg_rgba(cls("NSColor"), "colorWithRed:green:blue:alpha:", 255, 255, 255, maskTopA), "CGColor")
        let mBot = msg(msg_rgba(cls("NSColor"), "colorWithRed:green:blue:alpha:", 255, 255, 255, 255), "CGColor")
        let mcols = msg(msg(cls("NSMutableArray"), "alloc"), "init")
        msg_1(mcols, "addObject:", mBot)
        msg_1(mcols, "addObject:", mTop)
        msg_1(mask, "setColors:", mcols)
        msg_d2(mask, "setStartPoint:", 0, 0)
        msg_d2(mask, "setEndPoint:", 0, 1)
        msg_1(msg(vib, "layer"), "setMask:", mask)
    }
    let veil = msg_frame(msg(cls("NSView"), "alloc"), "initWithFrame:", 0, 0, toInt(w), hh)
    if veil == 0 { emit "1" }
    msg_1(veil, "setWantsLayer:", 1)
    let smoke = 0
    // True black ice: pure black in dark mode with subtle translucency
    // Light mode preserves exact gray: #E8EEF8 (232, 238, 248) at veilLightA alpha
    if toInt(dark) == 1 { smoke = msg_rgba(cls("NSColor"), "colorWithRed:green:blue:alpha:", 0, 0, 0, 96) }
    if toInt(dark) != 1 { smoke = msg_rgba(cls("NSColor"), "colorWithRed:green:blue:alpha:", 232, 238, 248, veilLightA) }
    msg_1(msg(veil, "layer"), "setBackgroundColor:", msg(smoke, "CGColor"))
    // Inner rim: hairline just inside the veil edge. Light mode needs a
    // darker hairline or it vanishes on the pale glass.
    let veilRim = msg_rgba(cls("NSColor"), "colorWithRed:green:blue:alpha:", 255, 255, 255, 70)
    if toInt(dark) != 1 { veilRim = msg_rgba(cls("NSColor"), "colorWithRed:green:blue:alpha:", 120, 140, 175, 170) }
    let veilLay = msg(veil, "layer")
    msg_d1(veilLay, "setBorderWidth:", 1)
    msg_1(veilLay, "setBorderColor:", msg(veilRim, "CGColor"))
    msg_1(veil, "setAutoresizingMask:", 18)
    msg_1(cv, "addSubview:", veil)
    // Titlebar fade: the smoke fades in below the titlebar, so the top of
    // the sheet stays clear and transitions into the smoked body with no
    // seam. Pinned to the top (flexible bottom margin + sizable width).
    let fadeH = 140
    let fade = msg_frame(msg(cls("NSView"), "alloc"), "initWithFrame:", 0, toInt(h) + 52 - fadeH, toInt(w), fadeH)
    if fade != 0 {
        msg_1(fade, "setWantsLayer:", 1)
        let fgrad = msg(msg(cls("CAGradientLayer"), "alloc"), "init")
        msg_frame(fgrad, "setFrame:", 0, 0, toInt(w), fadeH)
        let fSmoke = 0
        // True black ice: pure black fade in dark mode
        if toInt(dark) == 1 { fSmoke = msg_rgba(cls("NSColor"), "colorWithRed:green:blue:alpha:", 0, 0, 0, 72) }
        if toInt(dark) != 1 { fSmoke = msg_rgba(cls("NSColor"), "colorWithRed:green:blue:alpha:", 232, 238, 248, veilLightA) }
        let fClear = msg_rgba(cls("NSColor"), "colorWithRed:green:blue:alpha:", 255, 255, 255, 0)
        let fcols = msg(msg(cls("NSMutableArray"), "alloc"), "init")
        msg_1(fcols, "addObject:", msg(fSmoke, "CGColor"))
        msg_1(fcols, "addObject:", msg(fClear, "CGColor"))
        msg_1(fgrad, "setColors:", fcols)
        msg_d2(fgrad, "setStartPoint:", 0, 0)
        msg_d2(fgrad, "setEndPoint:", 0, 1)
        msg_1(msg(fade, "layer"), "addSublayer:", fgrad)
        msg_1(fade, "setAutoresizingMask:", 6)
        msg_1(cv, "addSubview:", fade)
    }
    // Diagonal sheen: white gradient from the top-left corner fading out,
    // the specular sweep that reads as glass over the blur.
    let sheen = msg_frame(msg(cls("NSView"), "alloc"), "initWithFrame:", 0, 0, toInt(w), hh)
    if sheen != 0 {
        msg_1(sheen, "setWantsLayer:", 1)
        let grad = msg(msg(cls("CAGradientLayer"), "alloc"), "init")
        msg_frame(grad, "setFrame:", 0, 0, toInt(w), hh)
        // True black ice: minimal sheen in dark mode for stark contrast
        let sheenA = 44
        if toInt(dark) != 1 { sheenA = sheenLightA }
        let cTop = msg(msg_rgba(cls("NSColor"), "colorWithRed:green:blue:alpha:", 255, 255, 255, sheenA), "CGColor")
        let cBot = msg(msg_rgba(cls("NSColor"), "colorWithRed:green:blue:alpha:", 255, 255, 255, 0), "CGColor")
        let cols = msg(msg(cls("NSMutableArray"), "alloc"), "init")
        msg_1(cols, "addObject:", cTop)
        msg_1(cols, "addObject:", cBot)
        msg_1(grad, "setColors:", cols)
        msg_d2(grad, "setStartPoint:", 0, 1)
        msg_d2(grad, "setEndPoint:", 1, 0)
        msg_1(msg(sheen, "layer"), "addSublayer:", grad)
        msg_1(sheen, "setAutoresizingMask:", 18)
        msg_1(cv, "addSubview:", sheen)
    }
    // Rim matched to the glass in both modes: smoked violet-cyan edge in
    // dark, pale frost blue-violet in light. 1px, translucent — an edge
    // tint, never a hard outline. Focus deepening comes from the system
    // window shadow, which renders stronger on the key window.
    msg_1(cv, "setWantsLayer:", 1)
    let rim = msg_rgba(cls("NSColor"), "colorWithRed:green:blue:alpha:", 103, 232, 249, 140)
    if toInt(dark) != 1 { rim = msg_rgba(cls("NSColor"), "colorWithRed:green:blue:alpha:", 165, 175, 220, rimLightA) }
    let cvl = msg(cv, "layer")
    msg_d1(cvl, "setBorderWidth:", 1)
    msg_1(cvl, "setBorderColor:", msg(rim, "CGColor"))
    emit "1"
}

// Canonical Kryptic Ice window setup. Applies the glass backdrop before
// callers add controls, with no opaque titlebar strip: full-size content,
// transparent titlebar, blurred material extending through it. dark is the
// default application appearance (1). reduced=1 is the opaque accessibility
// fallback (no blur or fade), while light mode keeps the locked gray shading.
func socamWindowIce(win, w, h, dark, reduced) {
    // Pin appearance to the requested mode: materials follow the window
    // appearance, so without this light mode renders through Dark Aqua
    // whenever the system is dark (dark glass in light mode).
    let appName = "NSAppearanceNameDarkAqua"
    if toInt(dark) != 1 { appName = "NSAppearanceNameAqua" }
    msg_1(win, "setAppearance:", msg_1(cls("NSAppearance"), "appearanceNamed:", nsString(appName)))
    msg_1(win, "setTitlebarAppearsTransparent:", 1)
    if toInt(reduced) == 1 {
        msg_1(win, "setOpaque:", 1)
        msg_1(win, "setBackgroundColor:", okGlassColor(glassRaised(dark)))
        emit "1"
    }
    msg_1(win, "setOpaque:", 0)
    msg_1(win, "setBackgroundColor:", okGlassColor(glassWindowBg(dark)))
    let variant = 2
    if toInt(dark) == 1 { variant = 0 }
    emit socamWindowGlassV(win, w, h, dark, variant)
}
