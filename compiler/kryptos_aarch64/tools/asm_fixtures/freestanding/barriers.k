// Gate 2 Slice C fixture — barrier + wait-for-interrupt intrinsics.
func barriers() {
    dsb("sy")
    dsb("ish")
    dsb("ishst")
    dmb("ish")
    dmb("ishld")
    isb()
    wfi()
}
