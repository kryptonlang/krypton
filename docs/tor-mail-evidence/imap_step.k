just run {
    let fd = sockMake()
    print("fd=" + fd + "\n")
    let rc = sockConnect(fd, 127, 0, 0, 1, 0, 9050)
    print("connect_rc=" + rc + "\n")
    if rc < 0 { print("FAIL connect\n") exit("1") }
    let a = fromCharCode(5) + fromCharCode(1)
    let sr1 = sockSend(fd, a, 2)
    let sr2 = sockSend(fd, fromCharCode(0), 1)
    print("hello_sent=" + sr1 + " " + sr2 + "\n")
    let hr = sockRecvStr(fd)
    print("hello_resp_len=" + len(hr) + "\n")
    if len(hr) > 0 { print("hello_resp[0]=" + charCode(hr[0]) + "\n") }
    let target = "c75assygjtuyr632mdper3hpxmbjvcwgrrx5l2cdvrndtd7yv3qyguqd.onion"
    let tlen = len(target)
    print("target_len=" + tlen + "\n")
    let b1 = fromCharCode(5) + fromCharCode(1)
    sockSend(fd, b1, 2)
    sockSend(fd, fromCharCode(0), 1)
    sockSend(fd, fromCharCode(3), 1)
    sockSend(fd, fromCharCode(tlen), 1)
    sockSend(fd, target, tlen)
    sockSend(fd, fromCharCode(0), 1)
    sockSend(fd, fromCharCode(143), 1)
    print("req_sent\n")
    let cr = sockRecvStr(fd)
    print("conn_resp_len=" + len(cr) + "\n")
    if len(cr) > 0 { print("conn_resp[0]=" + charCode(cr[0]) + "\n") }
    let banner = sockRecvStr(fd)
    print("banner=" + banner + "\n")
    sockClose(fd)
    exit("0")
}
