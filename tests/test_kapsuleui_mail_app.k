// End-to-end invariants for the assembled KapsuleUI mail app
// (k:kapsuleui/mail): open a folder, open a message, mark it read, watch the
// badge drop, and move a thread with a swipe - first on the memory adapter,
// then on the table adapter to prove the app is adapter-agnostic.
// Run: KRYPTON_ROOT=$PWD kcc tests/test_kapsuleui_mail_app.k -o /tmp/test_app --fast && /tmp/test_app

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

func freshApp() {
    emit mailApp(mailboxSource(fakeMailbox()), 900, 600)
}
func freshTableApp() {
    emit mailApp(mailboxSource(fakeMailboxTable()), 900, 600)
}

just run {
    print("KapsuleUI mail app end-to-end")

    // ── Boot: Inbox, no message open ────────────────────────
    let app = freshApp()
    check("app starts in Inbox", mailAppFolder(app) == "Inbox")
    check("app starts with seven unread", mailAppUnreadTotal(app) == 7)
    check("app Inbox badge", mailAppFolderUnread(app, "Inbox") == 5)
    check("app folder badges", folderListCount(mailAppFolders(app)) == 5)
    check("app Inbox message count", mailAppListCount(app) == 12)
    check("app list virtualized rows", mailAppListVisibleRows(app) == 12)
    check("app starts with no reading", mailAppReading(app) == "")

    // ── Open a message ─────────────────────────────────────
    app = mailAppOpenMessage(app, 0)
    check("open message subject", messageSubject(mailAppReading(app)) == "Design review notes")
    check("open message unread", mailAppReadingUnread(app) == 1)
    check("open message selected", messageListSelected(mailAppList(app)) == 0)
    check("open message status", mailAppStatus(app) == "message")

    // ── Mark it read: the badge drops ───────────────────────
    app = mailAppMarkRead(app, 1)
    check("read drops Inbox badge", mailAppFolderUnread(app, "Inbox") == 4)
    check("read drops total", mailAppUnreadTotal(app) == 6)
    check("read updates reading", mailAppReadingUnread(app) == 0)
    check("read updates source", messageUnread(sourceMessageById(mailAppSource(app), "m01")) == 0)
    check("read status", mailAppStatus(app) == "read")
    check("read keeps list count", mailAppListCount(app) == 12)

    // ── Mark it unread again ───────────────────────────────
    app = mailAppMarkRead(app, 0)
    check("unread restores Inbox badge", mailAppFolderUnread(app, "Inbox") == 5)
    check("unread restores total", mailAppUnreadTotal(app) == 7)

    // ── Open another folder ────────────────────────────────
    app = mailAppOpenFolder(app, "Archive")
    check("folder switch", mailAppFolder(app) == "Archive")
    check("folder switch count", mailAppListCount(app) == 5)
    check("folder switch badge", mailAppFolderUnread(app, "Archive") == 2)
    check("folder switch clears reading", mailAppReading(app) == "")
    check("folder switch status", mailAppStatus(app) == "folder:Archive")

    // ── Open and read a message there ──────────────────────
    app = mailAppOpenMessage(app, 0)
    check("archive open subject", messageSubject(mailAppReading(app)) == "KapsuleUI docs")
    check("archive open unread", mailAppReadingUnread(app) == 1)
    app = mailAppMarkRead(app, 1)
    check("archive read badge", mailAppFolderUnread(app, "Archive") == 1)
    check("archive read total", mailAppUnreadTotal(app) == 6)

    // ── Back to Inbox and move a thread with a swipe ───────
    app = mailAppOpenFolder(app, "Inbox")
    check("back to Inbox", mailAppFolderUnread(app, "Inbox") == 5 && mailAppUnreadTotal(app) == 6)
    app = mailAppSwipeOpen(app, 0)
    check("swipe opens thread row", swipeOpenIndex(mailAppSwipe(app)) == 0)
    check("swipe reveals the strip", swipeOffset(mailAppSwipe(app)) == 192)
    app = mailAppSwipePerform(app, "archive")
    check("swipe archive status", mailAppStatus(app) == "swipe:archive")
    check("swipe archive drops Inbox list", mailAppListCount(app) == 11)
    check("swipe archive drops Inbox badge", mailAppFolderUnread(app, "Inbox") == 4)
    check("swipe archive raises Archive badge", mailAppFolderUnread(app, "Archive") == 2)
    check("swipe archive keeps total", mailAppUnreadTotal(app) == 6)
    check("swipe archive updates source", messageFolder(sourceMessageById(mailAppSource(app), "m01")) == "Archive")
    check("swipe closes after action", swipeOpenIndex(mailAppSwipe(app)) == 0 - 1)

    // ── Another swipe: mark a thread read ──────────────────
    app = mailAppSwipeOpen(app, 0)
    app = mailAppSwipePerform(app, "read")
    check("swipe read status", mailAppStatus(app) == "swipe:read")
    check("swipe read drops Inbox badge", mailAppFolderUnread(app, "Inbox") == 3)
    check("swipe read drops total", mailAppUnreadTotal(app) == 5)
    check("swipe read updates source", messageUnread(sourceMessageById(mailAppSource(app), "m02")) == 0)

    // ── Assembled view ────────────────────────────────────
    let v = mailAppView(app, 1)
    check("app view has three panes", subviewCount(v) == 3)
    check("app view reading pane", findByTag(v, 300) != "")
    check("app view reading header", findByTag(v, 301) != "")
    check("app view reading body", findByTag(v, 302) != "")
    check("app view no unread strip after read", findByTag(v, 303) == "")
    let vUnread = mailAppView(mailAppOpenMessage(mailAppOpenFolder(freshApp(), "Inbox"), 0), 1)
    check("app view unread strip", findByTag(vUnread, 303) != "")
    check("app view folder rows", subviewCount(subviewAt(v, 0)) == 5)
    check("app view list rows", subviewCount(subviewAt(v, 1)) == mailAppListVisibleRows(app))

    // ── Same script on the table adapter (drop-in proof) ──
    let t = freshTableApp()
    check("table app starts equal", mailAppFolder(t) == "Inbox" && mailAppUnreadTotal(t) == 7 && mailAppFolderUnread(t, "Inbox") == 5)
    t = mailAppOpenMessage(t, 0)
    check("table app opens same message", messageSubject(mailAppReading(t)) == "Design review notes")
    t = mailAppMarkRead(t, 1)
    check("table app read badge", mailAppFolderUnread(t, "Inbox") == 4 && mailAppUnreadTotal(t) == 6)
    t = mailAppMarkRead(t, 0)
    t = mailAppOpenFolder(t, "Archive")
    check("table app folder switch", mailAppListCount(t) == 5 && mailAppFolderUnread(t, "Archive") == 2)
    t = mailAppMarkRead(mailAppOpenMessage(t, 0), 1)
    t = mailAppOpenFolder(t, "Inbox")
    t = mailAppSwipePerform(mailAppSwipeOpen(t, 0), "archive")
    check("table app swipe archive", mailAppListCount(t) == 11 && mailAppFolderUnread(t, "Inbox") == 4 && mailAppFolderUnread(t, "Archive") == 2)
    t = mailAppSwipePerform(mailAppSwipeOpen(t, 0), "read")
    check("table app matches memory app", mailAppFolderUnread(t, "Inbox") == 3 && mailAppUnreadTotal(t) == 5 && mailAppListCount(t) == 11)
    check("table app source kind", sourceKind(mailAppSource(t)) == "table")

    print("[PASS] kapsuleui mail app")
}
