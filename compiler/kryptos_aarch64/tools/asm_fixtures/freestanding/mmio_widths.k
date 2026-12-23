// Gate 2 Slice C fixture — volatile MMIO loads/stores at 8/16/32/64-bit widths.
func mmio_widths() {
    let a = mmioLoad8(0x1000)
    let b = mmioLoad16(0x1000)
    let c = mmioLoad32(0x1000)
    let d = mmioLoad64(0x1000)
    mmioStore8(0x1000, 0x11)
    mmioStore16(0x1000, 0x2233)
    mmioStore32(0x1000, 0x44556677)
    mmioStore64(0x1000, 0x12345678)
}
