// Unit tests for KapsuleUI mail controls, Slice 2 (k:kapsuleui/mail):
// thread/grouped views, rich compose/edit, address token field with
// autocomplete, and search with filter chips.
// Run: KRYPTON_ROOT=$PWD kcc tests/test_kapsuleui_mail_slice2.k -o /tmp/test_mail2 --fast && /tmp/test_mail2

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

// Fresh base for each scenario: control values alias, so never reuse one
// after passing it to an updating function.
func composeHello() {
    emit composeInsert(compose(), "Hello")
}

func composeTwoAttachments() {
    let c = compose()
    c = composeAddAttachment(c, "notes.txt")
    c = composeAddAttachment(c, "photo.png")
    emit c
}

func tokenFieldTwo() {
    let tf = tokenField()
    tf = tokenFieldAdd(tf, "ava@example.com")
    tf = tokenFieldAdd(tf, "sam@example.com")
    emit tf
}

just run {
    print("KapsuleUI mail controls (slice 2)")

    let mb = fakeMailbox()
    let src = mailboxSource(mb)

    // ── Thread and grouped views ────────────────────────────
    check("thread key strips re", threadKey(message("x", "", "Re: Hello", "", "", "", "", 0)) == "hello")
    check("thread key strips fwd re", threadKey(message("x", "", "Fwd: Re: Hello", "", "", "", "", 0)) == "hello")
    check("thread key strips fw", threadKey(message("x", "", "FW: Hello", "", "", "", "", 0)) == "hello")
    check("thread key trims and lowercases", threadKey(message("x", "", "  RE:Hello ", "", "", "", "", 0)) == "hello")
    check("thread key empty subject", threadKey(message("x", "", "", "", "", "", "", 0)) == "(no subject)")

    let threads = threadList(src)
    check("thread count", groupListCount(threads) == 21)
    check("thread unread total", groupUnreadTotal(threads) == 7)
    let t0 = groupAt(threads, 0)
    check("thread first key", groupKey(t0) == "design review notes")
    check("thread first label keeps case", groupLabel(t0) == "Design review notes")
    check("thread first count", groupCount(t0) == 2)
    check("thread first unread", groupUnread(t0) == 1)
    check("thread first indexes", groupIndexes(t0) == "0,17")
    check("thread first range", groupFirst(t0) == 0 && groupLast(t0) == 17)
    let tp = groupFind(threads, "patch set v3")
    check("thread re: merged", groupCount(tp) == 2 && groupIndexes(tp) == "1,18")
    let tl = groupFind(threads, "lunch friday?")
    check("thread read group unread", groupUnread(tl) == 0)
    check("thread find miss", groupFind(threads, "nope") == "")

    let bySender = groupMessages(src, "sender")
    check("group by sender count", groupListCount(bySender) == 14)
    check("group by sender first", groupKey(groupAt(bySender, 0)) == "Ava Chen" && groupCount(groupAt(bySender, 0)) == 2)
    let byFolder = groupMessages(src, "folder")
    check("group by folder count", groupListCount(byFolder) == 5)
    check("group by folder first", groupKey(groupAt(byFolder, 0)) == "Inbox" && groupCount(groupAt(byFolder, 0)) == 12)
    check("group by folder unread", groupUnread(groupFind(byFolder, "Inbox")) == 5)

    let toggled = groupToggle(threads, groupKey(t0))
    check("group toggle expands", groupExpanded(groupAt(toggled, 0)) == 1)
    check("group toggle collapses", groupExpanded(groupAt(groupToggle(toggled, groupKey(t0)), 0)) == 0)
    check("group toggle miss", groupListCount(groupToggle(threads, "nope")) == 21)

    let filtered = messageSourceFilter(src, groupIndexes(t0))
    check("thread source filter count", messageSourceCount(filtered) == 2)
    check("thread source filter ids", messageId(messageSourceAt(filtered, 0)) == "m01" && messageId(messageSourceAt(filtered, 1)) == "m18")
    check("thread source filter leaves original", messageSourceCount(src) == 24)
    check("thread source filter empty", messageSourceCount(messageSourceFilter(src, "")) == 0)

    let grow = groupRowView(t0, 0, 0, 0, 220, 24, 1)
    check("group row tag", toInt(viewTag(grow)) == 1)
    check("group row children", subviewCount(grow) == 2)
    check("group row count chip head", toInt(viewTag(subviewAt(grow, 0))) == 102)
    check("group row unread badge", toInt(viewTag(subviewAt(grow, 1))) == 1)
    let grow1 = groupRowView(groupFind(threads, "trip photos"), 5, 0, 0, 220, 24, 1)
    check("group row single read no children", subviewCount(grow1) == 0)
    let gbox = groupListBuild(threads, 0, 0, 200, 24, 1)
    check("group list build rows", subviewCount(gbox) == 21)
    check("group list build height", viewHeight(gbox) == 504)
    check("group list build head", toInt(viewTag(subviewAt(gbox, 0))) == 1)

    // ── Rich compose and edit control ──────────────────────
    let c = compose()
    check("compose starts empty", composeTo(c) == "" && composeSubject(c) == "" && composeBody(c) == "")
    check("compose starts clean", composeCursor(c) == 0 && composeStyle(c) == "plain" && composeDirty(c) == 0)
    check("compose starts no spans", composeSpans(c) == "" && composeAttachmentCount(c) == 0)
    check("compose starts no history", composeUndoDepth(c) == 0 && composeRedoDepth(c) == 0)

    c = composeInsert(c, "Hello")
    check("compose insert body", composeBody(c) == "Hello")
    check("compose insert cursor", composeCursor(c) == 5)
    check("compose insert dirty", composeDirty(c) == 1)
    check("compose insert undo depth", composeUndoDepth(c) == 1)

    check("compose cursor clamps high", composeCursor(composeSetCursor(composeHello(), 999)) == 5)
    check("compose cursor clamps low", composeCursor(composeSetCursor(composeHello(), 0 - 9)) == 0)
    check("compose cursor moves", composeCursor(composeMoveCursor(composeHello(), 0 - 2)) == 3)
    check("compose cursor move clamps", composeCursor(composeMoveCursor(composeHello(), 0 - 99)) == 0)

    let mid = composeInsert(composeSetCursor(c, 2), "XY")
    check("compose insert at cursor", composeBody(mid) == "HeXYllo")
    check("compose insert cursor advances", composeCursor(mid) == 4)

    let styled = composeInsert(composeSetStyle(composeSetCursor(mid, 4), "bold"), " bold")
    check("compose span recorded", composeSpans(styled) == "4,9,1")
    check("compose span at inside", composeSpanAt(styled, 5) == "bold")
    check("compose span at before", composeSpanAt(styled, 2) == "plain")
    check("compose span at end is plain", composeSpanAt(styled, 9) == "plain")
    check("compose style current", composeStyle(styled) == "bold")
    check("compose toggle style off", composeStyle(composeToggleStyle(styled, "bold")) == "plain")
    check("compose toggle style on", composeStyle(composeToggleStyle(composeToggleStyle(styled, "bold"), "italic")) == "italic")

    let shifted = composeInsert(composeSetStyle(composeSetCursor(styled, 0), "plain"), "Say: ")
    check("compose insert shifts span", composeSpans(shifted) == "9,14,1")
    check("compose shifted span at", composeSpanAt(shifted, 10) == "bold")
    check("compose shifted body", composeBody(shifted) == "Say: HeXY boldllo")

    let del = composeDelete(composeSetCursor(shifted, 0))
    check("compose forward delete body", composeBody(del) == "ay: HeXY boldllo")
    check("compose forward delete span", composeSpans(del) == "8,13,1")

    let bs = composeBackspace(composeSetCursor(del, 5))
    check("compose backspace body", composeBody(bs) == "ay: eXY boldllo")
    check("compose backspace cursor", composeCursor(bs) == 4)
    check("compose backspace span", composeSpans(bs) == "7,12,1")
    check("compose backspace at zero no-op", composeBody(composeBackspace(composeSetCursor(bs, 0))) == "ay: eXY boldllo")

    let beforeUndo = composeBody(bs)
    let edited = composeInsert(bs, "Z")
    let afterUndo = composeBody(edited)
    let undone = composeUndo(edited)
    check("compose undo body", composeBody(undone) == beforeUndo)
    check("compose undo cursor", composeCursor(undone) == composeCursor(bs))
    check("compose undo fed redo", composeRedoDepth(undone) == 1)
    let redone = composeRedo(undone)
    check("compose redo body", composeBody(redone) == afterUndo)
    check("compose redo consumed", composeRedoDepth(redone) == 0)
    check("compose undo at empty stack", composeBody(composeUndo(compose())) == "")

    let replaced = composeSetBody(composeInsert(c, "old"), "new body")
    check("compose set body", composeBody(replaced) == "new body")
    check("compose set body cursor", composeCursor(replaced) == 8)
    check("compose set body clears spans", composeSpans(replaced) == "")

    check("compose error no recipient", composeError(compose()) == "Add at least one recipient")
    check("compose error no subject", composeError(composeSetTo(compose(), "a@example.com")) == "Add a subject")
    check("compose error no body", composeError(composeSetSubject(composeSetTo(compose(), "a@example.com"), "Hi")) == "Write a message")
    check("compose valid", composeValid(composeSetBody(composeSetSubject(composeSetTo(compose(), "a@example.com"), "Hi"), "Text")) == 1)
    check("compose invalid", composeValid(compose()) == 0)

    let att = composeAddAttachment(composeAddAttachment(composeAddAttachment(compose(), "notes.txt"), "photo.png"), "notes.txt")
    check("compose attachments dedupe", composeAttachments(att) == "notes.txt,photo.png")
    check("compose attachment count", composeAttachmentCount(att) == 2)
    check("compose attachment remove", composeAttachments(composeRemoveAttachment(composeTwoAttachments(), "notes.txt")) == "photo.png")
    check("compose attachment remove miss", composeAttachments(composeRemoveAttachment(composeTwoAttachments(), "nope")) == "notes.txt,photo.png")
    check("compose attachment empty name", composeAttachmentCount(composeAddAttachment(compose(), "")) == 0)

    let draft = composeToMessage(composeSetBody(composeSetSubject(composeSetTo(compose(), "a@example.com"), "Draft subject"), "01234567890123456789012345678901234567890123456789"))
    check("compose draft id", messageId(draft) == "draft")
    check("compose draft folder", messageFolder(draft) == "Drafts")
    check("compose draft sender", messageSender(draft) == "Me")
    check("compose draft subject", messageSubject(draft) == "Draft subject")
    check("compose draft preview truncated", len(messagePreview(draft)) == 40)
    check("compose draft unread", messageUnread(draft) == 0)

    let cv = composeView(composeAddAttachment(composeAddAttachment(composeSetSubject(composeSetTo(compose(), "a@example.com"), "Hi"), "a.txt"), "b.txt"), 0, 0, 400, 1)
    check("compose view height", viewHeight(cv) == 284)
    check("compose view rows", subviewCount(cv) == 8)
    check("compose view to row", findByTag(cv, 1) != "" && subviewCount(findByTag(cv, 1)) == 1)
    check("compose view cc empty", subviewCount(findByTag(cv, 2)) == 0)
    check("compose view subject row", subviewCount(findByTag(cv, 4)) == 1)
    check("compose view body", findByTag(cv, 5) != "")
    check("compose view caret", findByTag(cv, 50) != "")
    check("compose view toolbar", findByTag(cv, 6) != "")
    check("compose view attachment chips", findByTag(cv, 10) != "" && findByTag(cv, 11) != "")
    check("compose view caret clamps", viewX(findByTag(composeView(composeSetCursor(composeInsert(compose(), "123456789012345678901234567890123456789012345678901234567890"), 60), 0, 0, 100, 1), 50)) == 98)

    // ── Address token field with autocomplete ──────────────
    let contacts = fakeContacts()
    check("contact list count", contactListCount(contacts) == 6)
    check("contact first", contactName(contactAt(contacts, 0)) == "Ava Chen" && contactAddress(contactAt(contacts, 0)) == "ava@example.com")
    check("contact find by address", contactName(contactFindByAddress(contacts, "sam@example.com")) == "Sam Lee")
    check("contact find miss", contactFindByAddress(contacts, "nope@example.com") == "")

    let tf = tokenField()
    check("token field starts empty", tokenFieldCount(tf) == 0 && tokenFieldInput(tf) == "" && tokenFieldSuggestionCount(tf) == 0)
    check("token autocomplete address prefix", tokenFieldSuggestionCount(tokenFieldSetInput(tokenField(), "av", contacts)) == 1)
    check("token autocomplete top", tokenFieldSuggestionAt(tokenFieldSetInput(tokenField(), "av", contacts), 0) == "ava@example.com")
    check("token autocomplete case insensitive", tokenFieldSuggestionCount(tokenFieldSetInput(tokenField(), "AV", contacts)) == 1)
    check("token autocomplete name prefix", tokenFieldSuggestionAt(tokenFieldSetInput(tokenField(), "pri", contacts), 0) == "priya@example.com")
    check("token autocomplete empty query", tokenFieldSuggestionCount(tokenFieldSetInput(tokenField(), "", contacts)) == 0)
    check("token autocomplete no match", tokenFieldSuggestionCount(tokenFieldSetInput(tokenField(), "zzz", contacts)) == 0)

    let accepted = tokenFieldAccept(tokenFieldSetInput(tokenField(), "av", contacts))
    check("token accept adds token", tokenFieldTokens(accepted) == "ava@example.com")
    check("token accept clears input", tokenFieldInput(accepted) == "" && tokenFieldSuggestionCount(accepted) == 0)
    let two = tokenFieldAccept(tokenFieldSetInput(tokenFieldAdd(tokenField(), "ava@example.com"), "sa", contacts))
    check("token accept second", tokenFieldTokens(two) == "ava@example.com,sam@example.com")
    check("token count", tokenFieldCount(two) == 2)
    check("token dedupe", tokenFieldCount(tokenFieldAdd(tokenFieldTwo(), "ava@example.com")) == 2)
    check("token remove last", tokenFieldTokens(tokenFieldRemoveLast(tokenFieldTwo())) == "ava@example.com")
    check("token remove", tokenFieldTokens(tokenFieldRemove(tokenFieldTwo(), "ava@example.com")) == "sam@example.com")
    check("token remove miss", tokenFieldTokens(tokenFieldRemove(tokenFieldTwo(), "nope")) == "ava@example.com,sam@example.com")
    check("token commit raw", tokenFieldTokens(tokenFieldCommit(tokenFieldSetInput(tokenField(), "raw@example.com", contacts))) == "raw@example.com")
    check("token commit empty input no-op", tokenFieldCount(tokenFieldCommit(tokenField())) == 0)

    let many = ""
    let ci = 0
    while ci < 7 {
        many = contactListAppend(many, contact("A" + ci, "a" + ci + "@example.com"))
        ci += 1
    }
    check("token suggestions capped", tokenFieldSuggestionCount(tokenFieldSetInput(tokenField(), "a", many)) == 5)

    let tfv = tokenFieldView(tokenFieldSetInput(tokenFieldTwo(), "sa", contacts), 0, 0, 400, 1)
    check("token view height", viewHeight(tfv) == 60)
    check("token view children", subviewCount(tfv) == 4)
    check("token view chip 0", viewX(findByTag(tfv, 1)) == 8 && viewWidth(findByTag(tfv, 1)) == 90)
    check("token view chip 1", viewX(findByTag(tfv, 2)) == 102)
    check("token view caret", viewX(findByTag(tfv, 90)) == 210)
    check("token view popup", findByTag(tfv, 100) != "" && findByTag(tfv, 101) == "")
    check("token view no popup when empty", subviewCount(tokenFieldView(tokenFieldTwo(), 0, 0, 400, 1)) == 3)

    // ── Search control with filter chips ───────────────────
    let s = searchControl()
    check("search starts empty", searchQuery(s) == "" && searchChipCount(s) == 0)
    s = searchAddChip(s, "unread", "Unread", "unread", "1")
    s = searchAddChip(s, "inbox", "Inbox", "folder", "Inbox")
    check("search chip count", searchChipCount(s) == 2)
    check("search chip order", searchChipKey(searchChipAt(s, 0)) == "unread" && searchChipKey(searchChipAt(s, 1)) == "inbox")
    check("search chip fields", searchChipField(searchChipFind(s, "unread")) == "unread" && searchChipValue(searchChipFind(s, "inbox")) == "Inbox")
    check("search chips start inactive", searchChipIsActive(s, "unread") == 0 && searchChipIsActive(s, "inbox") == 0)
    check("search toggle activates", searchChipIsActive(searchToggleChip(s, "unread"), "unread") == 1)
    check("search toggle deactivates", searchChipIsActive(searchToggleChip(searchToggleChip(searchAddChip(searchControl(), "unread", "Unread", "unread", "1"), "unread"), "unread"), "unread") == 0)
    check("search toggle miss", searchChipCount(searchToggleChip(s, "nope")) == 2)

    check("search all results", searchResultCount(searchControl(), src) == 24)
    let sq = searchSetQuery(searchControl(), "patch")
    check("search query results", searchResultCount(sq, src) == 3)
    check("search query first result", searchResultAt(sq, src, 0) == 1)
    check("search query last result", searchResultAt(sq, src, 2) == 18)
    check("search query case insensitive", searchResultCount(searchSetQuery(searchControl(), "PATCH"), src) == 3)
    check("search query body match", searchResultCount(searchSetQuery(searchControl(), "three-pane mock"), src) == 1)
    check("search no results", searchResultCount(searchSetQuery(searchControl(), "zzz"), src) == 0)
    check("search no result at", searchResultAt(searchSetQuery(searchControl(), "zzz"), src, 0) == 0 - 1)

    let sUnread = searchToggleChip(searchAddChip(searchControl(), "unread", "Unread", "unread", "1"), "unread")
    check("search unread chip results", searchResultCount(sUnread, src) == 7)
    let sQUnread = searchToggleChip(searchAddChip(searchSetQuery(searchControl(), "patch"), "unread", "Unread", "unread", "1"), "unread")
    check("search query and chip", searchResultCount(sQUnread, src) == 1)
    let sQInbox = searchToggleChip(searchAddChip(searchSetQuery(searchControl(), "patch"), "inbox", "Inbox", "folder", "Inbox"), "inbox")
    check("search query and inbox chip", searchResultCount(sQInbox, src) == 1)
    check("search chip toggle off restores", searchResultCount(searchToggleChip(sQUnread, "unread"), src) == 3)

    let svState = searchControl()
    svState = searchSetQuery(svState, "patch")
    svState = searchAddChip(svState, "unread", "Unread", "unread", "1")
    svState = searchAddChip(svState, "inbox", "Inbox", "folder", "Inbox")
    svState = searchToggleChip(svState, "unread")
    let sv = searchView(svState, src, 0, 0, 400, 1)
    check("search view height", viewHeight(sv) == 64)
    check("search view field", findByTag(sv, 1) != "")
    check("search view caret", viewX(findByTag(sv, 2)) == 43)
    check("search view chip tags", findByTag(sv, 10) != "" && findByTag(sv, 11) != "")
    check("search view active chip accent", viewBg(findByTag(sv, 10)) == iceAccent(1))
    check("search view inactive chip raised", viewBg(findByTag(sv, 11)) == iceRaised(1))
    check("search view badge", toInt(viewTag(findByTag(sv, 200))) == 200 && viewWidth(findByTag(sv, 200)) == 15)
    check("search view badge accent", viewBg(findByTag(sv, 200)) == iceAccent(1))

    print("[PASS] kapsuleui mail slice 2")
}
