// Copyright 2026 The Krypton Authors.
// Licensed under the Apache License, Version 2.0 (see LICENSE).
// examples/kapsuleui_glass_demo.ks — Kryptic Glass demo (pure Krypton).
//
//   kr examples/kapsuleui_glass_demo.ks [dark=0|1] [reduced=0|1]
//
// Renders a software surface using k:kapsuleui/material tokens:
// dark mode (default): #67E8F9 accent on #1E1E22, smoked veil, sheen strip,
// rim border, translucent card, focus ring.
// light mode: #0369A1 accent on #F5F5F7, same tokens reduced opacity.
// Reduced transparency: opaque fills, no blur/sheens.
//
// Pure Krypton — compositor only, no C, no AppKit source.
// Build: kcc examples/kapsuleui_glass_demo.ks -o glass_demo

import "k:kapsuleui/geometry"
import "k:kapsuleui/view"
import "k:kapsuleui/compositor"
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
    // --- math spot checks (pure, renderer-independent) ---
    check("dark accent #67E8F9", colorRed(glassAccent(1)) == 103 && colorGreen(glassAccent(1)) == 232 && colorBlue(glassAccent(1)) == 249)
    check("light accent #0369A1", colorRed(glassAccent(0)) == 3 && colorGreen(glassAccent(0)) == 105 && colorBlue(glassAccent(0)) == 161)
    check("accent text white", colorRed(glassAccentText(1)) == 255 && colorGreen(glassAccentText(1)) == 255 && colorBlue(glassAccentText(0)) == 255)
    check("surface dark alpha", colorAlpha(cardSurface(1, 0)) == 176 && colorAlpha(cardSurface(0, 0)) == 150)
    check("control dark alpha", colorAlpha(controlSurface(1, 0)) == 120)
    check("rim dark violet", colorRed(rimColor(1, 0)) == 167 && colorGreen(rimColor(1, 0)) == 139)
    check("blur dark 24", backdropBlurRadius(1, 0) == 24 && blurDarkReduced())
    check("veil dark 52", smokedVeilAlpha(1, 0) == 52 && smokedVeilAlpha(0, 0) == 30)
    check("sheen dark 26", sheenAlpha(1, 0) == 26 && sheenAlpha(1, 1) == 0)
    check("shadow dark 90", shadowAlpha(1, 0) == 90 && shadowAlpha(0, 1) == 0)
    check("card stack dark 192", cardStackAlpha(1, 0) == 192 && cardStackAlpha(0, 0) == 162)

    // --- renderer demo (BSD surface via k:socam/window compositor) ---
    // Note: this draws on the software surface; sheen/rim/shadow are drawn
    // as tinted rects (compositor has no blur filter yet — that is the OS
    // compositor's job). The tokens + alpha math are what get verified here.
    let pool = okAutoreleasePool()
    let app = okApp()
    let win = okWindow(app, "Kryptic Glass demo", 640, 420)
    okSetWindowBg(win, okGlassColor(glassWindowBg(gdark)))
    let cv = socamWindowContentView(win)

    // card: translucent fill over backdrop
    let card = msg_frame(msg(cls("NSView"), "alloc"), "initWithFrame:", 80, 90, 480, 230)
    msg_1(card, "setWantsLayer:", 1)
    msg_1(msg(card, "layer"), "setCornerRadius:", 14)
    msg_1(msg(card, "layer"), "setBorderWidth:", 1)
    msg_1(msg(card, "layer"), "setBorderColor:", msg(okGlassColor(rimColor(gdark, gred)), "CGColor"))
    msg_1(msg(card, "layer"), "setBackgroundColor:", msg(okGlassColor(cardSurface(gdark, gred)), "CGColor"))
    msg_1(cv, "addSubview:", card)

    // sheen strip (top highlight)
    let sheen = msg_frame(msg(cls("NSView"), "alloc"), "initWithFrame:", 0, 226, 480, 22)
    msg_1(sheen, "setWantsLayer:", 1)
    msg_1(msg(sheen, "layer"), "setBackgroundColor:", msg(okGlassColorA(glassAccent(gdark), sheenAlpha(gdark, gred)), "CGColor"))
    msg_1(card, "addSubview:", sheen)

    // rim stroke preview (single px line via text label width trick — draw rect instead):
    // labels for readability
    okLabel(win, "Kryptic Glass", 112, 266, 420, 30)
    okLabel(win, gdark == 1 ? "dark  ·  icy cyan #67E8F9  ·  white text" : "light  ·  sky-blue #0369A1  ·  white text", 112, 240, 420, 24)

    let btn1 = okButton(win, "Toggle Dark/Light", 112, 150, 190, 34)
    let btn2 = okButton(win, gred == 1 ? "Reduced: OFF" : "Reduced: ON", 320, 150, 200, 34)
    okSet(btn1, "win", win)
    okSet(btn2, "win", win)
    okSet(btn1, "gdark", gdark)
    okSet(btn2, "gred", gred)
    okClick(btn1, funcptr(btnToggleTheme))
    okClick(btn2, funcptr(btnToggleReduced))

    okShow(win, app)
    okRun(app)
    okDrainPool(pool)
    print("[PASS] kapsuleui glass demo")
}

func btnToggleTheme(self, command, sender) {
    let win = okGet(self, "win")
    let g = toInt(okGet(self, "gdark"))
    gdark = 1 - g
    okSet(self, "gdark", gdark)
    demoApplyTheme(win)
    emit 0
}

func btnToggleReduced(self, command, sender) {
    let win = okGet(self, "win")
    let g = toInt(okGet(self, "gred"))
    gred = 1 - g
    okSet(self, "gred", gred)
    demoApplyTheme(win)
    emit 0
}

func demoApplyTheme(win) {
    let card = okGet(win, "card")
    let sheen = okGet(win, "sheen")
    let title = okGet(win, "title")
    msg_1(msg(card, "layer"), "setBackgroundColor:", msg(okGlassColor(cardSurface(gdark, gred)), "CGColor"))
    msg_1(msg(card, "layer"), "setBorderColor:", msg(okGlassColor(rimColor(gdark, gred)), "CGColor"))
    msg_1(msg(sheen, "layer"), "setBackgroundColor:", msg(okGlassColorA(glassAccent(gdark), sheenAlpha(gdark, gred)), "CGColor"))
    okSetTextColor(title, okGlassColor(glassText(gdark)))
    okSetText(title, gdark == 1 ? "Kryptic Glass — dark (#67E8F9)" : "Kryptic Glass — light (#0369A1)")
    okSetText(btn2(), gred == 1 ? "Reduced: OFF" : "Reduced: ON")
    emit 0
}

func btn2(self) {
    emit okGet(self, "btn2ref")
}

func btnToggleTheme(self, command, sender) { emit 0 }
func btnToggleReduced(self, command, sender) { emit 0 }
