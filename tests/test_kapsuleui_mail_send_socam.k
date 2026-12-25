// Send-path suite for the assembled KapsuleUI mail app wired to the real
// Socam SMTP adapter over a local fake SMTP server fixture.
//
// Covers:
//   - success: connect/EHLO/MAIL/RCPT/DATA/QUIT with send status "sent"
//   - failure: unreachable server, rejected recipient, dropped connection
//     mid-DATA — each must fail clean with no partial send claimed
//
// The app shell is unchanged; only the injected adapter differs from the
// receive-side proof. Results must match on macOS arm64 and Linux x86_64.
//
// Run: KRYPTON_ROOT=$PWD kcc tests/test_kapsuleui_mail_send_socam.k -o /tmp/test_send && PORT=<fake> /tmp/test_send

import "k:kapsuleui/geometry"
import "k:kapsuleui/view"
import "k:kapsuleui/mail"
import "k:kapsuleui/mail_send"

func check(name, cond) {
    if cond {
        print("[PASS] " + name)
    } else {
        print("[FAIL] " + name)
        exit(1)
    }
}

func freshSendApp(host, port, user, pass) {
    let app = mailApp(mailboxSource(fakeMailbox()), 900, 600)
    app = setField(app, "compose", compose())
    app = mailAppSmtpConfig(app, host, port, user, pass)
    emit app
}

func composeMsg(app, to, cc, subject, body) {
    app = setField(app, "compose", composeSetTo(getField(app, "compose"), to))
    app = setField(app, "compose", composeSetCc(getField(app, "compose"), cc))
    app = setField(app, "compose", composeSetSubject(getField(app, "compose"), subject))
    app = setField(app, "compose", composeSetBody(getField(app, "compose"), body))
    emit app
}

just run {
    print("KapsuleUI mail app send path over Socam SMTP adapter")

    let portS = trim(environ("PORT"))

    // ── 1. Success: send a composed message ──
    let app = freshSendApp("127.0.0.1", portS, "alice@example.com", "pass")
    app = composeMsg(app, "bob@example.com", "carol@example.com", "Hello world",
                     "Line one\r\nLine two\r\n")
    check("compose valid before send", composeValid(getField(app, "compose")) == 1)
    app = mailAppSend(app)
    check("send status", getField(app, "sendStatus") == "sent")

    // ── 2. Failure: unreachable server ──
    let bad = freshSendApp("127.0.0.1", "1", "alice@example.com", "pass")
    bad = composeMsg(bad, "bob@example.com", "", "No server", "x")
    bad = mailAppSend(bad)
    check("unreachable server fails", getField(bad, "sendStatus") != "sent")
    check("unreachable server send-failed", startsWith(getField(bad, "sendStatus"), "send-failed:"))

    // ── 3. Failure: rejected recipient ──
    let rej = freshSendApp("127.0.0.1", portS, "alice@example.com", "pass")
    rej = composeMsg(rej, "reject@example.com", "", "Rejected", "x")
    rej = mailAppSend(rej)
    check("rejected recipient fails", getField(rej, "sendStatus") != "sent")
    check("rejected recipient send-failed", startsWith(getField(rej, "sendStatus"), "send-failed:"))

    // ── 4. Failure: dropped connection mid-DATA ──
    let drop = freshSendApp("127.0.0.1", portS, "alice@example.com", "pass")
    drop = composeMsg(drop, "drop@example.com", "", "Dropped", "x")
    drop = mailAppSend(drop)
    check("dropped connection fails", getField(drop, "sendStatus") != "sent")
    check("dropped connection send-failed", startsWith(getField(drop, "sendStatus"), "send-failed:"))

    print("[PASS] kapsuleui mail send path over Socam SMTP adapter")
}
