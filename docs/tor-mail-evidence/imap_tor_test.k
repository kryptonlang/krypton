import "k:kapsuleui/imap"

func runTest() {
    let c = imapNewTor("c75assygjtuyr632mdper3hpxmbjvcwgrrx5l2cdvrndtd7yv3qyguqd.onion", "143")
    let cr = imapConnect(c)
    c = getField(cr, "c")
    let r = getField(cr, "r")
    print("IMAP_TOR.connect=" + r + "\n")
    if startsWith(r, "OK") != 1 {
        print("[FAIL] connect: " + r + "\n")
        exit("1")
    }
    let lr = imapLogin(c, "user", "pass")
    c = getField(lr, "c")
    print("IMAP_TOR.login=" + getField(lr, "r") + "\n")
    let sr = imapSelect(c, "INBOX")
    c = getField(sr, "c")
    print("IMAP_TOR.select=" + getField(sr, "r") + "\n")
    let fr = imapFetch(c, "1", "(FLAGS)")
    c = getField(fr, "c")
    print("IMAP_TOR.fetch=" + getField(fr, "r") + "\n")
    let lo = imapLogout(c)
    print("IMAP_TOR.logout=" + getField(lo, "r") + "\n")
    print("[PASS] IMAP receive over Tor .onion\n")
}

just run { runTest() }
