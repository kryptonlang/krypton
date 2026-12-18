// Unit tests for KapsuleUI swipe actions on thread rows
// (k:kapsuleui/mail), wired through the Slice 2 fake-data source interface.
// Run: KRYPTON_ROOT=$PWD kcc tests/test_kapsuleui_mail_swipe.k -o /tmp/test_swipe --fast && /tmp/test_swipe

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

// Fresh controls per scenario: values alias, so never reuse one after an
// updating call.
func freshSwipe() {
    emit swipeList(mailboxSource(fakeMailbox()), "thread", 24, 300)
}
func freshFolderSwipe() {
    emit swipeList(mailboxSource(fakeMailbox()), "folder", 24, 300)
}

just run {
    print("KapsuleUI mail swipe actions")

    // ── Action set ───────────────────────────────────────────
    let acts = swipeActions(freshSwipe())
    check("swipe action count", swipeActionCount(acts) == 3)
    check("swipe action order", swipeActionKey(swipeActionAt(acts, 0)) == "read" && swipeActionKey(swipeActionAt(acts, 1)) == "archive" && swipeActionKey(swipeActionAt(acts, 2)) == "trash")
    check("swipe action labels", swipeActionLabel(swipeActionAt(acts, 0)) == "Read" && swipeActionLabel(swipeActionAt(acts, 2)) == "Trash")
    check("swipe action tones", swipeActionTone(swipeActionAt(acts, 0)) == "accent" && swipeActionTone(swipeActionAt(acts, 1)) == "neutral" && swipeActionTone(swipeActionAt(acts, 2)) == "danger")
    check("swipe action widths", swipeActionWidth(swipeActionAt(acts, 0)) == 64)
    check("swipe action total", swipeActionTotal(acts) == 192)
    check("swipe action find", swipeActionKey(swipeActionFind(acts, "archive")) == "archive")
    check("swipe action find miss", swipeActionFind(acts, "nope") == "")
    check("swipe action out of range", swipeActionAt(acts, 3) == "")

    // ── Constructor state ───────────────────────────────────
    let sw = freshSwipe()
    check("swipe rows from threads", swipeRowCount(sw) == 21)
    check("swipe starts closed", swipeOpenIndex(sw) == 0 - 1 && swipeOffset(sw) == 0)
    check("swipe starts no log", swipeLog(sw) == "" && swipeLastAction(sw) == "")
    check("swipe geometry", swipeListWidth(sw) == 300 && swipeRowHeight(sw) == 24)
    check("swipe mode", swipeMode(sw) == "thread")
    check("swipe total strip", swipeTotalActionWidth(sw) == 192)

    // ── Gestures ────────────────────────────────────────────
    check("swipe begin opens row", swipeOpenIndex(swipeBegin(freshSwipe(), 0)) == 0)
    check("swipe begin clamps low", swipeOpenIndex(swipeBegin(freshSwipe(), 0 - 5)) == 0)
    check("swipe begin clamps high", swipeOpenIndex(swipeBegin(freshSwipe(), 999)) == 20)
    check("swipe move reveals", swipeOffset(swipeMove(swipeBegin(freshSwipe(), 0), 50)) == 50)
    check("swipe move clamps high", swipeOffset(swipeMove(swipeBegin(freshSwipe(), 0), 500)) == 192)
    check("swipe move clamps low", swipeOffset(swipeMove(swipeBegin(freshSwipe(), 0), 0 - 500)) == 0)
    check("swipe end under half closes", swipeOpenIndex(swipeEnd(swipeMove(swipeBegin(freshSwipe(), 0), 50))) == 0 - 1)
    check("swipe end at half stays open", swipeOffset(swipeEnd(swipeMove(swipeBegin(freshSwipe(), 0), 96))) == 192)
    check("swipe end under half by one closes", swipeOpenIndex(swipeEnd(swipeMove(swipeBegin(freshSwipe(), 0), 95))) == 0 - 1)
    check("swipe open row", swipeOpenIndex(swipeOpen(freshSwipe(), 3)) == 3 && swipeOffset(swipeOpen(freshSwipe(), 3)) == 192)
    check("swipe close resets", swipeOpenIndex(swipeClose(swipeOpen(freshSwipe(), 3))) == 0 - 1 && swipeOffset(swipeClose(swipeOpen(freshSwipe(), 3))) == 0)
    check("swipe move without open is no-op", swipeOffset(swipeMove(freshSwipe(), 40)) == 0)

    let emptySwipe = swipeList(messageSource(), "thread", 24, 300)
    check("swipe empty rows", swipeRowCount(emptySwipe) == 0)
    check("swipe empty begin no-op", swipeOpenIndex(swipeBegin(emptySwipe, 3)) == 0 - 1)
    check("swipe empty build", subviewCount(swipeListBuild(emptySwipe, 0, 0, 1)) == 0)

    // ── Action geometry and hit testing ────────────────────
    let open = swipeOpen(freshSwipe(), 0)
    check("swipe action rect 0", rectOriginX(swipeActionRect(open, 0)) == 108 && rectWidth(swipeActionRect(open, 0)) == 64 && rectHeight(swipeActionRect(open, 0)) == 24)
    check("swipe action rect 1", rectOriginX(swipeActionRect(open, 1)) == 172)
    check("swipe action rect 2", rectOriginX(swipeActionRect(open, 2)) == 236)
    check("swipe hit action 0", swipeHitAction(open, 0, 110) == 0)
    check("swipe hit action 1", swipeHitAction(open, 0, 180) == 1)
    check("swipe hit action 2", swipeHitAction(open, 0, 250) == 2)
    check("swipe hit past end", swipeHitAction(open, 0, 300) == 0 - 1)
    check("swipe hit content", swipeHitAction(open, 0, 50) == 0 - 1)
    check("swipe hit other row", swipeHitAction(open, 1, 180) == 0 - 1)
    let half = swipeMove(swipeBegin(freshSwipe(), 0), 96)
    check("swipe hit partial next action", swipeHitAction(half, 0, 210) == 1)
    check("swipe hit partial covered", swipeHitAction(half, 0, 200) == 0 - 1)
    check("swipe content width closed", swipeContentWidth(freshSwipe(), 0) == 300)
    check("swipe content width open", swipeContentWidth(open, 0) == 108)
    check("swipe row bg closed", swipeRowBg(freshSwipe(), 0, 1) == iceSurface(1))
    check("swipe row bg open", swipeRowBg(open, 0, 1) == iceRaised(1))

    // ── Perform: wired through the source interface ────────
    let s0 = freshSwipe()
    let src0 = swipeSource(s0)
    let read = swipePerform(swipeOpen(s0, 0), "read")
    check("swipe read logged", swipeLog(read) == "0:read")
    check("swipe read last action", swipeLastAction(read) == "read")
    check("swipe read closes row", swipeOpenIndex(read) == 0 - 1 && swipeOffset(read) == 0)
    check("swipe read clears thread unread", groupUnread(groupFind(swipeGroups(read), "design review notes")) == 0)
    check("swipe read lowers source unread", messageSourceUnread(src0) == 6)
    check("swipe read message flag", messageUnread(messageSourceAt(src0, 0)) == 0)
    let readTwice = swipePerform(swipeOpen(read, 0), "trash")
    check("swipe log appends", swipeLog(readTwice) == "0:read,0:trash")

    let s1 = freshSwipe()
    let src1 = swipeSource(s1)
    let arch = swipePerform(swipeOpen(s1, 0), "archive")
    check("swipe archive logged", swipeLog(arch) == "0:archive")
    check("swipe archive folder field", messageFolder(messageSourceAt(src1, 0)) == "Archive")
    check("swipe archive unread count", messageSourceUnreadInFolder(src1, "Archive") == 3)
    check("swipe archive keeps threads", swipeRowCount(arch) == 21)

    let s2 = freshFolderSwipe()
    let src2 = swipeSource(s2)
    let trashed = swipePerform(swipeOpen(s2, 0), "trash")
    check("swipe trash folder mode groups", swipeRowCount(trashed) == 4)
    check("swipe trash inbox gone", groupFind(swipeGroups(trashed), "Inbox") == "")
    check("swipe trash group unread", groupUnread(groupFind(swipeGroups(trashed), "Trash")) == 5)
    check("swipe trash source folder", messageFolder(messageSourceAt(src2, 0)) == "Trash")

    let unknown = swipePerform(swipeOpen(freshSwipe(), 0), "nope")
    check("swipe unknown action no-op", swipeLog(unknown) == "" && swipeOpenIndex(unknown) == 0)
    check("swipe perform with no open row", swipeLog(swipePerform(freshSwipe(), "read")) == "")

    // Direct interface updates
    let direct = mailboxSource(fakeMailbox())
    let d1 = messageSourceUpdateField(direct, "0", "folder", "Custom")
    check("source update field", messageFolder(messageSourceAt(d1, 0)) == "Custom")
    check("source update keeps count", messageSourceCount(d1) == 24)
    let direct2 = mailboxSource(fakeMailbox())
    let d2 = messageSourceUpdateField(direct2, "0,1", "unread", 0)
    check("source update multiple", messageUnread(messageSourceAt(d2, 0)) == 0 && messageUnread(messageSourceAt(d2, 1)) == 0)
    check("source update unread total", messageSourceUnread(d2) == 5)
    let direct3 = mailboxSource(fakeMailbox())
    let d3 = messageSourceUpdateField(direct3, "999", "unread", 0)
    check("source update out of range", messageSourceUnread(d3) == 7 && messageSourceCount(d3) == 24)

    // ── Views ──────────────────────────────────────────────
    let vb = swipeListBuild(open, 0, 0, 1)
    check("swipe build rows", subviewCount(vb) == 21)
    check("swipe build height", viewHeight(vb) == 504)
    check("swipe build head row", toInt(viewTag(subviewAt(vb, 0))) == 1)
    check("swipe open row children", subviewCount(subviewAt(vb, 0)) == 4)
    check("swipe open row action tags", findByTag(vb, 200) != "" && findByTag(vb, 201) != "" && findByTag(vb, 202) != "")
    check("swipe open row content tag", findByTag(vb, 100) != "")
    check("swipe open row content width", viewWidth(findByTag(vb, 100)) == 108)
    check("swipe open row badge", subviewCount(findByTag(vb, 100)) == 1)
    let vclosed = swipeListBuild(freshSwipe(), 0, 0, 1)
    check("swipe closed row children", subviewCount(subviewAt(vclosed, 0)) == 1)
    check("swipe closed row no actions", findByTag(vclosed, 200) == "")
    check("swipe action colors", viewBg(findByTag(vb, 200)) == iceAccent(1) && viewBg(findByTag(vb, 201)) == iceBorder(1))

    print("[PASS] kapsuleui mail swipe")
}
