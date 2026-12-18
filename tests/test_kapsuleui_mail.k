// Unit tests for the KapsuleUI mail controls (k:kapsuleui/mail):
// message source interface, virtualized list window math, three-pane
// layout constraints, and unread/badge counts.
// Run: KRYPTON_ROOT=$PWD kcc tests/test_kapsuleui_mail.k -o /tmp/test_mail --fast && /tmp/test_mail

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

// A fresh list per scenario: controls are owned values, and the runtime's
// env structs alias, so tests never hold two derived controls at once.
func freshList(src, height) {
    emit messageList(0, 0, 300, height, 20, src)
}
func listAt(src, height, offset) {
    emit messageListSetScroll(freshList(src, height), offset)
}

just run {
    print("KapsuleUI mail controls")

    // ── Message source interface ─────────────────────────────
    let empty = messageSource()
    check("empty source count", messageSourceCount(empty) == 0)
    check("empty source at 0", messageSourceAt(empty, 0) == "")

    let src3 = messageSource()
    src3 = messageSourceAppend(src3, message("a", "Ann", "First", "p1", "b1", "09:00", "Inbox", 1))
    src3 = messageSourceAppend(src3, message("b", "Bob", "Second", "p2", "b2", "09:01", "Inbox", 0))
    src3 = messageSourceAppend(src3, message("c", "Cid", "Third", "p3", "b3", "09:02", "Archive", 1))
    check("source count after append", messageSourceCount(src3) == 3)
    check("source insertion order head", messageId(messageSourceAt(src3, 0)) == "a")
    check("source insertion order tail", messageId(messageSourceAt(src3, 2)) == "c")
    check("source out of range", messageSourceAt(src3, 3) == "")
    check("source negative index", messageSourceAt(src3, 0 - 1) == "")
    check("source unread total", messageSourceUnread(src3) == 2)
    check("source unread Inbox", messageSourceUnreadInFolder(src3, "Inbox") == 1)
    check("source unread Archive", messageSourceUnreadInFolder(src3, "Archive") == 1)
    check("source unread Sent", messageSourceUnreadInFolder(src3, "Sent") == 0)

    let m = message("id1", "Sender One", "Subject One", "Preview One", "Body One", "10:00", "Inbox", 1)
    check("message id", messageId(m) == "id1")
    check("message sender", messageSender(m) == "Sender One")
    check("message subject", messageSubject(m) == "Subject One")
    check("message preview", messagePreview(m) == "Preview One")
    check("message body", messageBody(m) == "Body One")
    check("message timestamp", messageTimestamp(m) == "10:00")
    check("message folder", messageFolder(m) == "Inbox")
    check("message unread", messageUnread(m) == 1)
    check("message read", messageUnread(message("x", "", "", "", "", "", "", 0)) == 0)
    check("message unread normalized", messageUnread(message("x", "", "", "", "", "", "", 7)) == 1)
    check("message accessor on empty", messageId("") == "" && messageUnread("") == 0)

    // ── Virtualized list window math ─────────────────────────
    // 100 messages, 20 px rows, 240 px viewport: 12 rows per screen,
    // content 2000, max scroll 1760.
    let big = messageSource()
    let bi = 0
    while bi < 100 {
        let u = 0
        if bi % 10 == 0 { u = 1 }
        big = messageSourceAppend(big, message("m" + bi, "S" + bi, "Subj " + bi, "prev", "body", "t", "Inbox", u))
        bi += 1
    }

    let list = freshList(big, 240)
    check("list count", messageListCount(list) == 100)
    check("list content height", messageListContentHeight(list) == 2000)
    check("list max scroll", messageListMaxScroll(list) == 1760)

    let w0 = listAt(big, 240, 0)
    check("window at top first", messageListFirstRow(w0) == 0)
    check("window at top end", messageListEndRow(w0) == 12)
    check("window at top visible", messageListVisibleRows(w0) == 12)

    let w10 = listAt(big, 240, 10)
    check("window partial first", messageListFirstRow(w10) == 0)
    check("window partial end", messageListEndRow(w10) == 13)
    check("window partial visible", messageListVisibleRows(w10) == 13)

    let w20 = listAt(big, 240, 20)
    check("window one row down first", messageListFirstRow(w20) == 1)
    check("window one row down end", messageListEndRow(w20) == 13)

    let w239 = listAt(big, 240, 239)
    check("window off-by-one first", messageListFirstRow(w239) == 11)
    check("window off-by-one end", messageListEndRow(w239) == 24)
    check("window off-by-one visible", messageListVisibleRows(w239) == 13)

    let wb = listAt(big, 240, 1760)
    check("window at bottom first", messageListFirstRow(wb) == 88)
    check("window at bottom end", messageListEndRow(wb) == 100)
    check("window at bottom visible", messageListVisibleRows(wb) == 12)

    check("scroll clamps above max", messageListScroll(messageListSetScroll(freshList(big, 240), 99999)) == 1760)
    check("scroll clamps below zero", messageListScroll(messageListSetScroll(freshList(big, 240), 0 - 5)) == 0)
    check("scroll by", messageListScroll(messageListScrollBy(listAt(big, 240, 100), 50)) == 150)

    let tall = freshList(big, 250)
    check("window non-multiple viewport", messageListVisibleRows(tall) == 13)
    let zeroH = freshList(big, 0)
    check("window zero height", messageListVisibleRows(zeroH) == 0 && messageListEndRow(zeroH) == 0)
    let emptyList = freshList(empty, 240)
    check("window empty source", messageListVisibleRows(emptyList) == 0 && messageListMaxScroll(emptyList) == 0)
    check("window empty source scroll clamps", messageListScroll(messageListSetScroll(freshList(empty, 240), 50)) == 0)

    let overs = messageListSetOverscan(listAt(big, 240, 20), 2)
    check("overscan first", messageListFirstRow(overs) == 0)
    check("overscan end", messageListEndRow(overs) == 15)
    check("overscan visible", messageListVisibleRows(overs) == 15)

    let wr = listAt(big, 240, 10)
    let rect0 = messageListRowRect(wr, 0)
    let rect1 = messageListRowRect(wr, 1)
    check("row rect scrolls up", rectOriginY(rect0) == 0 - 10)
    check("row rect next row", rectOriginY(rect1) == 10)
    check("row rect width", rectWidth(rect1) == 300 && rectHeight(rect1) == 20)

    let wh = listAt(big, 240, 10)
    check("row at top", messageListRowAt(wh, 0) == 0)
    check("row at inside partial", messageListRowAt(wh, 15) == 1)
    check("row at bottom edge", messageListRowAt(wh, 239) == 12)
    check("row at outside height", messageListRowAt(wh, 240) == 0 - 1)
    check("row at negative", messageListRowAt(wh, 0 - 1) == 0 - 1)

    check("select row", messageListSelected(messageListSelect(freshList(big, 240), 5)) == 5)
    check("select clamps high", messageListSelected(messageListSelect(freshList(big, 240), 999)) == 99)
    check("select clamps low", messageListSelected(messageListSelect(freshList(big, 240), 0 - 4)) == 0)
    check("select empty list clears", messageListSelected(messageListSelect(freshList(empty, 240), 3)) == 0 - 1)
    check("selected message", messageId(messageListSelectedMessage(messageListSelect(freshList(big, 240), 5))) == "m5")
    check("selected message none", messageListSelectedMessage(freshList(empty, 240)) == "")

    let bgList = freshList(big, 240)
    check("row bg unread", messageListRowBg(bgList, 0, 1) == iceRaised(1))
    check("row bg read", messageListRowBg(bgList, 1, 1) == iceSurface(1))
    check("row bg selected wins", messageListRowBg(messageListSelect(bgList, 1), 1, 1) == iceSelection(1))

    let win = messageListBuild(listAt(big, 240, 20), 1)
    check("build only visible rows", subviewCount(win) == 12)
    check("build head is first visible", toInt(viewTag(subviewAt(win, 0))) == 2)
    check("build first row absent", findByTag(win, 1) == "")
    check("build first visible present", findByTag(win, 2) != "")
    check("build last visible present", findByTag(win, 13) != "")
    check("build next row absent", findByTag(win, 14) == "")

    let winU = messageListBuild(freshList(big, 240), 1)
    check("build unread row has dot", subviewCount(subviewAt(winU, 0)) == 1)
    check("build read row has no dot", subviewCount(subviewAt(winU, 1)) == 0)

    check("list unread total", messageListUnread(freshList(big, 240)) == 10)
    check("list visible unread", messageListVisibleUnread(freshList(big, 240)) == 2)

    // ── Three-pane layout constraints ────────────────────────
    let p = threePane(1280)
    check("pane total", threePaneTotal(p) == 1280)
    check("pane defaults", threePaneFolderWidth(p) == 220 && threePaneListWidth(p) == 340)
    check("pane reading fills", threePaneReadingWidth(p) == 720)
    check("pane widths sum", threePaneFolderWidth(p) + threePaneListWidth(p) + threePaneReadingWidth(p) == 1280)
    check("pane mins respected", threePaneFolderWidth(p) >= threePaneMinFolder(p) && threePaneListWidth(p) >= threePaneMinList(p) && threePaneReadingWidth(p) >= threePaneMinReading(p))

    let p900 = threePane(900)
    check("pane 900 sums", threePaneFolderWidth(p900) + threePaneListWidth(p900) + threePaneReadingWidth(p900) == 900)
    check("pane 900 reading gets remainder", threePaneReadingWidth(p900) == 340)
    check("pane 900 mins", threePaneReadingWidth(p900) >= threePaneMinReading(p900))

    let p720 = threePane(720)
    check("pane 720 sums", threePaneFolderWidth(p720) + threePaneListWidth(p720) + threePaneReadingWidth(p720) == 720)
    check("pane 720 keeps reading min", threePaneReadingWidth(p720) == 320)
    check("pane 720 list min", threePaneListWidth(p720) == 240)
    check("pane 720 folder squeezed", threePaneFolderWidth(p720) == 160)

    let p600 = threePane(600)
    check("pane degenerate sums", threePaneFolderWidth(p600) + threePaneListWidth(p600) + threePaneReadingWidth(p600) == 600)
    check("pane degenerate proportional folder", threePaneFolderWidth(p600) == 120)
    check("pane degenerate proportional list", threePaneListWidth(p600) == 205)
    check("pane degenerate reading remainder", threePaneReadingWidth(p600) == 275)
    let p1 = threePane(1)
    check("pane tiny sums", threePaneFolderWidth(p1) + threePaneListWidth(p1) + threePaneReadingWidth(p1) == 1)

    let grow = threePaneResizeFolder(threePane(1280), 50)
    check("drag folder +50 folder", threePaneFolderWidth(grow) == 270)
    check("drag folder +50 list", threePaneListWidth(grow) == 290)
    check("drag folder +50 reading fixed", threePaneReadingWidth(grow) == 720)
    check("drag folder +50 sums", threePaneFolderWidth(grow) + threePaneListWidth(grow) + threePaneReadingWidth(grow) == 1280)

    let growMax = threePaneResizeFolder(threePane(1280), 10000)
    check("drag folder clamps at list min", threePaneListWidth(growMax) == 240 && threePaneFolderWidth(growMax) == 320)
    let shrinkMax = threePaneResizeFolder(threePane(1280), 0 - 10000)
    check("drag folder clamps at folder min", threePaneFolderWidth(shrinkMax) == 140 && threePaneListWidth(shrinkMax) == 420)
    check("drag folder clamp keeps reading", threePaneReadingWidth(shrinkMax) == 720)

    let listGrow = threePaneResizeList(threePane(1280), 100)
    check("drag list +100 list", threePaneListWidth(listGrow) == 440)
    check("drag list +100 reading", threePaneReadingWidth(listGrow) == 620)
    check("drag list +100 folder fixed", threePaneFolderWidth(listGrow) == 220)
    let listMax = threePaneResizeList(threePane(1280), 10000)
    check("drag list clamps at reading min", threePaneListWidth(listMax) == 740 && threePaneReadingWidth(listMax) == 320)
    let listMin = threePaneResizeList(threePane(1280), 0 - 10000)
    check("drag list clamps at list min", threePaneListWidth(listMin) == 240 && threePaneReadingWidth(listMin) == 820)

    check("drag dispatch splitter 0", threePaneFolderWidth(threePaneDrag(threePane(1280), 0, 50)) == 270)
    check("drag dispatch splitter 1", threePaneListWidth(threePaneDrag(threePane(1280), 1, 50)) == 390)
    check("drag dispatch unknown splitter", threePaneListWidth(threePaneDrag(threePane(1280), 5, 50)) == 340)
    check("degenerate drag is a no-op", threePaneFolderWidth(threePaneResizeFolder(threePane(600), 100)) == threePaneFolderWidth(threePane(600)))

    let ps = threePane(1280)
    check("splitter at folder edge", threePaneSplitterAt(ps, 220, 4) == 0)
    check("splitter at folder edge tolerance", threePaneSplitterAt(ps, 224, 4) == 0)
    check("splitter outside tolerance", threePaneSplitterAt(ps, 225, 4) == 0 - 1)
    check("splitter at list edge", threePaneSplitterAt(ps, 560, 4) == 1)
    check("splitter miss", threePaneSplitterAt(ps, 100, 4) == 0 - 1)
    check("folder splitter rect", rectOriginX(threePaneFolderSplitterRect(ps, 300)) == 217 && rectWidth(threePaneFolderSplitterRect(ps, 300)) == 6)
    check("list splitter rect", rectOriginX(threePaneListSplitterRect(ps, 300)) == 557)

    let p1000 = threePaneSetTotal(threePane(1280), 1000)
    check("set total shrink sums", threePaneFolderWidth(p1000) + threePaneListWidth(p1000) + threePaneReadingWidth(p1000) == 1000)
    check("set total keeps folder and list", threePaneFolderWidth(p1000) == 220 && threePaneListWidth(p1000) == 340)
    check("set total reading absorbs", threePaneReadingWidth(p1000) == 440)
    let p500 = threePaneSetTotal(threePane(1280), 500)
    check("set total degenerate sums", threePaneFolderWidth(p500) + threePaneListWidth(p500) + threePaneReadingWidth(p500) == 500)

    let pr = threePane(1280)
    check("pane folder rect", rectWidth(threePaneFolderRect(pr, 300)) == 220 && rectHeight(threePaneFolderRect(pr, 300)) == 300)
    check("pane list rect offset", rectOriginX(threePaneListRect(pr, 300)) == 220 && rectWidth(threePaneListRect(pr, 300)) == 340)
    check("pane reading rect offset", rectOriginX(threePaneReadingRect(pr, 300)) == 560 && rectRight(threePaneReadingRect(pr, 300)) == 1280)

    // ── Badges and unread counts ─────────────────────────────
    check("badge text zero hidden", badgeText(0) == "")
    check("badge text negative hidden", badgeText(0 - 3) == "")
    check("badge text one", badgeText(1) == "1")
    check("badge text double", badgeText(42) == "42")
    check("badge text max", badgeText(99) == "99")
    check("badge text capped", badgeText(100) == "99+")
    check("badge text capped large", badgeText(1000) == "99+")
    check("badge width zero", badgeWidth(0) == 0)
    check("badge width one digit", badgeWidth(1) == 15)
    check("badge width two digits", badgeWidth(42) == 22)
    check("badge width capped", badgeWidth(100) == 29)

    check("badge view zero is empty", badgeView(5, 6, 0, 1) == "")
    let bv = badgeView(5, 6, 7, 1)
    check("badge view frame", viewX(bv) == 5 && viewY(bv) == 6 && viewWidth(bv) == 15 && viewHeight(bv) == 16)
    check("badge view accent", viewBg(bv) == iceAccent(1))
    check("badge view tag is count", toInt(viewTag(bv)) == 7)
    check("badge view caps tag", toInt(viewTag(badgeView(0, 0, 150, 1))) == 99 && viewWidth(badgeView(0, 0, 150, 1)) == 29)
    check("unread dot", viewWidth(unreadDot(2, 3, 1)) == 6 && viewBg(unreadDot(2, 3, 1)) == iceAccent(1))

    let fsrc = messageSource()
    fsrc = messageSourceAppend(fsrc, message("f1", "", "", "", "", "", "Inbox", 1))
    fsrc = messageSourceAppend(fsrc, message("f2", "", "", "", "", "", "Inbox", 1))
    fsrc = messageSourceAppend(fsrc, message("f3", "", "", "", "", "", "Inbox", 1))
    fsrc = messageSourceAppend(fsrc, message("f4", "", "", "", "", "", "Sent", 1))
    fsrc = messageSourceAppend(fsrc, message("f5", "", "", "", "", "", "Archive", 0))
    let folders = folderListForSource(fsrc, "Inbox,Sent,Archive")
    check("folder list count", folderListCount(folders) == 3)
    check("folder inbox count", folderUnread(folderAt(folders, 0)) == 3 && folderName(folderAt(folders, 0)) == "Inbox")
    check("folder sent count", folderUnread(folderAt(folders, 1)) == 1)
    check("folder archive count", folderUnread(folderAt(folders, 2)) == 0)
    check("folder list unread total", folderListUnread(folders) == 4)
    check("folder find", folderUnread(folderFind(folders, "Sent")) == 1)
    check("folder find miss", folderFind(folders, "Nope") == "")

    let frow = folderRowView(folder("Inbox", 5), 2, 0, 0, 220, 32, 1)
    check("folder row tag", toInt(viewTag(frow)) == 3)
    check("folder row has badge", subviewCount(frow) == 1)
    check("folder badge tag", toInt(viewTag(subviewAt(frow, 0))) == 5)
    check("folder badge placed", viewX(subviewAt(frow, 0)) == 197 && viewY(subviewAt(frow, 0)) == 8)
    check("folder row no badge at zero", subviewCount(folderRowView(folder("Sent", 0), 0, 0, 0, 220, 32, 1)) == 0)
    let fbox = folderListBuild(folders, 0, 0, 200, 32, 1)
    check("folder list build rows", subviewCount(fbox) == 3)
    check("folder list build height", viewHeight(fbox) == 96)
    check("folder list build head", toInt(viewTag(subviewAt(fbox, 0))) == 1)

    let mb = fakeMailbox()
    let msrc = mailboxSource(mb)
    let mfolders = mailboxFolders(mb)
    check("fake mailbox count", messageSourceCount(msrc) == 24)
    check("fake mailbox folders", folderListCount(mfolders) == 5)
    check("fake mailbox unread total", messageSourceUnread(msrc) == 7)
    check("fake mailbox badge total", folderListUnread(mfolders) == 7)
    check("fake inbox badge", folderUnread(folderFind(mfolders, "Inbox")) == 5)
    check("fake archive badge", folderUnread(folderFind(mfolders, "Archive")) == 2)
    check("fake sent badge", folderUnread(folderFind(mfolders, "Sent")) == 0)
    check("fake inbox derives from source", folderUnread(folderFind(mfolders, "Inbox")) == messageSourceUnreadInFolder(msrc, "Inbox"))
    check("fake body present", messageBody(messageSourceAt(msrc, 0)) != "")

    print("[PASS] kapsuleui mail")
}
