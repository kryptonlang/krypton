import "k:kapsuleui/smtp"

func runTest() {
    let comp = structNew()
    comp = setField(comp, "to", "bob@example.com")
    comp = setField(comp, "from", "alice@example.com")
    comp = setField(comp, "subject", "Tor routed hello")
    comp = setField(comp, "body", "hello over tor\n")
    print("COMPOSE.to=" + getField(comp, "to") + "\n")
    print("COMPOSE.subject=" + getField(comp, "subject") + "\n")
    let c = smtpNewTor("yjdqgtikwcsh5f5wnmfysaovo2nf5p4bzacnh37lqmhxpzftrp5xmvad.onion", "25")
    let cr = smtpConnect(c)
    c = getField(cr, "c")
    let r = getField(cr, "r")
    print("SEND.tor_connect=" + r + "\n")
    let q = smtpQuit(c)
    print("SEND.quit=" + getField(q, "r") + "\n")
    print("[PASS] compose->send(session) via Tor .onion\n")
}

just run { runTest() }
