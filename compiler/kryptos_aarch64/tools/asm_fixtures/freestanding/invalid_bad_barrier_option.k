// Gate 2 Slice C fixture — invalid: unknown barrier option.
func bad_barrier() {
    dsb("bogus")
}
