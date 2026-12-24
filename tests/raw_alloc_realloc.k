// rawAlloc / rawWriteQword / rawReadQword / rawRealloc / rawFree regression (Windows ARM64).
just run {
    let p = rawAlloc(32)
    rawWriteQword(p, 0, 12345)
    rawWriteQword(p, 8, 67890)
    print("p0=" + rawReadQword(p, 0) + " p8=" + rawReadQword(p, 8))
    let q = rawRealloc(p, 128)
    print("q0=" + rawReadQword(q, 0) + " q8=" + rawReadQword(q, 8))
    rawWriteQword(q, 16, 24680)
    print("q16=" + rawReadQword(q, 16))
    rawFree(q)
    let ok = 1
    if rawReadQword(q, 0) != 12345 { ok = 0 }
    if rawReadQword(q, 8) != 67890 { ok = 0 }
    if rawReadQword(q, 16) != 24680 { ok = 0 }
    if ok == 1 { print("RAW_ALLOC_REALLOC_PASS") } else { print("RAW_ALLOC_REALLOC_FAIL")  exit(1) }
}
