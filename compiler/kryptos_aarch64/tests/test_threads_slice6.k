// test_threads_slice6.k — Kryptos threads Slice 6 acceptance program.
// Non-blocking channel ops (chanTrySend/chanTryRecv) + atomic completion
// (atomicSwap/atomicLoad/atomicStore). Try-send on a full channel returns
// 0 without blocking; try-recv on an empty channel returns -1 without
// blocking. Threaded part: producer retries chanTrySend (user-level
// retry while the consumer drains — the runtime itself never busy-waits),
// consumer uses blocking chanRecv; atomic total proves exactly-once.
// Expected output on Linux aarch64 / qemu-aarch64:
//   1
//   1
//   0
//   11
//   22
//   -1
//   5
//   9
//   4
//   100
//   100
//   4950
//   slice6-done

func producer6(pair) {
    let ch = rawReadQword(pair, 0)
    let i = 0
    while i < 100 {
        if chanTrySend(ch, i) == 1 { i = i + 1 }
    }
    emit i
}

func consumer6(pair) {
    let ch = rawReadQword(pair, 0)
    let cell = rawReadQword(pair, 8)
    let got = 0
    while got < 100 {
        let v = chanRecv(ch)
        atomicAdd(cell, v)
        got = got + 1
    }
    emit got
}

just run {
    let ch = chanNew(2)
    print(chanTrySend(ch, 11))
    print(chanTrySend(ch, 22))
    print(chanTrySend(ch, 33))
    print(chanTryRecv(ch))
    print(chanTryRecv(ch))
    print(chanTryRecv(ch))
    let cell = rawAlloc(8)
    rawWriteQword(cell, 0, 5)
    print(atomicSwap(cell, 9))
    print(atomicLoad(cell))
    atomicStore(cell, 4)
    print(atomicLoad(cell))
    let ch2 = chanNew(4)
    let total = rawAlloc(8)
    rawWriteQword(total, 0, 0)
    let pp = rawAlloc(16)
    rawWriteQword(pp, 0, ch2)
    rawWriteQword(pp, 8, 0)
    let cp = rawAlloc(16)
    rawWriteQword(cp, 0, ch2)
    rawWriteQword(cp, 8, total)
    let hp = threadSpawn(funcptr(producer6), pp)
    let hc = threadSpawn(funcptr(consumer6), cp)
    print(threadJoin(hp))
    print(threadJoin(hc))
    print(rawReadQword(total, 0))
    print("slice6-done")
}
