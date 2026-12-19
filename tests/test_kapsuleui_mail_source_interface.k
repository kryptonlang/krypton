// Adapter tests for the KapsuleUI message-source interface
// (k:kapsuleui/mail): the five mail operations, the table adapter, and
// swapping a second source shape in behind the same controls.
// Run: KRYPTON_ROOT=$PWD kcc tests/test_kapsuleui_mail_source_interface.k -o /tmp/test_srcif --fast && /tmp/test_srcif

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

// Fresh values per scenario: sources alias, so never reuse one after an
// updating call.
func freshMem() {
    emit mailboxSource(fakeMailbox())
}
func freshTable() {
    emit tableSourceFromSource(mailboxSource(fakeMailbox()))
}
func distinctTable() {
    let t = tableMessageSource("Inbox,Work")
    t = tableMessageSourceAdd(t, message("t1", "Alpha", "Hello", "p1", "body one", "t", "Inbox", 1))
    t = tableMessageSourceAdd(t, message("t2", "Beta", "Status", "p2", "body two", "t", "Work", 1))
    t = tableMessageSourceAdd(t, message("t3", "Gamma", "Hello", "p3", "body three", "t", "Inbox", 0))
    emit t
}

just run {
    print("KapsuleUI message source interface")

    // ── Interface over the original memory adapter ─────────
    check("memory kind", sourceKind(freshMem()) == "memory")
    check("memory count", sourceCount(freshMem()) == 24)
    check("memory folders", sourceFolders(freshMem()) == "Inbox,Archive,Sent,Drafts,Trash")
    check("memory messages in folder", messageSourceCount(sourceMessages(freshMem(), "Archive")) == 5)
    check("memory messages all", messageSourceCount(sourceMessages(freshMem(), "")) == 24)
    check("memory messages empty folder", messageSourceCount(sourceMessages(freshMem(), "Nope")) == 0)
    check("memory message by id", messageSubject(sourceMessageById(freshMem(), "m02")) == "Re: patch set v3")
    check("memory message by id miss", sourceMessageById(freshMem(), "nope") == "")
    check("memory at is ordered", messageId(sourceAt(freshMem(), 0)) == "m01" && messageId(sourceAt(freshMem(), 23)) == "m24")
    check("memory unread", sourceUnread(freshMem()) == 7)
    check("memory unread in folder", sourceUnreadInFolder(freshMem(), "Inbox") == 5)

    check("memory mark read", sourceUnread(sourceMarkRead(freshMem(), "m01", 0)) == 6)
    check("memory mark read record", messageUnread(sourceMessageById(sourceMarkRead(freshMem(), "m01", 0), "m01")) == 0)
    check("memory mark unread", sourceUnread(sourceMarkRead(sourceMarkRead(freshMem(), "m01", 0), "m01", 1)) == 7)
    check("memory mark unknown id", sourceUnread(sourceMarkRead(freshMem(), "nope", 0)) == 7)
    check("memory move", messageFolder(sourceMessageById(sourceMove(freshMem(), "m01", "Archive"), "m01")) == "Archive")
    check("memory move unread follows", sourceUnreadInFolder(sourceMove(freshMem(), "m01", "Archive"), "Archive") == 3)
    check("memory move unknown id", sourceCount(sourceMove(freshMem(), "nope", "Archive")) == 24)

    // ── Second adapter: id-indexed table ───────────────────
    check("table kind", sourceKind(freshTable()) == "table")
    check("table count", sourceCount(freshTable()) == 24)
    check("table ordered at head", messageId(sourceAt(freshTable(), 0)) == "m01")
    check("table ordered at tail", messageId(sourceAt(freshTable(), 23)) == "m24")
    check("table at out of range", sourceAt(freshTable(), 24) == "" && sourceAt(freshTable(), 0 - 1) == "")
    check("table folders", sourceFolders(freshTable()) == "Inbox,Archive,Sent,Drafts,Trash")
    check("table messages in folder", messageSourceCount(sourceMessages(freshTable(), "Archive")) == 5)
    check("table message by id", messageSubject(sourceMessageById(freshTable(), "m13")) == "KapsuleUI docs")
    check("table message by id miss", sourceMessageById(freshTable(), "nope") == "")
    check("table unread", sourceUnread(freshTable()) == 7)
    check("table unread in folder", sourceUnreadInFolder(freshTable(), "Archive") == 2)
    check("table mark read", sourceUnread(sourceMarkRead(freshTable(), "m01", 0)) == 6)
    check("table mark read record", messageUnread(sourceMessageById(sourceMarkRead(freshTable(), "m01", 0), "m01")) == 0)
    check("table mark unread", sourceUnread(sourceMarkRead(sourceMarkRead(freshTable(), "m01", 0), "m01", 1)) == 7)
    check("table mark unknown id", sourceUnread(sourceMarkRead(freshTable(), "nope", 0)) == 7)
    check("table move", messageFolder(sourceMessageById(sourceMove(freshTable(), "m01", "Archive"), "m01")) == "Archive")
    check("table move unread follows", sourceUnreadInFolder(sourceMove(freshTable(), "m01", "Archive"), "Archive") == 3)
    check("table move unknown id", sourceCount(sourceMove(freshTable(), "nope", "Archive")) == 24)

    // ── Swap equivalence: same data, two adapters, same controls ──
    let ml = messageListSetScroll(messageList(0, 0, 300, 240, 20, freshMem()), 48)
    let tl = messageListSetScroll(messageList(0, 0, 300, 240, 20, freshTable()), 48)
    check("swap list first row", messageListFirstRow(ml) == messageListFirstRow(tl))
    check("swap list end row", messageListEndRow(ml) == messageListEndRow(tl))
    check("swap list visible rows", messageListVisibleRows(ml) == 13 && messageListVisibleRows(tl) == 13)
    check("swap list selected message", messageId(messageListSelectedMessage(messageListSelect(ml, 5))) == messageId(messageListSelectedMessage(messageListSelect(tl, 5))))
    check("swap thread count", groupListCount(threadList(freshMem())) == groupListCount(threadList(freshTable())))
    check("swap thread unread", groupUnreadTotal(threadList(freshMem())) == groupUnreadTotal(threadList(freshTable())))
    check("swap thread count value", groupListCount(threadList(freshTable())) == 21)
    check("swap folder groups", groupListCount(groupMessages(freshMem(), "folder")) == groupListCount(groupMessages(freshTable(), "folder")))
    check("swap search results", searchResultCount(searchSetQuery(searchControl(), "patch"), freshMem()) == searchResultCount(searchSetQuery(searchControl(), "patch"), freshTable()))
    check("swap search count value", searchResultCount(searchSetQuery(searchControl(), "patch"), freshTable()) == 3)
    check("swap inbox badge", folderUnread(folderFind(folderListForSource(freshMem(), "Inbox"), "Inbox")) == folderUnread(folderFind(folderListForSource(freshTable(), "Inbox"), "Inbox")))

    let swMem = swipePerform(swipeOpen(swipeList(freshMem(), "thread", 24, 300), 0), "read")
    let swTab = swipePerform(swipeOpen(swipeList(freshTable(), "thread", 24, 300), 0), "read")
    check("swap swipe log", swipeLog(swMem) == swipeLog(swTab))
    check("swap swipe source unread", sourceUnread(swipeSource(swMem)) == sourceUnread(swipeSource(swTab)))
    check("swap swipe unread value", sourceUnread(swipeSource(swTab)) == 6)
    check("swap swipe groups unread", groupUnread(groupFind(swipeGroups(swMem), "design review notes")) == groupUnread(groupFind(swipeGroups(swTab), "design review notes")))

    // ── Distinct table dataset drives the controls ────────
    let t = distinctTable()
    check("distinct count", sourceCount(t) == 3)
    check("distinct folders", sourceFolders(t) == "Inbox,Work")
    check("distinct folder messages", messageSourceCount(sourceMessages(t, "Inbox")) == 2)
    check("distinct read by id", messageSender(sourceMessageById(t, "t2")) == "Beta")
    check("distinct unread", sourceUnread(t) == 2)
    check("distinct list visible", messageListVisibleRows(messageList(0, 0, 300, 240, 20, t)) == 3)
    check("distinct threads", groupListCount(threadList(t)) == 2)
    check("distinct thread merges subject", groupCount(groupAt(threadList(t), 0)) == 2)
    check("distinct search body", searchResultCount(searchSetQuery(searchControl(), "body two"), t) == 1)
    check("distinct search subject", searchResultCount(searchSetQuery(searchControl(), "hello"), t) == 2)
    check("distinct mark read", sourceUnread(sourceMarkRead(t, "t1", 0)) == 1)
    let moved = sourceMove(t, "t2", "Archive")
    check("distinct move folder", messageFolder(sourceMessageById(moved, "t2")) == "Archive")
    check("distinct move lists", messageSourceCount(sourceMessages(moved, "Archive")) == 1 && messageSourceCount(sourceMessages(moved, "Work")) == 0)
    check("distinct move keeps declared folders", sourceFolders(moved) == "Inbox,Work")

    let sw = swipePerform(swipeOpen(swipeList(distinctTable(), "thread", 24, 300), 0), "read")
    check("distinct swipe log", swipeLog(sw) == "0:read")
    check("distinct swipe unread", sourceUnread(swipeSource(sw)) == 1)

    print("[PASS] kapsuleui mail source interface")
}
