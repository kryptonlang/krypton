// stdlib/kapsuleui/mail_send.k — Tier B outbound SMTP for the assembled mail app.
//
// Module kapsuleui_mail_send: compose/send helpers split out of mail.k.
// Requires k:kapsuleui/mail (Tier A app/compose state) and the Socam SMTP
// adapter (imported relative to the sibling socam repo).

module kapsuleui_mail_send

import "k:kapsuleui/mail"
import "k:kapsuleui/smtp"

func mailAppSmtpConfig(app, host, port, user, pass) {
    app = setField(app, "smtpHost", host)
    app = setField(app, "smtpPort", port)
    app = setField(app, "smtpUser", user)
    app = setField(app, "smtpPassword", pass)
    emit app
}

// Normalize body line endings to CRLF bytes without doubling LF. Handles
// actual CRLF/CR/LF, literal backslash-r/backslash-n pairs (Linux), and the
// macOS literal form where "\r" stays backslash-r but "\n" becomes LF.
func _ensureCRLF(s) {
    let bs = fromCharCode(92)
    let cr = fromCharCode(13)
    let lf = fromCharCode(10)
    let out = ""
    let i = 0
    let n = len(s)
    while i < n {
        let ch = substring(s, i, i + 1)
        let c = toInt(charCode(ch))
        if ch == bs && i + 1 < n {
            let nx = substring(s, i + 1, i + 2)
            if nx == "r" {
                out = out + cr + lf
                i = i + 2
                if i < n && toInt(charCode(substring(s, i, i + 1))) == 10 { i = i + 1 }
                else if i < n && substring(s, i, i + 1) == "n" { i = i + 1 }
                else if i < n && substring(s, i, i + 1) == bs && i + 1 < n && substring(s, i + 1, i + 2) == "n" { i = i + 2 }
            } else if nx == "n" {
                out = out + cr + lf
                i = i + 2
                if i < n && toInt(charCode(substring(s, i, i + 1))) == 10 { i = i + 1 }
            } else {
                out = out + ch
                i = i + 1
            }
        } else if c == 13 {
            out = out + cr + lf
            i = i + 1
            if i < n && toInt(charCode(substring(s, i, i + 1))) == 10 { i = i + 1 }
        } else if c == 10 {
            out = out + cr + lf
            i = i + 1
        } else {
            out = out + ch
            i = i + 1
        }
    }
    emit out
}

func mailAppComposeMessage(app) {
    let comp = getField(app, "compose")
    let user = getField(app, "smtpUser")
    let msg = "From: <" + user + ">" + crlf()
    let to = composeTo(comp)
    if len(to) > 0 { msg = msg + "To: <" + to + ">" + crlf() }
    let cc = composeCc(comp)
    if len(cc) > 0 { msg = msg + "Cc: <" + cc + ">" + crlf() }
    msg = msg + "Subject: " + composeSubject(comp) + crlf()
    msg = msg + crlf()
    let body = _ensureCRLF(composeBody(comp))
    if len(body) > 0 && toInt(charCode(substring(body, len(body) - 1, len(body)))) != 10 {
        body = body + crlf()
    }
    msg = msg + body
    emit msg
}

// Close a live send socket only once and only for a real descriptor (>2).
func _smtpClose(sc) {
    let fd = toInt(getField(sc, "fd"))
    if fd > 2 { sockClose(fd) }
    sc = setField(sc, "fd", 0 - 1)
    emit sc
}

func mailAppSend(app) {
    let comp = getField(app, "compose")
    if composeValid(comp) == 0 {
        app = setField(app, "sendStatus", "send-failed: " + composeError(comp))
        emit app
    }
    let host = getField(app, "smtpHost")
    let portS = getField(app, "smtpPort")
    let user = getField(app, "smtpUser")
    let pass = getField(app, "smtpPassword")
    let to = composeTo(comp)
    let sc = smtpNew(host, portS)
    let cr = smtpConnect(sc)
    sc = getField(cr, "c")
    let r = getField(cr, "r")
    if !startsWith(r, "2") {
        // smtpConnect owns cleanup on its failure paths; avoid fd 0 / double-close.
        app = setField(app, "sendStatus", "send-failed: " + r)
        emit app
    }
    let er = smtpEhlo(sc)
    sc = getField(er, "c")
    r = getField(er, "r")
    if !startsWith(r, "2") {
        sc = _smtpClose(sc)
        app = setField(app, "sendStatus", "send-failed: " + r)
        emit app
    }

    let caps = getField(sc, "caps")
    let tlsDone = 0
    if contains(caps, "STARTTLS") {
        let tr = smtpStartTLS(sc)
        sc = getField(tr, "c")
        r = getField(tr, "r")
        if !startsWith(r, "2") {
            sc = _smtpClose(sc)
            app = setField(app, "sendStatus", "send-failed: " + r)
            emit app
        }
        let vr = smtpValidateCert(sc, host)
        sc = getField(vr, "c")
        r = getField(vr, "r")
        if !startsWith(r, "OK") {
            sc = _smtpClose(sc)
            app = setField(app, "sendStatus", "send-failed: " + r)
            emit app
        }
        tlsDone = 1
        let er2 = smtpEhlo(sc)
        sc = getField(er2, "c")
        r = getField(er2, "r")
        if !startsWith(r, "2") {
            sc = _smtpClose(sc)
            app = setField(app, "sendStatus", "send-failed: " + r)
            emit app
        }
        caps = getField(sc, "caps")
    }

    if contains(caps, "AUTH") {
        if tlsDone == 0 {
            sc = _smtpClose(sc)
            app = setField(app, "sendStatus", "send-failed: TLS required for AUTH")
            emit app
        }
        let ar = smtpAuthLogin(sc, user, pass)
        sc = getField(ar, "c")
        r = getField(ar, "r")
        if !startsWith(r, "2") {
            sc = _smtpClose(sc)
            app = setField(app, "sendStatus", "send-failed: " + r)
            emit app
        }
    }

    let mr = smtpMailFrom(sc, user)
    sc = getField(mr, "c")
    r = getField(mr, "r")
    if !startsWith(r, "2") {
        sc = _smtpClose(sc)
        app = setField(app, "sendStatus", "send-failed: " + r)
        emit app
    }
    let rr = smtpRcptTo(sc, to)
    sc = getField(rr, "c")
    r = getField(rr, "r")
    if !startsWith(r, "2") {
        sc = _smtpClose(sc)
        app = setField(app, "sendStatus", "send-failed: " + r)
        emit app
    }
    let msg = mailAppComposeMessage(app)
    let dr = smtpData(sc, msg)
    sc = getField(dr, "c")
    r = getField(dr, "r")
    if !startsWith(r, "2") {
        sc = _smtpClose(sc)
        app = setField(app, "sendStatus", "send-failed: " + r)
        emit app
    }
    let qr = smtpQuit(sc)
    sc = getField(qr, "c")
    let qcode = getField(qr, "r")
    sc = _smtpClose(sc)
    if !startsWith(qcode, "2") {
        app = setField(app, "sendStatus", "send-failed: " + qcode)
        emit app
    }
    app = setField(app, "sendStatus", "sent")
    emit app
}

// Tier B outbound SMTP over Tor with FAIL-CLOSED behavior.
// If Tor is not reachable, refuses to send — never falls back to clearnet.
// Route: app -> smtpNewTor -> Tor SOCKS5 proxy (127.0.0.1:9050) -> target SMTP.
func mailAppSendTor(app) {
    let comp = getField(app, "compose")
    if composeValid(comp) == 0 {
        app = setField(app, "sendStatus", "send-failed: " + composeError(comp))
        emit app
    }
    // Fail-closed: probe Tor SOCKS5 port before attempting any SMTP over Tor.
    // If Tor is down, reject immediately — no clearnet fallback, ever.
    let torProbe = smtpNewTor("127.0.0.1", "9")
    let pr = smtpConnect(torProbe)
    torProbe = getField(pr, "c")
    let prCode = getField(pr, "r")
    let fd = toInt(getField(torProbe, "fd"))
    if fd >= 0 { sockClose(fd) }
    if !startsWith(prCode, "2") {
        app = setField(app, "sendStatus", "send-failed: tor unavailable")
        emit app
    }
    let host = getField(app, "smtpHost")
    let portS = getField(app, "smtpPort")
    let user = getField(app, "smtpUser")
    let pass = getField(app, "smtpPassword")
    let to = composeTo(comp)
    let sc = smtpNewTor(host, portS)
    let cr = smtpConnect(sc)
    sc = getField(cr, "c")
    let r = getField(cr, "r")
    if !startsWith(r, "2") {
        app = setField(app, "sendStatus", "send-failed: tor: " + r)
        emit app
    }
    let er = smtpEhlo(sc)
    sc = getField(er, "c")
    r = getField(er, "r")
    if !startsWith(r, "2") {
        sc = _smtpClose(sc)
        app = setField(app, "sendStatus", "send-failed: tor: " + r)
        emit app
    }
    let caps = getField(sc, "caps")
    let tlsDone = 0
    if contains(caps, "STARTTLS") {
        let tr = smtpStartTLS(sc)
        sc = getField(tr, "c")
        r = getField(tr, "r")
        if !startsWith(r, "2") {
            sc = _smtpClose(sc)
            app = setField(app, "sendStatus", "send-failed: tor: " + r)
            emit app
        }
        let vr = smtpValidateCert(sc, host)
        sc = getField(vr, "c")
        r = getField(vr, "r")
        if !startsWith(r, "OK") {
            sc = _smtpClose(sc)
            app = setField(app, "sendStatus", "send-failed: tor: " + r)
            emit app
        }
        tlsDone = 1
        let er2 = smtpEhlo(sc)
        sc = getField(er2, "c")
        r = getField(er2, "r")
        if !startsWith(r, "2") {
            sc = _smtpClose(sc)
            app = setField(app, "sendStatus", "send-failed: tor: " + r)
            emit app
        }
        caps = getField(sc, "caps")
    }
    if contains(caps, "AUTH") {
        if tlsDone == 0 {
            sc = _smtpClose(sc)
            app = setField(app, "sendStatus", "send-failed: tor: TLS required for AUTH")
            emit app
        }
        let ar = smtpAuthLogin(sc, user, pass)
        sc = getField(ar, "c")
        r = getField(ar, "r")
        if !startsWith(r, "2") {
            sc = _smtpClose(sc)
            app = setField(app, "sendStatus", "send-failed: tor: " + r)
            emit app
        }
    }
    let mr = smtpMailFrom(sc, user)
    sc = getField(mr, "c")
    r = getField(mr, "r")
    if !startsWith(r, "2") {
        sc = _smtpClose(sc)
        app = setField(app, "sendStatus", "send-failed: tor: " + r)
        emit app
    }
    let rr = smtpRcptTo(sc, to)
    sc = getField(rr, "c")
    r = getField(rr, "r")
    if !startsWith(r, "2") {
        sc = _smtpClose(sc)
        app = setField(app, "sendStatus", "send-failed: tor: " + r)
        emit app
    }
    let msg = mailAppComposeMessage(app)
    let dr = smtpData(sc, msg)
    sc = getField(dr, "c")
    r = getField(dr, "r")
    if !startsWith(r, "2") {
        sc = _smtpClose(sc)
        app = setField(app, "sendStatus", "send-failed: tor: " + r)
        emit app
    }
    let qr = smtpQuit(sc)
    sc = getField(qr, "c")
    let qcode = getField(qr, "r")
    sc = _smtpClose(sc)
    if !startsWith(qcode, "2") {
        app = setField(app, "sendStatus", "send-failed: tor: " + qcode)
        emit app
    }
    app = setField(app, "sendStatus", "sent-via-tor")
    emit app
}
