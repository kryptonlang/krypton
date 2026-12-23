// Gate 2 Slice C fixture — invalid: unknown MMIO width intrinsic.
func bad_width() {
    mmioStore7(0x1000, 1)
}
