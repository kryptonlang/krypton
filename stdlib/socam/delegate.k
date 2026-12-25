// stdlib/socam/delegate.k — Automated delegate subclassing for Socam.
//
// Wraps the objk dynamic-class infrastructure (okNewCls / okAddFn / okRegCls)
// so creating window-delegate classes and binding closures is a single call.
// Callback closure signature:  fn handleFn(self, sel, win) { ... }
// where the callback pointer is resolved via funcptr().
module socam_delegate

import "k:objc"
import "k:objk"
import "k:choc_macos"

// Create a fresh Objective-C subclass of NSObject for one close callback.
// The requested className is used as a base, with a per-call suffix from a
// runtime-stored sequence so repeated calls never reuse an existing class
// (in particular the AppKit adapter's "SocamWindowDelegate" class and its
// windowWillClose:/windowDidResize: methods are never touched). Every call
// installs windowShouldClose: with this callback directly, so a second window
// or updated callback gets its own IMP.
//
// onCloseFn: funcptr() to a Krypton function with signature
//   func myCloseHandler(self, cmd, win) { emit 1 }
// Returns the registered class pointer, or 0 on failure.
func socamWindowDelegateClass(className, onCloseFn) {
    if className == "" || onCloseFn == 0 { emit 0 }
    let owner = cls("NSObject")
    let counter = chocNumberVal(chocGetAssocKey(owner, "kr.socam.delegateSeq")) + 1
    let nm = className + "_krSocam_" + counter
    while objc_lookUpClass(nm) != 0 {
        counter += 1
        nm = className + "_krSocam_" + counter
    }
    chocSetAssocKey(owner, "kr.socam.delegateSeq", chocNumber(counter))
    let c = chocClassNew(nm)
    if c == 0 { emit 0 }
    if chocClassAddMethod(c, "windowShouldClose:", onCloseFn, "B@:@") == "0" { emit 0 }
    if chocClassRegister(c) == "0" { emit 0 }
    emit c
}
// Assign an existing Krypton callback function pointer as the handler for the
// window's close button. Each call gets a unique delegate class and a retained
// delegate instance stored on the window, so multiple windows can have
// different callbacks and a later call on the same window replaces the old one.
func socamWindowOnClose(win, onCloseFn) {
    if win == 0 || win == "" || onCloseFn == 0 { emit 0 }
    let c = socamWindowDelegateClass("SocamWindowCloseDelegate", onCloseFn)
    if c == 0 { emit 0 }
    let delegate = msg(c, "new")
    if delegate == 0 { emit 0 }
    chocSetAssocKey(win, "kr.socam.closeDelegate", delegate)
    msg_1(win, "setDelegate:", delegate)
    msg(delegate, "release")
    emit delegate
}
