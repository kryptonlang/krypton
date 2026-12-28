import "../socam/smtp.ks"
import "k:kapsuleui/mail"

func mailAppSmtpConfig(app, host, port, user, pass) {
    app = setField(app, "smtpHost", host)
    app = setField(app, "smtpPort", port)
    app = setField(app, "smtpUser", user)
    app = setField(app, "smtpPassword", pass)
    emit app
}

just run {
    emit "mail_send test"
}