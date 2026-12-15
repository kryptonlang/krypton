// test_threads_slice8.k — Kryptos threads Slice 8 acceptance program.
// Async I/O seam: aWaitReadable(fd, ms) readiness waits (1 readable /
// 0 timeout / -1 invalid) over a loopback TCP pair built with the
// existing socket helpers. Nothing is sent before the first wait, so
// the 1ms wait must time out; after send, the peer is readable and the
// payload arrives intact. Invalid fd / negative timeout fail closed.
// Expected output on Linux aarch64 / qemu-aarch64:
//   0
//   1
//   hello
//   -1
//   -1
//   slice8-done

just run {
    let server = sockMake()
    sockBind(server, 117, 241)
    sockListen(server, 4)
    let client = sockMake()
    sockConnect(client, 127, 0, 0, 1, 117, 241)
    let peer = sockAccept(server)
    print(aWaitReadable(peer, 1))
    sockSend(client, "hello", 5)
    print(aWaitReadable(peer, 5000))
    print(sockRecvStr(peer))
    print(aWaitReadable(-1, 10))
    print(aWaitReadable(peer, -5))
    sockClose(peer)
    sockClose(client)
    sockClose(server)
    print("slice8-done")
}
