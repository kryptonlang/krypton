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
// busy backgrounds instead of flat. The veil stays translucent (dark 64/255,
// light 112/255): material tint plus veil plus card fills stack, so each
// layer stays translucent; cards carry the readability. Compact chrome and
// list fills are tuned to a darker silver (chromic) in light mode. A
// violet-cyan rim on the content layer closes the surface. dark: 1 = dark,
// 0 = light.
// w/h are the window content size. Returns "1" on success, "0" otherwise.
func socamWindowGlass(win, w, h, dark) { emit socamWindowGlassV(win, w, h, dark, 0) }

// Stack a glass layer beneath any content already in the content view.
// With existing subviews, insert just below the first sibling so the
// bottom-to-top glass order (material, veil, sheen, fade) is preserved and
// controls draw above the backdrop. With no content yet, append normally
// so later controls are added above the glass.
func socamGlassAttach(cv, view, anchor) {
    if anchor != 0 {
        msg_3(cv, "addSubview:positioned:relativeTo:", view, -1, anchor)
    } else {
        msg_1(cv, "addSubview:", view)
    }
    emit "1"
}

// Variant 0 = A (control), 1 = B (vibrant sidebar), 2 = C (frosted header).
// Variants differ only in light mode; dark composition is identical.
func socamWindowGlassV(win, w, h, dark, variant) {
    // variant is retained for API callers; the ice recipe is chosen by
    // appearance: dark = true black ice, light = darker silver (chromic
    // metallic), never bright white. Both use the same blurred material
    // so the ice reads as glass over the window behind it.
    let isDark = toInt(dark) == 1
    // Smoke veil alpha: translucent black in dark so the underlying blur
    // shows through (visible glass, never a flat fill); silver in light.
    let veilA = 64
    // Sheen: white specular sweep, stronger in dark so the icy accent
    // reads clearly; subtle in light.
    let sheenA = 44
    if isDark != 1 {
        // Light mode: darker silver (chromic metallic), never bright white
        // or light gray. The stronger smoke veil is what pulls the light
        // material down onto the silver metal range.
        veilA = 112
        sheenA = 70
    }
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
    // Existing content (controls, panes) must stay above the glass stack.
    let existing = msg(cv, "subviews")
    let anchor = 0
    if msg(existing, "count") > 0 { anchor = msg_1(existing, "objectAtIndex:", 0) }
    // Frames carry the titlebar allowance (52pt); autoresizing stretches
    // them to the exact content bounds from there.
    let hh = toInt(h) + 52
    let vib = msg_frame(msg(cls("NSVisualEffectView"), "alloc"), "initWithFrame:", 0, 0, toInt(w), hh)
    if vib == 0 { emit "0" }
    // Kryptic Ice glass: one blurred material in both appearances so the
    // ice reads as glass over the window behind it, never flat shading.
    msg_1(vib, "setMaterial:", 21)
    msg_1(vib, "setBlendingMode:", 0)   // behind-window blur
    msg_1(vib, "setState:", 1)          // follows active/inactive window
    msg_1(vib, "setEmphasized:", 1)     // stronger blur when key
    msg_1(vib, "setAutoresizingMask:", 18)
    socamGlassAttach(cv, vib, anchor)
    // Smoke veil over the blurred backdrop.
    let veil = msg_frame(msg(cls("NSView"), "alloc"), "initWithFrame:", 0, 0, toInt(w), hh)
    if veil == 0 { emit "1" }
    msg_1(veil, "setWantsLayer:", 1)
    let smoke = 0
    if isDark == 1 {
        // True black ice: pure black, translucent enough that the blur
        // behind the window remains visible (glass, not a flat fill).
        smoke = msg_rgba(cls("NSColor"), "colorWithRed:green:blue:alpha:", 0, 0, 0, veilA)
    }
    if isDark != 1 {
        // Light mode: darker silver (chromic metallic), never bright white
        // or light gray; cool blue-silver cast over the warm light material.
        smoke = msg_rgba(cls("NSColor"), "colorWithRed:green:blue:alpha:", 84, 96, 124, veilA)
    }
    msg_1(msg(veil, "layer"), "setBackgroundColor:", msg(smoke, "CGColor"))
    msg_1(veil, "setAutoresizingMask:", 18)
    socamGlassAttach(cv, veil, anchor)
    // Diagonal sheen: white gradient from the top-left corner fading out,
    // the specular sweep that reads as glass over the blur.
    let sheen = msg_frame(msg(cls("NSView"), "alloc"), "initWithFrame:", 0, 0, toInt(w), hh)
    if sheen != 0 {
        msg_1(sheen, "setWantsLayer:", 1)
        let grad = msg(msg(cls("CAGradientLayer"), "alloc"), "init")
        msg_frame(grad, "setFrame:", 0, 0, toInt(w), hh)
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
        socamGlassAttach(cv, sheen, anchor)
    }
    // Top-to-bottom fade: mode color at the top just below the titlebar,
    // fading to clear toward the body, so the ice reads as a sheet of glass
    // over the window behind it. Kept in both modes.
    let fadeH = 140
    let fade = msg_frame(msg(cls("NSView"), "alloc"), "initWithFrame:", 0, hh - fadeH, toInt(w), fadeH)
    if fade != 0 {
        msg_1(fade, "setWantsLayer:", 1)
        let fgrad = msg(msg(cls("CAGradientLayer"), "alloc"), "init")
        msg_frame(fgrad, "setFrame:", 0, 0, toInt(w), fadeH)
        let fSmoke = 0
        if isDark == 1 {
            fSmoke = msg_rgba(cls("NSColor"), "colorWithRed:green:blue:alpha:", 0, 0, 0, 72)
        }
        if isDark != 1 {
            fSmoke = msg_rgba(cls("NSColor"), "colorWithRed:green:blue:alpha:", 84, 96, 124, 70)
        }
        let fClear = msg_rgba(cls("NSColor"), "colorWithRed:green:blue:alpha:", 255, 255, 255, 0)
        let fcols = msg(msg(cls("NSMutableArray"), "alloc"), "init")
        msg_1(fcols, "addObject:", msg(fSmoke, "CGColor"))
        msg_1(fcols, "addObject:", msg(fClear, "CGColor"))
        msg_1(fgrad, "setColors:", fcols)
        msg_d2(fgrad, "setStartPoint:", 0, 0)
        msg_d2(fgrad, "setEndPoint:", 0, 1)
        msg_1(msg(fade, "layer"), "addSublayer:", fgrad)
        msg_1(fade, "setAutoresizingMask:", 6)
        socamGlassAttach(cv, fade, anchor)
    }
    emit "1"
}

func socamWindowIce(win, w, h, dark, reduced) {
    let pinned = toInt(dark)
    // Pin the appearance unless the caller wants system-follow.
    if pinned == 0 {
        msg_1(win, "setAppearance:", msg_1(cls("NSAppearance"), "appearanceNamed:", nsString("NSAppearanceNameAqua")))
    }
    if pinned == 1 {
        msg_1(win, "setAppearance:", msg_1(cls("NSAppearance"), "appearanceNamed:", nsString("NSAppearanceNameDarkAqua")))
    }
    msg_1(win, "setTitlebarAppearsTransparent:", 1)
    // NSWindowTitlebarSeparatorStyleNone (macOS 11+): kills the hairline
    // between titlebar and content even in the standard chrome.
    msg_1(win, "setTitlebarSeparatorStyle:", 0)
    // Resolve effective appearance for the veil/sheen/fade recipe when
    // following the system; otherwise the pinned value decides.
    let effDark = pinned
    if pinned == 2 {
        let names = okArray()
        okArrayAdd(names, nsString("NSAppearanceNameDarkAqua"))
        okArrayAdd(names, nsString("NSAppearanceNameAqua"))
        let eff = msg_1(msg(win, "effectiveAppearance"), "bestMatchFromAppearancesWithNames:", names)
        effDark = 1
        if msg_1(eff, "isEqualToString:", nsString("NSAppearanceNameAqua")) == 1 { effDark = 0 }
    }
    if toInt(reduced) == 1 {
        msg_1(win, "setOpaque:", 1)
        msg_1(win, "setBackgroundColor:", okGlassColor(glassRaised(effDark)))
        emit "1"
    }
    msg_1(win, "setOpaque:", 0)
    msg_1(win, "setBackgroundColor:", okGlassColor(glassWindowBg(effDark)))
    let variant = 2
    if effDark == 1 { variant = 0 }
    emit socamWindowGlassV(win, w, h, effDark, variant)
}
