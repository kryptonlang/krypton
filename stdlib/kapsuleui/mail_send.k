module kapsuleui_mail_send

import "k:kapsuleui/mail"
import "../../../socam/src/socam/smtp.k"

func mailAppSmtpConfig(app, host, port, user, pass) {
    app = setField(app, "smtpHost", host)
    app = setField(app, "smtpPort", port)
    app = setField(app, "smtpUser", user)
    app = setField(app, "smtpPassword", pass)
    emit app
}

// Add a main function for testing
func main() {
    let app = {}
    mailAppSend(app)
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
            }
            i = i + 1
        }
    }
}