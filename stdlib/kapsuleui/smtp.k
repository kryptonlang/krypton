// src/socam/smtp.k — Socam SMTP client core.
//
// Implements: EHLO/HELO, MAIL FROM, RCPT TO, DATA, QUIT, NOOP, RSET, VRFY,
// STARTTLS, AUTH LOGIN, plus SMTP response parsing (3-digit codes, multiline
// "-" continuation). All transport goes through the Krypton socket builtins
// (sockMake/sockConnect/sockSend/sockRecvStr/sockClose), so it runs on the
// macOS arm64 backend without curl or WinINet.
//
// No real mail is sent here; tests use recorded transcripts and a local
// fake-server fixture.
//
// Connection state is carried on the connection struct `c` (fields: host, port,
// fd, greeting, caps, secure, untagged). Krypton bare-assignment inside a
// function is function-local and does not persist across calls, so all state
// lives on `c`.

import "k:string"

// CRLF helper
func crlf() {
    emit fromCharCode(13) + fromCharCode(10)
}
func lf() {
    emit fromCharCode(10)
}

// ---------- connection ----------

func smtpNew(host, port) {
    let c = structNew()
    c = setField(c, "host", host)
    c = setField(c, "port", port)
    c = setField(c, "fd", "-1")
    c = setField(c, "greeting", "")
    c = setField(c, "caps", "")
    c = setField(c, "secure", "0")
    c = setField(c, "untagged", "")
    c = setField(c, "useTor", "0")
    c = setField(c, "torHost", "127.0.0.1")
    c = setField(c, "torPort", "9050")
    emit c
}

// Build a connection that routes through Tor's SOCKS5 proxy (default 127.0.0.1:9050).
// Fail-closed: if Tor is not reachable, smtpConnect refuses and never falls back
// to a clearnet connection.
func smtpNewTor(host, port) {
    let c = smtpNew(host, port)
    c = setField(c, "useTor", "1")
    c = setField(c, "torHost", "127.0.0.1")
    c = setField(c, "torPort", "9050")
    emit c
}

func smtpConnect(c) {
    let useTor = getField(c, "useTor")
    if useTor == "1" {
        // Tor SOCKS5 proxy routing — fail-closed: never falls back to clearnet.
        let torHost = getField(c, "torHost")
        let torPortS = getField(c, "torPort")
        let tp = toInt(torPortS)
        if tp <= 0 { emit connR(c, "ERR: bad tor port: " + torPortS) }
        let tph = tp / 256
        let tpl = tp - tph * 256
        // Parse Tor proxy dotted-quad IPv4.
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
        // SOCKS5 greeting: version 5, 1 method, method = no-auth (0x00).
        // Send in pieces to avoid embedded-null string concat issues.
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
        if helloV != 5 || helloM != 0 {
            sockClose(fd)
            emit connR(c, "ERR: tor hello method rejected")
        }
        // SOCKS5 connect request: \x05\x01\x00\x03<addrlen><addr><port_hi><port_lo>
        let targetHost = getField(c, "host")
        let targetPortS = getField(c, "port")
        let tp2 = toInt(targetPortS)
        let t2h = tp2 / 256
        let t2l = tp2 - t2h * 256
        let addrLen = len(targetHost)
        // Send in pieces to avoid embedded-null string concat issues.
        let reqA = fromCharCode(5) + fromCharCode(1)
        let sr2a = sockSend(fd, reqA, 2)
        if sr2a < 0 { sockClose(fd); emit connR(c, "ERR: tor connect send failed: " + sr2a) }
        let sr2b = sockSend(fd, fromCharCode(0), 1)
        if sr2b < 0 { sockClose(fd); emit connR(c, "ERR: tor connect send failed: " + sr2b) }
        let sr2c = sockSend(fd, fromCharCode(3), 1)
        if sr2c < 0 { sockClose(fd); emit connR(c, "ERR: tor connect send failed: " + sr2c) }
        let sr2d = sockSend(fd, fromCharCode(addrLen), 1)
        if sr2d < 0 { sockClose(fd); emit connR(c, "ERR: tor connect send failed: " + sr2d) }
        let sr2e = sockSend(fd, targetHost, addrLen)
        if sr2e < 0 { sockClose(fd); emit connR(c, "ERR: tor connect send failed: " + sr2e) }
        let sr2f = sockSend(fd, fromCharCode(t2h), 1)
        if sr2f < 0 { sockClose(fd); emit connR(c, "ERR: tor connect send failed: " + sr2f) }
        let sr2g = sockSend(fd, fromCharCode(t2l), 1)
        if sr2g < 0 { sockClose(fd); emit connR(c, "ERR: tor connect send failed: " + sr2g) }
        if sr2 < 0 { sockClose(fd); emit connR(c, "ERR: tor connect request send failed: " + sr2) }
        let connResp = sockRecvStr(fd)
        if len(connResp) < 1 { sockClose(fd); emit connR(c, "ERR: tor connect response empty") }
        let connV = charCode(connResp[0])
        let connR2 = 0
        if len(connResp) >= 2 { connR2 = charCode(connResp[1]) }
        if connV != 5 || connR2 != 0 {
            sockClose(fd)
            emit connR(c, "ERR: tor circuit refused: reply=" + connR2)
        }
        c = setField(c, "fd", "" + fd)
        c = setField(c, "untagged", "")
        let greet = sockRecvStr(fd)
        if len(greet) == 0 {
            sockClose(fd)
            c = setField(c, "fd", "-1")
            emit connR(c, "ERR: connection closed")
        }
        greet = trim(greet)
        let code = substring(greet, 0, 3)
        let rest = trim(substring(greet, 4, len(greet)))
        c = setField(c, "greeting", greet)
        c = setField(c, "fd", "" + fd)
        emit connR(c, code + " " + rest)
    }
    let host = getField(c, "host")
    let portS = getField(c, "port")
    let p = toInt(portS)
    if p <= 0 { emit connR(c, "ERR: bad port: " + portS) }
    let ph = p / 256
    let pl = p - ph * 256
    // Parse dotted-quad IPv4 manually (avoids needing stdlib/string splitk).
    let n = len(host)
    let d1 = -1
    let d2 = -1
    let d3 = -1
    let i = 0
    while i < n {
        if substring(host, i, i + 1) == "." {
            if d1 < 0 { d1 = i }
            else if d2 < 0 { d2 = i }
            else if d3 < 0 { d3 = i }
        }
        i = i + 1
    }
    if d1 < 0 || d2 < 0 || d3 < 0 { emit connR(c, "ERR: bad host: " + host) }
    let a = toInt(substring(host, 0, d1))
    let b = toInt(substring(host, d1 + 1, d2))
    let cc = toInt(substring(host, d2 + 1, d3))
    let d = toInt(substring(host, d3 + 1, n))
    let fd = sockMake()
    if fd < 0 { emit connR(c, "ERR: sockMake failed") }
    let rc2 = sockConnect(fd, a, b, cc, d, ph, pl)
    if rc2 < 0 {
        sockClose(fd)
        emit connR(c, "ERR: sockConnect failed: " + rc2)
    }
    c = setField(c, "fd", "" + fd)
    c = setField(c, "untagged", "")
    let greet2 = sockRecvStr(fd)
    if len(greet2) == 0 {
        sockClose(fd)
        c = setField(c, "fd", "-1")
        emit connR(c, "ERR: connection closed")
    }
    greet2 = trim(greet2)
    let code2 = substring(greet2, 0, 3)
    let rest2 = trim(substring(greet2, 4, len(greet2)))
    c = setField(c, "greeting", greet2)
    c = setField(c, "fd", "" + fd)
    emit connR(c, code2 + " " + rest2)
}

func connR(c, r) {
    let s = structNew()
    s = setField(s, "c", c)
    s = setField(s, "r", r)
    emit s
}

// ---------- low-level send / receive ----------

func smtpSendRaw(c, data) {
    let fd = toInt(getField(c, "fd"))
    let total = len(data)
    let sent = 0
    while sent < total {
        let chunk = substring(data, sent, total)
        let rc = sockSend(fd, chunk, len(chunk))
        if rc < 0 { emit connR(c, "ERR: send failed: " + rc) }
        if rc <= 0 { break }
        sent = sent + rc
    }
    if sent < total { emit connR(c, "ERR: send incomplete") }
    else { emit connR(c, "OK") }
}

func smtpSendCommand(c, command) {
    let r = smtpSendRaw(c, command + crlf())
    c = getField(r, "c")
    let cr = smtpReadResponse(c)
    c = getField(cr, "c")
    emit connR(c, getField(cr, "r"))
}

// Read one server block from c.fd. SMTP responses are 3-digit codes; multiline
// replies continue with "code-..." and terminate with "code ...".
// Returns connR(c, "<code> <rest>") where <code> is the 3-digit reply code, or
// connR(c, "ERR: ...") on transport failure.
//
// sockRecvStr may return empty before the server's reply has arrived
// (non-blocking behavior on some backends). Retry with a yield between
// attempts until a real response line is found.
func smtpReadResponse(c) {
    let fd = toInt(getField(c, "fd"))
    let data = sockRecvStr(fd)
    // Retry if sockRecvStr returns empty before the server's reply arrives.
    // sockRecvStr can return empty on non-blocking sockets before the peer
    // has processed our data and sent its response.
    let retries = 0
    while len(data) == 0 && retries < 100 {
        exec("sleep 1")  // yield so the server process can send its reply
        data = sockRecvStr(fd)
        retries = retries + 1
    }
    if len(data) == 0 { emit connR(c, "ERR: connection closed") }
    c = setField(c, "untagged", "")
    let code = ""
    let rest = ""
    // Keep reading until we find a line starting with a 3-digit reply code.
    // The first sockRecvStr may return leftover untagged lines (e.g. "* CERTIFICATE...")
    // from a previous command; skip past them to find the actual response.
    while len(code) == 0 {
        let n = lineCount(data)
        let i = 0
        while i < n {
            let line = getLine(data, i)
            c = setField(c, "untagged", getField(c, "untagged") + lf() + line)
            if len(line) >= 3 {
                let c3 = substring(line, 0, 3)
                if isDigit(c3[0]) && isDigit(c3[1]) && isDigit(c3[2]) {
                    let cont = substring(line, 3, 4)
                    if len(line) > 3 && cont == "-" {
                        // continuation line: don't set code/rest
                    } else {
                        code = c3
                        rest = trim(substring(line, 4, len(line)))
                    }
                }
            }
            i = i + 1
        }
        if len(code) == 0 {
            exec("sleep 1")  // yield so the server process can send its reply
            let more = sockRecvStr(fd)
            if len(more) == 0 { emit connR(c, "ERR: connection closed") }
            data = data + more
        }
    }
    emit connR(c, code + " " + rest)
}

func smtpUntagged(c) {
    emit getField(c, "untagged")
}

func smtpIsSuccess(code) {
    if len(code) >= 1 { emit substring(code, 0, 1) == "2" }
    else { emit "0" }
}

func smtpIsIntermediate(code) {
    if len(code) >= 1 { emit substring(code, 0, 1) == "3" }
    else { emit "0" }
}

// ---------- EHLO / HELO ----------

func smtpEhlo(c) {
    let r = smtpSendCommand(c, "EHLO localhost")
    c = getField(r, "c")
    let resp = getField(r, "r")
    let code = substring(resp, 0, 3)
    if startsWith(code, "2") {
        c = setField(c, "caps", getField(c, "untagged"))
    }
    emit connR(c, resp)
}

func smtpHelo(c) {
    let r = smtpSendCommand(c, "HELO localhost")
    c = getField(r, "c")
    let resp = getField(r, "r")
    emit connR(c, resp)
}

// ---------- STARTTLS / certificate validation (protocol-layer simulation) ----------

func smtpStartTLS(c) {
    // smtpSendCommand already sent STARTTLS and read the response.
    let r = smtpSendCommand(c, "STARTTLS")
    c = getField(r, "c")
    let resp = getField(r, "r")
    emit connR(c, resp)
}

func smtpReadUntagged(c) {
    let fd = toInt(getField(c, "fd"))
    let data = sockRecvStr(fd)
    if len(data) == 0 { emit connR(c, "ERR: connection closed") }
    emit connR(c, data)
}

func smtpValidateCert(c, expectedHost) {
    // Read the follow-up "* CERTIFICATE CN=<host>" line from the socket.
    let data = getField(c, "untagged")
    let idx = indexOf(data, "CN=")
    if idx < 0 {
        let cr = smtpReadUntagged(c)
        c = getField(cr, "c")
        data = getField(cr, "r")
        idx = indexOf(data, "CN=")
        if idx < 0 { emit connR(c, "ERR: certificate rejected: no CN") }
    }
    let cn = ""
    if idx >= 0 {
        let after = substring(data, idx + 3, len(data))
        let sp = indexOf(after, " ")
        let nl = indexOf(after, "\r")
        let end = len(after)
        if sp >= 0 && sp < end { end = sp }
        if nl >= 0 && nl < end { end = nl }
        if end < 0 { end = len(after) }
        cn = trim(substring(after, 0, end))
    }
    if len(cn) == 0 { emit connR(c, "ERR: certificate rejected: no CN") }
    else if cn == expectedHost { emit connR(c, "OK " + cn) }
    else { emit connR(c, "ERR: certificate rejected: CN=" + cn + " != " + expectedHost) }
}

// ---------- MAIL / RCPT / DATA ----------

func smtpMailFrom(c, address) {
    // smtpSendCommand already sent MAIL FROM and read the response.
    let r = smtpSendCommand(c, "MAIL FROM: <" + address + ">")
    c = getField(r, "c")
    let resp = getField(r, "r")
    emit connR(c, resp)
}

func smtpRcptTo(c, address) {
    // smtpSendCommand already sent RCPT TO and read the response.
    let r = smtpSendCommand(c, "RCPT TO: <" + address + ">")
    c = getField(r, "c")
    let resp = getField(r, "r")
    emit connR(c, resp)
}

func smtpData(c, message) {
    // smtpSendCommand already sent "DATA\r\n" and read the 354 response.
    let r = smtpSendCommand(c, "DATA")
    c = getField(r, "c")
    let resp = getField(r, "r")
    let code = substring(resp, 0, 3)
    if !smtpIsIntermediate(code) { emit connR(c, resp) }
    // Send the message as-is, terminated by a dot line. The composed message
    // already ends with CRLF; the dot-terminator line ends the content, so the
    // captured content is the message minus its final CRLF. Do not add a second
    // CRLF here: endsWith on a CRLF-valued string behaves inconsistently
    // across backends (Linux vs macOS), which would make the transmitted bytes
    // differ between platforms.
    let s = smtpSendRaw(c, message + "." + crlf())
    c = getField(s, "c")
    let r2 = getField(s, "r")
    if startsWith(r2, "ERR:") { emit connR(c, r2) }
    // Read the server's 250 OK: queued response after the message data.
    // smtpSendRaw blocks until the data is written; the server then sends its
    // 250 reply which smtpReadResponse reads (blocking sockRecvStr).
    let cr = smtpReadResponse(c)
    c = getField(cr, "c")
    let resp2 = getField(cr, "r")
    emit connR(c, resp2)
}
// ---------- misc ----------

func smtpVrfy(c, user) {
    // smtpSendCommand already sent VRFY and read the response.
    let r = smtpSendCommand(c, "VRFY " + user)
    c = getField(r, "c")
    let resp = getField(r, "r")
    emit connR(c, resp)
}

func smtpNoop(c) {
    // smtpSendCommand already sent NOOP and read the response.
    let r = smtpSendCommand(c, "NOOP")
    c = getField(r, "c")
    let resp = getField(r, "r")
    emit connR(c, resp)
}

func smtpRset(c) {
    // smtpSendCommand already sent RSET and read the response.
    let r = smtpSendCommand(c, "RSET")
    c = getField(r, "c")
    let resp = getField(r, "r")
    emit connR(c, resp)
}

func smtpQuit(c) {
    let r = smtpSendCommand(c, "QUIT")
    c = getField(r, "c")
    let resp = getField(r, "r")
    let fd = toInt(getField(c, "fd"))
    c = setField(c, "fd", "-1")
    if fd > 2 { sockClose(fd) }
    emit connR(c, resp)
}
// ---------- AUTH LOGIN (base64) ----------

func smtpAuthLogin(c, user, password) {
    // smtpSendCommand already sent AUTH LOGIN and read the 334 response.
    let r = smtpSendCommand(c, "AUTH LOGIN")
    c = getField(r, "c")
    let resp = getField(r, "r")
    let code = substring(resp, 0, 3)
    if !smtpIsIntermediate(code) { emit connR(c, resp) }
    let b64user = base64(user)
    let s1 = smtpSendRaw(c, b64user + crlf())
    c = getField(s1, "c")
    let s1r = getField(s1, "r")
    if startsWith(s1r, "ERR:") { emit connR(c, s1r) }
    let cr2 = smtpReadResponse(c)
    c = getField(cr2, "c")
    let code2 = substring(getField(cr2, "r"), 0, 3)
    if !smtpIsIntermediate(code2) { emit connR(c, getField(cr2, "r")) }
    let b64pass = base64(password)
    let s2 = smtpSendRaw(c, b64pass + crlf())
    c = getField(s2, "c")
    let s2r = getField(s2, "r")
    if startsWith(s2r, "ERR:") { emit connR(c, s2r) }
    let cr3 = smtpReadResponse(c)
    c = getField(cr3, "c")
    let resp3 = getField(cr3, "r")
    emit connR(c, resp3)
}

// ---------- helpers ----------

func q(s) {
    emit "\"" + s + "\""
}

// Minimal base64 encoder (RFC 4648). Encodes ASCII input.
func base64(input) {
    let alphabet = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
    let out = sbNew()
    let n = len(input)
    let i = 0
    while i < n {
        let b0 = charCode(input[i])
        let b1 = 0
        let b2 = 0
        let remaining = n - i
        if remaining >= 2 { b1 = charCode(input[i + 1]) }
        if remaining >= 3 { b2 = charCode(input[i + 2]) }
        let triple = (b0 * 65536) + (b1 * 256) + b2
        out = sbAppend(out, substring(alphabet, (triple / 262144) % 64, (triple / 262144) % 64 + 1))
        out = sbAppend(out, substring(alphabet, (triple / 4096) % 64, (triple / 4096) % 64 + 1))
        if remaining >= 2 {
            out = sbAppend(out, substring(alphabet, (triple / 64) % 64, (triple / 64) % 64 + 1))
        } else {
            out = sbAppend(out, "=")
        }
        if remaining >= 3 {
            out = sbAppend(out, substring(alphabet, triple % 64, triple % 64 + 1))
        } else {
            out = sbAppend(out, "=")
        }
        i = i + 3
    }
    emit sbToString(out)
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
