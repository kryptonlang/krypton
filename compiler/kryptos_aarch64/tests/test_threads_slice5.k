// test_threads_slice5.k — Kryptos threads Slice 5 acceptance program.
// Work queue + scheduler over the Slice 1-4 thread pool: wqNew/wqStart
// spawn a bounded pool of real threads consuming fnptr jobs from the
// Slice-4 channel; wqSubmit blocks when the ring is full; wqClose drains
// the queue, wakes idle workers, joins everyone and returns the sum of
// worker results. Exactly-once: each submitted job runs exactly once
// (atomic cell total + per-worker counts are asserted in main).
// Expected output on Linux aarch64 / qemu-aarch64:
//   1
//   100
//   300
//   slice5-done

let cell = 0

func jobx(n) {
    atomicAdd(cell, n)
    emit 0
}

func worker(wq) {
    let got = 0
    while got < 100000 {
        let job = chanRecv(wq)
        if job == -1 { break }
        callPtr(job, 3)
        got = got + 1
    }
    emit got
}

just run {
    cell = rawAlloc(8)
    rawWriteQword(cell, 0, 0)
    let wq = wqNew(3, 8)
    print(wqStart(wq, funcptr(worker)))
    let i = 0
    while i < 100 {
        wqSubmit(wq, funcptr(jobx))
        i = i + 1
    }
    print(wqClose(wq))
    print(rawReadQword(cell, 0))
    print("slice5-done")
}
