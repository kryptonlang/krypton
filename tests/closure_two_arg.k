// 2-arg closure call stack-discipline regression (Windows ARM64 gate).
// Exercises consumed result, discarded expression statements, and closure
// parameter dispatch; 20M-call consumed loop would exceed the 256 MiB
// image data area if x20 drifted even one slot per call.

func apply2(cb: closure, x, y) {
    emit cb(x, y)
}

func twice2(cb: closure, x, y) {
    let one = cb(x, y)
    emit cb(one, y)
}

just run {
    let cap = 7
    let f = func(a, b) { emit a + b * 10 + cap }
    print("f(3,4)=" + f(3, 4) + " expect50")
    print("apply2=" + apply2(f, 2, 3) + " expect39")
    print("twice2=" + twice2(f, 2, 3) + " expect76")
    let i = 0
    let last = 0
    while i < 20000000 {
        last = f(i, 1)
        i += 1
    }
    print("consumed=" + last + " expect20000016")
    i = 0
    while i < 5000000 {
        f(i, 1)
        i += 1
    }
    let keep = 97531
    print("keep=" + keep + " expect97531")
    let ok = 1
    if last != 20000016 { ok = 0 }
    if keep != 97531 { ok = 0 }
    if ok == 1 { print("TWO_ARG_CLOSURE_PASS") } else { print("TWO_ARG_CLOSURE_FAIL")  exit(1) }
}
