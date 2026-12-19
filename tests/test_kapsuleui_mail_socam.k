// Adapter tests for the Socam IMAP-backed message source.
//
// Verifies the Socam adapter (src/socam/socam_mail.k) satisfies the
// KapsuleUI message-source interface (k:kapsuleui/mail) using the real IMAP
// client against the local fake IMAP server, and that it is swap-equivalent
// with the memory adapter so the mail controls need no changes.
//
// Run: KRYPTON_ROOT=$PWD kcc tests/test_kapsuleui_mail_socam.k -o /tmp/test_src_socam && PORT=<fake> /tmp/test_src_socam

import "k:kapsuleui/mail"
import "../../socam/src/socam/socam_mail.k"

func check(name, cond) {
    if cond {
        print("[PASS] " + name)
    } else {
        print("[FAIL] " + name)
        exit("1")
    }
}

func freshMem() {
    emit mailboxSource(fakeMailbox())
}

func freshImap() {
    emit imapMessageSource("127.0.0.1", trim(environ("PORT")), "user", "pass")
}

just run {
    print("Socam IMAP-backed message source adapter")
    // ── Interface over the IMAP adapter ────────────────────────
    check("imap kind", sourceKind(freshImap()) == "imap")
    check("imap count", sourceCount(freshImap()) == 24)
    check("imap folders", sourceFolders(freshImap()) == "Inbox,Archive,Sent,Drafts,Trash")
    check("imap messages in folder", messageSourceCount(sourceMessages(freshImap(), "Archive")) == 5)
    check("imap messages all", messageSourceCount(sourceMessages(freshImap(), "")) == 24)
    check("imap messages empty folder", messageSourceCount(sourceMessages(freshImap(), "Nope")) == 0)
    check("imap message by id", messageSubject(sourceMessageById(freshImap(), "m02")) == "Re: patch set v3")
    check("imap message by id miss", sourceMessageById(freshImap(), "nope") == "")
    check("imap at is ordered", messageId(sourceAt(freshImap(), 0)) == "m01" && messageId(sourceAt(freshImap(), 23)) == "m24")
    check("imap unread", sourceUnread(freshImap()) == 7)
    check("imap unread in folder", sourceUnreadInFolder(freshImap(), "Inbox") == 5)
    check("imap mark read", sourceUnread(sourceMarkRead(freshImap(), "m01", 0)) == 6)
    check("imap mark read record", messageUnread(sourceMessageById(sourceMarkRead(freshImap(), "m01", 0), "m01")) == 0)
    check("imap mark unread", sourceUnread(sourceMarkRead(sourceMarkRead(freshImap(), "m01", 0), "m01", 1)) == 7)
    check("imap mark unknown id", sourceUnread(sourceMarkRead(freshImap(), "nope", 0)) == 7)
    check("imap move", messageFolder(sourceMessageById(sourceMove(freshImap(), "m01", "Archive"), "m01")) == "Archive")
    check("imap move unread follows", sourceUnreadInFolder(sourceMove(freshImap(), "m01", "Archive"), "Archive") == 3)
    check("imap move unknown id", sourceCount(sourceMove(freshImap(), "nope", "Archive")) == 24)

    // ── Swap equivalence: IMAP adapter in place of memory adapter ──
    let ml = messageListSetScroll(messageList(0, 0, 300, 240, 20, freshMem()), 48)
    let il = messageListSetScroll(messageList(0, 0, 300, 240, 20, freshImap()), 48)
    check("swap list first row", messageListFirstRow(ml) == messageListFirstRow(il))
    check("swap list end row", messageListEndRow(ml) == messageListEndRow(il))
    check("swap list visible rows", messageListVisibleRows(ml) == 13 && messageListVisibleRows(il) == 13)
    check("swap list selected message", messageId(messageListSelectedMessage(messageListSelect(ml, 5))) == messageId(messageListSelectedMessage(messageListSelect(il, 5))))
    check("swap thread count", groupListCount(threadList(freshMem())) == groupListCount(threadList(freshImap())))
    check("swap thread unread", groupUnreadTotal(threadList(freshMem())) == groupUnreadTotal(threadList(freshImap())))
    check("swap folder groups", groupListCount(groupMessages(freshMem(), "folder")) == groupListCount(groupMessages(freshImap(), "folder")))
    check("swap search results", searchResultCount(searchSetQuery(searchControl(), "patch"), freshMem()) == searchResultCount(searchSetQuery(searchControl(), "patch"), freshImap()))
    check("swap search count value", searchResultCount(searchSetQuery(searchControl(), "patch"), freshImap()) == 3)
    check("swap inbox badge", folderUnread(folderFind(folderListForSource(freshMem(), "Inbox"), "Inbox")) == folderUnread(folderFind(folderListForSource(freshImap(), "Inbox"), "Inbox")))

    let swMem = swipePerform(swipeOpen(swipeList(freshMem(), "thread", 24, 300), 0), "read")
    let swImap = swipePerform(swipeOpen(swipeList(freshImap(), "thread", 24, 300), 0), "read")
    check("swap swipe log", swipeLog(swMem) == swipeLog(swImap))
    check("swap swipe source unread", sourceUnread(swipeSource(swMem)) == sourceUnread(swipeSource(swImap)))
    check("swap swipe unread value", sourceUnread(swipeSource(swImap)) == 6)
    check("swap swipe groups unread", groupUnread(groupFind(swipeGroups(swMem), "design review notes")) == groupUnread(groupFind(swipeGroups(swImap), "design review notes")))

    print("[PASS] kapsuleui mail socam adapter")
}
