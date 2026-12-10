// test_choc_dispatch.k — unit test for _chocDispatchEvent wire parsing
// (k:choc_linux). Crafts wl_keyboard/wl_pointer/wl_touch wire messages in a
// buffer and verifies decoded fields. Regression coverage for the
// opcode/offset fixes: wl_keyboard.key is (serial, time, key, state) and
// wl_pointer.button is (serial, time, button, state) — code@+16, state@+20;
// wl_pointer.motion is op2 (time, x, y); wl_touch id@+12. No compositor
// needed. Run: build with any Linux frontend, execute, expect
// "dispatch-test-ok" and rc=0.
import "k:choc_linux"

func fakeWin() {
    let w = structNew()
    w = setField(w, "fd", 0)
    w = setField(w, "wm", 47)
    w = setField(w, "xdg", 45)
    w = setField(w, "top", 46)
    w = setField(w, "kb", 42)
    w = setField(w, "ptr", 43)
    w = setField(w, "touch", 44)
    w = setField(w, "ti", 0)
    w = setField(w, "mods", 0)
    w = setField(w, "modsLocked", 0)
    w = setField(w, "lastText", "")
    w = setField(w, "lastKey", 0)
    w = setField(w, "lastKeyState", 0)
    w = setField(w, "lastKeyMods", 0)
    w = setField(w, "lastButton", 0)
    w = setField(w, "lastButtonState", 0)
    w = setField(w, "pointerX", 0)
    w = setField(w, "pointerY", 0)
    w = setField(w, "pointerDirty", 0)
    w = setField(w, "lastTouchType", "")
    w = setField(w, "lastTouchId", 0)
    w = setField(w, "lastTouchX", 0)
    w = setField(w, "lastTouchY", 0)
    w = setField(w, "onKey", 0)
    w = setField(w, "onPointer", 0)
    w = setField(w, "onText", 0)
    emit w
}

func msg(obj, op, sz, a0, a1, a2, a3) {
    let b = bufNew(64)
    _wlPutU32(b, 0, obj)
    _wlPutU16(b, 4, op)
    _wlPutU16(b, 6, sz)
    _wlPutU32(b, 8, a0)
    _wlPutU32(b, 12, a1)
    _wlPutU32(b, 16, a2)
    if sz > 20 { _wlPutU32(b, 20, a3) }
    emit b
}

func check(name, expected, actual) {
    if expected != actual {
        print("[FAIL] " + name + " expected=" + expected + " actual=" + actual)
        exit("1")
    }
    print("[PASS] " + name)
}

just run {
    let win = fakeWin()

    // wl_keyboard.modifiers op4: serial, depressed=1 (shift), latched, locked caps=0, group
    let bMods = msg(42, 4, 28, 100, 1, 0, 0)
    win = _chocDispatchEvent(win, bMods, 0, 42, 4, 28)
    check("mods depressed", 1, toInt(getField(win, "mods")))

    // wl_keyboard.key op3 press 'h' (evdev 35) with shift depressed -> "H"
    // Wire: serial@+8, time@+12, key@+16, state@+20.
    let bKey = msg(42, 3, 24, 1000, 110, 35, 1)
    win = _chocDispatchEvent(win, bKey, 0, 42, 3, 20)
    check("key code", 35, toInt(getField(win, "lastKey")))
    check("key state", 1, toInt(getField(win, "lastKeyState")))
    check("key text shift-H", "H", getField(win, "lastText"))
    check("key mods tracked", 1, toInt(getField(win, "lastKeyMods")))

    // release shift via modifiers depressed=0, key release 'h' state=0 -> no text change
    let bMods0 = msg(42, 4, 28, 120, 0, 0, 0)
    win = _chocDispatchEvent(win, bMods0, 0, 42, 4, 28)
    let bKeyUp = msg(42, 3, 24, 1001, 130, 35, 0)
    win = _chocDispatchEvent(win, bKeyUp, 0, 42, 3, 20)
    check("key release no text", "H", getField(win, "lastText"))
    // Press priority: the release coalesced with the pending press in the
    // same batch must not clobber lastKeyState (consumed next iteration).
    check("key release coalesced keeps press", 1, toInt(getField(win, "lastKeyState")))

    // backspace evdev 14 press -> sentinel charCode 8 appended
    let bBs = msg(42, 3, 24, 1002, 140, 14, 1)
    win = _chocDispatchEvent(win, bBs, 0, 42, 3, 20)
    check("backspace sentinel len", 2, len(getField(win, "lastText")))
    check("backspace sentinel code", 8, charCode(getField(win, "lastText")[1]))

    // Escape evdev 1 press -> lastKey=1 state=1, no text
    let bEsc = msg(42, 3, 24, 1003, 150, 1, 1)
    win = _chocDispatchEvent(win, bEsc, 0, 42, 3, 20)
    check("escape key", 1, toInt(getField(win, "lastKey")))
    check("escape text unchanged", 2, len(getField(win, "lastText")))

    // wl_pointer.motion op2: time, x=300.5 fixed, y=100.25 fixed
    let bMot = msg(43, 2, 24, 200, 300 * 256 + 128, 100 * 256 + 64, 0)
    win = _chocDispatchEvent(win, bMot, 0, 43, 2, 24)
    check("motion x", 300, toInt(getField(win, "pointerX")))
    check("motion y", 100, toInt(getField(win, "pointerY")))
    check("motion dirty", 1, toInt(getField(win, "pointerDirty")))

    // wl_pointer.button op3: serial, time, button=272 (BTN_LEFT), state=1
    let bBtn = msg(43, 3, 24, 2000, 210, 272, 1)
    win = _chocDispatchEvent(win, bBtn, 0, 43, 3, 20)
    check("button code", 272, toInt(getField(win, "lastButton")))
    check("button state", 1, toInt(getField(win, "lastButtonState")))

    // Release of the same button in the same batch keeps the pending press.
    let bBtnUp = msg(43, 3, 24, 2001, 290, 272, 0)
    win = _chocDispatchEvent(win, bBtnUp, 0, 43, 3, 24)
    check("button release coalesced keeps press", 1, toInt(getField(win, "lastButtonState")))
    check("button release coalesced code", 272, toInt(getField(win, "lastButton")))

    // wl_pointer.enter op0: serial, surface=99, x=10*256, y=20*256
    let bEnt = msg(43, 0, 24, 220, 99, 10 * 256, 20 * 256)
    win = _chocDispatchEvent(win, bEnt, 0, 43, 0, 24)
    check("enter x", 10, toInt(getField(win, "pointerX")))
    check("enter y", 20, toInt(getField(win, "pointerY")))

    // wl_touch.down op0: time, id=7, x=50.5, y=60.5
    let bTd = msg(44, 0, 28, 300, 7, 50 * 256 + 128, 60 * 256 + 128)
    win = _chocDispatchEvent(win, bTd, 0, 44, 0, 28)
    check("touch down type", "down", getField(win, "lastTouchType"))
    check("touch down id", 7, toInt(getField(win, "lastTouchId")))
    check("touch down x", 50, toInt(getField(win, "lastTouchX")))
    check("touch down y", 60, toInt(getField(win, "lastTouchY")))

    // wl_touch.motion op2: time, id=7, x=51, y=61
    let bTm = msg(44, 2, 28, 310, 7, 51 * 256, 61 * 256)
    win = _chocDispatchEvent(win, bTm, 0, 44, 2, 28)
    check("touch move type", "move", getField(win, "lastTouchType"))
    check("touch move x", 51, toInt(getField(win, "lastTouchX")))

    // wl_touch.up op1: time, id=7
    let bTu = msg(44, 1, 16, 320, 7, 0, 0)
    win = _chocDispatchEvent(win, bTu, 0, 44, 1, 16)
    check("touch up type", "up", getField(win, "lastTouchType"))
    check("touch up id", 7, toInt(getField(win, "lastTouchId")))

    print("dispatch-test-ok")
}
