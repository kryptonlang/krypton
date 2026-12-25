// Copyright 2026 The Krypton Authors.
// Licensed under the Apache License, Version 2.0 (see LICENSE or
// http://www.apache.org/licenses/LICENSE-2.0).
// wayland.k — native Wayland client over the raw wire protocol, pure Krypton.
// Companion to stdlib/x11.k. No libwayland. Talks the wl wire format directly
// over the $WAYLAND_DISPLAY unix socket (unixConnect, same as X11).
//
// Wire format (little-endian): every message is
//   [0..3] object id (u32)
//   [4..5] opcode    (u16)
//   [6..7] size      (u16, total bytes incl. this 8-byte header)
//   [8..]  arguments
// Arg types: uint/int/new_id/object = 4 bytes; string = u32 length (incl
// trailing NUL) then the bytes, padded up to a 4-byte boundary; fd is passed
// out-of-band via SCM_RIGHTS (sockSendFd), never in the byte stream.
//
// Writes pack bytes one at a time (bufSetWordAt/bufSetDwordAt are no-op stubs
// in the Linux backend — see krypton-linux-native-bugs); reads use the
// implemented bufGet*At LE getters.
//
// CRITICAL: client-chosen object ids (new_id args) MUST be allocated
// SEQUENTIALLY with NO forward gaps, in creation order. display=1, registry=2,
// then 3,4,5,... as you create each object. Skipping ids (e.g. binding to 11
// while 6..10 are unused) makes the compositor reject the request with
// "invalid arguments". Bind/create in the order the ids increase.

// ── little-endian byte packing (writes) ─────────────────────────────────
func _wlPutU32(buf, off, v) {
    bufSetByte(buf, off, v - v / 256 * 256)
    let b1 = v / 256
    bufSetByte(buf, off + 1, b1 - b1 / 256 * 256)
    let b2 = v / 65536
    bufSetByte(buf, off + 2, b2 - b2 / 256 * 256)
    let b3 = v / 16777216
    bufSetByte(buf, off + 3, b3 - b3 / 256 * 256)
}
func _wlPutU16(buf, off, v) {
    bufSetByte(buf, off,     v - v / 256 * 256)
    bufSetByte(buf, off + 1, v / 256 - v / 65536 * 256)
}
// round a byte length up to the next 4-byte boundary
func _wlPad4(n) {
    let p = n
    while p - p / 4 * 4 != 0 { p += 1 }
    emit p
}

// ── registry handshake ──────────────────────────────────────────────
// The Wayland globals list is NOT atomic on the wire: a compositor may
// deliver wl_registry.global events in several TCP packets, and a client
// that reads a single recv() can see only the first global (and then try to
// bind to a name it never received). Every real client waits for
// wl_display.sync to complete before touching globals. This helper does
// exactly that: it sends sync with `syncId` and accumulates EVERYTHING the
// compositor sends until the callback's done event arrives.
// Returns the byte count accumulated in rb, or -1 on connection failure.
func wlSyncRegistry(fd, syncId, rb, maxlen) {
    wlSync(fd, syncId)
    let used = 0
    let gotAll = 0
    while gotAll == 0 {
        let chunk = bufNew(8192)
        let n = wlRecvInto(fd, chunk, 8192)
        if n <= 0 { emit 0 - 1 }
        let i = 0
        while i < n { bufSetByte(rb, used + i, bufGetByte(chunk, i))  i += 1 }
        used += n
        if used > maxlen { emit 0 - 1 }
        let off = 0
        while off + 8 <= used && gotAll == 0 {
            let mobj = wlObject(rb, off)
            let mop = wlOpcode(rb, off)
            let msz = wlSize(rb, off)
            if msz < 8 { off = used }
            else {
                if mobj == syncId && mop == 0 { gotAll = 1 }
                off = off + msz
            }
        }
    }
    emit used
}


func wlSockPath() {
    let disp = environ("WAYLAND_DISPLAY")
    if disp == "" { disp = "wayland-0" }
    if len(disp) > 0 && disp[0] == "/" { emit disp }
    let dir = environ("XDG_RUNTIME_DIR")
    if dir == "" { dir = "/run/user/1000" }
    emit dir + "/" + disp
}
func wlConnect() { emit unixConnect(wlSockPath()) }

// ── object id allocation ───────────────────────────────────────────────
// Client-chosen object ids (new_id args) MUST be allocated SEQUENTIALLY with
// NO forward gaps, in creation order. Module-level `let` state does NOT
// persist across an import boundary in Krypton (see k:server_native's header),
// so a shared counter here would silently return 0 forever (verified
// 2026-11-17). wlNewId() was removed for that reason.
//
// Pattern: keep a counter in YOUR main module (top-level `let` works there)
// and increment it for every id you allocate:
//     let nextId = 2
//     func newId() { let id = nextId; nextId = nextId + 1; emit id }
// socam_linux keeps the counter inside its app struct instead (see
// socam_linux/app.k) — either works. Hardcoding ids also works if you
// guarantee density and order (cortex did exactly this).

// ── requests ───────────────────────────────────────────────────────────────
// wl_display(1).get_registry(opcode 1): new_id registry.
func wlGetRegistry(fd, registryId) {
    let m = bufNew(12)
    _wlPutU32(m, 0, 1)
    _wlPutU16(m, 4, 1)
    _wlPutU16(m, 6, 12)
    _wlPutU32(m, 8, registryId)
    sockSend(fd, m, 12)
    emit 1
}
// wl_display(1).sync(opcode 0): new_id callback — round-trip marker.
func wlSync(fd, cbId) {
    let m = bufNew(12)
    _wlPutU32(m, 0, 1)
    _wlPutU16(m, 4, 0)
    _wlPutU16(m, 6, 12)
    _wlPutU32(m, 8, cbId)
    sockSend(fd, m, 12)
    emit 1
}
// wl_registry(registryId).bind(opcode 0): name, interface(string), version, new_id.

// Find a global in the registry reply by interface name; returns the global's
// id (name) or -1 if absent.
func wlRegistryFind(b, n, iface) {
    let off = 0
    while off + 8 <= n {
        let sz = wlSize(b, off)
        if sz < 8 || off + sz > n { emit -1 }
        if wlObject(b, off) == 2 && wlOpcode(b, off) == 0 && sz >= 16 {
            let slen = wlU32(b, off + 12)
            if slen <= sz - 16 && wlReadStr(b, off + 12) == iface { emit wlU32(b, off + 8) }
        }
        off = off + sz
    }
    emit -1
}

func wlBind(fd, registryId, name, iface, version, newId) {
    let ilen = len(iface) + 1
    let padded = _wlPad4(ilen)
    let size = 8 + 4 + 4 + padded + 4 + 4
    let m = bufNew(size)
    _wlPutU32(m, 0, registryId)
    _wlPutU16(m, 4, 0)
    _wlPutU16(m, 6, size)
    _wlPutU32(m, 8, name)
    _wlPutU32(m, 12, ilen)
    let i = 0
    while i < len(iface) { bufSetByte(m, 16 + i, charCode(iface[i]))  i += 1 }
    let voff = 16 + padded
    _wlPutU32(m, voff, version)
    _wlPutU32(m, voff + 4, newId)
    sockSend(fd, m, size)
    emit 1
}

// ── input (wl_seat: keyboard + pointer) ─────────────────────────────────────
// wl_seat.get_pointer (opcode 0) / get_keyboard (opcode 1): new_id.
func wlGetPointer(fd, seatId, ptrId)  { emit _wlSend1(fd, seatId, 0, ptrId) }
func wlGetKeyboard(fd, seatId, kbId)  { emit _wlSend1(fd, seatId, 1, kbId) }
func wlGetTouch(fd, seatId, touchId) { emit _wlSend1(fd, seatId, 2, touchId) }
// wl_seat.get_data_device (opcode 3): new_id. Drag-and-drop receive side:
// the compositor reports offers/drag-enter/drop on this object, and hands
// out wl_data_offer objects (server-assigned ids) via its data_offer event.
func wlGetDataDevice(fd, seatId, devId) { emit _wlSend1(fd, seatId, 3, devId) }
// wl_data_offer.receive (opcode 0): mime string, data fd (ancillary). The
// source writes the payload for `mime` into the fd (a memfd works: read it
// back through mmapShared, since no lseek builtin exists).
func wlDataOfferReceive(fd, offerId, mime, dataFd) {
    let slen = len(mime) + 1
    let padded = _wlPad4(slen)
    let size = 8 + 4 + padded
    let m = bufNew(size)
    _wlPutU32(m, 0, offerId)  _wlPutU16(m, 4, 0)  _wlPutU16(m, 6, size)
    _wlPutU32(m, 8, slen)
    let i = 0
    while i < len(mime) { bufSetByte(m, 12 + i, charCode(mime[i]))  i += 1 }
    sockSendFd(fd, m, size, dataFd)
    emit 1
}
// wl_data_offer.finish (opcode 1): payload fully read.
func wlDataOfferFinish(fd, offerId) { emit _wlSend0(fd, offerId, 1) }
// Receive one message plus any SCM_RIGHTS fds (up to 4). fdsBuf qwords:
// [0]=count, [1..]=fds. Returns bytes read. This is the fd-receiving
// counterpart to sockSendFd, needed by compositors (shm pools, keymaps,
// data-transfer) — plain sockRecv discards ancillary fds.
func wlSockRecvFd(fd, buf, maxlen, fdsBuf) { emit sockRecvFd(fd, buf, maxlen, fdsBuf) }
// Event arg offsets (absolute byte off of the message header):
//   wl_data_device.data_offer (op0): new_id offer object at +8
//   wl_data_device.enter      (op1): serial +8, surface +12, x/y fixed
//   wl_data_device.leave      (op2) / drop (op4): no args
//   wl_data_offer.offer       (op0): mime string at +8
// NOTE: wl_keyboard.keymap (event op 0) carries an xkb-keymap fd via SCM_RIGHTS.
// cortex doesn't need it: Wayland `key` events deliver raw evdev codes, and
// X11 keycodes (what cortex's keymap uses) are just evdev+8 -> see wlKeyToKc.
// Reading events with plain sockRecv discards the dangling fd (MSG_CTRUNC) and
// still delivers the message bytes, so no sockRecvFd is required for input.
//
// Event arg offsets (absolute byte off of the message header):
//   wl_keyboard.enter (op1): serial,surface,keys[]        focus gained
//   wl_keyboard.leave (op2): serial,surface
//   wl_keyboard.key   (op3): serial,time,key(+16),state(+20)  state 1=press 0=release
//   wl_keyboard.modifiers(op4): serial,depressed(+12),latched,locked,group
//      depressed bit0=Shift bit2=Ctrl bit3=Alt (same layout cortex decodes)
//   wl_pointer.enter  (op0): serial,surface,x(fixed +16),y(fixed +20)
//   wl_pointer.motion (op2): time,x(fixed +12),y(fixed +16)
//   wl_pointer.button (op3): serial,time,button(+16),state(+20)
//      button: 0x110=left 0x111=right 0x112=middle ; state 1=press
// X11-vestige (future-edit item): wlKeyToKc maps evdev keycodes to the X11
// keycode grid (+8) so brain/cortex/stem_wl can index their hardcoded US-layout
// tables. This is NOT an X11 dependency; it is a legacy constant grid. The
// real fix is xkbcommon keysyms from the wl_keyboard.keymap event — migrate
// all three apps together when it lands.
func wlKeyToKc(wlKey) { emit wlKey + 8 }          // evdev -> X11 keycode
// 24.8 signed fixed-point -> int pixel coordinate. Read byte-wise and sign-extend
// the 24-bit integer part: bufGetDwordAt would zero-extend a NEGATIVE coordinate
// (cursor at/past the window's top/left edge) into the pointer range, which the
// runtime then misreads as a string pointer and crashes. Bytes stay small + safe.
func wlFixed(b, off)  {
    let v = bufGetByte(b, off + 1) + bufGetByte(b, off + 2) * 256 + bufGetByte(b, off + 3) * 65536
    if bufGetByte(b, off + 3) >= 128 { emit v - 16777216 }
    emit v
}
func wlBtnToX(button) {                            // evdev button -> X11 button (1=L,2=M,3=R)
    if button == 272 { emit 1 }                    // 0x110 BTN_LEFT
    if button == 273 { emit 3 }                    // 0x111 BTN_RIGHT
    if button == 274 { emit 2 }                    // 0x112 BTN_MIDDLE
    emit 0
}

// ── reading ────────────────────────────────────────────────────────────────
// Read up to maxlen bytes into b; returns nbytes (or <=0).
func wlRecvInto(fd, b, maxlen) { emit sockRecv(fd, b, maxlen) }

// message header getters (LE) at byte offset off
func wlObject(b, off) { emit bufGetDwordAt(b, off) }
func wlOpcode(b, off) { emit bufGetWordAt(b, off + 4) }
func wlSize(b, off)   { emit bufGetWordAt(b, off + 6) }
func wlU32(b, off)    { emit bufGetDwordAt(b, off) }   // raw u32 at absolute off

// read a wl string at absolute byte offset `off` (u32 len + bytes). Returns the
// string (without trailing NUL). Advance past it with wlStrEnd.
let WL_MAX_STR = 65536
func wlReadStr(b, off) {
    let n = bufGetDwordAt(b, off)
    if n == 0 { emit "" }
    // Wire strings are length-prefixed; reject absurd lengths so a malformed
    // or truncated event cannot loop for billions of iterations.
    if n > WL_MAX_STR { emit "" }
    let s = ""
    let i = 0
    while i < n - 1 { s = s + fromCharCode(bufGetByte(b, off + 4 + i))  i += 1 }
    emit s
}
func wlStrEnd(b, off) {            // absolute offset just past a string field
    let n = bufGetDwordAt(b, off)
    if n > WL_MAX_STR { n = WL_MAX_STR }
    emit off + 4 + _wlPad4(n)
}

// ── generic message emit helpers ───────────────────────────────────────────
// send a header-only request (no args)
func _wlSend0(fd, obj, op) {
    let m = bufNew(8)
    _wlPutU32(m, 0, obj)  _wlPutU16(m, 4, op)  _wlPutU16(m, 6, 8)
    sockSend(fd, m, 8)
    emit 1
}
// send a request with one u32 arg
func _wlSend1(fd, obj, op, a0) {
    let m = bufNew(12)
    _wlPutU32(m, 0, obj)  _wlPutU16(m, 4, op)  _wlPutU16(m, 6, 12)
    _wlPutU32(m, 8, a0)
    sockSend(fd, m, 12)
    emit 1
}
// send a request with two u32 args
func _wlSend2(fd, obj, op, a0, a1) {
    let m = bufNew(16)
    _wlPutU32(m, 0, obj)  _wlPutU16(m, 4, op)  _wlPutU16(m, 6, 16)
    _wlPutU32(m, 8, a0)  _wlPutU32(m, 12, a1)
    sockSend(fd, m, 16)
    emit 1
}

// ── object construction ─────────────────────────────────────────────────────
// wl_compositor.create_surface (opcode 0): new_id surface
func wlCreateSurface(fd, compId, surfId) { emit _wlSend1(fd, compId, 0, surfId) }
// xdg_wm_base.get_xdg_surface (opcode 2): new_id xdgsurf, object surface
func wlGetXdgSurface(fd, wmId, xdgSurfId, surfId) { emit _wlSend2(fd, wmId, 2, xdgSurfId, surfId) }
// xdg_surface.get_toplevel (opcode 1): new_id toplevel
func wlGetToplevel(fd, xdgSurfId, topId) { emit _wlSend1(fd, xdgSurfId, 1, topId) }
// xdg_toplevel.set_title (opcode 2): string
func wlSetTitle(fd, topId, title) {
    let slen = len(title) + 1
    let padded = _wlPad4(slen)
    let size = 8 + 4 + padded
    let m = bufNew(size)
    _wlPutU32(m, 0, topId)  _wlPutU16(m, 4, 2)  _wlPutU16(m, 6, size)
    _wlPutU32(m, 8, slen)
    let i = 0
    while i < len(title) { bufSetByte(m, 12 + i, charCode(title[i]))  i += 1 }
    sockSend(fd, m, size)
    emit 1
}
// xdg_toplevel.set_app_id (opcode 3): string
func wlSetAppId(fd, topId, appid) {
    let slen = len(appid) + 1
    let padded = _wlPad4(slen)
    let size = 8 + 4 + padded
    let m = bufNew(size)
    _wlPutU32(m, 0, topId)  _wlPutU16(m, 4, 3)  _wlPutU16(m, 6, size)
    _wlPutU32(m, 8, slen)
    let i = 0
    while i < len(appid) { bufSetByte(m, 12 + i, charCode(appid[i]))  i += 1 }
    sockSend(fd, m, size)
    emit 1
}

// ── surface lifecycle ───────────────────────────────────────────────────────
func wlCommit(fd, surfId)          { emit _wlSend0(fd, surfId, 6) }            // wl_surface.commit
func wlAckConfigure(fd, xdgSurfId, serial) { emit _wlSend1(fd, xdgSurfId, 4, serial) } // xdg_surface.ack_configure
func wlPong(fd, wmId, serial)      { emit _wlSend1(fd, wmId, 3, serial) }      // xdg_wm_base.pong
// Object destruction (opcode 0 on each interface). Destroy children before
// their parents: xdg_toplevel, then xdg_surface, then wl_surface. Buffers and
// their shm pools are destroyed with wlBufferDestroy/wlPoolDestroy below.
func wlToplevelDestroy(fd, topId)      { emit _wlSend0(fd, topId, 0) }       // xdg_toplevel.destroy
func wlXdgSurfaceDestroy(fd, xdgSurfId) { emit _wlSend0(fd, xdgSurfId, 0) }  // xdg_surface.destroy
func wlSurfaceDestroy(fd, surfId)      { emit _wlSend0(fd, surfId, 0) }      // wl_surface.destroy

// wl_surface.attach (opcode 1): object buffer, int x, int y  (3 args)
func wlSurfaceAttach(fd, surfId, bufId, x, y) {
    let m = bufNew(20)
    _wlPutU32(m, 0, surfId)  _wlPutU16(m, 4, 1)  _wlPutU16(m, 6, 20)
    _wlPutU32(m, 8, bufId)  _wlPutU32(m, 12, x)  _wlPutU32(m, 16, y)
    sockSend(fd, m, 20)
    emit 1
}
// wl_surface.damage (opcode 2): int x, y, w, h (surface coords).
func wlDamage(fd, surfId, x, y, w, h) {
    let m = bufNew(24)
    _wlPutU32(m, 0, surfId)  _wlPutU16(m, 4, 2)  _wlPutU16(m, 6, 24)
    _wlPutU32(m, 8, x)  _wlPutU32(m, 12, y)  _wlPutU32(m, 16, w)  _wlPutU32(m, 20, h)
    sockSend(fd, m, 24)
    emit 1
}
// wl_surface.damage_buffer (opcode 9, surface v4+): damage in BUFFER
// coordinates — this is what Socam sends per coalesced snapshot rect x scale.
func wlDamageBuffer(fd, surfId, x, y, w, h) {
    let m = bufNew(24)
    _wlPutU32(m, 0, surfId)  _wlPutU16(m, 4, 9)  _wlPutU16(m, 6, 24)
    _wlPutU32(m, 8, toInt(x))  _wlPutU32(m, 12, toInt(y))
    _wlPutU32(m, 16, toInt(w))  _wlPutU32(m, 20, toInt(h))
    sockSend(fd, m, 24)
    emit 1
}
// wl_surface.frame (opcode 3): new_id wl_callback — done fires at next
// vsync (or next display round-trip).
func wlSurfaceFrame(fd, surfId, cbId) {
    let m = bufNew(12)
    _wlPutU32(m, 0, surfId)  _wlPutU16(m, 4, 3)  _wlPutU16(m, 6, 12)
    _wlPutU32(m, 8, toInt(cbId))
    sockSend(fd, m, 12)
    emit 1
}
// wl_surface.set_buffer_scale (opcode 8, surface v6+): integer scale.
func wlSetBufferScale(fd, surfId, scale) {
    let m = bufNew(12)
    _wlPutU32(m, 0, surfId)  _wlPutU16(m, 4, 8)  _wlPutU16(m, 6, 12)
    _wlPutU32(m, 8, toInt(scale))
    sockSend(fd, m, 12)
    emit 1
}

// ── client-side framebuffer drawing ────────────────────────────────────────
// Wayland has no server-side draw: everything is rendered into the shm pixel
// buffer (the mmapShared addr, used directly as a buf). Pixels are XRGB8888,
// little-endian, i.e. 4 bytes per pixel in order B,G,R,X. `color` args are
// packed 0xRRGGBB ints. fbW/fbH are the buffer's width/height in pixels.

// fill the whole buffer with one color
func fbClear(px, fbW, fbH, color) { fbFillRect(px, fbW, 0, 0, fbW, fbH, color) }

// fill rect (x,y,w,h) with color. No clipping — caller keeps it in bounds.
func fbFillRect(px, fbW, x, y, w, h, color) {
    let b = color - color / 256 * 256
    let g = color / 256 - color / 65536 * 256
    let r = color / 65536 - color / 16777216 * 256
    let row = 0
    while row < h {
        let base = ((y + row) * fbW + x) * 4
        let col = 0
        while col < w {
            let o = base + col * 4
            bufSetByte(px, o, b)
            bufSetByte(px, o + 1, g)
            bufSetByte(px, o + 2, r)
            bufSetByte(px, o + 3, 0)
            col += 1
        }
        row += 1
    }
}

// Alpha-blend a solid rect over the destination (0..255 alpha).
func fbGlassBlend(px, fbW, x, y, w, h, color, alpha) {
    let b = color - color / 256 * 256
    let g = color / 256 - color / 65536 * 256
    let r = color / 65536 - color / 16777216 * 256
    let a = alpha
    if a < 0 { a = 0 }
    if a > 255 { a = 255 }
    let ia = 255 - a
    let row = 0
    while row < h {
        let base = ((y + row) * fbW + x) * 4
        let col = 0
        while col < w {
            let o = base + col * 4
            let db = bufGetByte(px, o)
            let dg = bufGetByte(px, o + 1)
            let dr = bufGetByte(px, o + 2)
            bufSetByte(px, o, (b * a + db * ia) / 255)
            bufSetByte(px, o + 1, (g * a + dg * ia) / 255)
            bufSetByte(px, o + 2, (r * a + dr * ia) / 255)
            col += 1
        }
        row += 1
    }
}

// Alpha-blend a rounded rect. r is the corner radius in pixels.
func fbBlendRoundRect(px, fbW, fbH, x, y, w, h, r, color, alpha) {
    let b = color - color / 256 * 256
    let g = color / 256 - color / 65536 * 256
    let rr = color / 65536 - color / 16777216 * 256
    let a = alpha
    if a < 0 { a = 0 }
    if a > 255 { a = 255 }
    let ia = 255 - a
    let rad = r
    if rad > w / 2 { rad = w / 2 }
    if rad > h / 2 { rad = h / 2 }
    let row = 0
    while row < h {
        let py = y + row
        if py >= 0 && py < fbH {
            let col = 0
            while col < w {
                let pxx = x + col
                let inside = 1
                if rad > 0 {
                    let dx = 0
                    let dy = 0
                    if col < rad && row < rad { dx = rad - col  dy = rad - row }
                    else if col >= w - rad && row < rad { dx = col - (w - rad - 1)  dy = rad - row }
                    else if col < rad && row >= h - rad { dx = rad - col  dy = row - (h - rad - 1) }
                    else if col >= w - rad && row >= h - rad { dx = col - (w - rad - 1)  dy = row - (h - rad - 1) }
                    if dx * dx + dy * dy > rad * rad { inside = 0 }
                }
                if inside == 1 && pxx >= 0 && pxx < fbW {
                    let o = (py * fbW + pxx) * 4
                    bufSetByte(px, o, (b * a + bufGetByte(px, o) * ia) / 255)
                    bufSetByte(px, o + 1, (g * a + bufGetByte(px, o + 1) * ia) / 255)
                    bufSetByte(px, o + 2, (rr * a + bufGetByte(px, o + 2) * ia) / 255)
                }
                col += 1
            }
        }
        row += 1
    }
}

func _fbLerp(c1, c2, t) {
    let a = c1 / 65536
    let b = c2 / 65536
    let g1 = (c1 / 256) % 256
    let g2 = (c2 / 256) % 256
    let b1 = c1 % 256
    let b2 = c2 % 256
    let r = a + (b - a) * t / 255
    let g = g1 + (g2 - g1) * t / 255
    let bl = b1 + (b2 - b1) * t / 255
    emit r * 65536 + g * 256 + bl
}

// Linear gradient. horizontal=0 top→bottom, horizontal=1 left→right.
func fbGradientRect(px, fbW, x, y, w, h, c1, c2, horizontal) {
    let row = 0
    while row < h {
        let t = 0
        if horizontal == 1 { t = row * 255 / w } else { t = row * 255 / h }
        let col = 0
        while col < w {
            let tt = t
            if horizontal == 1 { tt = col * 255 / w }
            let c = _fbLerp(c1, c2, tt)
            let o = ((y + row) * fbW + x + col) * 4
            bufSetByte(px, o, c % 256)
            bufSetByte(px, o + 1, (c / 256) % 256)
            bufSetByte(px, o + 2, (c / 65536) % 256)
            col += 1
        }
        row += 1
    }
}

// Soft rectangular shadow: layered translucent rings outside the rect.
func fbShadowRect(px, fbW, fbH, x, y, w, h, color, alpha) {
    let spread = 4
    let b = color - color / 256 * 256
    let g = color / 256 - color / 65536 * 256
    let r = color / 65536 - color / 16777216 * 256
    let i = spread
    while i > 0 {
        let a = alpha * (spread - i + 1) / spread / 4
        let ia = 255 - a
        let row = 0
        while row < h + i * 2 {
            let py = y - i + row
            if py >= 0 && py < fbH {
                let base = (py * fbW + x - i) * 4
                let col = 0
                while col < w + i * 2 {
                    let pxx = x - i + col
                    if pxx >= 0 && pxx < fbW {
                        let o = base + col * 4
                        bufSetByte(px, o, (b * a + bufGetByte(px, o) * ia) / 255)
                        bufSetByte(px, o + 1, (g * a + bufGetByte(px, o + 1) * ia) / 255)
                        bufSetByte(px, o + 2, (r * a + bufGetByte(px, o + 2) * ia) / 255)
                    }
                    col += 1
                }
            }
            row += 1
        }
        i = i - 1
    }
}

// blit a BGRA source image (4 bytes/px, same layout as cortex's icon rasters)
// to (dx,dy), clipped to the fb. Source alpha is ignored (opaque copy) — pre-
// composite against the destination bg first if you need transparency.
func fbBlitBGRA(px, fbW, fbH, dx, dy, src, sw, sh) {
    let sy = 0
    while sy < sh {
        let py = dy + sy
        if py >= 0 && py < fbH {
            let sx = 0
            while sx < sw {
                let pxx = dx + sx
                if pxx >= 0 && pxx < fbW {
                    let so = (sy * sw + sx) * 4
                    let dofs = (py * fbW + pxx) * 4
                    bufSetByte(px, dofs,     bufGetByte(src, so))
                    bufSetByte(px, dofs + 1, bufGetByte(src, so + 1))
                    bufSetByte(px, dofs + 2, bufGetByte(src, so + 2))
                    bufSetByte(px, dofs + 3, 0)
                }
                sx += 1
            }
        }
        sy += 1
    }
}

// filled circle centered at (cx,cy) radius r — replaces X11 FillArc(...,0,23040).
func fbFillCircle(px, fbW, fbH, cx, cy, r, color) {
    let dy = 0 - r
    while dy <= r {
        let py = cy + dy
        if py >= 0 && py < fbH {
            // half-width at this row: floor(sqrt(r*r - dy*dy))
            let rem = r * r - dy * dy
            let hw = 0
            while (hw + 1) * (hw + 1) <= rem { hw += 1 }
            fbFillRect(px, fbW, cx - hw, py, hw + hw + 1, 1, color)
        }
        dy += 1
    }
}
// filled rounded rectangle (corner radius rr) — for pills/selection.
func fbRoundRect(px, fbW, fbH, x, y, w, h, rr, color) {
    fbFillRect(px, fbW, x + rr, y, w - rr - rr, h, color)
    fbFillRect(px, fbW, x, y + rr, w, h - rr - rr, color)
    fbFillCircle(px, fbW, fbH, x + rr, y + rr, rr, color)
    fbFillCircle(px, fbW, fbH, x + w - rr - 1, y + rr, rr, color)
    fbFillCircle(px, fbW, fbH, x + rr, y + h - rr - 1, rr, color)
    fbFillCircle(px, fbW, fbH, x + w - rr - 1, y + h - rr - 1, rr, color)
}
// alpha-composite a BGRA source (B,G,R,A per px) onto the fb at (dx,dy),
// blending each pixel by its A against the existing destination. Use for
// transparent icons (convert ... BGRA:-). Clipped to the fb.
func fbBlitAlpha(px, fbW, fbH, dx, dy, src, sw, sh) {
    let sy = 0
    while sy < sh {
        let py = dy + sy
        if py >= 0 && py < fbH {
            let sx = 0
            while sx < sw {
                let pxx = dx + sx
                if pxx >= 0 && pxx < fbW {
                    let so = (sy * sw + sx) * 4
                    let a = bufGetByte(src, so + 3)
                    if a > 0 {
                        let dofs = (py * fbW + pxx) * 4
                        if a == 255 {
                            bufSetByte(px, dofs, bufGetByte(src, so))
                            bufSetByte(px, dofs + 1, bufGetByte(src, so + 1))
                            bufSetByte(px, dofs + 2, bufGetByte(src, so + 2))
                        } else {
                            let ia = 255 - a
                            bufSetByte(px, dofs,     (bufGetByte(src, so) * a + bufGetByte(px, dofs) * ia) / 255)
                            bufSetByte(px, dofs + 1, (bufGetByte(src, so + 1) * a + bufGetByte(px, dofs + 1) * ia) / 255)
                            bufSetByte(px, dofs + 2, (bufGetByte(src, so + 2) * a + bufGetByte(px, dofs + 2) * ia) / 255)
                        }
                    }
                }
                sx += 1
            }
        }
        sy += 1
    }
}
// read a pixel's packed 0xRRGGBB (for tests / verification)
func fbGetPixel(px, fbW, x, y) {
    let o = (y * fbW + x) * 4
    emit bufGetByte(px, o + 2) * 65536 + bufGetByte(px, o + 1) * 256 + bufGetByte(px, o)
}

// ── embedded 8x16 bitmap font (printable ASCII 32..126) ─────────────────────
// Wayland has no text. This is a JetBrainsMono-derived atlas baked to bits:
// 95 glyphs, 16 bytes each (one byte per row, bit 7 = leftmost column).
// Load once with wlFontLoad() -> a 1520-byte buf; pass it to fbDrawText.
func wlFontHex() {
    emit "000000000000000000000000000000000000000000181818181818000018000000000000002424242400000000000000000000000012247e2424fe484848000000000000003c7e4070381c06467c180000000000006292946810162b49ce000000000000003864602071caccce73000000000000001818181000000000000000000000000c1810303030303010180c000000000030180808080808080818300000000000000018187e183824000000000000000000000018187e181810000000000000000000000000000000181810100000000000000000003c000000000000000000000000000000000000181800000000000604040c08181010302060400000000000003c6642425a4242663c0000000000000018680808080808087e000000000000003c664606040810207e000000000000007c0c08180c0646643c000000000000000818102064447c0404000000000000007c40407c040646643c000000000000000810303c664242663c000000000000007e4246040c08181010000000000000003c6646643c6642663c000000000000003c664242663c0818100000000000000000001818000000181800000000000000000018180000001818101000000000000000061860701c0600000000000000000000007e00007e00000000000000000000006018060e38600000000000000000380c04041810001030000000000000003c62424e5252524e40603c00000000001818382c24247e4642000000000000007c4646447c4642467c000000000000003c664040404040663c000000000000007c444646464646447c000000000000007e6060607c6060607e000000000000007e4040407e60404040000000000000003c6640404e4646663c00000000000000464646467e66464646000000000000007e181818181818187e000000000000000606060606064444380000000000000042444c4878484c46420000000000000020202020202020203e0000000000000066667a5a5a424242420000000000000066667656564e4e4e46000000000000003c644646464646643c000000000000007c4642467c40404040000000000000003c664642424246663c0c0600000000007c4642467c48444446000000000000003c6440601c0642663c000000000000007e18181818181818180000000000000046464646464646643c0000000000000042466624242c381818000000000000009bda5a5a5a6a6666660000000000000046642c1818182c6442000000000000004266243c1818181818000000000000007e040c08181020607e00000000001c101010101010101010101c0000000000000000000000000000000000000000380808080808080808080838000000000000181824244600000000000000000000000000000000000000007e0000000000301800000000000000000000000000000000003c66063e46463e0000000000000040407c66464646667c0000000000000000003c66404040663c0000000000000006063e66464646663e0000000000000000003c64467e40643c000000000000001e10107e10101010100000000000000000003e664646663e06063c000000000040407c6646464646460000000000000018007808080808087e000000000000000c007c0c0c0c0c0c0c08780000000000606066646c786c646600000000000000f0101010101010101e0000000000000000007e5a52525252520000000000000000007c6646464646460000000000000000003c64464646643c0000000000000000007c66464646667c4040000000000000003e66464646663e0606000000000000007c6662606060600000000000000000003c64603c06663c0000000000000010107e10101010101e0000000000000000004646464646643c000000000000000000426624243c1818000000000000000000da5a5a5a6e6464000000000000000000662438183824460000000000000000004266242c1818181030000000000000007e04081830607e00000000000e080808081870080808080e00000000181818181818181818181818000000007010101010101e1010101070000000000000000000725a4c0000000000"
}
func _wlHexNib(cc) {
    if cc >= 48 && cc <= 57 { emit cc - 48 }
    emit cc - 87                                  // 'a'(97) -> 10
}
func wlFontLoad() {
    let hex = wlFontHex()
    let n = 95 * 16
    let b = bufNew(n)
    let i = 0
    while i < n {
        bufSetByte(b, i, _wlHexNib(charCode(hex[i * 2])) * 16 + _wlHexNib(charCode(hex[i * 2 + 1])))
        i += 1
    }
    emit b
}

// draw one glyph (ASCII code) at (x,y) in color. 8 wide, 16 tall.
func fbDrawChar(px, fbW, fbH, font, x, y, code, color) {
    if code < 32 { emit 0 }
    if code > 126 { emit 0 }
    let off = (code - 32) * 16
    let b = color - color / 256 * 256
    let g = color / 256 - color / 65536 * 256
    let r = color / 65536 - color / 16777216 * 256
    let row = 0
    while row < 16 {
        let bits = bufGetByte(font, off + row)
        let py = y + row
        if py >= 0 && py < fbH {
            let mask = 128
            let col = 0
            while col < 8 {
                let bit = bits / mask
                if bit - bit / 2 * 2 == 1 {
                    let pxx = x + col
                    if pxx >= 0 && pxx < fbW {
                        let o = (py * fbW + pxx) * 4
                        bufSetByte(px, o, b)  bufSetByte(px, o + 1, g)
                        bufSetByte(px, o + 2, r)  bufSetByte(px, o + 3, 0)
                    }
                }
                mask = mask / 2
                col += 1
            }
        }
        row += 1
    }
    emit 1
}
// draw a string at (x,y); fixed 8px advance per char. Returns end x.
func fbDrawText(px, fbW, fbH, font, x, y, s, color) {
    let i = 0
    let cx = x
    while i < len(s) {
        fbDrawChar(px, fbW, fbH, font, cx, y, charCode(s[i]), color)
        cx = cx + 8
        i += 1
    }
    emit cx
}
func fbTextWidth(s) { emit len(s) * 8 }

// ── zwp_text_input_manager_v3 (unstable text-input-v3) ──────────────────────
// Wayland has no "type a character" event: compositors route typed text
// (including IME composition and emoji) through this protocol. Clients using
// text-input-v3 receive commit_string (UTF-8) for every printable key, while
// wl_keyboard still delivers raw key events for modifiers/control combos.
// Bind the manager if the compositor exposes it (Hyprland does); without it,
// fall back to a plain ASCII keymap (degraded but functional).
//
// zwp_text_input_v3 request opcodes (there is NO destroy request on the
// text-input object in v3; the manager's destroy is opcode 1 there):
//   0 enable  1 disable  2 set_surrounding_text  3 set_content_type
//   4 set_cursor_rectangle  5 commit  (6 set_text_cursor_rectangle since v2)
// Manager requests: 0 get_text_input_v3  1 destroy.
// (Previously these were all off by one from a phantom destroy at 0,
// which made Hyprland destroy the manager and then error invalid_object
// on the text-input object; weston headless never hit it — no seat.)
// Event opcodes:
//   0 enter  1 leave  2 preedit_string  3 commit_string  4 delete_surrounding_text
//   5 done   (6 action, 7 language, 8 preedit_hint — v2, unused)
func wlGetTextInput(fd, managerId, textInputId, seatId) {
    let m = bufNew(16)
    _wlPutU32(m, 0, managerId)  _wlPutU16(m, 4, 0)  _wlPutU16(m, 6, 16)
    _wlPutU32(m, 8, textInputId)  _wlPutU32(m, 12, seatId)
    sockSend(fd, m, 16)
    emit 1
}
func wlTextInputEnable(fd, tiId)  { emit _wlSend0(fd, tiId, 0) }
func wlTextInputDisable(fd, tiId) { emit _wlSend0(fd, tiId, 1) }
// set_surrounding_text (opcode 2): string text, int32 cursor, int32 anchor.
// `text` is raw UTF-8 bytes; len() is the byte count. `cursor`/`anchor` are
// byte offsets into `text`.
func wlTextInputSetSurrounding(fd, tiId, text, cursor, anchor) {
    let slen = len(text) + 1
    let padded = _wlPad4(slen)
    let size = 8 + 4 + padded + 8
    let m = bufNew(size)
    _wlPutU32(m, 0, tiId)  _wlPutU16(m, 4, 2)  _wlPutU16(m, 6, size)
    _wlPutU32(m, 8, slen)
    let i = 0
    while i < len(text) { bufSetByte(m, 12 + i, charCode(text[i]))  i += 1 }
    let o = 12 + padded
    _wlPutU32(m, o, cursor)
    _wlPutU32(m, o + 4, anchor)
    sockSend(fd, m, size)
    emit 1
}
// set_content_type (opcode 3): uint hint, uint purpose. 0/0 = plain normal text.
func wlTextInputSetContentType(fd, tiId, hint, purpose) { emit _wlSend2(fd, tiId, 3, hint, purpose) }
// set_cursor_rectangle (opcode 4): int32 x, int32 y, int32 width, int32 height —
// surface-local coordinates; compositors position the preedit box from this.
func wlTextInputSetCursorRectangle(fd, tiId, x, y, w, h) {
    let m = bufNew(24)
    _wlPutU32(m, 0, tiId)  _wlPutU16(m, 4, 4)  _wlPutU16(m, 6, 24)
    _wlPutU32(m, 8, x)  _wlPutU32(m, 12, y)  _wlPutU32(m, 16, w)  _wlPutU32(m, 20, h)
    sockSend(fd, m, 24)
    emit 1
}
// commit (opcode 5): apply the staged double-buffered state.
func wlTextInputCommit(fd, tiId) { emit _wlSend0(fd, tiId, 5) }
// Parse the string argument of a preedit_string/commit_string event at `off`
// (absolute offset of the message header).
func wlTextInputEventText(b, off) { emit wlReadStr(b, off + 8) }
// preedit_string adds two int32s after the variable-length string:
//   cursor_begin at off + 8 + padded(strlen), cursor_end at +4 after that.
func wlPreeditCursorBegin(b, off) { emit bufGetDwordAt(b, wlStrEnd(b, off + 8)) }
func wlPreeditCursorEnd(b, off)   { emit bufGetDwordAt(b, wlStrEnd(b, off + 8) + 4) }

// ── shared-memory buffers ───────────────────────────────────────────────────
// wl_shm.create_pool (opcode 0): new_id pool, fd(ancillary), int size.
// The fd rides out-of-band via SCM_RIGHTS (sockSendFd) — only pool+size are
// in the byte stream (16 bytes total).
func wlCreatePool(fd, shmId, poolId, memfd, size) {
    let m = bufNew(16)
    _wlPutU32(m, 0, shmId)  _wlPutU16(m, 4, 0)  _wlPutU16(m, 6, 16)
    _wlPutU32(m, 8, poolId)  _wlPutU32(m, 12, size)
    sockSendFd(fd, m, 16, memfd)
    emit 1
}
// wl_buffer.destroy (opcode 0) / wl_shm_pool.destroy (opcode 1). Destroy the
// previous frame's buffer+pool before creating the next (ids are not reused;
// keep allocating fresh increasing ids). Close the memfd separately.
func wlBufferDestroy(fd, bufId) { emit _wlSend0(fd, bufId, 0) }
func wlPoolDestroy(fd, poolId)  { emit _wlSend0(fd, poolId, 1) }
// wl_shm_pool.create_buffer (opcode 0): new_id buf, int offset,w,h,stride,format
func wlPoolCreateBuffer(fd, poolId, bufId, offset, w, h, stride, fmt) {
    let m = bufNew(32)
    _wlPutU32(m, 0, poolId)  _wlPutU16(m, 4, 0)  _wlPutU16(m, 6, 32)
    _wlPutU32(m, 8, bufId)  _wlPutU32(m, 12, offset)  _wlPutU32(m, 16, w)
    _wlPutU32(m, 20, h)  _wlPutU32(m, 24, stride)  _wlPutU32(m, 28, fmt)
    sockSend(fd, m, 32)
    emit 1
}
