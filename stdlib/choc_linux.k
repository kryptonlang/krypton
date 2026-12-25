// stdlib/choc_linux.k — Linux slice of the choc UI kit (pure Krypton).
//
// Copyright 2026 The Krypton Authors. Licensed under the Apache License, Version 2.0.
//
// choc_macos.k binds AppKit through the Objective-C FFI; Linux has neither
// AppKit nor a usable foreign-call path in the ELF backend (no libc linking,
// raw syscalls only). This slice therefore talks the Wayland wire protocol
// directly (k:wayland) and renders into an in-arena KapsuleUI surface, blitting
// pixels via wl_shm. No libwayland, no GTK, no FFI — works on the same
// static-syscall ELF pipeline as cortex_wl.k.
//
// API mirrors choc_macos where the semantics carry over. Deliberate
// single-window MVP deviations (documented, not hidden):
//   - chocSharedApp() returns a constant the caller threads back in; there is
//     one window at a time.
//   - chocRun(win) pumps the Wayland loop until chocQuit(win) is called on it.
//     The parameter is the window (not an NSApplication) for the same reason.
//   - Controls (button/checkbox/...) do not exist yet. chocFillRect /
//     chocDrawText + hit-testing via chocOnKey/chocOnPointer are the
//     primitives an application is expected to build from.
//
// Drawing colors are 24-bit RGB ints (0xRRGGBB), matching k:x11/wayland.k.

module choc_linux

import "k:wayland"
import "k:kapsuleui/compositor"

// Mutable state lives in the win struct (krypton module-level `let` does NOT
// persist across an import boundary — see k:server_native's header note;
// verified 2026-11-17). Every function that changes state takes the win
// handle and emits it back; callers MUST keep the latest handle.
// Field map: nextId (dense object id counter), prevBuf/prevPool/prevMfd
// (last frame's wl_buffer, pool, memfd), dirty, quit, onKey, onPointer.

// ── colors it needs ──────────────────────────────────────────────────
func chocColor(r, g, b) { emit r * 65536 + g * 256 + b }

// ── lifecycle ─────────────────────────────────────────────────────────
func chocInit() { emit 1 }
func chocSharedApp() { emit 1 }
func chocQuit(win) {
    if win == "" { emit 1 }
    win = setField(win, "quit", 1)
    emit win
}
func chocRun(win) {
    // The quit flag lives in the win struct; the app that calls chocQuit
    // must thread the same win the loop polls.
    win = setField(win, "quit", 0)
    while getField(win, "quit") != 1 {
        let eb = bufNew(8192)
        let en = wlRecvInto(getField(win, "fd"), eb, 8192)
        if en <= 0 { win = setField(win, "quit", 1) }
        if en > 0 {
            let off = 0
            while off + 8 <= en {
                let obj = wlObject(eb, off)
                let op = wlOpcode(eb, off)
                let s = wlSize(eb, off)
                if s < 8 || off + s > en { off = en }
                else {
                    win = _chocDispatchEvent(win, eb, off, obj, op, s)
                    off = off + s
                }
            }
        }
        // If the WM configured us (configure event marks dirty), re-present.
        if getField(win, "dirty") == 1 { win = setField(win, "dirty", 0); win = _chocPresentFrame(win) }
    }
    sockClose(getField(win, "fd"))
    emit win
}

// ── window ───────────────────────────────────────────────────────────
func chocWindow(app, title, w, h) {
    let fd = wlConnect()
    if fd < 0 { print("connect failed"); exit(1) }
    let nextId = 2
    let REG = nextId
    nextId = nextId + 1
    wlGetRegistry(fd, REG)
    let rb = bufNew(8192)
    let SYNCB = nextId
    nextId = nextId + 1
    let rn = wlSyncRegistry(fd, SYNCB, rb, 8192)
    if rn < 0 {
        print("refused: registry handshake failed"); exit("1")
    }
    let compName = wlRegistryFind(rb, rn, "wl_compositor")
    let shmName = wlRegistryFind(rb, rn, "wl_shm")
    let xdgName = wlRegistryFind(rb, rn, "xdg_wm_base")
    let seatName = wlRegistryFind(rb, rn, "wl_seat")
    if compName < 0 || shmName < 0 || xdgName < 0 {
        print("refused: missing required globals"); exit("1")
    }
    let COMP = nextId
    nextId = nextId + 1
    let SHM = nextId
    nextId = nextId + 1
    let WM = nextId
    nextId = nextId + 1
    let SEAT = 0
    let KB  = 0
    let PTR = 0
    let TOUCH = 0
    let TI = 0
    wlBind(fd, REG, compName, "wl_compositor", 4, COMP)
    wlBind(fd, REG, shmName, "wl_shm", 1, SHM)
    wlBind(fd, REG, xdgName, "xdg_wm_base", 1, WM)
    if seatName >= 0 {
        SEAT = nextId
        nextId = nextId + 1
        KB = nextId
        nextId = nextId + 1
        PTR = nextId
        nextId = nextId + 1
        TOUCH = nextId
        nextId = nextId + 1
        wlBind(fd, REG, seatName, "wl_seat", 5, SEAT)
        wlGetKeyboard(fd, SEAT, KB)
        wlGetPointer(fd, SEAT, PTR)
        wlGetTouch(fd, SEAT, TOUCH)
    }
    let SURF = nextId
    nextId = nextId + 1
    let XS = nextId
    nextId = nextId + 1
    let TOP = nextId
    nextId = nextId + 1
    wlCreateSurface(fd, COMP, SURF)
    wlGetXdgSurface(fd, WM, XS, SURF)
    wlGetToplevel(fd, XS, TOP)
    wlSetTitle(fd, TOP, title)
    wlSetAppId(fd, TOP, appidOf(title))
    wlCommit(fd, SURF)

    // NOTE: text input intentionally does NOT use zwp_text_input_v3 here.
    // Hyprland silently refuses to create the text-input object for raw
    // clients (get_text_input_v3 is a no-op server-side, then enable/pool
    // calls fail with invalid object/arguments — verified empirically;
    // libwayland clients like foot are unaffected for reasons unrelated
    // to wire format). Typing therefore uses the wl_keyboard ASCII
    // fallback in _chocDispatchEvent (key events -> lastText), which
    // works on both weston and Hyprland. TI stays 0; chocTextInputEnable
    // is a no-op. Revisit if Hyprland's TI creation is fixed upstream.

    let font = wlFontLoad()
    let surf = surface(w, h)
    let state = structNew()
    state = setField(state, "fd", fd)
    state = setField(state, "w", toInt(w))
    state = setField(state, "h", toInt(h))
    state = setField(state, "surf", SURF)
    state = setField(state, "xdg", XS)
    state = setField(state, "top", TOP)
    state = setField(state, "shm", SHM)
    state = setField(state, "wm", WM)
    state = setField(state, "kb", KB)
    state = setField(state, "ptr", PTR)
    state = setField(state, "touch", TOUCH)
    state = setField(state, "lastTouchType", "")
    state = setField(state, "lastTouchX", 0)
    state = setField(state, "lastTouchY", 0)
    state = setField(state, "lastTouchId", 0)
    state = setField(state, "ti", TI)
    state = setField(state, "closed", 0)
    state = setField(state, "lastText", "")
    state = setField(state, "onText", 0)
    state = setField(state, "pointerX", 0)
    state = setField(state, "pointerY", 0)
    state = setField(state, "scale", 1)
    state = setField(state, "kapsule", surf)
    state = setField(state, "font", font)
    state = setField(state, "nextId", nextId)
    state = setField(state, "prevBuf", 0)
    state = setField(state, "prevPool", 0)
    state = setField(state, "prevMfd", 0)
    state = setField(state, "prev2Buf", 0)
    state = setField(state, "prev2Pool", 0)
    state = setField(state, "prev2Mfd", 0)
    state = setField(state, "mods", 0)
    state = setField(state, "modsLocked", 0)
    state = setField(state, "dirty", 1)
    state = setField(state, "acked", 0)
    state = setField(state, "inPresent", 0)
    state = setField(state, "presentSeq", 0)
    state = setField(state, "quit", 0)
    state = setField(state, "onKey", 0)
    state = setField(state, "onPointer", 0)
    // Nonblocking socket: chocPumpEvents polls (with a short sleep), so the
    // pump-before-attach drain in chocPresent can never block indefinitely
    // waiting for a configure that only arrives after the attach.
    fdSetNonblock(fd)
    // Shared mutable ring/nextId/seq state: win struct copies diverge when
    // adapter and mainline sessions alternate presents, so ring state must
    // live in a buf handle (shared by reference across all win copies):
    // slots 0/8/16 = prev buf/pool/mfd, 24/32/40 = prev2, 48 = nextId,
    // 56 = presentSeq, 64 = inPresent.
    let ring = bufNew(72)
    bufSetQwordAt(ring, 48, nextId)
    state = setField(state, "ring", ring)
    // Wait for the initial xdg configure and ack it before returning:
    // attaching a buffer before that ack is a fatal protocol error
    // ("xdg_surface has never been configured") and the compositor
    // drops the client. The ack happens in _chocDispatchEvent; pump
    // (nonblocking, throttled inside) until acked, bounded.
    let ackTries = 0
    while toInt(getField(state, "acked")) == 0 && ackTries < 250 {
        state = chocPumpEvents(state)
        ackTries = ackTries + 1
    }
    emit state
}

func chocShow(win, app) { emit 1 }   // mapped on create; no-op for API parity
func chocTransparentTitlebar(win) { emit 1 }  // Wayland has no such thing
func chocSetWindowMinSize(win, w, h) { emit 1 }

func chocSetTitle(win, title) {
    if win == "" { emit 0 }
    else {
        wlSetTitle(getField(win, "fd"), getField(win, "top"), title)
        emit 1
    }
}

// appid from the title: lowercase, strip to [a-z0-9-]
func appidOf(title) {
    let out = ""
    let i = 0
    let n = len(title)
    while i < n {
        let c = title[i]
        let cc = charCode(c)
        if cc >= 65 && cc <= 90 { out = out + fromCharCode(cc + 32) }
        else if (cc >= 97 && cc <= 122) || (cc >= 48 && cc <= 57) { out = out + c }
        else if cc == 32 || cc == 95 || cc == 45 { out = out + "-" }
        i += 1
    }
    if len(out) == 0 { emit "choc-linux" }
    emit out
}

// ── drawing ─────────────────────────────────────────────────────────
func chocClear(win, color) {
    if win == "" { emit 0 }
    surfaceClear(getField(win, "kapsule"), color)
    emit 1
}
func chocFillRect(win, x, y, w, h, color) {
    if win == "" { emit 0 }
    surfaceFillRect(getField(win, "kapsule"), toInt(x), toInt(y), toInt(w), toInt(h), color)
    emit 1
}
func chocStrokeRect(win, x, y, w, h, color, borderWidth) {
    if win == "" { emit 0 }
    surfaceStrokeRect(getField(win, "kapsule"), toInt(x), toInt(y), toInt(w), toInt(h), color, toInt(borderWidth))
    emit 1
}
func chocDrawText(win, x, y, text, color) {
    if win == "" { emit 0 }
    let font = getField(win, "font")
    let surf = getField(win, "kapsule")
    let px = surfaceBuffer(surf)
    let w = surfaceWidth(surf)
    let h = surfaceHeight(surf)
    // No px == "" guard: buf handles compare equal to "" on the seed ELF
    // frontends, which silently disabled all text drawing.
    if w <= 0 || h <= 0 { emit 0 }
    fbDrawText(px, w, h, font, toInt(x), toInt(y), text, color)
    emit 1
}

// ── present + event dispatch ─────────────────────────────────────────
// Blit the KapsuleUI surface into a fresh wl_buffer (memfd + pool) and attach it.
// Fresh ids per frame; previous frame is destroyed (ids never reused).
func chocPresent(win) {
    if win == "" { emit 0 }
    // Drain+ack pending events (incl. xdg configure) before attaching, like
    // a libwayland client dispatching its queue. Reentrancy: the pump may
    // present via _chocPresentFrame; presentSeq detects that and skips the
    // outer duplicate present. No acked-gate: Hyprland only sends its
    // initial configure after the first buffer commit, so gating on acked
    // would deadlock (weston sends configure on the empty commit instead).
    let ring = getField(win, "ring")
    if toInt(bufGetQwordAt(ring, 64)) != 1 {
        bufSetQwordAt(ring, 64, 1)
        let seqBefore = bufGetQwordAt(ring, 56)
        win = chocPumpEvents(win)
        bufSetQwordAt(ring, 64, 0)
        if bufGetQwordAt(ring, 56) != seqBefore { emit win }
    }
    let fd = getField(win, "fd")
    let W = getField(win, "w")
    let H = getField(win, "h")
    let surf = getField(win, "kapsule")
    // Compositor-configured size may differ from the KapsuleUI surface size
    // (Hyprland configures 720x852 for a 480x260 request; weston keeps the
    // requested size). Reallocate the surface to the configured size,
    // preserving already-painted pixels, so the blit below stays in bounds.
    let surfW = surfaceWidth(surf)
    let surfH = surfaceHeight(surf)
    if surfW != W || surfH != H {
        let ns = surface(W, H)
        let oldBuf = surfaceBuffer(surf)
        let newBuf = surfaceBuffer(ns)
        let copyW = W
        if surfW < copyW { copyW = surfW }
        let copyH = H
        if surfH < copyH { copyH = surfH }
        let row = 0
        while row < copyH {
            let col = 0
            while col < copyW * 4 {
                bufSetByte(newBuf, row * W * 4 + col, bufGetByte(oldBuf, row * surfW * 4 + col))
                col += 1
            }
            row += 1
        }
        win = setField(win, "kapsule", ns)
        surf = ns
    }
    let stride = W * 4
    let sz = stride * H

    // Free the frame from two presents ago (ring deferral): destroying the
    // immediately previous buffer while it is still the surface's attached
    // buffer is rejected by Hyprland (weston tolerates it). By the time a
    // buffer is two frames old it has been replaced and its release event
    // processed by the pump-before-attach drain above.
    let prevBuf = bufGetQwordAt(ring, 0)
    let prev2Buf = bufGetQwordAt(ring, 24)
    if prev2Buf != 0 {
        wlBufferDestroy(fd, prev2Buf)
        wlPoolDestroy(fd, bufGetQwordAt(ring, 32))
        sockClose(bufGetQwordAt(ring, 40))
        bufSetQwordAt(ring, 24, 0)
    }
    let nextId = bufGetQwordAt(ring, 48)
    if nextId == 0 { nextId = 1000 }
    let pool = nextId
    let buf = nextId + 1
    bufSetQwordAt(ring, 48, nextId + 2)

    let m = memfdCreate(sz)
    if m < 0 { print("choc_linux: memfdCreate failed"); exit("1") }
    let px = mmapShared(m, sz)
    let sb = surfaceBuffer(surf)
    let i = 0
    while i < sz {
        bufSetByte(px, i, bufGetByte(sb, i))
        i = i + 1
    }

    wlCreatePool(fd, getField(win, "shm"), pool, m, sz)
    wlPoolCreateBuffer(fd, pool, buf, 0, W, H, stride, 1)
    wlSurfaceAttach(fd, getField(win, "surf"), buf, 0, 0)
    wlDamage(fd, getField(win, "surf"), 0, 0, W, H)
    wlCommit(fd, getField(win, "surf"))

    bufSetQwordAt(ring, 24, prevBuf)
    bufSetQwordAt(ring, 32, bufGetQwordAt(ring, 8))
    bufSetQwordAt(ring, 40, bufGetQwordAt(ring, 16))
    bufSetQwordAt(ring, 0, buf)
    bufSetQwordAt(ring, 8, pool)
    bufSetQwordAt(ring, 16, m)
    bufSetQwordAt(ring, 56, bufGetQwordAt(ring, 56) + 1)
    emit win
}

func _chocPresentFrame(win) { win = chocPresent(win)  emit win }

// ASCII fallback for wl_keyboard key events (evdev codes -> char, "" if
// unmapped). Shift from the key event's mods bit0 or tracked depressed
// state; caps from the modifiers event's locked mask (bit1). Backspace
// yields the \b sentinel (charCode 8) which Socam text appenders interpret
// as delete-last-char. Return/Enter yields "" (single-line fields).
func _chocShifted(ch) {
    if ch == "1" { emit "!" }
    if ch == "2" { emit "@" }
    if ch == "3" { emit "#" }
    if ch == "4" { emit "$" }
    if ch == "5" { emit "%" }
    if ch == "6" { emit "^" }
    if ch == "7" { emit "&" }
    if ch == "8" { emit "*" }
    if ch == "9" { emit "(" }
    if ch == "0" { emit ")" }
    if ch == "-" { emit "_" }
    if ch == "=" { emit "+" }
    if ch == "[" { emit "{" }
    if ch == "]" { emit "}" }
    if ch == ";" { emit ":" }
    if ch == "'" { emit "\"" }
    if ch == "`" { emit "~" }
    if ch == "\\" { emit "|" }
    if ch == "," { emit "<" }
    if ch == "." { emit ">" }
    if ch == "/" { emit "?" }
    emit ch
}
func _chocKeyChar(code, shift, caps) {
    let rows = "qwertyuiop"
    if code >= 16 && code <= 25 {
        let ch = substring(rows, code - 16, code - 15)
        if shift + caps == 1 { emit toUpper(ch) }
        emit ch
    }
    let rowA = "asdfghjkl"
    if code >= 30 && code <= 38 {
        let ch = substring(rowA, code - 30, code - 29)
        if shift + caps == 1 { emit toUpper(ch) }
        emit ch
    }
    let rowZ = "zxcvbnm"
    if code >= 44 && code <= 50 {
        let ch = substring(rowZ, code - 44, code - 43)
        if shift + caps == 1 { emit toUpper(ch) }
        emit ch
    }
    let digs = "1234567890"
    if code >= 2 && code <= 11 {
        let ch = substring(digs, code - 2, code - 1)
        if shift == 1 { emit _chocShifted(ch) }
        emit ch
    }
    if code == 12 { if shift == 1 { emit "_" } emit "-" }
    if code == 13 { if shift == 1 { emit "+" } emit "=" }
    if code == 26 { if shift == 1 { emit "{" } emit "[" }
    if code == 27 { if shift == 1 { emit "}" } emit "]" }
    if code == 39 { if shift == 1 { emit ":" } emit ";" }
    if code == 40 { if shift == 1 { emit "\"" } emit "'" }
    if code == 41 { if shift == 1 { emit "~" } emit "`" }
    if code == 43 { if shift == 1 { emit "|" } emit "\\" }
    if code == 51 { if shift == 1 { emit "<" } emit "," }
    if code == 52 { if shift == 1 { emit ">" } emit "." }
    if code == 53 { if shift == 1 { emit "?" } emit "/" }
    if code == 57 { emit " " }
    if code == 15 { emit fromCharCode(9) }
    if code == 14 { emit fromCharCode(8) }
    if code == 71 { emit "7" }
    if code == 72 { emit "8" }
    if code == 73 { emit "9" }
    if code == 75 { emit "4" }
    if code == 76 { emit "5" }
    if code == 77 { emit "6" }
    if code == 79 { emit "1" }
    if code == 80 { emit "2" }
    if code == 81 { emit "3" }
    if code == 82 { emit "0" }
    if code == 83 { emit "." }
    emit ""
}

// Key events (kb op==3): wl_keyboard.key args are serial@+8, time@+12,
// key@+16, state@+20 — there is NO modifiers argument in the event (mods
// come from the tracked wl_keyboard.modifiers depressed/locked masks).
// Pointer: motion is op 2 (time@+8, x@+12, y@+16), button is op 3
// (serial@+8, time@+12, button@+16, state@+20). Touch down/motion:
// time@+8, id@+12, x@+16, y@+20; up: time@+8, id@+12. (Verified against
// live Hyprland wire traffic; earlier layouts without the serial/time
// prefix decoded time counters as key/button codes.)
func _chocDispatchEvent(win, eb, off, obj, op, sizeB) {
    let fd = getField(win, "fd")
    let wm = getField(win, "wm")
    if obj == wm && op == 0 && sizeB >= 12 { wlPong(fd, wm, wlU32(eb, off + 8)) }
    else if obj == getField(win, "xdg") && op == 0 && sizeB >= 12 { wlAckConfigure(fd, getField(win, "xdg"), wlU32(eb, off + 8)); win = setField(win, "dirty", 1); win = setField(win, "acked", 1) }
    else if obj == getField(win, "top") && op == 0 && sizeB >= 16 {
        let cw = wlU32(eb, off + 8)
        let chh = wlU32(eb, off + 12)
        if cw > 0 && chh > 0 {
            win = setField(win, "w", cw)
            win = setField(win, "h", chh)
        }
        win = setField(win, "dirty", 1)
    }
    else if obj == getField(win, "top") && op == 1 {
        // xdg_toplevel.close — the user closed the window.
        win = setField(win, "closed", 1)
    }
    else if obj == getField(win, "ti") && op == 3 && sizeB >= 12 {
        // zwp_text_input_v3.commit_string — deliver committed text.
        // The string length must fit inside this event's declared size.
        let slen = wlU32(eb, off + 8)
        if slen <= sizeB - 12 {
            let cb = getField(win, "onText")
            let txt = wlTextInputEventText(eb, off)
            win = setField(win, "lastText", txt)
            if cb != 0 { callPtr(cb, txt) }
        }
    }
    else if obj == getField(win, "kb") && op == 4 && sizeB >= 28 {
        // wl_keyboard.modifiers: serial@+8 depressed@+12 latched@+16 locked@+20 group@+24
        win = setField(win, "mods", wlU32(eb, off + 12))
        win = setField(win, "modsLocked", wlU32(eb, off + 20))
    }
    else if obj == getField(win, "kb") && op == 3 && sizeB >= 24 {
        // wl_keyboard.key: serial@+8, time@+12, key@+16, state@+20 (1=pressed).
        let st = wlU32(eb, off + 20)
        let kc = wlU32(eb, off + 16)
        let tracked = toInt(getField(win, "mods"))
        // Press priority: a release arriving in the same pump batch as its
        // press (fast tap) must not overwrite the pending press — the
        // single-slot lastKey/lastButton fields are consumed once per loop
        // iteration by kappNextEvent.
        let keepPress = 0
        if st != 1 && toInt(getField(win, "lastKeyState")) == 1 && toInt(getField(win, "lastKey")) == kc { keepPress = 1 }
        if keepPress == 0 {
            win = setField(win, "lastKey", kc)
            win = setField(win, "lastKeyState", st)
            win = setField(win, "lastKeyMods", tracked)
        }
        let cb = getField(win, "onKey")
        if st == 1 && cb != 0 {
            callPtr(cb, kc, tracked)
        }
        // ASCII fallback into lastText (consumed like IME commit text).
        if st == 1 {
            let shift = 0
            if tracked - tracked / 2 * 2 == 1 { shift = 1 }
            let locked = toInt(getField(win, "modsLocked"))
            let caps = 0
            if locked / 2 - locked / 4 * 2 == 1 { caps = 1 }
            let ch = _chocKeyChar(kc, shift, caps)
            if ch != "" {
                win = setField(win, "lastText", getField(win, "lastText") + ch)
            }
        }
    }
    else if obj == getField(win, "ptr") && op == 0 && sizeB >= 24 {
        // wl_pointer.enter: serial@+8, surface@+12, x@+16, y@+20.
        let fx = wlU32(eb, off + 16)
        let fy = wlU32(eb, off + 20)
        win = setField(win, "pointerX", fx / 256)
        win = setField(win, "pointerY", fy / 256)
        win = setField(win, "pointerDirty", 1)
    }
    else if obj == getField(win, "ptr") && op == 2 && sizeB >= 20 {
        // wl_pointer.motion: time@+8, x@+12, y@+16 (wl_fixed 24.8).
        let fx = wlU32(eb, off + 12)
        let fy = wlU32(eb, off + 16)
        win = setField(win, "pointerX", fx / 256)
        win = setField(win, "pointerY", fy / 256)
        win = setField(win, "pointerDirty", 1)
        let cb = getField(win, "onPointer")
        if cb != 0 { callPtr(cb, fx / 256, fy / 256) }
    }
    else if obj == getField(win, "ptr") && op == 3 && sizeB >= 24 {
        // wl_pointer.button: serial@+8, time@+12, button@+16, state@+20.
        // Press priority (see wl_keyboard.key above): a release in the same
        // pump batch as its press must not clobber the pending press state.
        let bcode = wlU32(eb, off + 16)
        let bst = wlU32(eb, off + 20)
        let keepPress = 0
        if bst != 1 && toInt(getField(win, "lastButtonState")) == 1 && toInt(getField(win, "lastButton")) == bcode { keepPress = 1 }
        if keepPress == 0 {
            win = setField(win, "lastButton", bcode)
            win = setField(win, "lastButtonState", bst)
        }
        win = setField(win, "pointerDirty", 1)
    }
    else if obj == getField(win, "touch") && op == 0 && sizeB >= 24 {
        // wl_touch.down: time@+8, id@+12, x@+16, y@+20.
        win = setField(win, "lastTouchType", "down")
        win = setField(win, "lastTouchId", wlU32(eb, off + 12))
        win = setField(win, "lastTouchX", wlU32(eb, off + 16) / 256)
        win = setField(win, "lastTouchY", wlU32(eb, off + 20) / 256)
    }
    else if obj == getField(win, "touch") && op == 1 && sizeB >= 16 {
        // wl_touch.up: time@+8, id@+12.
        win = setField(win, "lastTouchType", "up")
        win = setField(win, "lastTouchId", wlU32(eb, off + 12))
    }
    else if obj == getField(win, "touch") && op == 2 && sizeB >= 24 {
        // wl_touch.motion: time@+8, id@+12, x@+16, y@+20.
        win = setField(win, "lastTouchType", "move")
        win = setField(win, "lastTouchId", wlU32(eb, off + 12))
        win = setField(win, "lastTouchX", wlU32(eb, off + 16) / 256)
        win = setField(win, "lastTouchY", wlU32(eb, off + 20) / 256)
    }
    else if obj == getField(win, "touch") && op == 4 {
        win = setField(win, "lastTouchType", "cancel")
    }
    else if obj == 1 && op == 0 && sizeB >= 16 { print("wl error code=" + wlU32(eb, off + 12)) }
    emit win
}

func chocOnKey(win, fnPtr) {
    if win == "" { emit 0 }
    // Store the raw funcptr: toInt() on a function pointer yields 0.
    win = setField(win, "onKey", fnPtr)
    emit win
}
func chocOnPointer(win, fnPtr) {
    if win == "" { emit 0 }
    win = setField(win, "onPointer", fnPtr)
    emit win
}
func chocOnText(win, fnPtr) {
    if win == "" { emit 0 }
    win = setField(win, "onText", fnPtr)
    emit win
}
func chocTextInputEnable(win) {
    let ti = getField(win, "ti")
    if ti != 0 {
        wlTextInputEnable(getField(win, "fd"), ti)
        emit 1
    }
    emit 0
}
func chocTextInputDisable(win) {
    let ti = getField(win, "ti")
    if ti != 0 {
        wlTextInputDisable(getField(win, "fd"), ti)
    }
    emit 0
}
func chocSetScale(win, scale) {
    if win == "" { emit win }
    win = setField(win, "scale", toInt(scale))
    emit win
}

// Partial present: damage_buffer per rect in damageText ("x,y,w,h,..."),
// then attach+commit. damageText == "" → full damage (adapter fallback).
// (AppKit parity shape: same attach/damage/commit contract, minus the
// separate frame callback — v0 commits synchronously.)
func chocPresentDamage(win, damageText) {
    if win == "" { emit win }
    let fd = getField(win, "fd")
    let surf = getField(win, "surf")
    if damageText == "" {
        wlDamageBuffer(fd, surf, 0, 0, getField(win, "w"), getField(win, "h"))
    } else {
        let parts = count(damageText)
        let i = 0
        while i + 3 < parts {
            let x = toInt(split(damageText, i))
            let y = toInt(split(damageText, i + 1))
            let w = toInt(split(damageText, i + 2))
            let h = toInt(split(damageText, i + 3))
            wlDamageBuffer(fd, surf, x, y, w, h)
            i += 4
        }
    }
    wlCommit(fd, surf)
    emit win
}

// Single command: pump one event batch; present the frame if dirty.
// Emits the (possibly updated) win handle — reassign it.
func chocPumpEvents(win) {
    if win == "" { emit 0 }
    let fd = getField(win, "fd")
    let eb = bufNew(8192)
    let en = wlRecvInto(fd, eb, 8192)
    if en > 0 {
        let off = 0
        while off + 8 <= en {
            let obj = wlObject(eb, off)
            let op = wlOpcode(eb, off)
            let s = wlSize(eb, off)
            if s < 8 || off + s > en { off = en }
            else {
                win = _chocDispatchEvent(win, eb, off, obj, op, s)
                off = off + s
            }
        }
    }
    // The fd is nonblocking (set in chocWindow): throttle empty polls so
    // callers looping on chocPumpEvents do not busy-spin.
    if en <= 0 { sleepUs(0, 4000) }
    if getField(win, "dirty") == 1 { win = setField(win, "dirty", 0); win = _chocPresentFrame(win) }
    emit win
}

// Minimal convenience query used by apps: is the window ready?
func chocWindowReady(win) {
    if win == "" { emit 0 }
    emit 1
}
