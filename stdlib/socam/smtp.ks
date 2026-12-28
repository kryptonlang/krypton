// Stub module for socam SMTP functions.
// Provides minimal stubs so that mail_send.k can import it without error.
// The real implementation would be in the actual Socam implementation.
export func smtpConnect(host, port, user, pass) {
    // Placeholder: normally establishes a connection.
    emit "connected"
}
export func smtpEhlo(conn) {
    // Placeholder: normally sends EHLO.
    emit "ehlo"
}
export func smtpMailFrom(conn, sender) {
    // Placeholder: normally sends MAIL FROM.
    emit "mail-from"
}
export func smtpRcptTo(conn, recipient) {
    // Placeholder: normally sends RCPT TO.
    emit "rcpt-to"
}
export func smtpData(conn, data) {
    // Placeholder: normally sends DATA.
    emit "data"
}
export func smtpQuit(conn) {
    // Placeholder: normally sends QUIT.
    emit "quit"
}