// src/socam/imap.k — Socam IMAP4rev1 client core (clean-room rewrite).
//
// Implements: LOGIN, SELECT, FETCH, SEARCH, APPEND, STORE, MOVE, COPY, IDLE,
// CAPABILITY, NOOP, LOGOUT, STARTTLS, plus response parsing (untagged * lines
// + tagged OK/NO/BAD/CONT) and a tag counter. All transport goes through the
// Krypton socket builtins (sockMake/sockConnect/sockSend/sockRecvStr/sockClose),
// so it runs on the macOS arm64 backend without curl or WinINet.
//
// No real mailbox is touched here; tests use recorded transcripts and a local
// fake-server fixture.
//
// Connection state is carried on the connection struct `c` (fields: host, port,
// fd, tag, greeting, caps, secure, untagged, permissions) rather than module
// globals, because Krypton bare-assignment inside a function is function-local
// and does not persist across calls.
//
// KUDO manifest interface (kernel/iaas agent owns KUDO implementation; this is
// the review-and-manifest contract only, no duplicate implementation):
//
//   module:     imap
//   permissions: net            // outbound TCP to IMAP server
//   auth-material: runtime      // user/pass passed per call, never embedded
//   sandbox:    default-deny    // launcher wraps bundle; network denied unless "net" declared
//
// These declarations are the interface contract the KAPSULE/manifest reviewer
// checks. The connection struct carries `permissions` so the launcher's
// kappSandboxProfile can see the declared grant; the client itself never
// attempts to bypass sandbox restrictions.

module imap

import "k:string"

// Permission token required for outbound network access. Default-deny sandbox:
// a bundle without the "net" token has network denied by the launcher profile.
// The client declares it here so the manifest reviewer can see the contract.
const IMAP_PERM_NET = "net"

// CRLF helper
func crlf() {
    emit fromCharCode(13) + fromCharCode(10)
}
func lf() {
    emit fromCharCode(10)
}

// ---------- connection ----------

// Build a fresh connection struct. host/port are strings; credentials are NOT
// stored here — they are passed per-call at runtime so auth material stays
// outside the app surface.
func imapNew(host, port) {
    let c = structNew()
    c = setField(c, "host", host)
    c = setField(c, "port", port)
    c = setField(c, "fd", "0")
    c = setField(c, "tag", "0")
    c = setField(c, "greeting", "")
    c = setField(c, "caps", "")
    c = setField(c, "_idleTag", "")
    c = setField(c, "secure", "0")
    c = setField(c, "require_tls", "0")
    c = setField(c, "untagged", "")
    c = setField(c, "_pending", "")
    c = setField(c, "permissions", IMAP_PERM_NET)
    c = setField(c, "useTor", "0")
    c = setField(c, "torHost", "127.0.0.1")
    c = setField(c, "torPort", "9050")
    emit c
}

// Construct a connection with the strict TLS policy: imapLogin refuses to
// send credentials until STARTTLS has been validated (c.secure == "1").
func imapNewStrict(host, port) {
    let c = imapNew(host, port)
    c = setField(c, "require_tls", "1")
    emit c
}

// Tor-routed connection (SOCKS5). Fail-closed: no clearnet fallback.
func imapNewTor(host, port) {
    let c = imapNew(host, port)
    c = setField(c, "useTor", "1")
    c = setField(c, "torHost", "127.0.0.1")
    c = setField(c, "torPort", "9050")
    emit c
}

// Return a {c, r} result pair carrying the (possibly updated) connection and a
// response string ("OK ..." / "NO ..." / "BAD ..." / "CONT ..." / "ERR: ...").
func connR(c, r) {
    let s = structNew()
    s = setField(s, "c", c)
    s = setField(s, "r", r)
    emit s
}

// Open a TCP connection to the IMAP server and read the greeting. Requires the
// "net" permission (default-deny: denied unless declared).
// When useTor==1, routes via SOCKS5 (127.0.0.1:9050 by default). Fail-closed:
// on any Tor/SOCKS failure returns ERR and never falls back to clearnet.
func imapConnect(c) {
    let perms = "," + getField(c, "permissions") + ","
    if indexOf(perms, "," + IMAP_PERM_NET + ",") < 0 {
        emit connR(c, "ERR: sandbox denied: net permission not declared")
    }
    let host = getField(c, "host")
    let portS = getField(c, "port")
    let p = toInt(portS)
    if allDigits(portS) == 0 || p < 1 || p > 65535 {
        emit connR(c, "ERR: bad port: " + portS)
    }
    let useTor = getField(c, "useTor")
    if useTor == "1" {
        let torHost = getField(c, "torHost")
        let torPortS = getField(c, "torPort")
        let tp = toInt(torPortS)
        if tp <= 0 { emit connR(c, "ERR: bad tor port: " + torPortS) }
        let tph = tp / 256
        let tpl = tp - tph * 256
        let tn = len(torHost)
        let td1 = -1
        let td2 = -1
        let td3 = -1
        let ti = 0
        while ti < tn {
            if substring(torHost, ti, ti + 1) == "." {
                if td1 < 0 { td1 = ti }
                else if td2 < 0 { td2 = ti }
                else if td3 < 0 { td3 = ti }
            }
            ti = ti + 1
        }
        if td1 < 0 || td2 < 0 || td3 < 0 { emit connR(c, "ERR: bad tor host: " + torHost) }
        let ta = toInt(substring(torHost, 0, td1))
        let tb = toInt(substring(torHost, td1 + 1, td2))
        let tcc = toInt(substring(torHost, td2 + 1, td3))
        let td = toInt(substring(torHost, td3 + 1, tn))
        let fd = sockMake()
        if fd < 0 { emit connR(c, "ERR: sockMake failed") }
        let rc = sockConnect(fd, ta, tb, tcc, td, tph, tpl)
        if rc < 0 {
            sockClose(fd)
            emit connR(c, "ERR: tor connect failed: " + rc)
        }
        // SOCKS5 greeting (piecewise to avoid embedded-null concat issues)
        let helloA = fromCharCode(5) + fromCharCode(1)
        let sr = sockSend(fd, helloA, 2)
        if sr < 0 { sockClose(fd); emit connR(c, "ERR: tor hello send failed: " + sr) }
        let sr0 = sockSend(fd, fromCharCode(0), 1)
        if sr0 < 0 { sockClose(fd); emit connR(c, "ERR: tor hello send failed: " + sr0) }
        let helloResp = sockRecvStr(fd)
        if len(helloResp) < 1 { sockClose(fd); emit connR(c, "ERR: tor hello response empty") }
        let helloV = charCode(helloResp[0])
        let helloM = 0
        if len(helloResp) >= 2 { helloM = charCode(helloResp[1]) }
        if helloV != 5 || helloM != 0 { sockClose(fd); emit connR(c, "ERR: tor hello method rejected") }
        // SOCKS5 connect request (domain name)
        let tp2 = toInt(portS)
        let t2h = tp2 / 256
        let t2l = tp2 - t2h * 256
        let addrLen = len(host)
        let reqA = fromCharCode(5) + fromCharCode(1)
        let sr2a = sockSend(fd, reqA, 2)
        if sr2a < 0 { sockClose(fd); emit connR(c, "ERR: tor connect send failed: " + sr2a) }
        let sr2b = sockSend(fd, fromCharCode(0), 1)
        if sr2b < 0 { sockClose(fd); emit connR(c, "ERR: tor connect send failed: " + sr2b) }
        let sr2c = sockSend(fd, fromCharCode(3), 1)
        if sr2c < 0 { sockClose(fd); emit connR(c, "ERR: tor connect send failed: " + sr2c) }
        let sr2d = sockSend(fd, fromCharCode(addrLen), 1)
        if sr2d < 0 { sockClose(fd); emit connR(c, "ERR: tor connect send failed: " + sr2d) }
        let sr2e = sockSend(fd, host, addrLen)
        if sr2e < 0 { sockClose(fd); emit connR(c, "ERR: tor connect send failed: " + sr2e) }
        let sr2f = sockSend(fd, fromCharCode(t2h), 1)
        if sr2f < 0 { sockClose(fd); emit connR(c, "ERR: tor connect send failed: " + sr2f) }
        let sr2g = sockSend(fd, fromCharCode(t2l), 1)
        if sr2g < 0 { sockClose(fd); emit connR(c, "ERR: tor connect send failed: " + sr2g) }
        let connResp = sockRecvStr(fd)
        if len(connResp) < 1 { sockClose(fd); emit connR(c, "ERR: tor connect response empty") }
        let connV = charCode(connResp[0])
        let connR2 = 0
        if len(connResp) >= 2 { connR2 = charCode(connResp[1]) }
        if connV != 5 || connR2 != 0 { sockClose(fd); emit connR(c, "ERR: tor circuit refused: reply=" + connR2) }
        c = setField(c, "fd", "" + fd)
        c = setField(c, "tag", "0")
        c = setField(c, "untagged", "")
        c = setField(c, "_pending", "")
        c = setField(c, "secure", "0")
        let greet = sockRecvStr(fd)
        if len(greet) == 0 {
            sockClose(fd)
            emit connR(c, "ERR: connection closed")
        }
        let gtrim = trim(greet)
        let okGreet = 0
        if gtrim == "* OK" { okGreet = 1 }
        if startsWith(gtrim, "* OK ") == 1 { okGreet = 1 }
        if gtrim == "* PREAUTH" { okGreet = 1 }
        if startsWith(gtrim, "* PREAUTH ") == 1 { okGreet = 1 }
        if okGreet == 0 {
            sockClose(fd)
            c = setField(c, "fd", "-1")
            emit connR(c, "ERR: unexpected greeting: " + gtrim)
        }
        c = setField(c, "greeting", greet)
        c = setField(c, "fd", "" + fd)
        emit connR(c, "OK ")
    }
    let ph = p / 256
    let pl = p - ph * 256
    // Parse dotted-quad IPv4 manually: exactly 4 decimal octets 0..255.
    let oct = splitk(host, ".")
    if count(oct) != 4 { emit connR(c, "ERR: bad host: " + host) }
    let oi = 0
    while oi < 4 {
        let o = split(oct, oi)
        if allDigits(o) == 0 { emit connR(c, "ERR: bad host: " + host) }
        let ov = toInt(o)
        if ov < 0 || ov > 255 { emit connR(c, "ERR: bad host: " + host) }
        oi = oi + 1
    }
    let a = toInt(split(oct, 0))
    let b = toInt(split(oct, 1))
    let cc = toInt(split(oct, 2))
    let d = toInt(split(oct, 3))
    let fd = sockMake()
    if fd < 0 { emit connR(c, "ERR: sockMake failed") }
    let rc = sockConnect(fd, a, b, cc, d, ph, pl)
    if rc != 0 {
        sockClose(fd)
        emit connR(c, "ERR: sockConnect failed: " + rc)
    }
    c = setField(c, "fd", "" + fd)
    c = setField(c, "tag", "0")
    c = setField(c, "untagged", "")
    c = setField(c, "_pending", "")
    c = setField(c, "secure", "0")
    let greet = sockRecvStr(fd)
    if len(greet) == 0 {
        sockClose(fd)
        emit connR(c, "ERR: connection closed")
    }
    // A greeting is anchored on "* OK" or "* PREAUTH"; a server refusal such
    // as "* BYE ..." (or any other line) is not a successful connect.
    let gtrim = trim(greet)
    let okGreet = 0
    if gtrim == "* OK" { okGreet = 1 }
    if startsWith(gtrim, "* OK ") == 1 { okGreet = 1 }
    if gtrim == "* PREAUTH" { okGreet = 1 }
    if startsWith(gtrim, "* PREAUTH ") == 1 { okGreet = 1 }
    if okGreet == 0 {
        sockClose(fd)
        c = setField(c, "fd", "-1")
        emit connR(c, "ERR: unexpected greeting: " + gtrim)
    }
    c = setField(c, "greeting", greet)
    c = setField(c, "fd", "" + fd)
    emit connR(c, "OK ")
}

// ---------- low-level send / receive ----------

func imapSendRaw(c, data) {
    let fd = toInt(getField(c, "fd"))
    if fd < 0 { emit connR(c, "ERR: send failed: invalid fd " + fd) }
    let total = len(data)
    let sent = 0
    // Loop on partial writes: sockSend may return fewer bytes than asked.
    // On Linux a failed write returns a negative errno; on macOS arm64 the
    // raw write syscall returns the positive errno value, which is never a
    // valid byte count (larger than the remaining chunk).
    while sent < total {
        let remaining = total - sent
        let chunk = substring(data, sent, total)
        let rc = sockSend(fd, chunk, remaining)
        if rc < 0 { emit connR(c, "ERR: send failed: " + rc) }
        if rc == 0 { emit connR(c, "ERR: send incomplete: 0 bytes written") }
        if rc > remaining { emit connR(c, "ERR: send failed: " + rc) }
        sent = sent + rc
    }
    emit connR(c, "OK")
}

func imapSendCommand(c, tag, command) {
    let line = tag + " " + command + crlf()
    let r = imapSendRaw(c, line)
    emit r
}

// Read one server block from c.fd. Parse all lines: accumulate untagged "*"
// lines into c.untagged, return connR(c, "OK <rest>" / "NO <rest>" /
// "BAD <rest>" / "CONT <text>" / "ERR: ...") for the first tagged response
// matching wantedTag.
func imapReadTagged(c, wantedTag) {
    c = setField(c, "untagged", "")
    let resultR = ""
    let data = getField(c, "_pending")
    c = setField(c, "_pending", "")
    let needRead = 0
    if len(data) == 0 { needRead = 1 }
    while len(resultR) == 0 {
        if needRead == 1 {
            let fd = toInt(getField(c, "fd"))
            let chunk = sockRecvStr(fd)
            if len(chunk) == 0 {
                if len(data) == 0 { emit connR(c, "ERR: connection closed") }
                break
            }
            data = data + chunk
            needRead = 0
        }
        let n = lineCount(data)
        let i = 0
        while i < n {
            let line = getLine(data, i)
            let firstChar = substring(line, 0, 1)
            if firstChar == "*" {
                let prev = getField(c, "untagged")
                c = setField(c, "untagged", prev + lf() + line)
            } else if firstChar == "+" {
                resultR = "CONT " + trim(substring(line, 1, len(line)))
                // Preserve any lines coalesced after the continuation (e.g.
                // "+ idling\\r\\n* 7 EXISTS") for the next read.
                let contTrail = ""
                let cj = i + 1
                while cj < n {
                    let ctl = trim(getLine(data, cj))
                    if len(ctl) > 0 { contTrail = contTrail + ctl + crlf() }
                    cj = cj + 1
                }
                c = setField(c, "_pending", contTrail)
                i = n
            } else {
            let wantedLen = len(wantedTag)
            if len(line) >= wantedLen {
                let prefix = substring(line, 0, wantedLen)
                if prefix == wantedTag {
                    // Require the tag to be followed by a space so that, e.g.,
                    // tag "A1" does not spuriously match a "A10 ..." response.
                    let sep = substring(line, wantedLen, wantedLen + 1)
                    if sep == " " {
                        let afterTag = trim(substring(line, wantedLen + 1, len(line)))
                        let sp = indexOf(afterTag, " ")
                        let status = ""
                        let rest = ""
                        if sp < 0 { status = afterTag; rest = "" }
                        else { status = substring(afterTag, 0, sp); rest = trim(substring(afterTag, sp + 1, len(afterTag))) }
                        if status == "OK" { resultR = "OK " + rest }
                        else if status == "NO" { resultR = "NO " + rest }
                        else if status == "BAD" { resultR = "BAD " + rest }
                        else if status == "" { resultR = "ERR: empty tagged status" }
                        else { resultR = "ERR: unexpected tagged status: " + status + " " + rest }
                        // Keep any lines that followed this tagged response in
                        // the same read block for the next response read (e.g.
                        // the "* CERTIFICATE" line sent right after STARTTLS OK
                        // can coalesce into this recv; dropping it would block
                        // imapValidateCert forever).
                        let trailing = ""
                        let j = i + 1
                        while j < n {
                            let tl = trim(getLine(data, j))
                            if len(tl) > 0 { trailing = trailing + tl + crlf() }
                            j = j + 1
                        }
                        c = setField(c, "_pending", trailing)
                        i = n
                    }
                }
            }
        }
            i = i + 1
        }
        if len(resultR) == 0 && needRead == 0 {
            // The buffered block did not hold the wanted tag; read the socket.
            data = ""
            needRead = 1
        }
    }
    if len(resultR) == 0 { resultR = "ERR: no tagged response" }
    emit connR(c, resultR)
}

func imapUntagged(c) {
    emit getField(c, "untagged")
}

// ---------- capability ----------

func imapCapability(c) {
    let nt = imapNextTag(c)
    c = getField(nt, "c")
    let tag = getField(nt, "r")
    let r = imapSendCommand(c, tag, "CAPABILITY")
    c = getField(r, "c")
    if startsWith(getField(r, "r"), "ERR:") { emit connR(c, getField(r, "r")) }
    let cr = imapReadTagged(c, tag)
    c = getField(cr, "c")
    let resp = getField(cr, "r")
    emit connR(c, resp)
}

// ---------- login / select ----------

func imapLogin(c, user, password) {
    if getField(c, "require_tls") == "1" && getField(c, "secure") != "1" {
        emit connR(c, "ERR: TLS required before LOGIN")
    }
    if qHasCtl(user) == 1 || qHasCtl(password) == 1 {
        emit connR(c, "ERR: invalid quoted argument: CR/LF/NUL not allowed")
    }
    let nt = imapNextTag(c)
    c = getField(nt, "c")
    let tag = getField(nt, "r")
    let r = imapSendCommand(c, tag, "LOGIN " + q(user) + " " + q(password))
    c = getField(r, "c")
    if startsWith(getField(r, "r"), "ERR:") { emit connR(c, getField(r, "r")) }
    let cr = imapReadTagged(c, tag)
    c = getField(cr, "c")
    let resp = getField(cr, "r")
    emit connR(c, resp)
}

func imapSelect(c, mailbox) {
    if qHasCtl(mailbox) == 1 {
        emit connR(c, "ERR: invalid quoted argument: CR/LF/NUL not allowed")
    }
    let nt = imapNextTag(c)
    c = getField(nt, "c")
    let tag = getField(nt, "r")
    let r = imapSendCommand(c, tag, "SELECT " + q(mailbox))
    c = getField(r, "c")
    if startsWith(getField(r, "r"), "ERR:") { emit connR(c, getField(r, "r")) }
    let cr = imapReadTagged(c, tag)
    c = getField(cr, "c")
    let resp = getField(cr, "r")
    emit connR(c, resp)
}

// ---------- fetch / search / append ----------

func imapFetch(c, msgSet, items) {
    let nt = imapNextTag(c)
    c = getField(nt, "c")
    let tag = getField(nt, "r")
    let r = imapSendCommand(c, tag, "FETCH " + msgSet + " " + items)
    c = getField(r, "c")
    if startsWith(getField(r, "r"), "ERR:") { emit connR(c, getField(r, "r")) }
    let cr = imapReadTagged(c, tag)
    c = getField(cr, "c")
    let resp = getField(cr, "r")
    emit connR(c, resp)
}

func imapSearch(c, charset, criteria) {
    let nt = imapNextTag(c)
    c = getField(nt, "c")
    let tag = getField(nt, "r")
    let r = imapSendCommand(c, tag, "SEARCH " + charset + " " + criteria)
    c = getField(r, "c")
    if startsWith(getField(r, "r"), "ERR:") { emit connR(c, getField(r, "r")) }
    let cr = imapReadTagged(c, tag)
    c = getField(cr, "c")
    let resp = getField(cr, "r")
    emit connR(c, resp)
}

func imapAppend(c, mailbox, flags, dateTime, message) {
    if qHasCtl(mailbox) == 1 || qHasCtl(dateTime) == 1 {
        emit connR(c, "ERR: invalid quoted argument: CR/LF/NUL not allowed")
    }
    let nt = imapNextTag(c)
    c = getField(nt, "c")
    let tag = getField(nt, "r")
    let cmd = "APPEND " + q(mailbox)
    if len(flags) > 0 { cmd = cmd + " " + flags }
    if len(dateTime) > 0 { cmd = cmd + " " + q(dateTime) }
    // imapSendCommand appends the single CRLF that ends this command line.
    cmd = cmd + " {" + len(message) + "}"
    let r = imapSendCommand(c, tag, cmd)
    c = getField(r, "c")
    if startsWith(getField(r, "r"), "ERR:") { emit connR(c, getField(r, "r")) }
    let cr = imapReadTagged(c, tag)
    c = getField(cr, "c")
    let rr = getField(cr, "r")
    if startsWith(rr, "ERR:") { emit connR(c, rr) }
    if startsWith(rr, "CONT ") {
        let s = imapSendRaw(c, message + crlf())
        c = getField(s, "c")
        let sr = getField(s, "r")
        if startsWith(sr, "ERR:") { emit connR(c, sr) }
        let cr = imapReadTagged(c, tag)
        c = getField(cr, "c")
        let resp = getField(cr, "r")
        emit connR(c, resp)
    }
    emit connR(c, rr)
}

// ---------- store ----------

// STORE +FLAGS (\Seen) or -FLAGS (\Seen) on a message set. The value is an
// IMAP flag-list such as "(\Seen)" and is sent verbatim (unquoted); quoting
// it would make an invalid STORE (a quoted string is not a flag-list).
func imapStore(c, msgSet, item, value) {
    let nt = imapNextTag(c)
    c = getField(nt, "c")
    let tag = getField(nt, "r")
    let r = imapSendCommand(c, tag, "STORE " + msgSet + " " + item + " " + value)
    c = getField(r, "c")
    if startsWith(getField(r, "r"), "ERR:") { emit connR(c, getField(r, "r")) }
    let cr = imapReadTagged(c, tag)
    c = getField(cr, "c")
    let resp = getField(cr, "r")
    emit connR(c, resp)
}

// ---------- move ----------

// MOVE <msgset> <mailbox>: move messages to another mailbox.
func imapMoveMsg(c, msgSet, mailbox) {
    if qHasCtl(mailbox) == 1 {
        emit connR(c, "ERR: invalid quoted argument: CR/LF/NUL not allowed")
    }
    let nt = imapNextTag(c)
    c = getField(nt, "c")
    let tag = getField(nt, "r")
    let r = imapSendCommand(c, tag, "MOVE " + msgSet + " " + q(mailbox))
    c = getField(r, "c")
    if startsWith(getField(r, "r"), "ERR:") { emit connR(c, getField(r, "r")) }
    let cr = imapReadTagged(c, tag)
    c = getField(cr, "c")
    let resp = getField(cr, "r")
    emit connR(c, resp)
}

// ---------- copy ----------

// COPY <msgset> <mailbox>: copy messages to another mailbox.
func imapCopyMsg(c, msgSet, mailbox) {
    if qHasCtl(mailbox) == 1 {
        emit connR(c, "ERR: invalid quoted argument: CR/LF/NUL not allowed")
    }
    let nt = imapNextTag(c)
    c = getField(nt, "c")
    let tag = getField(nt, "r")
    let r = imapSendCommand(c, tag, "COPY " + msgSet + " " + q(mailbox))
    c = getField(r, "c")
    if startsWith(getField(r, "r"), "ERR:") { emit connR(c, getField(r, "r")) }
    let cr = imapReadTagged(c, tag)
    c = getField(cr, "c")
    let resp = getField(cr, "r")
    emit connR(c, resp)
}

// ---------- IDLE ----------

func imapIdleStart(c) {
    let nt = imapNextTag(c)
    c = getField(nt, "c")
    let tag = getField(nt, "r")
    c = setField(c, "_idleTag", tag)
    let r = imapSendCommand(c, tag, "IDLE")
    c = getField(r, "c")
    if startsWith(getField(r, "r"), "ERR:") { emit connR(c, getField(r, "r")) }
    let cr = imapReadTagged(c, tag)
    c = getField(cr, "c")
    let resp = getField(cr, "r")
    emit connR(c, resp)
}

func imapIdleDone(c) {
    let r = imapSendRaw(c, "DONE" + crlf())
    c = getField(r, "c")
    if startsWith(r, "ERR:") { emit connR(c, getField(r, "r")) }
    let cr = imapReadTagged(c, getField(c, "_idleTag"))
    c = getField(cr, "c")
    let resp = getField(cr, "r")
    emit connR(c, resp)
}

// ---------- STARTTLS / certificate validation (protocol-layer simulation) ----------

// Krypton exposes plain TCP sockets only (sockConnect / sockSend / sockRecvStr),
// so there is no kernel TLS. The client models the STARTTLS upgrade and
// validates the server's presented certificate at the application layer: after
// a successful STARTTLS, the fake server sends one untagged line
// "* CERTIFICATE CN=<host>". The client accepts the upgrade only when CN
// matches the configured host; otherwise it aborts the connection. This is
// deterministic and identical on macOS and Linux.

func imapStartTLS(c) {
    let nt = imapNextTag(c)
    c = getField(nt, "c")
    let tag = getField(nt, "r")
    let r = imapSendCommand(c, tag, "STARTTLS")
    c = getField(r, "c")
    if startsWith(getField(r, "r"), "ERR:") { emit connR(c, getField(r, "r")) }
    let cr = imapReadTagged(c, tag)
    c = getField(cr, "c")
    let resp = getField(cr, "r")
    emit connR(c, resp)
}

// Read one more server block and return connR(c, rawText) (untagged cert line,
// etc.). Returns connR(c, "ERR: connection closed") on EOF.
func imapReadUntagged(c) {
    let pending = getField(c, "_pending")
    if len(pending) > 0 {
        c = setField(c, "_pending", "")
        emit connR(c, pending)
    }
    let fd = toInt(getField(c, "fd"))
    let data = sockRecvStr(fd)
    if len(data) == 0 { emit connR(c, "ERR: connection closed") }
    emit connR(c, data)
}

// Extract the CN= value from a certificate line, validate against expectedHost.
// Returns connR(c, "OK <cn>") or connR(c, "ERR: certificate rejected: <reason>").
func imapValidateCert(c, expectedHost) {
    let cr = imapReadUntagged(c)
    c = getField(cr, "c")
    let data = getField(cr, "r")
    if startsWith(data, "ERR:") { emit connR(c, data) }
    // Only a line introduced by "* CERTIFICATE " is a certificate line; a
    // CN= embedded in any other untagged text is not accepted.
    let certLine = ""
    let ln = lineCount(data)
    let li = 0
    while li < ln {
        let lnText = trim(getLine(data, li))
        if startsWith(lnText, "* CERTIFICATE ") {
            certLine = lnText
            li = ln
        }
        li = li + 1
    }
    let cn = ""
    let idx = indexOf(certLine, "CN=")
    if idx >= 0 {
        let after = substring(certLine, idx + 3, len(certLine))
        let sp = indexOf(after, " ")
        let nl = indexOf(after, "\r")
        let end = len(after)
        if sp >= 0 && sp < end { end = sp }
        if nl >= 0 && nl < end { end = nl }
        if end < 0 { end = len(after) }
        cn = trim(substring(after, 0, end))
    }
    if len(cn) == 0 { emit connR(c, "ERR: certificate rejected: no CN") }
    else if cn == expectedHost {
        c = setField(c, "secure", "1")
        emit connR(c, "OK " + cn)
    }
    else { emit connR(c, "ERR: certificate rejected: CN=" + cn + " != " + expectedHost) }
}

// TLS-established flag: "1" after a STARTTLS certificate validated against
// the configured host, "0" otherwise.
func imapSecure(c) {
    if c == "" { emit "0" }
    emit getField(c, "secure")
}

// ---------- misc ----------

func imapNoop(c) {
    let nt = imapNextTag(c)
    c = getField(nt, "c")
    let tag = getField(nt, "r")
    let r = imapSendCommand(c, tag, "NOOP")
    c = getField(r, "c")
    if startsWith(getField(r, "r"), "ERR:") { emit connR(c, getField(r, "r")) }
    let cr = imapReadTagged(c, tag)
    c = getField(cr, "c")
    let resp = getField(cr, "r")
    emit connR(c, resp)
}

func imapLogout(c) {
    let nt = imapNextTag(c)
    c = getField(nt, "c")
    let tag = getField(nt, "r")
    let r = imapSendCommand(c, tag, "LOGOUT")
    c = getField(r, "c")
    if startsWith(getField(r, "r"), "ERR:") { emit connR(c, getField(r, "r")) }
    let cr = imapReadTagged(c, tag)
    c = getField(cr, "c")
    let resp = getField(cr, "r")
    let fd = toInt(getField(c, "fd"))
    if fd >= 0 { sockClose(fd) }
    c = setField(c, "fd", "-1")
    c = setField(c, "_pending", "")
    emit connR(c, resp)
}

// ---------- tag / helpers ----------

// Next tag: A1..A99999 (no zero-padding loop, because on the Linux x86_64
// backend `+` coerces numeric-looking string operands to arithmetic, so
// `"0" + n` would never grow `n`). Tags start with "A" so they never collide
// with untagged "*" or continuation "+" lines; imapReadTagged requires a
// separator space after the tag to avoid "A1" matching "A10 ...".
func imapNextTag(c) {
    let t = toInt(getField(c, "tag")) + 1
    let ns = "" + t
    let tag = "A" + ns
    c = setField(c, "tag", "" + t)
    let s = structNew()
    s = setField(s, "c", c)
    s = setField(s, "r", tag)
    emit s
}

// Return 1 when s is a non-empty string of ASCII decimal digits.
func allDigits(s) {
    if len(s) == 0 { emit 0 }
    let i = 0
    while i < len(s) {
        let cc = charCode(s[i])
        if cc < 48 || cc > 57 { emit 0 }
        i = i + 1
    }
    emit 1
}

// Return 1 when s contains CR, LF or NUL: characters forbidden in an IMAP
// quoted string and usable to inject a new command line.
func qHasCtl(s) {
    let i = 0
    while i < len(s) {
        let cc = charCode(s[i])
        if cc == 13 { emit 1 }
        if cc == 10 { emit 1 }
        if cc == 0 { emit 1 }
        i = i + 1
    }
    emit 0
}

// Quote an IMAP string argument per RFC 3501 quoted-string rules: wrap in
// DQUOTE and escape backslash and DQUOTE with a backslash. Callers reject
// CR/LF/NUL via qHasCtl before building commands.
func q(s) {
    let bslash = fromCharCode(92)
    let dquote = fromCharCode(34)
    let out = ""
    let i = 0
    while i < len(s) {
        let ch = s[i]
        if ch == bslash || ch == dquote {
            out = out + bslash + ch
        } else {
            out = out + ch
        }
        i = i + 1
    }
    emit dquote + out + dquote
}

func lineCount(t) {
    let n = 0
    let i = 0
    while i < len(t) {
        if charCode(t[i]) == 10 { n = n + 1 }
        i = i + 1
    }
    if len(t) == 0 { emit 0 }
    else { emit n + 1 }
}

func getLine(t, idx) {
    let i = 0
    let li = 0
    let start = 0
    while i <= len(t) {
        if i == len(t) || charCode(t[i]) == 10 {
            if li == idx { emit substring(t, start, i) }
            start = i + 1
            li = li + 1
        }
        i = i + 1
    }
    emit ""
}
