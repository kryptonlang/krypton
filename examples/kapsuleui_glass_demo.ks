#!/usr/bin/env kr
// kapsuleui_glass_demo.ks — Kryptic Glass proof demo (not baked into Socam
// defaults until Brian approves the screenshots).
//
//   kr examples/kapsuleui_glass_demo.ks [dark=0|1] [reduced=0|1]
//
// Shows the variable-layer material API from k:kapsuleui/material on a
// real NSVisualEffectView backdrop (k:socam/window): smoked veil, sheen
// strip, rim border, translucent card (cardSurface token), focus accent.
// Buttons toggle dark/light and reduced transparency live (card/sheen/
// rim recolor; the backdrop veil itself is Socam-owned — reduced mode at
// launch skips the glass backdrop entirely for a fully opaque window).
import "k:okui"
import "k:socam/window"
import "k:kapsuleui/material"
import "k:script"

let gdark = 1
let gred = 0

func demoApplyTheme(win) {
    let card = okGet(win, "demo.card")
    let layer = msg(card, "layer")
    msg_1(layer, "setBackgroundColor:", msg(okGlassColor(cardSurface(gdark, gred)), "CGColor"))
    msg_1(layer, "setBorderColor:", msg(okGlassColor(rimColor(gdark, gred)), "CGColor"))
    let sheen = okGet(win, "demo.sheen")
    msg_1(msg(sheen, "layer"), "setBackgroundColor:", msg(okGlassColorA(glassAccent(gdark), sheenAlpha(gdark, gred)), "CGColor"))
    let title = okGet(win, "demo.title")
    okSetTextColor(title, okGlassColor(glassText(gdark)))
    emit 0
}

func demoToggleTheme(self, command, sender) {
    let win = okGet(sender, "demo.win")
    gdark = 1 - gdark
    demoApplyTheme(win)
    emit 0
}

func demoToggleReduced(self, command, sender) {
    let win = okGet(sender, "demo.win")
    gred = 1 - gred
    demoApplyTheme(win)
    emit 0
}

just run {
    gdark = argCount() > 0 ? toInt(arg(0)) : 1
    gred = argCount() > 1 ? toInt(arg(1)) : 0

    // Perf proof: material math throughput.
    let t0 = scNowMs()
    let acc = 0
    let i = 0
    while i < 2000 { acc += cardStackAlpha(gdark, gred)  i += 1 }
    printErr("perf cardStackAlpha x2000 ms=" + (toInt(scNowMs()) - toInt(t0)) + " acc=" + acc + "\n")

    let pool = okAutoreleasePool()
    let app = okApp()
    let win = okWindow(app, "Kryptic Glass Proof", 640, 420)
    okMinSize(win, 480, 320)
    if gred == 1 {
        okSetWindowBg(win, okGlassColor(glassWindowBg(gdark)))
    } else {
        socamWindowGlass(win, 640, 420, gdark)
    }
    let cv = socamWindowContentView(win)
    let card = msg_frame(msg(cls("NSView"), "alloc"), "initWithFrame:", 80, 90, 480, 230)
    msg_1(card, "setWantsLayer:", 1)
    msg_1(msg(card, "layer"), "setCornerRadius:", 14)
    msg_1(msg(card, "layer"), "setBorderWidth:", 1)
    msg_1(msg(card, "layer"), "setMasksToBounds:", 1)
    msg_1(cv, "addSubview:", card)
    let sheen = msg_frame(msg(cls("NSView"), "alloc"), "initWithFrame:", 0, 196, 480, 34)
    msg_1(sheen, "setWantsLayer:", 1)
    msg_1(card, "addSubview:", sheen)
    okSet(win, "demo.card", card)
    okSet(win, "demo.sheen", sheen)

    let title = okLabel(win, "Kryptic Glass — variable layers", 112, 262, 420, 30)
    okSet(win, "demo.title", title)
    okLabel(win, "veil · sheen · rim · card · focus ring", 112, 232, 420, 24)
    let themeBtn = okButton(win, "Toggle Dark/Light", 112, 150, 190, 34)
    let redBtn = okButton(win, "Reduced Transparency", 318, 150, 220, 34)
    okSet(themeBtn, "demo.win", win)
    okSet(redBtn, "demo.win", win)
    okClick(themeBtn, funcptr(demoToggleTheme))
    okClick(redBtn, funcptr(demoToggleReduced))

    demoApplyTheme(win)
    okShow(win, app)
    okRun(app)
    okDrainPool(pool)
}
