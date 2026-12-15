// test_threads_slice7.k — Kryptos threads Slice 7 acceptance program.
// Futex timed wait (threadJoinTimeout): a 1ms join timeout expires while
// the worker is still running and returns -2 WITHOUT consuming the wake
// (the same handle then joins successfully); a generous timeout returns
// the worker result promptly when it finishes; a null handle fails
// closed with -1 immediately.
// Expected output on Linux aarch64 / qemu-aarch64:
//   -2
//   77
//   -1
//   slice7-done

func sleeper(n) {
    let s = 0
    let i = 0
    while i < 3000000 {
        s = s + i
        i = i + 1
    }
    emit 77
}

just run {
    let h = threadSpawn(funcptr(sleeper), 0)
    print(threadJoinTimeout(h, 1))
    print(threadJoinTimeout(h, 60000))
    print(threadJoinTimeout(0, 10))
    print("slice7-done")
}
