// examples/kapsuleui_mail_app.k - runnable assembled mail app on fake data.
// Boots the three-pane app (folder list, message list, reading pane, badges,
// swipe actions) over the memory adapter, drives it like a user, then paints
// the assembled view through the software compositor and prints a surface map.
//   KRYPTON_ROOT=$PWD kcc examples/kapsuleui_mail_app.k -o /tmp/mail_app --fast
//   /tmp/mail_app

import "k:kapsuleui/geometry"
import "k:kapsuleui/view"
import "k:kapsuleui/compositor"
import "k:kapsuleui/mail"

func appCheck(name, cond) {
    if cond == 0 {
        print("[FAIL] " + name)
        exit("1")
    }
    print("[PASS] " + name)
}

func appGlyph(c) {
    if c == iceWindowBg(1) { emit " " }
    if c == iceSurface(1) { emit "." }
    if c == iceRaised(1) { emit "-" }
    if c == iceSelection(1) { emit "=" }
    if c == iceAccent(1) { emit "#" }
    if c == iceBorder(1) { emit "|" }
    emit "?"
}

func printAppMap(s, w, h) {
    let sy = 0
    while sy < h {
        let line = ""
        let sx = 0
        while sx < w {
            line = line + appGlyph(surfacePixel(s, sx, sy))
            sx += 10
        }
        print(line)
        sy += 16
    }
}

just run {
    let winW = 720
    let winH = 480
    let dark = 1
    let app = mailApp(mailboxSource(fakeMailbox()), winW, winH)
    print("KapsuleUI mail app")
    print("boot: folder=" + mailAppFolder(app) + " unread=" + mailAppUnreadTotal(app) + " inboxBadge=" + mailAppFolderUnread(app, "Inbox") + " messages=" + mailAppListCount(app))

    app = mailAppOpenMessage(app, 1)
    print("open: [" + messageId(mailAppReading(app)) + "] " + messageSubject(mailAppReading(app)) + " unread=" + mailAppReadingUnread(app))

    app = mailAppMarkRead(app, 1)
    print("mark read: inboxBadge=" + mailAppFolderUnread(app, "Inbox") + " total=" + mailAppUnreadTotal(app) + " readingUnread=" + mailAppReadingUnread(app))
    appCheck("read dropped the Inbox badge", mailAppFolderUnread(app, "Inbox") == 4)
    appCheck("read dropped the total", mailAppUnreadTotal(app) == 6)

    app = mailAppOpenFolder(app, "Archive")
    print("folder: " + mailAppFolder(app) + " messages=" + mailAppListCount(app) + " badge=" + mailAppFolderUnread(app, "Archive"))
    appCheck("folder switch lists Archive", mailAppListCount(app) == 5)

    app = mailAppOpenFolder(app, "Inbox")
    app = mailAppSwipeOpen(app, 0)
    print("swipe: openRow=" + swipeOpenIndex(mailAppSwipe(app)) + " offset=" + swipeOffset(mailAppSwipe(app)))
    app = mailAppSwipePerform(app, "archive")
    print("swipe archive: inboxMessages=" + mailAppListCount(app) + " inboxBadge=" + mailAppFolderUnread(app, "Inbox") + " archiveBadge=" + mailAppFolderUnread(app, "Archive") + " status=" + mailAppStatus(app))
    appCheck("swipe moved the thread", mailAppListCount(app) == 11)
    appCheck("swipe updated both badges", mailAppFolderUnread(app, "Inbox") == 3 && mailAppFolderUnread(app, "Archive") == 3)

    app = mailAppOpenMessage(app, 0)
    print("reading: [" + messageId(mailAppReading(app)) + "] " + messageSubject(mailAppReading(app)) + " unread=" + mailAppReadingUnread(app))

    let s = surface(winW, winH)
    viewDisplayRect(mailAppView(app, dark), s, 0, 0)
    print("surface: " + winW + "x" + winH + " panes=" + subviewCount(mailAppView(app, dark)))
    print("app map ('.' surface, '-' raised, '=' selection, '#' accent, '|' border):")
    printAppMap(s, winW, winH)
    print("app-ok")
}
