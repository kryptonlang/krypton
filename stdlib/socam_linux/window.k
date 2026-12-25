// stdlib/socam_linux/window.k — Linux Window management for Socam (pure Krypton).
module socam_linux_window

import "k:wayland"
import "k:kapsuleui/compositor"
import "k:socam_linux/app"

// Create a top-level Wayland surface + xdg toplevel, commit it.
// Returns a window struct or 0 on failure.
func socamLinuxWindowCreate(app, w, h, title) {
    if app == 0 || app == "" { emit 0 }
    let fd = toInt(getField(app, "fd"))
    if fd <= 2 { emit 0 }
    let iw = toInt(w)
    let ih = toInt(h)
    if iw <= 0 || ih <= 0 || iw > 65535 || ih > 65535 { emit 0 }
    let nextId = getField(app, "nextId")
    if nextId == 0 { nextId = 2 }
    let surf = nextId
    let xdgSurf = nextId + 1
    let topId = nextId + 2

    wlCreateSurface(fd, getField(app, "comp"), surf)
    wlGetXdgSurface(fd, getField(app, "wm"), xdgSurf, surf)
    wlGetToplevel(fd, xdgSurf, topId)
    app = setField(app, "nextId", nextId + 3)

    let win = structNew()
    win = setField(win, "fd", fd)
    win = setField(win, "surf", surf)
    win = setField(win, "xdgS", xdgSurf)
    win = setField(win, "top", topId)
    win = setField(win, "w", iw)
    win = setField(win, "h", ih)
    win = setField(win, "app", app)
    win = setField(win, "title", title)
    win = setField(win, "appid", appidOf(title))
    win = setField(win, "closed", 0)
    win = setField(win, "nextId", nextId + 3)
    win = setField(win, "prevBuf", 0)
    win = setField(win, "prevPool", 0)
    win = setField(win, "prevMfd", 0)

    wlSetTitle(fd, topId, title)
    wlSetAppId(fd, topId, appidOf(title))

    wlCommit(fd, surf)
    emit win
}

// Set the window title at runtime.
func socamLinuxWindowSetTitle(win, title) {
    if win == 0 { emit 0 }
    let fd = getField(win, "fd")
    let top = getField(win, "top")
    wlSetTitle(fd, top, title)
    win = setField(win, "title", title)
    emit win
}

// Close the window and tear down its Wayland objects in protocol order:
// xdg_toplevel -> xdg_surface -> wl_surface, then the last committed
// wl_buffer/wl_shm_pool and its memfd. Handles are cleared and the call is
// idempotent: a second close sends no requests. An invalid/closed fd still
// marks the handle closed but cannot send wire requests.
func socamLinuxWindowClose(win) {
    if win == 0 || win == "" { emit 0 }
    if toInt(getField(win, "closed")) == 1 { emit win }
    let fd = toInt(getField(win, "fd"))
    let canSend = fd > 2
    if canSend {
        let top = getField(win, "top")
        if top != 0 && top != "" { wlToplevelDestroy(fd, top) }
        let xdgS = getField(win, "xdgS")
        if xdgS != 0 && xdgS != "" { wlXdgSurfaceDestroy(fd, xdgS) }
        let surf = getField(win, "surf")
        if surf != 0 && surf != "" { wlSurfaceDestroy(fd, surf) }
        let prevBuf = getField(win, "prevBuf")
        if prevBuf != 0 && prevBuf != "" { wlBufferDestroy(fd, prevBuf) }
        let prevPool = getField(win, "prevPool")
        if prevPool != 0 && prevPool != "" { wlPoolDestroy(fd, prevPool) }
    }
    let prevMfd = toInt(getField(win, "prevMfd"))
    if prevMfd > 2 { sockClose(prevMfd) }
    win = setField(win, "top", 0)
    win = setField(win, "xdgS", 0)
    win = setField(win, "surf", 0)
    win = setField(win, "prevBuf", 0)
    win = setField(win, "prevPool", 0)
    win = setField(win, "prevMfd", 0)
    win = setField(win, "closed", 1)
    emit win
}
