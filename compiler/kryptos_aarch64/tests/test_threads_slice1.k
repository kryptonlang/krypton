// test_threads_slice1.k — Kryptos threads Slice 1 acceptance program.
// Contract (docs/threads-design.md Slice 1): spawned functions must not
// allocate and must not touch shared mutable globals except raw cells
// passed as their argument; the spawner joins before further allocation.
// Build: frontend IR -> Kryptos elf_host -> aarch64 ELF (see test-threads.sh).
// Expected output when executed on Linux aarch64 / qemu-aarch64:
//   6765
//   1000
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

func bumper(cell) {
    let i = 0
    while i < 250 {
        atomicInc(cell)
        i = i + 1
    }
    emit 0
}

just run {
    let hf = threadSpawn(funcptr(fib), 20)
    let rf = threadJoin(hf)
    print(rf)
    let cell = rawAlloc(8)
    rawWriteQword(cell, 0, 0)
    let h1 = threadSpawn(funcptr(bumper), cell)
    let h2 = threadSpawn(funcptr(bumper), cell)
    let h3 = threadSpawn(funcptr(bumper), cell)
    let h4 = threadSpawn(funcptr(bumper), cell)
    threadJoin(h1)
    threadJoin(h2)
    threadJoin(h3)
    threadJoin(h4)
    print(rawReadQword(cell, 0))
    let k = 0
    while k < 100 {
        let hx = threadSpawn(funcptr(fib), 10)
        threadJoin(hx)
        let junk = "gc-pressure-" + k
        k = k + 1
    }
    print("slice1-done")
}
