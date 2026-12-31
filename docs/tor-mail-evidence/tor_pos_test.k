import "k:kapsuleui/smtp"

just run {
    let c = smtpNewTor("yjdqgtikwcsh5f5wnmfysaovo2nf5p4bzacnh37lqmhxpzftrp5xmvad.onion", "25")
    let cr = smtpConnect(c)
    c = getField(cr, "c")
    let r = getField(cr, "r")
    print("TOR_POSITIVE connect result=" + r + "\n")
    if startsWith(r, "2") {
        print("[PASS] Tor positive: SMTP greeting received through Tor (.onion)\n")
        let qr = smtpQuit(c)
        let qr2 = getField(qr, "r")
        print("QUIT=" + qr2 + "\n")
        exit("0")
    } else {
        print("[FAIL] Tor positive: no SMTP greeting via Tor, got: " + r + "\n")
        exit("1")
    }
}
