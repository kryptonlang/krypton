// test_threads_slice2.k — Kryptos threads Slice 2 acceptance program.
// Slice 2 additions over Slice 1: atomicAdd, atomicCas, explicit control
// blocks (threadCtrlAlloc/threadSpawn2/threadArg/threadAlloc), join munmap.
// Same contract: spawned fns allocate only thread-local raw arena memory
// via threadAlloc (never GC-managed values); shared mutation is only via
// atomic* on raw cells passed as arguments.
// Expected output on Linux aarch64 / qemu-aarch64:
//   6765
//   7
//   7
//   7
//   7
//   1000
//   1
//   slice1-done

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

func bumper2(ctrl) {
    let cell = threadArg(ctrl)
    let buf = threadAlloc(ctrl, 64)
    if buf == 0 { emit -1 }
    rawWriteQword(buf, 0, 7)
    let i = 0
    while i < 250 {
        atomicAdd(cell, 1)
        i = i + 1
    }
    emit rawReadQword(buf, 0)
}

func casworker(cell) {
    emit atomicCas(cell, 0, 1)
}

just run {
    let hf = threadSpawn(funcptr(fib), 20)
    print(threadJoin(hf))
    let cell = rawAlloc(8)
    rawWriteQword(cell, 0, 0)
    let c1 = threadCtrlAlloc()
    let c2 = threadCtrlAlloc()
    let c3 = threadCtrlAlloc()
    let c4 = threadCtrlAlloc()
    let h1 = threadSpawn2(funcptr(bumper2), cell, c1)
    let h2 = threadSpawn2(funcptr(bumper2), cell, c2)
    let h3 = threadSpawn2(funcptr(bumper2), cell, c3)
    let h4 = threadSpawn2(funcptr(bumper2), cell, c4)
    print(threadJoin(h1))
    print(threadJoin(h2))
    print(threadJoin(h3))
    print(threadJoin(h4))
    print(rawReadQword(cell, 0))
    let cell2 = rawAlloc(8)
    rawWriteQword(cell2, 0, 0)
    let ha = threadSpawn(funcptr(casworker), cell2)
    let hb = threadSpawn(funcptr(casworker), cell2)
    let hc = threadSpawn(funcptr(casworker), cell2)
    let hd = threadSpawn(funcptr(casworker), cell2)
    let sum = threadJoin(ha) + threadJoin(hb) + threadJoin(hc) + threadJoin(hd)
    print(sum)
    let k = 0
    while k < 100 {
        let hx = threadSpawn(funcptr(fib), 10)
        threadJoin(hx)
        let junk = "gc-pressure-" + k
        k = k + 1
    }
    print("slice1-done")
}
