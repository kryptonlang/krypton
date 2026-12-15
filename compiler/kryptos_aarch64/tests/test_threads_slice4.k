// test_threads_slice4.k — Kryptos threads Slice 4 acceptance program.
// Bounded MPMC channel on real threads: blocking chanSend/chanRecv
// (futex sleep, no busy-wait), chanClose wakes blocked receivers which
// fail cleanly with -1 once drained. 4 producers x 250 messages into a
// capacity-16 channel, 2 consumers drain after close; every message must
// be delivered exactly once (atomic total is checked).
// Expected output on Linux aarch64 / qemu-aarch64:
//   250
//   250
//   250
//   250
//   1
//   1000
//   1624500
//   -1
//   slice4-done

func producer(pair) {
    let ch = rawReadQword(pair, 0)
    let base = rawReadQword(pair, 8)
    let i = 0
    while i < 250 {
        let ok = chanSend(ch, base + i)
        if ok == 0 { emit -1 }
        i = i + 1
    }
    emit 250
}

func consumer(pair) {
    let ch = rawReadQword(pair, 0)
    let cell = rawReadQword(pair, 8)
    let got = 0
    while got < 200000 {
        let v = chanRecv(ch)
        if v == -1 { break }
        atomicAdd(cell, v)
        got = got + 1
    }
    emit got
}

func recvonce(ch) {
    emit chanRecv(ch)
}

just run {
    let ch = chanNew(16)
    let total = rawAlloc(8)
    rawWriteQword(total, 0, 0)
    let pairs = rawAlloc(32)
    rawWriteQword(pairs, 0, ch)
    rawWriteQword(pairs, 8, 0)
    rawWriteQword(pairs, 16, ch)
    rawWriteQword(pairs, 24, total)
    let p1 = rawAlloc(16)
    rawWriteQword(p1, 0, ch)
    rawWriteQword(p1, 8, 0)
    let p2 = rawAlloc(16)
    rawWriteQword(p2, 0, ch)
    rawWriteQword(p2, 8, 1000)
    let p3 = rawAlloc(16)
    rawWriteQword(p3, 0, ch)
    rawWriteQword(p3, 8, 2000)
    let p4 = rawAlloc(16)
    rawWriteQword(p4, 0, ch)
    rawWriteQword(p4, 8, 3000)
    let h1 = threadSpawn(funcptr(producer), p1)
    let h2 = threadSpawn(funcptr(producer), p2)
    let h3 = threadSpawn(funcptr(producer), p3)
    let h4 = threadSpawn(funcptr(producer), p4)
    let c1 = threadSpawn(funcptr(consumer), pairs)
    let c2 = threadSpawn(funcptr(consumer), pairs + 16)
    print(threadJoin(h1))
    print(threadJoin(h2))
    print(threadJoin(h3))
    print(threadJoin(h4))
    print(chanClose(ch))
    let got = threadJoin(c1) + threadJoin(c2)
    print(got)
    print(rawReadQword(total, 0))
    let ch2 = chanNew(4)
    let hx = threadSpawn(funcptr(recvonce), ch2)
    print(chanClose(ch2))
    print(threadJoin(hx))
    print("slice4-done")
}
