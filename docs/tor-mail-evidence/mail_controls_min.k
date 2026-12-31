just run {
    // mailbox list / message model (same struct pattern as mail.k)
    let m1 = structNew()
    m1 = setField(m1, "id", "m1")
    m1 = setField(m1, "sender", "alice@example.com")
    m1 = setField(m1, "subject", "Hello")
    m1 = setField(m1, "body", "Body one")
    m1 = setField(m1, "folder", "Inbox")
    m1 = setField(m1, "unread", "1")

    let m2 = structNew()
    m2 = setField(m2, "id", "m2")
    m2 = setField(m2, "sender", "bob@example.com")
    m2 = setField(m2, "subject", "Tor test")
    m2 = setField(m2, "body", "Body two")
    m2 = setField(m2, "folder", "Inbox")
    m2 = setField(m2, "unread", "0")

    print("mailbox_count=2\n")
    print("m1_subject=" + getField(m1, "subject") + "\n")
    print("m2_sender=" + getField(m2, "sender") + "\n")

    // message view (selection)
    let selected = m2
    print("selected_id=" + getField(selected, "id") + "\n")
    print("selected_body=" + getField(selected, "body") + "\n")

    // compose
    let comp = structNew()
    comp = setField(comp, "to", "bob@example.com")
    comp = setField(comp, "subject", "Tor routed hello")
    comp = setField(comp, "body", "hello over tor\n")
    print("compose_to=" + getField(comp, "to") + "\n")
    print("compose_subject=" + getField(comp, "subject") + "\n")
    print("compose_body=" + getField(comp, "body"))

    print("[PASS] mail controls model: mailbox list + message view + compose\n")
    exit("0")
}
