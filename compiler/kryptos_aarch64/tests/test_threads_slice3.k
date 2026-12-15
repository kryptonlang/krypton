// test_threads_slice3.k — Kryptos threads Slice 3 acceptance program.
// Slice 3: per-thread GC roots + thread-safe bump cell. Workers allocate
// GC-managed values (StringBuilder growth goes through the alloc wrapper,
// which derives the worker's GC cell from x22 via the thread registry and
// serializes GC blob calls under a global GC lock) in addition to their
// thread-local raw arena (threadAlloc). Main-thread allocation after joins
// must be unaffected (join restores the main gc_base_slot).
// Expected output on Linux aarch64 / qemu-aarch64:
//   7250
//   7250
//   7250
//   7250
//   1000
//   gc-ok-250
//   slice3-done

func bumper3(ctrl) {
    let cell = threadArg(ctrl)
    let buf = threadAlloc(ctrl, 64)
    if buf == 0 { emit -1 }
    rawWriteQword(buf, 0, 7)
    let sb = sbNew()
    let i = 0
    while i < 250 {
        sb = sbAppend(sb, "x")
        atomicAdd(cell, 1)
        i = i + 1
    }
    let s = sbToString(sb)
    emit len(s) + rawReadQword(buf, 0) * 1000
}

func fib(n) {
    let a = 0
    let b = 1
    let i = 0
    while i < n {
        let t = a + b
        a = b
        b = t
        i = i + 1
    }
    emit a
}

just run {
    let cell = rawAlloc(8)
    rawWriteQword(cell, 0, 0)
    let c1 = threadCtrlAlloc()
    let c2 = threadCtrlAlloc()
    let c3 = threadCtrlAlloc()
    let c4 = threadCtrlAlloc()
    let h1 = threadSpawn2(funcptr(bumper3), cell, c1)
    let h2 = threadSpawn2(funcptr(bumper3), cell, c2)
    let h3 = threadSpawn2(funcptr(bumper3), cell, c3)
    let h4 = threadSpawn2(funcptr(bumper3), cell, c4)
    print(threadJoin(h1))
    print(threadJoin(h2))
    print(threadJoin(h3))
    print(threadJoin(h4))
    print(rawReadQword(cell, 0))
    let sb = sbNew()
    let j = 0
    while j < 250 {
        sb = sbAppend(sb, "y")
        j = j + 1
    }
    print("gc-ok-" + len(sbToString(sb)))
    let k = 0
    while k < 100 {
        let hx = threadSpawn(funcptr(fib), 10)
        threadJoin(hx)
        let junk = "gc-pressure-" + k
        k = k + 1
    }
    print("slice3-done")
}
