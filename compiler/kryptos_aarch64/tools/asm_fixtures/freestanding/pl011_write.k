// Gate 2 Slice C fixture — PL011 UART-style MMIO write sequence (freestanding).
func pl011_puts() {
    mmioStore32(0x09000000, 0x48)
    mmioStore32(0x09000000, 0x69)
    dsb("sy")
    isb()
}
