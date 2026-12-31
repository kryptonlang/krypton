import "k:kapsuleui/imap"

func runTest() {
    let c = imapNewTor("c75assygjtuyr632mdper3hpxmbjvcwgrrx5l2cdvrndtd7yv3qyguqd.onion", "143")
    let cr = imapConnect(c)
    let r = getField(cr, "r")
    print("IMAP_TOR_NEG.connect=" + r + "\n")
    if startsWith(r, "OK") == 1 {
        print("[FAIL] connected despite Tor down\n")
        exit("1")
    } else {
        print("[PASS] IMAP Tor negative: fail-closed (no clearnet)\n")
        exit("0")
    }
}

just run { runTest() }
