import "k:kapsuleui/smtp"

just run {
    let c = smtpNewTor("192.168.1.98", "49634")
    let cr = smtpConnect(c)
    c = getField(cr, "c")
    let r = getField(cr, "r")
    print("TOR_NEGATIVE connect result=" + r + "\n")
    if startsWith(r, "2") {
        print("[FAIL] Tor negative: connect succeeded when Tor should be down\n")
        let qr = smtpQuit(c)
        exit("1")
    } else {
        print("[PASS] Tor negative: connect refused when Tor is down (fail-closed)\n")
        exit("0")
    }
}
