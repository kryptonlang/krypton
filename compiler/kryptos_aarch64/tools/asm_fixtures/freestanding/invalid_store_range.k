// Gate 2 Slice C fixture — invalid: store value out of range for 8-bit width.
func bad_store() {
    mmioStore8(0x1000, 300)
}
