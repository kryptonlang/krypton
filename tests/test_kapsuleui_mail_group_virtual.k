// Tests for the virtualized grouped/thread view
// (k:kapsuleui/mail): group rows share the message-list window math and
// only visible rows are materialized.
// Run: KRYPTON_ROOT=$PWD kcc tests/test_kapsuleui_mail_group_virtual.k -o /tmp/test_gv --fast && /tmp/test_gv

import "k:kapsuleui/geometry"
import "k:kapsuleui/view"
import "k:kapsuleui/mail"

func check(name, cond) {
    if cond {
        print("[PASS] " + name)
    } else {
        print("[FAIL] " + name)
        exit("1")
    }
}

func threads() {
    emit threadList(mailboxSource(fakeMailbox()))
}

just run {
    print("KapsuleUI grouped list virtualization")

    check("group count", groupListCount(threads()) == 21)
    check("group content height", groupListContentHeight(threads(), 24) == 504)
    check("group max scroll", groupListMaxScroll(threads(), 24, 160) == 344)
    check("group max scroll minimum", groupListMaxScroll(threadList(messageSourceFilter(mailboxSource(fakeMailbox()), "")), 24, 160) == 0)
    check("group scroll clamps low", groupListScrollClamped(threads(), 24, 160, 0 - 5) == 0)
    check("group scroll clamps high", groupListScrollClamped(threads(), 24, 160, 500) == 344)

    check("group window at top first", groupListFirstRow(threads(), 160, 24, 0, 0) == 0)
    check("group window at top end", groupListEndRow(threads(), 160, 24, 0, 0) == 7)
    check("group window at top visible", groupListVisibleRows(threads(), 160, 24, 0, 0) == 7)
    check("group window scrolled first", groupListFirstRow(threads(), 160, 24, 24, 0) == 1)
    check("group window scrolled end", groupListEndRow(threads(), 160, 24, 24, 0) == 8)
    check("group window at bottom first", groupListFirstRow(threads(), 160, 24, 344, 0) == 14)
    check("group window at bottom end", groupListEndRow(threads(), 160, 24, 344, 0) == 21)
    check("group window at bottom visible", groupListVisibleRows(threads(), 160, 24, 344, 0) == 7)
    check("group window zero height", groupListVisibleRows(threads(), 0, 24, 24, 0) == 0)
    check("group window short height", groupListVisibleRows(threads(), 10, 24, 0, 0) == 1)
    check("group window partial row", groupListVisibleRows(threads(), 25, 24, 0, 0) == 2)
    check("group window overscan first", groupListFirstRow(threads(), 160, 24, 24, 2) == 0)
    check("group window overscan end", groupListEndRow(threads(), 160, 24, 24, 2) == 10)

    let empty = threadList(messageSourceFilter(mailboxSource(fakeMailbox()), ""))
    check("group empty content", groupListContentHeight(empty, 24) == 0)
    check("group empty visible", groupListVisibleRows(empty, 160, 24, 0, 0) == 0)
    check("group empty build", subviewCount(groupListVirtual(empty, 0, 0, 240, 160, 24, 0, 0, 1)) == 0)

    let v = groupListVirtual(threads(), 0, 0, 240, 160, 24, 0, 0, 1)
    check("group virtual rows", subviewCount(v) == 7)
    check("group virtual frame", viewWidth(v) == 240 && viewHeight(v) == 160)
    check("group virtual head", toInt(viewTag(subviewAt(v, 0))) == 1)
    check("group virtual last visible", findByTag(v, 7) != "")
    check("group virtual next absent", findByTag(v, 8) == "")

    let vs = groupListVirtual(threads(), 0, 0, 240, 160, 24, 24, 0, 1)
    check("group virtual scrolled head", toInt(viewTag(subviewAt(vs, 0))) == 2)
    check("group virtual scrolled last row", toInt(viewTag(subviewAt(vs, subviewCount(vs) - 1))) == 8)
    check("group virtual scrolled head at top", viewY(subviewAt(vs, 0)) == 0)
    check("group virtual scrolled next row", viewY(subviewAt(vs, 1)) == 24)

    let vc = groupListVirtual(threads(), 0, 0, 240, 160, 24, 500, 0, 1)
    check("group virtual clamps scroll", toInt(viewTag(subviewAt(vc, 0))) == 15)
    check("group virtual overscan rows", subviewCount(groupListVirtual(threads(), 0, 0, 240, 160, 24, 24, 2, 1)) == 10)

    print("[PASS] kapsuleui group virtual")
}
