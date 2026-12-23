// examples/kapsuleui_mail_demo.k - runnable headless harness for the
// KapsuleUI mail-controls slices. Builds the three-pane mail view, a thread
// group list, a compose window (with the token field), and a search bar from
// fake data, paints each through the software compositor, prints layout and
// ASCII surface maps, and self-checks the key invariants.
//   KRYPTON_ROOT=$PWD kcc examples/kapsuleui_mail_demo.k -o /tmp/mail_demo --fast
//   /tmp/mail_demo

import "k:kapsuleui/geometry"
import "k:kapsuleui/view"
import "k:kapsuleui/compositor"
import "k:kapsuleui/mail"

func demoCheck(name, cond) {
    if cond == 0 {
        print("[FAIL] " + name)
        exit("1")
    }
    print("[PASS] " + name)
}

func glyph(c) {
    if c == iceWindowBg(1) { emit " " }
    if c == iceSurface(1) { emit "." }
    if c == iceRaised(1) { emit "-" }
    if c == iceSelection(1) { emit "=" }
    if c == iceAccent(1) { emit "#" }
    if c == iceBorder(1) { emit "|" }
    if c == colorRGB(190, 70, 70) { emit "!" }
    emit "?"
}

func printSurfaceMap(s, w, h) {
    let sy = 0
    while sy < h {
        let line = ""
        let sx = 0
        while sx < w {
            line = line + glyph(surfacePixel(s, sx, sy))
            sx += 10
        }
        print(line)
        sy += 16
    }
}

func twoTokens() {
    let tf = tokenField()
    tf = tokenFieldAdd(tf, "ava@example.com")
    tf = tokenFieldAdd(tf, "sam@example.com")
    emit tf
}

just run {
    let winW = 900
    let winH = 320
    let dark = 1

    let mb = fakeMailbox()
    let src = mailboxSource(mb)
    let folders = mailboxFolders(mb)

    // ── Main three-pane mail view ───────────────────────────
    let p = threePane(winW)
    p = threePaneResizeFolder(p, 30)
    p = threePaneResizeList(p, 0 - 20)
    let fw = threePaneFolderWidth(p)
    let lw = threePaneListWidth(p)
    let rw = threePaneReadingWidth(p)
    let rx = fw + lw

    let list = messageList(fw, 0, lw, winH, 24, src)
    list = messageListSetScroll(list, 48)
    list = messageListSelect(list, 3)
    let sel = messageListSelectedMessage(list)

    let root = view(0, 0, winW, winH, iceWindowBg(dark))
    let reading = view(rx, 0, rw, winH, iceRaised(dark))
    reading = addSubview(reading, view(0, 0, rw, 44, iceBorder(dark)))
    reading = addSubview(reading, view(16, 60, rw - 32, 140, iceSurface(dark)))
    if messageUnread(sel) == 1 {
        reading = addSubview(reading, view(16, 60, 4, 140, iceAccent(dark)))
    }
    root = addSubview(root, reading)
    root = addSubview(root, messageListBuild(list, dark))
    let folderPane = view(0, 0, fw, winH, iceSurface(dark))
    folderPane = addSubview(folderPane, folderListBuild(folders, 0, 0, fw, 32, dark))
    root = addSubview(root, folderPane)

    let s = surface(winW, winH)
    viewDisplayRect(root, s, 0, 0)

    print("KapsuleUI mail demo")
    print("window: " + winW + "x" + winH + " dark=" + dark)
    print("panes: folders=" + fw + " list=" + lw + " reading=" + rw + " (sum=" + (fw + lw + rw) + ")")

    let fi = 0
    let folderLine = ""
    while fi < folderListCount(folders) {
        if fi > 0 { folderLine = folderLine + " " }
        folderLine = folderLine + folderName(folderAt(folders, fi)) + "(" + folderUnread(folderAt(folders, fi)) + ")"
        fi += 1
    }
    print("folders: " + folderLine + " total=" + folderListUnread(folders))
    print("list: " + messageListCount(list) + " messages rowH=" + messageListRowHeight(list) + " scroll=" + messageListScroll(list) + " window=[" + messageListFirstRow(list) + "," + messageListEndRow(list) + ") visible=" + messageListVisibleRows(list))
    print("selected: [" + messageId(sel) + "] " + messageSender(sel) + " - " + messageSubject(sel) + " unread=" + messageUnread(sel))

    demoCheck("pane widths tile the window", fw + lw + rw == winW)
    demoCheck("list source count", messageListCount(list) == 24)
    demoCheck("list window is virtualized", messageListVisibleRows(list) == 14 && messageListVisibleRows(list) < messageListCount(list))
    demoCheck("inbox badge derives from source", folderUnread(folderFind(folders, "Inbox")) == messageSourceUnreadInFolder(src, "Inbox"))
    demoCheck("inbox badge is 5", folderUnread(folderFind(folders, "Inbox")) == 5)
    demoCheck("folder pane painted", surfacePixel(s, 10, 300) == iceSurface(dark))
    demoCheck("reading pane painted", surfacePixel(s, rx + 5, 300) == iceRaised(dark))
    demoCheck("reading header painted", surfacePixel(s, rx + 5, 10) == iceBorder(dark))
    demoCheck("list read row painted", surfacePixel(s, fw + 20, 55) == iceSurface(dark))
    demoCheck("list selected row painted", surfacePixel(s, fw + 20, 29) == iceSelection(dark))
    demoCheck("list unread dot painted", surfacePixel(s, fw + 10, 35) == iceAccent(dark))
    demoCheck("folder badge painted", surfacePixel(s, 230, 12) == iceAccent(dark))

    print("surface map ('.' surface, '-' raised, '=' selection, '#' accent, '|' border):")
    printSurfaceMap(s, winW, winH)

    // ── Thread and grouped view ────────────────────────────
    let threads = threadList(src)
    print("threads: " + groupListCount(threads) + " groups, unread=" + groupUnreadTotal(threads) + ", first=" + groupLabel(groupAt(threads, 0)) + " x" + groupCount(groupAt(threads, 0)) + " idx=" + groupIndexes(groupAt(threads, 0)))

    let tv = groupListVirtual(threads, 0, 0, 240, 160, 24, 0, 0, dark)
    let ts = surface(240, 160)
    viewDisplayRect(tv, ts, 0, 0)
    demoCheck("thread count", groupListCount(threads) == 21)
    demoCheck("thread unread total", groupUnreadTotal(threads) == 7)
    demoCheck("thread re: merged", groupCount(groupAt(threads, 0)) == 2)
    demoCheck("thread list virtualized", subviewCount(tv) == 7)
    demoCheck("thread virtual first row", toInt(viewTag(subviewAt(tv, 0))) == 1)
    let tvScrolled = groupListVirtual(threads, 0, 0, 240, 160, 24, 24, 0, dark)
    demoCheck("thread virtual scrolled", subviewCount(tvScrolled) == 7 && toInt(viewTag(subviewAt(tvScrolled, 0))) == 2)
    demoCheck("thread row painted", surfacePixel(ts, 10, 40) == iceSurface(dark))
    demoCheck("thread badge painted", surfacePixel(ts, 220, 8) == iceAccent(dark))

    print("thread map (first 6 groups):")
    printSurfaceMap(ts, 240, 160)

    // ── Compose window: token field + compose + search ────
    let contacts = fakeContacts()
    let tf = tokenFieldSetInput(twoTokens(), "sa", contacts)
    let comp = compose()
    comp = composeSetTo(comp, "ava@example.com")
    comp = composeSetSubject(comp, "Re: Design review notes")
    comp = composeSetBody(comp, "Looks good - landing slice 1.")
    comp = composeSetStyle(comp, "bold")
    comp = composeInsert(comp, " Two nits in the diff.")
    comp = composeAddAttachment(comp, "mockup.png")

    let search = searchControl()
    search = searchSetQuery(search, "patch")
    search = searchAddChip(search, "unread", "Unread", "unread", "1")
    search = searchAddChip(search, "inbox", "Inbox", "folder", "Inbox")
    search = searchToggleChip(search, "unread")

    let panelW = 560
    let panelH = 384
    let panel = view(0, 0, panelW, panelH, iceWindowBg(dark))
    panel = addSubview(panel, searchView(search, src, 0, 320, panelW, dark))
    panel = addSubview(panel, composeView(comp, 0, 60, panelW, dark))
    panel = addSubview(panel, tokenFieldView(tf, 0, 0, panelW, dark))

    let ps = surface(panelW, panelH)
    viewDisplayRect(panel, ps, 0, 0)

    print("compose: body=[" + composeBody(comp) + "] cursor=" + composeCursor(comp) + " spans=[" + composeSpans(comp) + "] attachments=" + composeAttachmentCount(comp) + " valid=" + composeValid(comp))
    print("token field: tokens=" + tokenFieldTokens(tf) + " suggestions=" + tokenFieldSuggestionCount(tf) + " height=" + tokenFieldViewHeight(tf))
    print("search: query=[" + searchQuery(search) + "] chips=" + searchChipCount(search) + " results=" + searchResultCount(search, src))

    demoCheck("compose valid", composeValid(comp) == 1)
    demoCheck("compose span recorded", composeSpans(comp) != "")
    demoCheck("compose attachment", composeAttachmentCount(comp) == 1)
    demoCheck("token field tokens", tokenFieldCount(tf) == 2)
    demoCheck("token field suggestion", tokenFieldSuggestionCount(tf) == 1)
    demoCheck("token field height", tokenFieldViewHeight(tf) == 60)
    demoCheck("search results", searchResultCount(search, src) == 1)

    demoCheck("token chip painted", surfacePixel(ps, 10, 12) == iceRaised(dark))
    demoCheck("token suggestion painted", surfacePixel(ps, 10, 48) == iceSelection(dark))
    demoCheck("compose header painted", surfacePixel(ps, 200, 70) == iceRaised(dark))
    demoCheck("compose attachment painted", surfacePixel(ps, 10, 305) == iceRaised(dark))
    demoCheck("search active chip painted", surfacePixel(ps, 10, 355) == iceAccent(dark))
    demoCheck("search inactive chip painted", surfacePixel(ps, 75, 355) == iceRaised(dark))
    demoCheck("search badge painted", surfacePixel(ps, 540, 330) == iceAccent(dark))

    print("control panel map (token field | compose | search):")
    printSurfaceMap(ps, panelW, panelH)

    // ── Swipe actions on a thread row ──────────────────────
    let sw = swipeList(mailboxSource(fakeMailbox()), "thread", 24, 300)
    sw = swipeOpen(sw, 0)
    let swView = swipeListBuild(sw, 0, 0, dark)
    let swS = surface(300, 160)
    viewDisplayRect(swView, swS, 0, 0)
    let swOpenBefore = swipeOpenIndex(sw)
    let swOffsetBefore = swipeOffset(sw)
    let swAfter = swipePerform(sw, "read")
    print("swipe: actions=" + swipeActionCount(swipeActions(sw)) + " strip=" + swipeTotalActionWidth(sw) + " open=" + swOpenBefore + " offset=" + swOffsetBefore + " log=" + swipeLog(swAfter) + " sourceUnread=" + messageSourceUnread(swipeSource(swAfter)))
    demoCheck("swipe action strip", swipeTotalActionWidth(sw) == 192)
    demoCheck("swipe row open", swOpenBefore == 0 && swOffsetBefore == 192)
    demoCheck("swipe content shifted", viewWidth(findByTag(swView, 100)) == 108)
    demoCheck("swipe action views", findByTag(swView, 200) != "" && findByTag(swView, 202) != "")
    demoCheck("swipe read logged", swipeLog(swAfter) == "0:read")
    demoCheck("swipe read cleared thread", groupUnread(groupFind(swipeGroups(swAfter), "design review notes")) == 0)
    demoCheck("swipe action painted", surfacePixel(swS, 120, 12) == iceAccent(dark) && surfacePixel(swS, 250, 12) == colorRGB(190, 70, 70))
    print("swipe map (open thread row with Read | Archive | Trash):")
    printSurfaceMap(swS, 300, 160)

    print("demo-ok")
}
